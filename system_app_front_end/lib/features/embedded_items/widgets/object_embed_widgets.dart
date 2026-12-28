import '../../information_boards/board_page.dart' show addInfoToBoard;
import 'object_topic_color.dart';
import '../../documents/editor/object_clipboard.dart';
import '../../documents/editor/object_save_queue.dart';
import '../../documents/editor/editor_save_registry.dart';
import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../infrastructure/http/api_config.dart';
import '../../../app/app_state.dart';
import '../data/image_payload.dart';
import '../data/inner_task_mark.dart';
import '../data/inner_tasks.dart';
import '../data/inner_lists.dart';
import '../data/object_embed.dart';
import '../links/add_connection_dialog.dart';
import '../../topics/topic/topic_appearance.dart';
import '../../documents/editor/document_secondary_tap.dart';
import '../../documents/editor/document_text_flow.dart';
import '../../documents/editor/edit_conflict.dart';
import '../../documents/editor/editor_key_handoff.dart';
import '../../documents/editor/embed_caret_bridge.dart';
import '../../documents/rich_text/block_text_actions.dart';
import '../../documents/rich_text/block_text_focus.dart';
import '../../documents/rich_text/connect_info.dart';
import '../../documents/rich_text/document_context_menu.dart';
import '../../documents/rich_text/formatted_text_field.dart';
import '../../documents/rich_text/span_text_editing_controller.dart';
import '../../documents/rich_text/text_formatting.dart';
import '../../../infrastructure/ui/app_typography.dart';
import 'image_display_size.dart';
import 'object_design_dialog.dart';
import 'object_look.dart';

/// Compose API `title` + `body` into one editable string (first line = title).
String composeInfoText(String title, String body) {
  if (title.isEmpty && body.isEmpty) return '';
  if (body.isEmpty) return title;
  return '$title\n$body';
}

(String title, String body) splitInfoText(String text) {
  final nl = text.indexOf('\n');
  if (nl < 0) return (text, '');
  return (text.substring(0, nl), text.substring(nl + 1));
}

String infoEditSnapshot({
  required String title,
  required String body,
  required List<dynamic> spans,
  List<dynamic> titleSpans = const [],
}) => jsonEncode({
  'title': title,
  'body': body,
  'spans': spans,
  'title_spans': titleSpans,
});

String infoSnapshotFromEmbed(ObjectEmbed embed) {
  final info = embed.information ?? const {};
  final meta = info['metadata'];
  final rawSpans = meta is Map ? meta['spans'] : null;
  final rawTitle = meta is Map ? meta['title_spans'] : null;
  final spans = rawSpans is List ? rawSpans : const [];
  final titleSpans = rawTitle is List ? rawTitle : const [];
  return infoEditSnapshot(
    title: info['title'] as String? ?? '',
    body: info['body'] as String? ?? '',
    spans: spans,
    titleSpans: titleSpans,
  );
}

/// Body + title spans → offsets in the combined title\\nbody string.
List<Map<String, dynamic>> infoSpansToCombined(
  List<Map<String, dynamic>> bodySpans,
  String combined, {
  List<Map<String, dynamic>> titleSpans = const [],
}) {
  final nl = combined.indexOf('\n');
  if (nl < 0) {
    // Title-only info: spans are stored as title spans (or legacy body key).
    return [
      for (final s in [...titleSpans, ...bodySpans])
        if ((s['end'] as int) > (s['start'] as int) ||
            s['direction'] == 'rtl' ||
            s['direction'] == 'ltr')
          Map<String, dynamic>.from(s),
    ];
  }
  final offset = nl + 1;
  return [
    for (final s in titleSpans)
      if (((s['end'] as int) > 0 && (s['start'] as int) < nl) ||
          (nl == 0 && (s['direction'] == 'rtl' || s['direction'] == 'ltr')))
        {
          ...s,
          'start': (s['start'] as int).clamp(0, nl),
          'end': (s['end'] as int).clamp(0, nl),
        },
    for (final s in bodySpans)
      {
        ...s,
        'start': (s['start'] as int) + offset,
        'end': (s['end'] as int) + offset,
      },
  ];
}

/// Combined-string spans → title + body spans for the API.
({List<Map<String, dynamic>> title, List<Map<String, dynamic>> body})
infoSpansForApi(List<Map<String, dynamic>> combinedSpans, String combined) {
  final nl = combined.indexOf('\n');
  if (nl < 0) {
    return (
      title: [
        for (final s in combinedSpans)
          if ((s['end'] as int) > (s['start'] as int) ||
              s['direction'] == 'rtl' ||
              s['direction'] == 'ltr')
            Map<String, dynamic>.from(s),
      ],
      body: const <Map<String, dynamic>>[],
    );
  }
  final offset = nl + 1;
  final bodyLen = combined.length - offset;
  final title = <Map<String, dynamic>>[];
  final body = <Map<String, dynamic>>[];
  for (final s in combinedSpans) {
    var start = s['start'] as int;
    var end = s['end'] as int;
    if ((end > 0 && start < nl) ||
        (nl == 0 && (s['direction'] == 'rtl' || s['direction'] == 'ltr'))) {
      title.add({...s, 'start': start.clamp(0, nl), 'end': end.clamp(0, nl)});
    }
    if (end <= offset) continue;
    if (start < offset) start = offset;
    start -= offset;
    end -= offset;
    if (start >= bodyLen) continue;
    if (end > bodyLen) end = bodyLen;
    if (start >= end) continue;
    body.add({...s, 'start': start, 'end': end});
  }
  return (title: title, body: body);
}

