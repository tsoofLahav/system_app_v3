import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'format_range.dart';
import 'span_text_editing_controller.dart';
import '../../../infrastructure/platform/platform_text.dart';
import '../../../app/widgets/app_context_menu.dart';
import '../editor/document_mark.dart';
import '../editor/document_text_flow.dart';
import 'text_formatting.dart';

/// Active block text field for context-menu clipboard/format actions.
///
/// See [RICH_TEXT.md]. Keeps a frozen [FormatRange] for the duration of each menu.
class BlockTextFocusRegistry {
  BlockTextFocusRegistry._();

  static TextEditingController? activeController;
  static VoidCallback? onChanged;
  static Map<String, dynamic>? activeBlockContent;
  static FocusNode? activeFocusNode;
  static int? activeBlockId;
  static int? activeTaskId;
  static double baseFontSize = 12.5;

  /// The flow of the editor the caret is in, when there is one. Its presence is
  /// what lets actions reach across parts.
  static DocumentTextFlow? activeFlow;

  static int _menuSessionDepth = 0;
  static int _menuEpoch = 0;

  /// Bumped on every top-level [openMenuSession] so a stale
  /// [closeMenuSession] from a dismissed menu cannot unfreeze the next one.
  static int _sessionToken = 0;
  static FormatRange? _frozenRange;
  static DocumentMark? _frozenMark;
  static TextEditingController? _frozenController;
  static DocumentMark? _pendingMark;

  /// Last non-collapsed selection on a controller — survives macOS EditableText
  /// collapsing the selection on secondary-tap-up before the menu freezes.
  static TextEditingController? _snapshotController;
  static TextSelection? _snapshotSelection;

  static final ValueNotifier<int> menuSessionListenable = ValueNotifier(0);

  static int _emojiPickerSessionDepth = 0;
  static _EmojiPickerTarget? _emojiPickerTarget;
  static bool _emojiPickerPrefersDocument = false;

  static int _aiInsertSessionDepth = 0;
  static _AiInsertTarget? _aiInsertTarget;
  static _RecentTextTarget? _recentTarget;

  // A value snapshot of the last writing target, separate from context-menu
  // freezes. Chrome may blur the field before its onPressed callback runs.
  static FocusNode? _agentTargetNode;
  static String? _agentTargetText;

  static void clearAgentTarget() {
    _agentTargetNode = null;
    _agentTargetText = null;
  }

  static String? textForAgent(bool Function(FocusNode node) owns) {
    final controller = activeController;
    if (controller != null && activeFocusNode?.hasFocus == true) {
      _noteAgentTarget(controller);
    }
    final node = _agentTargetNode;
    return node != null && owns(node) ? _agentTargetText : null;
  }

  static void _noteAgentTarget(TextEditingController controller) {
    if (!identical(controller, activeController) ||
        activeFocusNode?.hasFocus != true ||
        !controller.selection.isValid) {
      return;
    }
    final mark = _resolveLiveMark();
    _agentTargetNode = activeFocusNode;
    _agentTargetText = mark.text;
  }

  static final ValueNotifier<int> focusListenable = ValueNotifier(0);

  static bool get hasFocus => activeController != null;
  static bool get isInMenuSession => _menuSessionDepth > 0;

  /// A new right-click is aiming. Drop the previous menu freeze so this
  /// pointer can mark a different line and open its menu — even while the
  /// last right-click menu is still on screen.
  ///
  /// Completing the old [openMenuSession] is async (the overlay Completer),
  /// so a second [openMenuSession] would otherwise look nested and keep the
  /// first freeze.
  static void beginNewPointerAim() {
    _menuEpoch++;
    _sessionToken++;
    AppContextMenu.dismissActive();
    _menuSessionDepth = 0;
    _frozenMark = null;
    _frozenRange = null;
    _frozenController = null;
    _pendingMark = null;
    discardTransientMark();
    FormatRange.clearPending();
    menuSessionListenable.value++;
  }

  static bool get isInEmojiPickerSession => _emojiPickerSessionDepth > 0;
  static bool get hasEmojiPickerTarget => _emojiPickerTarget != null;
  static bool get emojiPickerPrefersDocument => _emojiPickerPrefersDocument;
  static FormatRange? get frozenFormatRange => _frozenRange;

