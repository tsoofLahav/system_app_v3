import 'package:flutter/material.dart';

import '../../../infrastructure/localization/app_strings.dart';
import '../../../infrastructure/ui/app_typography.dart';
import '../editor/document_text_flow.dart';
import '../editor/editor_key_handoff.dart';
import '../model/document_codec.dart';
import '../model/document_model.dart';
import 'block_text_actions.dart';
import 'document_context_menu.dart';
import 'formatted_text_field.dart';
import 'span_text_editing_controller.dart';

class RichListEditor extends StatefulWidget {
  const RichListEditor({
    super.key,
    required this.node,
    required this.strings,
    required this.onChanged,
    required this.onExitList,
    this.onDeleteList,
    this.onFocus,
    this.onStyleChanged,
    this.documentBaseOffset = 0,
  });

  final ListNode node;
  final AppStrings strings;
  final ValueChanged<ListNode> onChanged;
  /// Called when the user exits the list (empty item + Enter). Passes the empty item index.
  final ValueChanged<int> onExitList;

  /// Backspace on the last empty bullet — remove the list from the file.
  final VoidCallback? onDeleteList;
  final VoidCallback? onFocus;

  /// Switches the whole list between `'bullet'` and `'numbered'`.
  final ValueChanged<String>? onStyleChanged;

  /// Start of this list's fence in the marker-text buffer.
  final int documentBaseOffset;

  @override
  State<RichListEditor> createState() => _RichListEditorState();
}

class _RichListEditorState extends State<RichListEditor> {
  final _controllers = <SpanTextEditingController>[];
  final _focusNodes = <FocusNode>[];
  // Item identity is tracked locally: `widget.node` is stale between edits
  // because the parent applies changes without rebuilding.
  final _itemIds = <String>[];
  final _itemIndents = <int>[];
  int? _pendingFocusIndex;

  @override
  void initState() {
    super.initState();
    _syncFromNode();
  }

  bool _localStateMatchesNode() {
    if (_controllers.length != widget.node.items.length) return false;
    for (var i = 0; i < _controllers.length; i++) {
      if (imeVisibleText(_controllers[i].text) != widget.node.items[i].text) {
        return false;
      }
    }
    return true;
  }