/// Combined-string spans → body-relative spans for the API.
///
/// Prefer [infoSpansForApi] when title spans must also persist.
List<Map<String, dynamic>> infoSpansToBody(
  List<Map<String, dynamic>> combinedSpans,
  String combined,
) => infoSpansForApi(combinedSpans, combined).body;

/// Renders the first line as title weight/size; rest as body + user spans.
/// Inner-task marks paint as circular [InnerTaskMark] widgets (not `[ ]` text).
class _InfoTextController extends SpanTextEditingController {
  /// Body-local mark offset — wired so every circle is tappable (WidgetSpans
  /// otherwise swallow hits and only the first mark often works via text hit).
  void Function(int bodyMarkStart)? onInnerMarkPressed;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final titleStyle = AppTypography.noteTitleStyle;
    final bodyStyle = AppTypography.noteBodyStyle;
    final t = text;
    final nl = t.indexOf('\n');
    if (nl < 0) {
      return TextSpanBuilder.build(
        text: t,
        baseStyle: titleStyle,
        spans: displaySpans,
      );
    }

    final titlePart = t.substring(0, nl);
    final bodyPart = t.substring(nl + 1);
    final titleSpans = <Map<String, dynamic>>[];
    final bodySpans = <Map<String, dynamic>>[];
    for (final s in displaySpans) {
      final start = s['start'] as int;
      final end = s['end'] as int;
      if (end > 0 && start < nl) {
        titleSpans.add({
          ...s,
          'start': start.clamp(0, nl),
          'end': end.clamp(0, nl),
        });
      }
      if (end > nl + 1) {
        final bs = (start - (nl + 1)).clamp(0, bodyPart.length);
        final be = (end - (nl + 1)).clamp(0, bodyPart.length);
        if (bs < be) {
          bodySpans.add({...s, 'start': bs, 'end': be});
        }
      }
    }
    // Merge (not append) so a done line's strikethrough doesn't repaint —
    // and thus visually duplicate — text already covered by another span
    // (bold, a connected/description-link run, ...).
    final doneRanges = [
      for (final item in parseInnerTaskLines(bodyPart))
        if (item.done && item.markEnd < item.end)
          (start: item.markEnd, end: item.end),
    ];
    final mergedBodySpans = overlaySpansWithStrikethrough(
      bodySpans,
      doneRanges,
      bodyPart.length,
    );

    return TextSpan(
      children: [
        TextSpanBuilder.build(
          text: titlePart,
          baseStyle: titleStyle,
          spans: titleSpans,
        ),
        TextSpan(text: '\n', style: bodyStyle),
        ..._bodyInlineSpans(bodyPart, bodyStyle, mergedBodySpans),
      ],
    );
  }

  List<InlineSpan> _bodyInlineSpans(
    String body,
    TextStyle bodyStyle,
    List<Map<String, dynamic>> bodySpans,
  ) {
    final items = parseInnerTaskLines(body);
    if (items.isEmpty) {
      return [
        TextSpanBuilder.build(
          text: body,
          baseStyle: bodyStyle,
          spans: bodySpans,
        ),
      ];
    }
    final out = <InlineSpan>[];
    var cursor = 0;
    for (final item in items) {
      if (item.markStart > cursor) {
        out.add(
          TextSpanBuilder.build(
            text: body.substring(cursor, item.markStart),
            baseStyle: bodyStyle,
            spans: _spansInSlice(bodySpans, cursor, item.markStart),
          ),
        );
      }
      // One caret slot for ☐ / ☑ — painted as a round checklist mark.
      final markStart = item.markStart;
      out.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.only(right: 1),
            child: InnerTaskMark(
              done: item.done,
              size: 13,
              onToggle: onInnerMarkPressed == null
                  ? null
                  : () => onInnerMarkPressed!(markStart),
            ),
          ),
        ),
      );
      cursor = item.markEnd;
    }
    if (cursor < body.length) {
      out.add(
        TextSpanBuilder.build(
          text: body.substring(cursor),
          baseStyle: bodyStyle,
          spans: _spansInSlice(bodySpans, cursor, body.length),
        ),
      );
    }
    return out;
  }

  List<Map<String, dynamic>> _spansInSlice(
    List<Map<String, dynamic>> spans,
    int from,
    int to,
  ) {
    final len = to - from;
    if (len <= 0) return const [];
    final out = <Map<String, dynamic>>[];
    for (final s in spans) {
      var start = s['start'] as int;
      var end = s['end'] as int;
      if (end <= from || start >= to) continue;
      if (start < from) start = from;
      if (end > to) end = to;
      start -= from;
      end -= from;
      if (start >= end) continue;
      out.add({...s, 'start': start, 'end': end});
    }
    return out;
  }
}