  /// True when the live/recent embed field is inside [owns].
  static bool markBelongsTo(bool Function(FocusNode node) owns) {
    final node = activeFocusNode ?? _recentTarget?.focusNode;
    if (node == null) return false;
    return owns(node);
  }

  /// The mark an open menu will act on, frozen when the menu opened.
  static DocumentMark? get frozenMark => _frozenMark;

  /// The single target for any action: the current selection, or the line at
  /// the caret when nothing is marked.
  ///
  /// Every action must go through this — see [DocumentMark]. While a menu is
  /// open the mark frozen at open time wins, so the target cannot shift under
  /// the user mid-menu.
  static DocumentMark resolveMark() {
    final frozen = _frozenMark;
    if (frozen != null && frozen.isValid) return frozen;
    final pending = _pendingMark;
    if (pending != null && pending.isValid) return pending;
    return _resolveLiveMark();
  }

  static DocumentMark _resolveLiveMark() {
    final flow = activeFlow;
    if (flow != null) {
      final mark = DocumentMark.resolve(flow);
      if (mark.isValid) return mark;
    }

    final controller = activeController ?? _recentTarget?.controller;
    if (controller == null) return const DocumentMark.empty();
    return DocumentMark.resolveForController(
      controller,
      onChanged: onChanged ?? _recentTarget?.onChanged,
    );
  }

  /// Remember a real text selection so a later right-click can still freeze it
  /// if the platform clears the selection before [capturePendingMark].
  static void noteLiveSelection(TextEditingController controller) {
    _noteAgentTarget(controller);
    final sel = controller.selection;
    if (!sel.isValid || sel.isCollapsed) return;
    _snapshotController = controller;
    _snapshotSelection = sel;
  }

  /// Drop a leftover snapshot / pending mark so a new pointer aim can freeze
  /// the caret line instead of the previous selection on this field.
  static void discardTransientMark() {
    _pendingMark = null;
    _snapshotController = null;
    _snapshotSelection = null;
  }

  static void _collapseIfMarked(TextEditingController? controller) {
    if (controller == null) return;
    final sel = controller.selection;
    if (!sel.isValid || sel.isCollapsed) return;
    try {
      controller.selection = TextSelection.collapsed(offset: sel.extentOffset);
    } catch (_) {}
  }

  /// Captured on secondary pointer-down, before opening the menu can disturb
  /// focus or collapse the selection.
  static void capturePendingMark() {
    if (_pendingMark != null && _pendingMark!.isValid) return;

    final flow = activeFlow;
    if (flow != null &&
        flow.selection != null &&
        !flow.selection!.isCollapsed) {
      final mark = DocumentMark.resolve(flow);
      if (mark.isValid) {
        _pendingMark = mark;
        return;
      }
    }

    final controller = activeController ?? _recentTarget?.controller;
    if (controller != null) {
      final sel = controller.selection;
      if (sel.isValid && !sel.isCollapsed) {
        _pendingMark = DocumentMark([
          MarkedSpan(
            controller: controller,
            start: sel.start,
            end: sel.end,
            segmentId: activeFlow?.focusedSegmentId,
            onChanged: onChanged ?? _recentTarget?.onChanged,
          ),
        ], fromMarking: true);
        return;
      }
      // Platform may have collapsed the selection already — use the snapshot
      // when it still belongs to this field.
      final snap = _snapshotSelection;
      if (identical(controller, _snapshotController) &&
          snap != null &&
          snap.isValid &&
          !snap.isCollapsed) {
        final start = snap.start.clamp(0, controller.text.length);
        final end = snap.end.clamp(0, controller.text.length);
        if (end > start) {
          _pendingMark = DocumentMark([
            MarkedSpan(
              controller: controller,
              start: start,
              end: end,
              segmentId: activeFlow?.focusedSegmentId,
              onChanged: onChanged ?? _recentTarget?.onChanged,
            ),
          ], fromMarking: true);
          return;
        }
      }
    }

    _pendingMark = _resolveLiveMark();
  }