  @override
  void didUpdateWidget(RichListEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.node.id != widget.node.id) {
      _disposeControllers();
      _syncFromNode();
      return;
    }
    if (_localStateMatchesNode()) return;
    if (_focusNodes.any((f) => f.hasFocus)) {
      return;
    }
    if (hardwareKeysAreDown()) {
      runWhenKeyboardIdle(() {
        if (!mounted) return;
        if (_localStateMatchesNode()) return;
        final focusIdx = _pendingFocusIndex;
        _disposeControllers();
        _syncFromNode();
        if (focusIdx != null && focusIdx >= 0 && focusIdx < _focusNodes.length) {
          _pendingFocusIndex = focusIdx;
          _applyPendingFocus();
        }
      });
      return;
    }
    final focusIdx = _pendingFocusIndex ?? _focusNodes.indexWhere((f) => f.hasFocus);
    _disposeControllers();
    _syncFromNode();
    if (focusIdx >= 0 && focusIdx < _focusNodes.length) {
      _pendingFocusIndex = focusIdx;
      WidgetsBinding.instance.addPostFrameCallback((_) => _applyPendingFocus());
    }
  }

  void _applyPendingFocus() {
    runWhenKeyboardIdle(() {
      if (!mounted) return;
      final idx = _pendingFocusIndex;
      if (idx == null || idx < 0 || idx >= _focusNodes.length) return;
      _pendingFocusIndex = null;
      _focusNodes[idx].requestFocus();
      final controller = _controllers[idx];
      controller.selection = TextSelection.collapsed(offset: controller.text.length);
    });
  }

  void _syncFromNode() {
    for (final item in widget.node.items) {
      _controllers.add(
        SpanTextEditingController(
          text: item.text,
          spans: item.spans.map((s) => s.toJson()).toList(),
        ),
      );
      _focusNodes.add(FocusNode());
      _itemIds.add(item.id);
      _itemIndents.add(item.indent);
    }
    if (_controllers.isEmpty) {
      _controllers.add(SpanTextEditingController(text: ''));
      _focusNodes.add(FocusNode());
      _itemIds.add(DocumentCodec.newId('li'));
      _itemIndents.add(0);
    }
  }

  void _disposeControllers() {
    for (final c in _controllers) {
      c.dispose();
    }
    for (final f in _focusNodes) {
      f.dispose();
    }
    _controllers.clear();
    _focusNodes.clear();
    _itemIds.clear();
    _itemIndents.clear();
  }

  @override
  void dispose() {
    _disposeControllers();
    super.dispose();
  }

  void _emit() {
    widget.onChanged(
      widget.node.copyWith(
        items: [
          for (var i = 0; i < _controllers.length; i++)
            ListItem(
              id: _itemIds[i],
              text: imeVisibleText(_controllers[i].text),
              indent: _itemIndents[i],
              spans: [
                for (final s in _controllers[i].spans)
                  TextSpanMark.fromJson(Map<String, dynamic>.from(s)),
              ],
            ),
        ],
      ),
    );
  }

  void _insertItemAfter(int index) {
    final newIndex = index + 1;
    setState(() {
      _controllers.insert(newIndex, SpanTextEditingController(text: ''));
      _focusNodes.insert(newIndex, FocusNode());
      _itemIds.insert(newIndex, DocumentCodec.newId('li'));
      _itemIndents.insert(newIndex, _itemIndents[index]);
    });
    _emit();
    _pendingFocusIndex = newIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyPendingFocus());
  }

  void _removeItemAt(int index) {
    if (_controllers.length <= 1) {
      // Empty last bullet + Backspace deletes the list (fluent text). Enter on
      // an empty bullet still uses [onExitList] to continue writing below.
      (widget.onDeleteList ?? () => widget.onExitList(index))();
      return;
    }
    final removedFocus = _focusNodes[index];
    setState(() {
      _controllers.removeAt(index).dispose();
      _focusNodes.removeAt(index);
      _itemIds.removeAt(index);
      _itemIndents.removeAt(index);
    });
    _emit();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      removedFocus.dispose();
      if (!mounted) return;
      final focusPrev = index > 0 ? index - 1 : 0;
      if (focusPrev < _focusNodes.length) {
        _focusNodes[focusPrev].requestFocus();
      }
    });
  }

  void _handleEnter(int index) {
    widget.onFocus?.call();
    final text = _controllers[index].text;
    if (imeFieldLooksEmpty(text)) {
      widget.onExitList(index);
      return;
    }
    _insertItemAfter(index);
  }

  Future<void> _handleBackspace(int index) async {
    widget.onFocus?.call();
    if (imeFieldLooksEmpty(_controllers[index].text)) {
      _removeItemAt(index);
    }
  }

  Future<void> _showMenu(TapDownDetails details) async {
    await DocumentContextMenu.showListMenu(
      context: context,
      globalPosition: details.globalPosition,
      strings: widget.strings,
      isOrdered: widget.node.isOrdered,
      onAction: (action) async {
        if (action.startsWith('list:style:')) {
          widget.onStyleChanged?.call(action.substring('list:style:'.length));
          return;
        }
        await runBlockTextAction(action);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final ordered = widget.node.isOrdered;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < _controllers.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 28,
                  child: Text(
                    ordered ? '${i + 1}.' : '•',
                    style: AppTypography.documentParagraphStyle,
                  ),
                ),
                Expanded(
                  child: FormattedTextField(
                    controller: _controllers[i],
                    focusNode: _focusNodes[i],
                    segmentId: listItemSegmentId(widget.node.id, i),
                    documentBaseOffset: widget.documentBaseOffset,
                    style: AppTypography.documentParagraphStyle,
                    maxLines: null,
                    minLines: 1,
                    onChanged: (_) => _emit(),
                    onEnter: () => _handleEnter(i),
                    onBackspaceAtStart: () => _handleBackspace(i),
                    onSecondaryTapDown: _showMenu,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