/// Info object — one text field; first line is the title (diagrams / API).
class InfoEmbed extends StatefulWidget {
  const InfoEmbed({
    super.key,
    required this.embed,
    required this.blockId,
    required this.state,
    required this.onRefresh,
    this.onFocus,
    this.onExitBelow,
    this.onDeleteObject,
    this.documentBaseOffset = 0,
  });

  final ObjectEmbed embed;
  final String blockId;
  final AppState state;
  final VoidCallback onRefresh;
  final VoidCallback? onFocus;
  final VoidCallback? onExitBelow;

  /// Backspace on a fully empty info object — remove it from the file.
  final VoidCallback? onDeleteObject;

  /// Start of this pointer slice in the marker-text buffer.
  final int documentBaseOffset;

  @override
  InfoEmbedState createState() => InfoEmbedState();
}

class InfoEmbedState extends State<InfoEmbed>
    with EmbedLineGatewayMixin
    implements EmbedCaretGateway {
  /// Info field that currently owns the caret — for the add-connection shortcut.
  static InfoEmbedState? keyboardFocus;

  late _InfoTextController _controller;
  late final FocusNode _focus;
  Timer? _saveTimer;
  final _saveQueue = ObjectSaveQueue();
  EmbedCaretRegistry? _registry;
  var _dirty = false;
  var _conflictOpen = false;
  late String _baselineKey;

  @override
  String get nodeId => widget.blockId;

  @override
  int get lineCount => 1;

  @override
  void focusLine(int index, {required bool fromAbove}) {
    focusFieldLine(_focus, _controller, fromAbove: fromAbove);
  }

  @override
  void prepareObjectMenuMark() {
    BlockTextFocusRegistry.register(
      controller: _controller,
      changed: _scheduleSave,
      focusNode: _focus,
      fontSize: AppTypography.noteTitleStyle.fontSize ?? 14,
    );
    BlockTextFocusRegistry.capturePendingMark();
  }

  void _seedFromEmbed(ObjectEmbed embed, {bool preserveSelection = false}) {
    final info = embed.information ?? const {};
    final title = info['title'] as String? ?? '';
    final body = info['body'] as String? ?? '';
    final meta = info['metadata'];
    List<Map<String, dynamic>> mapsFrom(dynamic raw) => raw is List
        ? [
            for (final s in raw)
              if (s is Map) Map<String, dynamic>.from(s),
          ]
        : <Map<String, dynamic>>[];
    final bodySpans = mapsFrom(meta is Map ? meta['spans'] : null);
    final titleSpans = mapsFrom(meta is Map ? meta['title_spans'] : null);
    final canonicalBody = canonicalizeInnerTaskMarks(body);
    final remappedBodySpans = canonicalBody == body
        ? bodySpans
        : remapSpansForTextEdit(bodySpans, body, canonicalBody);
    final combined = composeInfoText(title, canonicalBody);
    _controller.setRichState(
      text: combined,
      spans: infoSpansToCombined(
        remappedBodySpans,
        combined,
        titleSpans: titleSpans,
      ),
      preserveSelection: preserveSelection,
    );
    if (canonicalBody != body) {
      // Rewrite legacy `[ ]` marks to ☐ without waiting for the next keystroke.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scheduleSave();
      });
    }
  }

  (String, String, List<Map<String, dynamic>>, List<Map<String, dynamic>>)
  _splitForApi() {
    final combined = _controller.text;
    final parts = splitInfoText(combined);
    final split = infoSpansForApi(_controller.spans, combined);
    return (parts.$1, parts.$2, split.body, split.title);
  }

  @override
  void initState() {
    super.initState();
    _focus = FocusNode();
    _focus.addListener(_onKeyboardFocus);
    _controller = _InfoTextController();
    _controller.onInnerMarkPressed = (bodyMarkStart) {
      final bodyAt = _controller.text.indexOf('\n');
      if (bodyAt < 0) return;
      _consumeInnerTap(bodyAt + 1 + bodyMarkStart);
    };
    _seedFromEmbed(widget.embed);
    _baselineKey = infoSnapshotFromEmbed(widget.embed);
    EditorSaveRegistry.register(
      this,
      () => _save(flush: true),
      objectId: widget.embed.id,
    );
    widget.state.addListener(_onAppState);
  }

  void _onKeyboardFocus() {
    if (_focus.hasFocus) {
      keyboardFocus = this;
      return;
    }
    if (identical(keyboardFocus, this)) keyboardFocus = null;
    final cached = _cachedEmbed;
    if (cached != null) _considerInbound(cached);
  }

  Future<void> addConnectionFromShortcut() => _addConnection();

  Future<void> connectInfoFromShortcut() => connectInfoFromMark(
    context: context,
    state: widget.state,
    host: widget.embed,
    segmentId: infoTextSegmentId(widget.blockId),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = EmbedCaretScope.maybeOf(context)?.registry;
    if (!identical(next, _registry)) {
      _registry?.unregister(nodeId);
      _registry = next;
      _registry?.register(this);
    }
  }

  /// Push live controllers into AppState cache before a structural remount.
  Future<void> flushToCache() async {
    pushControllersToCache();
    await _save(flush: true);
  }

  @override
  void didUpdateWidget(InfoEmbed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.embed.id != widget.embed.id) {
      _setDirty(false);
      _seedFromEmbed(widget.embed);
      _baselineKey = infoSnapshotFromEmbed(widget.embed);
      return;
    }
    _considerInbound(widget.embed);
  }

  @override
  void dispose() {
    EditorSaveRegistry.unregister(this);
    widget.state.removeListener(_onAppState);
    if (identical(keyboardFocus, this)) keyboardFocus = null;
    _focus.removeListener(_onKeyboardFocus);
    _registry?.unregister(nodeId);
    _registry = null;
    _saveTimer?.cancel();
    if (_shouldFlushOnDispose()) {
      unawaited(_save(flush: true).catchError((_) {}));
    }
    UnsavedEmbedEdits.mark(widget.embed.id, false);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  ObjectEmbed? get _cachedEmbed {
    final list = widget.state.embedsByFileId[widget.embed.fileId];
    if (list == null) return null;
    for (final embed in list) {
      if (embed.id == widget.embed.id) return embed;
    }
    return null;
  }

  void _onAppState() {
    if (!mounted) return;
    final cached = _cachedEmbed;
    if (cached == null) return;
    _considerInbound(cached);
  }

  void _setDirty(bool value) {
    _dirty = value;
    UnsavedEmbedEdits.mark(
      widget.embed.id,
      value,
      baselineKey: value ? _baselineKey : null,
    );
  }

  String get _localKey {
    final (title, body, spans, titleSpans) = _splitForApi();
    return infoEditSnapshot(
      title: title,
      body: body,
      spans: spans,
      titleSpans: titleSpans,
    );
  }

  bool _shouldFlushOnDispose() {
    if (!_dirty) return false;
    final cached = _cachedEmbed;
    if (cached == null) return true;
    final cacheKey = infoSnapshotFromEmbed(cached);
    if (cacheKey == _localKey) return false;
    if (cacheKey != _baselineKey) return false;
    return true;
  }

  void _considerInbound(ObjectEmbed inbound) {
    if (UnsavedEmbedEdits.takeLocalOverInbound && _dirty) {
      UnsavedEmbedEdits.takeLocalOverInbound = false;
      unawaited(
        _save().catchError((Object e) {
          widget.state.error = e.toString();
        }),
      );
      return;
    }
    final inboundKey = infoSnapshotFromEmbed(inbound);
    if (_saveQueue.isLocalEcho(inboundKey)) return;
    final decision = decideRemoteEdit(
      localDirty: _dirty,
      inboundEqualsLocal: inboundKey == _localKey,
      inboundEqualsBaseline: inboundKey == _baselineKey,
    );
    switch (decision) {
      case RemoteEditDecision.ignore:
        return;
      case RemoteEditDecision.takeRemote:
        // A clean focused info can accept checkbox-only changes while keeping
        // its caret. Other remote text still waits for blur.
        final info = inbound.information ?? const <String, dynamic>{};
        final nextText = composeInfoText(
          info['title'] as String? ?? '',
          info['body'] as String? ?? '',
        );
        final marksOnly =
            nextText != _controller.text &&
            setAllCombinedInnerTasks(nextText, done: false) ==
                setAllCombinedInnerTasks(_controller.text, done: false);
        if (_focus.hasFocus && !marksOnly) return;
        _applyRemote(inbound);
        return;
      case RemoteEditDecision.ask:
        if (UnsavedEmbedEdits.fileConflictPending) return;
        _askConflict(inbound);
        return;
    }
  }

  void _applyRemote(ObjectEmbed inbound) {
    _saveTimer?.cancel();
    _setDirty(false);
    void paint() {
      if (!mounted) return;
      runWhenKeyboardIdle(() {
        if (!mounted) return;
        _seedFromEmbed(inbound, preserveSelection: _focus.hasFocus);
        _baselineKey = infoSnapshotFromEmbed(inbound);
        setState(() {});
      });
    }

    paint();
  }

  void _askConflict(ObjectEmbed inbound) {
    if (_conflictOpen) return;
    void run() async {
      if (!mounted || _conflictOpen) return;
      final key = infoSnapshotFromEmbed(inbound);
      if (_saveQueue.isLocalEcho(key) ||
          decideRemoteEdit(
                localDirty: _dirty,
                inboundEqualsLocal: key == _localKey,
                inboundEqualsBaseline: key == _baselineKey,
              ) !=
              RemoteEditDecision.ask) {
        return;
      }
      _conflictOpen = true;
      final choice = await showEditConflictDialog(
        context: context,
        strings: widget.state.strings,
      );
      _conflictOpen = false;
      if (!mounted) return;
      if (choice == EditConflictChoice.keepYours) {
        unawaited(_save());
        return;
      }
      _applyRemote(inbound);
    }

    runWhenKeyboardIdle(() {
      WidgetsBinding.instance.addPostFrameCallback((_) => run());
    });
  }

  void _scheduleSave() {
    widget.onFocus?.call();
    _setDirty(true);
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), () {
      unawaited(_save());
    });
  }

  Future<void> _save({bool flush = false}) {
    _saveTimer?.cancel();
    return _saveQueue.flush(
      needsSave: () => mounted && _dirty,
      capture: () => _localKey,
      write: (snapshot) {
        final (title, body, spans, titleSpans) = _splitForApi();
        return widget.state.updateInfoObject(
          widget.embed,
          title: title,
          body: body,
          spans: spans,
          titleSpans: titleSpans,
        );
      },
      acknowledge: (snapshot) {
        _baselineKey = snapshot;
        if (mounted) _setDirty(_localKey != snapshot);
      },
    );
  }

  /// Sync cache only — use before structural rebuild; API can catch up async.
  void pushControllersToCache() {
    final (title, body, spans, titleSpans) = _splitForApi();
    widget.state.patchInfoObjectCache(
      widget.embed,
      title: title,
      body: body,
      spans: spans,
      titleSpans: titleSpans,
    );
  }

  bool get _isEmptyObject => _controller.text.trim().isEmpty;

  Future<void> _onBackspaceAtStart() async {
    widget.onFocus?.call();
    if (_isEmptyObject) {
      runWhenKeyboardIdle(() => widget.onDeleteObject?.call());
    }
  }

  void _applyInnerEdit(InnerTaskEdit next) {
    _controller.value = TextEditingValue(
      text: next.text,
      selection: TextSelection.collapsed(offset: next.caret),
    );
    _scheduleSave();
    _syncOuterFromInner();
  }

  void _syncOuterFromInner() {
    final body = splitInfoText(_controller.text).$2;
    widget.state.applyOuterTaskMarksFromInfo(
      infoObjectId: widget.embed.id,
      body: body,
    );
  }

  void _onTextChanged(String _) {
    final caret = _controller.selection.isValid
        ? _controller.selection.baseOffset
        : _controller.text.length;
    final promoted =
        promoteBareDashToInnerList(_controller.text, caret) ??
        promoteBareStarToCheckbox(_controller.text, caret);
    if (promoted != null) {
      _applyInnerEdit(promoted);
      return;
    }
    _scheduleSave();
    _syncOuterFromInner();
  }

  void _onInfoEnter() {
    final caret = _controller.selection.isValid
        ? _controller.selection.baseOffset
        : _controller.text.length;
    final next = _controller.selection.isCollapsed
        ? (continueInnerList(_controller.text, caret) ??
              insertInnerTaskLineOnEnter(_controller.text, caret))
        : null;
    if (next != null) {
      _applyInnerEdit(next);
      return;
    }
    final selection = _controller.selection;
    final start = selection.isValid ? selection.start : _controller.text.length;
    final end = selection.isValid ? selection.end : start;
    _applyInnerEdit(
      InnerTaskEdit(
        text: _controller.text.replaceRange(start, end, '\n'),
        caret: start + 1,
      ),
    );
  }

  /// Menu / ⌘T while this info has the caret — convert the mark, or insert.
  void insertInnerChecklist() {
    final sel = _controller.selection;
    final next = sel.isValid && !sel.isCollapsed
        ? convertSelectionToInnerTasks(_controller.text, sel.start, sel.end)
        : insertInnerTaskAtCaret(
            _controller.text,
            sel.isValid ? sel.baseOffset : _controller.text.length,
          );
    _applyInnerEdit(next);
    if (!_focus.hasFocus) {
      runWhenKeyboardIdle(() {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  /// Insert-bar / ⌘L uses the live selection; menus use the frozen mark.
  void insertInnerBulletList({bool fromMenu = false}) {
    var selection = _controller.selection;
    if (fromMenu) {
      final range = BlockTextFocusRegistry.resolveMark().spans
          .where((span) => identical(span.controller, _controller))
          .firstOrNull;
      if (range != null) selection = range.selection;
    }
    _applyInnerEdit(
      insertInnerList(
        _controller.text,
        selection.isValid ? selection.start : _controller.text.length,
        selection.isValid ? selection.end : _controller.text.length,
      ),
    );
    runWhenKeyboardIdle(() {
      if (mounted) _focus.requestFocus();
    });
  }

  bool _consumeInnerTap(int offset) {
    if (!tapHitsCombinedInnerMark(_controller.text, offset)) return false;
    final next = toggleCombinedInnerTask(_controller.text, offset);
    if (next == null) return false;
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: offset.clamp(0, next.length)),
    );
    _scheduleSave();
    _syncOuterFromInner();
    unawaited(
      _save()
          .then((_) {
            if (mounted) widget.state.notifyInfoChecklistChanged();
          })
          .catchError((Object error) {
            widget.state.error = error.toString();
          }),
    );
    widget.state.notifyInfoChecklistChanged();
    return true;
  }

  KeyEventResult _onHostKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey != LogicalKeyboardKey.backspace) {
      return KeyEventResult.ignored;
    }
    if (!_controller.selection.isValid || !_controller.selection.isCollapsed) {
      return KeyEventResult.ignored;
    }
    final next =
        backspaceInnerList(
          _controller.text,
          _controller.selection.baseOffset,
        ) ??
        backspaceInnerTaskPrefix(
          _controller.text,
          _controller.selection.baseOffset,
        );
    if (next == null) return KeyEventResult.ignored;
    _applyInnerEdit(next);
    return KeyEventResult.handled;
  }

  Future<void> _showTextMenu(TapDownDetails details) async {
    final ranges = descriptionRangesForSegment(
      state: widget.state,
      fileId: widget.embed.fileId,
      segmentId: infoTextSegmentId(widget.blockId),
    );
    await DocumentContextMenu.showInfoFieldMenu(
      context: context,
      globalPosition: details.globalPosition,
      strings: widget.state.strings,
      includeDisconnectInfo: descriptionRangeCoveringMark(ranges) != null,
      onAction: (action) async {
        if (action == 'info:board') {
          await addInfoToBoard(context, widget.state, widget.embed);
          return;
        }
        if (action == 'info:add_list') {
          insertInnerBulletList(fromMenu: true);
          return;
        }
        if (action == 'info:add_checklist') {
          insertInnerChecklist();
          return;
        }
        if (action == 'text:connect_info') {
          await connectInfoFromMark(
            context: context,
            state: widget.state,
            host: widget.embed,
            segmentId: infoTextSegmentId(widget.blockId),
          );
          if (mounted) setState(() {});
          return;
        }
        if (action == 'text:disconnect_info') {
          await disconnectInfoAtMark(state: widget.state, ranges: ranges);
          if (mounted) setState(() {});
          return;
        }
        await runBlockTextAction(action);
      },
    );
  }

  Future<void> _addConnection() async {
    final pick = await showAddConnectionDialog(
      context: context,
      state: widget.state,
      source: widget.embed,
    );
    if (pick == null) return;
    await widget.state.addRelatedObjectLink(
      widget.embed,
      targetObjectId: pick.objectId,
    );
    widget.onRefresh();
  }

  @override
  Widget build(BuildContext context) {
    final tags = widget.embed.tags;
    final look = ObjectLook.infoOf(widget.embed.payload);
    final persistedInfo = widget.embed.information ?? const <String, dynamic>{};
    final descriptionBaseText = composeInfoText(
      persistedInfo['title'] as String? ?? '',
      canonicalizeInnerTaskMarks(persistedInfo['body'] as String? ?? ''),
    );
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FormattedTextField(
          controller: _controller,
          focusNode: _focus,
          segmentId: infoTextSegmentId(widget.blockId),
          documentBaseOffset: widget.documentBaseOffset,
          style: AppTypography.noteTitleStyle,
          maxLines: null,
          minLines: 1,
          onChanged: _onTextChanged,
          onEnter: _onInfoEnter,
          consumeTapAtOffset: _consumeInnerTap,
          hostKeyEvent: _onHostKey,
          onBackspaceAtStart: _onBackspaceAtStart,
          onSecondaryTapDown: _showTextMenu,
          descriptionRanges: descriptionRangesForSegment(
            state: widget.state,
            fileId: widget.embed.fileId,
            segmentId: infoTextSegmentId(widget.blockId),
          ),
          descriptionRangesBaseText: descriptionBaseText,
          onDescriptionActivate: (range) =>
              openDescriptionTarget(state: widget.state, link: range.link),
          onDescriptionAnchorsChanged: (ranges) {
            unawaited(persistRemappedDescriptionAnchors(widget.state, ranges));
          },
          onArrowExitAbove: () => navigateEmbedLine(
            lineIndex: 0,
            lineCount: lineCount,
            focusLine: focusLine,
            goingDown: false,
          ),
          onArrowExitBelow: () => navigateEmbedLine(
            lineIndex: 0,
            lineCount: lineCount,
            focusLine: focusLine,
            goingDown: true,
          ),
        ),
        if (tags.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final tag in tags)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: TopicAppearance.colorFromHex(
                      tag.color ?? TopicAppearance.defaultColor,
                    ).withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${tag.icon?.isNotEmpty == true ? '${tag.icon} ' : ''}${tag.name}',
                    style: AppTypography.metaStyle.copyWith(fontSize: 11),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
    return wrapInfoLook(
      look: look,
      accent: objectTopicColor(widget.state, widget.embed.fileId),
      child: body,
    );
  }
}