  /// Chrome / whole-object menu: freeze the entire field as the mark.
  static void capturePendingWholeFieldMark({
    required TextEditingController controller,
    VoidCallback? onChanged,
    String? segmentId,
  }) {
    final end = controller.text.length;
    _pendingMark = end <= 0
        ? const DocumentMark.empty()
        : DocumentMark([
            MarkedSpan(
              controller: controller,
              start: 0,
              end: end,
              segmentId: segmentId,
              onChanged: onChanged,
            ),
          ], fromMarking: true);
  }

  static void clearPendingMark() => _pendingMark = null;

  static void register({
    required TextEditingController controller,
    required VoidCallback changed,
    Map<String, dynamic>? blockContent,
    double? fontSize,
    FocusNode? focusNode,
    int? blockId,
    int? taskId,
    DocumentTextFlow? flow,
  }) {
    final previous = activeController ?? _recentTarget?.controller;
    final previousFlow = activeFlow;
    if (previous != null && !identical(previous, controller)) {
      _collapseIfMarked(previous);
      discardTransientMark();
    }
    if (previousFlow != null &&
        !identical(previousFlow, flow) &&
        !previousFlow.isDisposed) {
      previousFlow.clearSelection();
    }
    if (!identical(_agentTargetNode, focusNode)) {
      _agentTargetNode = null;
      _agentTargetText = null;
    }
    activeController = controller;
    onChanged = changed;
    activeBlockContent = blockContent;
    activeFocusNode = focusNode;
    activeBlockId = blockId;
    activeTaskId = taskId;
    activeFlow = flow;
    if (fontSize != null) baseFontSize = fontSize;
    _recentTarget = _RecentTextTarget(
      controller: controller,
      onChanged: changed,
      focusNode: focusNode,
    );
    _noteAgentTarget(controller);
    _retargetEmojiPickerIfOpen(
      controller: controller,
      onChanged: changed,
      focusNode: focusNode,
    );
    _bumpFocus();
  }

  /// Palette search must not steal the insert target, but a new object field
  /// that took the caret should — same as clicking the body retargets.
  static void _retargetEmojiPickerIfOpen({
    required TextEditingController controller,
    required VoidCallback onChanged,
    FocusNode? focusNode,
  }) {
    if (_emojiPickerSessionDepth <= 0) return;
    _emojiPickerPrefersDocument = false;
    _emojiPickerTarget = _EmojiPickerTarget(
      controller: controller,
      onChanged: onChanged,
      focusNode: focusNode,
      selection: controller.selection,
    );
  }

  /// Keep the freeze on the last caret the user placed while the field still
  /// had focus. Search / the emoji grid can unfocus the field and collapse
  /// the live selection before the insert runs.
  static void noteEmojiPickerCaret(TextEditingController controller) {
    if (_emojiPickerSessionDepth <= 0) return;
    final target = _emojiPickerTarget;
    if (target == null || !identical(target.controller, controller)) return;
    final node = target.focusNode;
    if (node != null && !node.hasFocus) return;
    final sel = controller.selection;
    if (!sel.isValid) return;
    target.selection = sel;
  }

  /// Super Editor took the writing caret while the palette is open.
  static void noteEmojiPickerDocumentFocus() {
    if (_emojiPickerSessionDepth <= 0) return;
    _emojiPickerPrefersDocument = true;
  }