class ImageEmbed extends StatefulWidget {
  const ImageEmbed({
    super.key,
    required this.embed,
    required this.state,
    required this.onPayloadChanged,
    this.canMergeNext = false,
    this.onMergeNext,
    this.onSplit,
  });

  final ObjectEmbed embed;
  final AppState state;
  final ValueChanged<Map<String, dynamic>> onPayloadChanged;
  final bool canMergeNext;
  final Future<void> Function()? onMergeNext;
  final Future<void> Function()? onSplit;

  @override
  State<ImageEmbed> createState() => _ImageEmbedState();
}

class _ImageEmbedState extends State<ImageEmbed> {
  late List<TextEditingController> _captionControllers;
  late List<FocusNode> _captionFocus;
  Timer? _captionSaveTimer;
  bool _captionsDirty = false;
  Future<void>? _captionWrite;
  var _uploading = false;
  late double _scale;

  Map<String, dynamic> get _payload {
    final list = widget.state.embedsByFileId[widget.embed.fileId];
    if (list != null) {
      for (final embed in list) {
        if (embed.id == widget.embed.id) {
          return embed.payload ?? const {};
        }
      }
    }
    return widget.embed.payload ?? const {};
  }

  List<Map<String, String>> get _panes => ImageObjectPayload.panesOf(_payload);

  @override
  void initState() {
    super.initState();
    _scale = ImageDisplaySize.scaleOf(widget.embed.payload);
    _captionControllers = [
      for (final pane in _panes) TextEditingController(text: pane['caption']),
    ];
    _captionFocus = [for (final _ in _panes) FocusNode()];
    EditorSaveRegistry.register(this, _flushCaptions);
  }

  @override
  void didUpdateWidget(ImageEmbed oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextScale = ImageDisplaySize.scaleOf(_payload);
    if (nextScale != _scale) _scale = nextScale;
    _syncCaptionControllers();
  }

  void _syncCaptionControllers() {
    if (_captionsDirty || _captionWrite != null) return;
    final panes = _panes;
    while (_captionControllers.length > panes.length) {
      _captionControllers.removeLast().dispose();
      _captionFocus.removeLast().dispose();
    }
    while (_captionControllers.length < panes.length) {
      final i = _captionControllers.length;
      _captionControllers.add(
        TextEditingController(text: panes[i]['caption'] ?? ''),
      );
      _captionFocus.add(FocusNode());
    }
    for (var i = 0; i < panes.length; i++) {
      final next = panes[i]['caption'] ?? '';
      if (_captionFocus[i].hasFocus) continue;
      if (next != _captionControllers[i].text) {
        _captionControllers[i].text = next;
      }
    }
  }