  static void _bumpFocus() {
    // Defer so listeners (e.g. AppShortcutsScope) are not rebuilt while the
    // widget tree is locked during dispose/unmount (task reorder, block reload).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      focusListenable.value++;
    });
  }

  static void unregister(TextEditingController controller) {
    if (_menuSessionDepth > 0 ||
        _emojiPickerSessionDepth > 0 ||
        _aiInsertSessionDepth > 0) {
      return;
    }
    if (activeController != controller) return;
    activeController = null;
    onChanged = null;
    activeBlockContent = null;
    activeFocusNode = null;
    activeBlockId = null;
    activeTaskId = null;
    _bumpFocus();
  }

  /// Clears a leftover embed mark when the user claims the Super Editor body
  /// or another file. Collapses the field selection so it cannot keep painting.
  static void releaseLiveMark({bool preserveAgentTarget = false}) {
    if (_menuSessionDepth > 0) return;
    final agentNode = _agentTargetNode;
    final agentText = _agentTargetText;
    final node = activeFocusNode ?? _recentTarget?.focusNode;
    final controller = activeController ?? _recentTarget?.controller;
    _collapseIfMarked(controller);
    final flow = activeFlow;
    if (flow != null && !flow.isDisposed) {
      flow.clearSelection();
    }
    if (node != null && node.hasFocus) {
      node.unfocus();
    }
    abandonStashedFocus();
    if (preserveAgentTarget) {
      _agentTargetNode = agentNode;
      _agentTargetText = agentText;
    }
  }

  /// Clears focus registry before a structural reload (e.g. block insert).
  static void abandonStashedFocus() {
    _agentTargetNode = null;
    _agentTargetText = null;
    activeController = null;
    onChanged = null;
    activeBlockContent = null;
    activeFocusNode = null;
    activeBlockId = null;
    activeTaskId = null;
    activeFlow = null;
    _recentTarget = null;
    _frozenMark = null;
    _pendingMark = null;
    _frozenController = null;
    _snapshotController = null;
    _snapshotSelection = null;
    _bumpFocus();
  }

  /// Opens a freeze for the current mark. Nested calls share the freeze.
  ///
  /// Returns a token; pass it to [closeMenuSession] so a dismissed menu's
  /// `finally` cannot close a newer freeze (the overlay Completer is async).
  static int openMenuSession() {
    final opening = _menuSessionDepth == 0;
    _menuSessionDepth++;
    // Only freeze once per top-level menu. Nested openMenuSession must not
    // re-resolve from a collapsed live selection and clobber the mark.
    if (opening) {
      _sessionToken++;
      _frozenMark = _pendingMark ?? _resolveLiveMark();
      _pendingMark = null;
      _frozenController = activeController;
      final controller = activeController;
      if (controller == null) {
        _frozenRange = FormatRange.pending;
      } else {
        final mark = _frozenMark;
        final span = mark != null && mark.isValid ? mark.first : null;
        if (span != null && !span.isEmpty) {
          _frozenRange = FormatRange(start: span.safeStart, end: span.safeEnd);
        } else {
          _frozenRange = FormatRange.consume(
            controller.text,
            controller.selection,
          );
        }
      }
    }
    menuSessionListenable.value++;
    return _sessionToken;
  }

  static void closeMenuSession([int? token]) {
    if (token != null && token != _sessionToken) return;
    if (_menuSessionDepth <= 0) return;
    final epoch = _menuEpoch;
    _menuSessionDepth--;
    if (_menuSessionDepth > 0) {
      menuSessionListenable.value++;
      return;
    }
    FormatRange.clearPending();

    final range = _frozenRange;
    final frozenController = _frozenController;
    final node = activeFocusNode;
    final controller = activeController;
    final mark = _frozenMark;
    _frozenRange = null;
    _frozenMark = null;
    _frozenController = null;
    _pendingMark = null;
    menuSessionListenable.value++;

    // Collapse the field the menu froze — not whoever owns writing now.
    // A mark that covered several parts stays if that same field still has
    // the caret; otherwise the old wash is leftover and must go.
    final keepMultiPart =
        mark != null &&
        mark.spansParts &&
        identical(frozenController, controller);
    if (!keepMultiPart &&
        frozenController != null &&
        range != null &&
        range.isValid) {
      try {
        frozenController.selection = TextSelection.collapsed(
          offset: range.end.clamp(0, frozenController.text.length),
        );
      } catch (_) {}
    }

    if (keepMultiPart) return;
    if (node == null || controller == null) return;
    if (!identical(controller, frozenController)) return;

    final restoreController = controller;
    final restoreNode = node;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (epoch != _menuEpoch) return;
      if (restoreController != activeController) return;
      try {
        if (restoreNode.context != null &&
            !restoreNode.hasFocus &&
            restoreNode.canRequestFocus) {
          restoreNode.requestFocus();
        }
        if (range != null && range.isValid) {
          restoreController.selection = TextSelection.collapsed(
            offset: range.end,
          );
        }
      } catch (_) {
        // Controller or focus node may have been disposed after a reload.
      }
    });
  }

  /// Freeze the field that owns writing. [allowUnfocusedRecent] covers the
  /// insert-bar tap: the button can take focus a moment before the palette
  /// opens, while the object is still open.
  ///
  /// Always starts a session, even when the caret is in the file body, so a
  /// later click into an object can still freeze that field.
  static void beginEmojiPickerSession({bool allowUnfocusedRecent = false}) {
    if (_emojiPickerSessionDepth == 0) {
      final controller =
          activeController ??
          (allowUnfocusedRecent ? _recentTarget?.controller : null);
      final changed =
          onChanged ?? (allowUnfocusedRecent ? _recentTarget?.onChanged : null);
      if (controller != null && changed != null) {
        _emojiPickerTarget = _EmojiPickerTarget(
          controller: controller,
          onChanged: changed,
          focusNode: activeFocusNode ?? _recentTarget?.focusNode,
          selection: controller.selection,
        );
        _emojiPickerPrefersDocument = false;
      } else {
        _emojiPickerTarget = null;
        _emojiPickerPrefersDocument = true;
      }
    }
    _emojiPickerSessionDepth++;
  }

  static void endEmojiPickerSession({bool restoreFocus = true}) {
    if (_emojiPickerSessionDepth > 0) _emojiPickerSessionDepth--;
    if (_emojiPickerSessionDepth > 0) return;

    _emojiPickerPrefersDocument = false;
    final target = _emojiPickerTarget;
    _emojiPickerTarget = null;
    if (target == null || !restoreFocus) return;

    final restoreController = target.controller;
    final restoreNode = target.focusNode;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        if (restoreNode != null &&
            restoreNode.context != null &&
            !restoreNode.hasFocus &&
            restoreNode.canRequestFocus) {
          restoreNode.requestFocus();
        }
        final offset = restoreController.selection.baseOffset.clamp(
          0,
          restoreController.text.length,
        );
        restoreController.selection = TextSelection.collapsed(offset: offset);
      } catch (_) {
        // Controller or focus node may have been disposed after a reload.
      }
    });
  }

  static void beginAiInsertSession({int? fallbackInsertOffset}) {
    if (_aiInsertSessionDepth == 0) {
      _aiInsertTarget = _insertTargetForOffset(fallbackInsertOffset);
    }
    if (_aiInsertTarget == null) return;
    _aiInsertSessionDepth++;
  }

  static void endAiInsertSession() {
    if (_aiInsertSessionDepth > 0) _aiInsertSessionDepth--;
    if (_aiInsertSessionDepth > 0) return;

    final target = _aiInsertTarget;
    _aiInsertTarget = null;
    if (target == null) return;

    final restoreController = target.controller;
    final restoreNode = target.focusNode;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        if (restoreNode != null &&
            restoreNode.context != null &&
            !restoreNode.hasFocus &&
            restoreNode.canRequestFocus) {
          restoreNode.requestFocus();
        }
        restoreController.selection = TextSelection.collapsed(
          offset: target.insertOffset.clamp(0, restoreController.text.length),
        );
      } catch (_) {
        // Controller or focus node may have been disposed after a reload.
      }
    });
  }

  static bool get hasAiInsertTarget => _aiInsertTarget != null;

  static void insertAiEmoji(String text) {
    final target = _aiInsertTarget;
    if (target == null || text.isEmpty) return;
    final index = target.insertOffset.clamp(0, target.controller.text.length);
    _applyInsert(target.controller, target.onChanged, index, index, text);
    target.insertOffset = index + text.length;
  }

  static void insertAiText(String text) {
    insertAiEmoji(text);
  }

  static _AiInsertTarget? _insertTargetForOffset(int? fallbackInsertOffset) {
    final controller = activeController ?? _recentTarget?.controller;
    final changed = onChanged ?? _recentTarget?.onChanged;
    if (controller == null || changed == null) return null;

    final offset = insertOffsetFor(controller) ?? fallbackInsertOffset;
    if (offset == null) return null;

    return _AiInsertTarget(
      controller: controller,
      onChanged: changed,
      focusNode: activeFocusNode ?? _recentTarget?.focusNode,
      insertOffset: offset,
    );
  }

  static int? insertOffsetFor(TextEditingController controller) {
    final selection = controller.selection;
    if (!selection.isValid) return null;
    if (!selection.isCollapsed) {
      return selection.end.clamp(0, controller.text.length);
    }
    return selection.baseOffset.clamp(0, controller.text.length);
  }

  static Future<void> cut() async {
    final mark = resolveMark();
    if (!mark.isValid) return;
    await setClipboardText(mark.text);
    final fullyCovered = mark.fullyCoveredSegmentIds;
    mark.delete();
    _afterMarkEdit(mark, fullyCovered: fullyCovered);
  }

  static Future<void> copy() async {
    final mark = resolveMark();
    if (!mark.isValid) return;
    await setClipboardText(mark.text);
  }

  /// Task-list rows: multi-line paste creates one task per line.
  static Future<bool> Function(String text)? pasteOverride;

  static Future<void> paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null) return;
    final override = pasteOverride;
    if (override != null && await override(sanitizePlatformText(text))) {
      return;
    }
    final mark = resolveMark();
    if (mark.fromMarking) {
      if (mark.spans.isEmpty) return;
      // Pasting over parts that were marked in full replaces them, so the
      // emptied structures should go the same way as for a cut.
      final fullyCovered = mark.fullyCoveredSegmentIds;
      mark.replaceWith(sanitizePlatformText(text));
      _afterMarkEdit(mark, fullyCovered: fullyCovered, keepFirstPart: true);
      return;
    }
    // Nothing marked: insert at the caret, same as Super Editor body paste.
    insertText(sanitizePlatformText(text));
  }

  /// After an edit the old mark no longer describes anything, so the caret is
  /// left collapsed where the edit happened and any structure that was fully
  /// consumed is dropped.
  static void _afterMarkEdit(
    DocumentMark mark, {
    Set<String> fullyCovered = const {},
    bool keepFirstPart = false,
  }) {
    if (!mark.spansParts) return;
    _frozenMark = null;
    final flow = activeFlow;
    flow?.clearSelection();
    final prunable = {...fullyCovered};
    if (keepFirstPart) {
      // Paste leaves its text in the first part, so that part must survive.
      prunable.remove(mark.first?.segmentId);
    }
    flow?.pruneStructures(prunable, spansParts: true);
  }

  static void insertText(String text) {
    if (text.isEmpty) return;

    final target = _emojiPickerTarget;
    final liveOwnsWriting =
        activeController != null &&
        onChanged != null &&
        activeFocusNode?.hasFocus == true;
    final controller = liveOwnsWriting
        ? activeController!
        : (target?.controller ?? activeController);
    final changed = liveOwnsWriting
        ? onChanged!
        : (target?.onChanged ?? onChanged);
    if (controller == null || changed == null) return;

    if (liveOwnsWriting &&
        target != null &&
        !identical(target.controller, controller)) {
      _emojiPickerTarget = _EmojiPickerTarget(
        controller: controller,
        onChanged: changed,
        focusNode: activeFocusNode,
        selection: controller.selection,
      );
    }

    final fieldFocused = liveOwnsWriting || target?.focusNode?.hasFocus == true;
    final selection = fieldFocused
        ? controller.selection
        : (target?.selection ?? controller.selection);
    final start = selection.start.clamp(0, controller.text.length);
    final end = selection.end.clamp(0, controller.text.length);
    _applyInsert(controller, changed, start, end, text);
    final freeze = _emojiPickerTarget;
    if (freeze != null && identical(freeze.controller, controller)) {
      freeze.selection = controller.selection;
    }
  }

  /// Text an action will run on: what is marked, or the caret's line.
  ///
  /// This is the text AI actions should be given.
  static String? markedText() {
    final mark = resolveMark();
    if (!mark.isValid) return null;
    final text = mark.text.trim();
    return text.isEmpty ? null : text;
  }

  /// Offset just after the mark, in the mark's last part.
  static int? markInsertOffset() {
    final mark = resolveMark();
    if (!mark.isValid) return null;
    return mark.spans.last.safeEnd;
  }

  /// Caret after a highlight, or at the caret when suggesting from a line.
  static int? emojiInsertOffset() {
    final controller = activeController ?? _recentTarget?.controller;
    if (controller == null) return null;
    return insertOffsetFor(controller);
  }

  static bool get hasMarkedText => markedText() != null;

  static void insertTextAtOffset(int offset, String text) {
    if (text.isEmpty) return;
    if (_aiInsertTarget != null) {
      insertAiEmoji(text);
      return;
    }
    final controller = activeController ?? _recentTarget?.controller;
    final changed = onChanged ?? _recentTarget?.onChanged;
    if (controller == null || changed == null) return;
    final index = offset.clamp(0, controller.text.length);
    _applyInsert(controller, changed, index, index, text);
  }

  static void _applyInsert(
    TextEditingController controller,
    VoidCallback changed,
    int start,
    int end,
    String text,
  ) {
    final safeText = sanitizePlatformText(text);
    if (safeText.isEmpty) return;
    final (rangeStart, rangeEnd) = normalizeUtf16Range(
      controller.text,
      start,
      end,
    );
    final next = controller.text.replaceRange(rangeStart, rangeEnd, safeText);
    controller.value = controller.value.copyWith(
      text: sanitizePlatformText(next),
      selection: TextSelection.collapsed(offset: rangeStart + safeText.length),
      composing: TextRange.empty,
    );
    if (controller is SpanTextEditingController) {
      controller.ensureSpansMatchText();
    }
    changed();
  }

  static void applyTextFormat(String action) {
    final mark = resolveMark();
    if (action.startsWith('text:direction:')) {
      final targets = <SpanTextEditingController>{
        for (final span in mark.spans)
          if (span.spanController != null) span.spanController!,
      };
      final active = activeController;
      if (targets.isEmpty && active is SpanTextEditingController)
        targets.add(active);
      for (final target in targets) {
        target.applyFormatAction(
          action,
          range: FormatRange(start: 0, end: target.text.length),
          baseFontSize: baseFontSize,
        );
      }
      final callbacks = <VoidCallback>{
        for (final span in mark.spans)
          if (span.onChanged != null) span.onChanged!,
        if (onChanged != null) onChanged!,
      };
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final callback in callbacks) {
          callback();
        }
      });
      return;
    }

    // Formatting spans the whole mark, so it reaches every part the user marked.
    if (mark.isValid && mark.spans.any((s) => s.spanController != null)) {
      try {
        mark.applyFormat(action, baseFontSize: baseFontSize);
      } catch (_) {
        return;
      }
      if (!mark.spansParts) {
        final span = mark.spans.first;
        span.controller.selection = TextSelection.collapsed(
          offset: span.safeEnd,
        );
      }
      // Persist even when a MarkedSpan lost its onChanged (lone fields / menus).
      final changed = onChanged;
      if (changed != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          try {
            changed();
          } catch (_) {}
        });
      }
      return;
    }

    final controller = activeController;
    final changed = onChanged;
    if (controller == null || changed == null) return;

    final range =
        _frozenRange ??
        FormatRange.resolve(controller.text, controller.selection);
    if (!range.isValid) return;

    final content = activeBlockContent;
    if (content == null) return;
    final next = applyTextFormatToContent(
      content: content,
      action: action,
      selection: range.selection,
      text: controller.text,
      baseFontSize: baseFontSize,
    );
    activeBlockContent = next;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        changed();
      } catch (_) {}
    });
  }
}

class _EmojiPickerTarget {
  _EmojiPickerTarget({
    required this.controller,
    required this.onChanged,
    required this.focusNode,
    required this.selection,
  });

  final TextEditingController controller;
  final VoidCallback onChanged;
  final FocusNode? focusNode;
  TextSelection selection;
}

class _RecentTextTarget {
  const _RecentTextTarget({
    required this.controller,
    required this.onChanged,
    required this.focusNode,
  });

  final TextEditingController controller;
  final VoidCallback onChanged;
  final FocusNode? focusNode;
}

class _AiInsertTarget {
  _AiInsertTarget({
    required this.controller,
    required this.onChanged,
    required this.focusNode,
    required this.insertOffset,
  });

  final TextEditingController controller;
  final VoidCallback onChanged;
  final FocusNode? focusNode;
  int insertOffset;
}