  @override
  void dispose() {
    EditorSaveRegistry.unregister(this);
    _captionSaveTimer?.cancel();
    for (final c in _captionControllers) {
      c.dispose();
    }
    for (final n in _captionFocus) {
      n.dispose();
    }
    super.dispose();
  }

  Future<void> _pick() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
    );
    final file = result?.files.firstOrNull;
    if (file?.bytes == null) return;
    setState(() => _uploading = true);
    try {
      final uploaded = await widget.state.uploadImageBytes(
        file!.name,
        file.bytes!,
      );
      final url = uploaded['url'] as String? ?? '';
      widget.onPayloadChanged({
        ..._payload,
        'url': url,
        'width': _scale,
        'caption': _captionControllers.firstOrNull?.text ?? '',
      });
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  void _scheduleCaptionSave() {
    _captionsDirty = true;
    _captionSaveTimer?.cancel();
    _captionSaveTimer = Timer(
      const Duration(milliseconds: 400),
      _commitCaptions,
    );
  }

  void _commitCaptions() {
    unawaited(
      _flushCaptions().catchError((Object e) {
        widget.state.error = e.toString();
      }),
    );
  }

  Future<void> _flushCaptions() async {
    _captionSaveTimer?.cancel();
    if (_captionWrite != null) await _captionWrite;
    if (!_captionsDirty) return;
    _captionsDirty = false;

    final panes = [
      for (var i = 0; i < _panes.length; i++)
        {
          'url': _panes[i]['url'] ?? '',
          'caption': i < _captionControllers.length
              ? _captionControllers[i].text
              : (_panes[i]['caption'] ?? ''),
        },
    ];
    final write = widget.state.updateObjectPayload(
      widget.embed.id,
      ImageObjectPayload.mirrored(
        panes,
        existing: {..._payload, 'width': _scale},
      ),
    );
    _captionWrite = write;
    try {
      await write;
    } catch (_) {
      _captionsDirty = true;
      rethrow;
    } finally {
      if (identical(_captionWrite, write)) _captionWrite = null;
    }
    if (mounted && _captionsDirty) await _flushCaptions();
  }

  Future<void> _onSecondaryTap(TapDownDetails details) async {
    DocumentSecondaryTap.markEmbedHandled();
    if (!mounted) return;
    await DocumentContextMenu.showImageMenu(
      onCopyObject: () => copyObjectPointer(widget.embed.id, 'image'),
      context: context,
      globalPosition: details.globalPosition,
      strings: widget.state.strings,
      scale: _scale,
      canMergeNext: widget.canMergeNext,
      canSplit: _panes.length > 1 && widget.onSplit != null,
      onAction: (action) async {
        if (action == 'image:split') {
          await widget.onSplit?.call();
          return;
        }
        if (action == 'image:merge_next') {
          await widget.onMergeNext?.call();
          return;
        }
        if (action == 'object:design') {
          await _openDesign();
          return;
        }
        final next = ImageDisplaySize.apply(action, {
          ..._payload,
          'width': _scale,
        });
        if (next == null) return;
        final scale = ImageDisplaySize.scaleOf(next);
        setState(() => _scale = scale);
        widget.onPayloadChanged(next);
      },
    );
  }

  Future<void> _openDesign() async {
    await showObjectDesignDialog(
      context: context,
      strings: widget.state.strings,
      kind: 'image',
      look: ObjectLook.imageOf(_payload),
      greyscale: ObjectLook.imageGreyscaleOf(_payload),
      onLook: (look) {
        widget.onPayloadChanged(
          ObjectLook.withLook(
            _payload,
            look,
            greyscale: ObjectLook.imageGreyscaleOf(_payload),
          ),
        );
        if (mounted) setState(() {});
      },
      onGreyscale: (value) {
        widget.onPayloadChanged(
          ObjectLook.withLook(
            _payload,
            ObjectLook.imageOf(_payload),
            greyscale: value,
          ),
        );
        if (mounted) setState(() {});
      },
    );
  }

  Widget _picture(String url) {
    final resolved = url.startsWith('http') ? url : '${ApiConfig.baseUrl}$url';
    Widget picture = Image.network(
      resolved,
      fit: BoxFit.contain,
      errorBuilder: (_, error, stackTrace) =>
          Text('Image unavailable', style: AppTypography.metaStyle),
    );
    return wrapImageLook(
      look: ObjectLook.imageOf(_payload),
      greyscale: ObjectLook.imageGreyscaleOf(_payload),
      child: picture,
    );
  }

  Widget _captionField(int index) {
    return FormattedTextField(
      controller: _captionControllers[index],
      focusNode: _captionFocus[index],
      style: AppTypography.metaStyle,
      maxLines: null,
      minLines: 1,
      stripNewlines: true,
      onChanged: (_) => _scheduleCaptionSave(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final panes = _panes;
    final hasPicture = panes.any((p) => (p['url'] ?? '').isNotEmpty);

    return GestureDetector(
      onSecondaryTapDown: _onSecondaryTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasPicture)
            LayoutBuilder(
              builder: (context, constraints) {
                final rowWidth = constraints.maxWidth * _scale;
                if (panes.length == 1) {
                  final url = panes.first['url'] ?? '';
                  return Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: SizedBox(
                      width: rowWidth,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (url.isNotEmpty) _picture(url),
                          const SizedBox(height: 4),
                          _captionField(0),
                        ],
                      ),
                    ),
                  );
                }
                return Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: SizedBox(
                    width: rowWidth,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < panes.length; i++) ...[
                          if (i > 0) const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if ((panes[i]['url'] ?? '').isNotEmpty)
                                  _picture(panes[i]['url'] ?? ''),
                                const SizedBox(height: 4),
                                _captionField(i),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            )
          else ...[
            OutlinedButton.icon(
              onPressed: _uploading ? null : _pick,
              icon: const Icon(Icons.image_outlined, size: 18),
              label: Text(_uploading ? 'Uploading…' : 'Add image'),
            ),
            const SizedBox(height: 4),
            _captionField(0),
          ],
        ],
      ),
    );
  }
}

extension _FirstOrNull<E> on Iterable<E> {
  E? get firstOrNull {
    final it = iterator;
    if (!it.moveNext()) return null;
    return it.current;
  }
}
