import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_state.dart';
import '../../infrastructure/ui/app_colors.dart';
import '../../infrastructure/ui/app_icons.dart';
import '../documents/editor/document_editor_controller.dart';
import 'agent_model_field.dart';
import 'agent_result_ui.dart';

class _ChatVisibility extends InheritedWidget {
  const _ChatVisibility({required this.open, required super.child});
  final bool open;

  @override
  bool updateShouldNotify(_ChatVisibility oldWidget) => open != oldWidget.open;
}

/// The shell keeps one in-memory conversation per AppState. Hiding the panel
/// leaves the page interactive and preserves both the draft and the transcript.
class AgentChatHost extends StatefulWidget {
  const AgentChatHost({super.key, required this.state, required this.child});
  final AppState state;
  final Widget child;

  static bool isOpen(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ChatVisibility>()?.open ??
      false;

  static void toggle(BuildContext context) =>
      context.findAncestorStateOfType<_AgentChatHostState>()?._toggle();

  @override
  State<AgentChatHost> createState() => _AgentChatHostState();
}

class _AgentChatHostState extends State<AgentChatHost> {
  final _draft = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _turns = <Map<String, String>>[];
  bool _open = false;
  bool _sending = false;
  String _model = '';
  String? _error;
  AgentMarkedText? _selection;
  AppState get state => widget.state;

  @override
  void dispose() {
    _draft.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toggle() {
    if (!_open && !state.hasAiContext) return;
    if (!_open) {
      _selection =
          DocumentEditorRegistry.captureMarkedTextForAgent() ?? _selection;
      _focus.requestFocus();
    } else {
      _focus.unfocus();
    }
    setState(() => _open = !_open);
    _follow();
  }

  void _follow() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  void _reset() {
    setState(() {
      _turns.clear();
      _draft.clear();
      _selection = null;
      _error = null;
    });
    _focus.requestFocus();
  }

  List<Map<String, String>> _history() {
    int remaining = 60000;
    final recent = <Map<String, String>>[];
    for (final turn in _turns.reversed.take(40)) {
      remaining -= turn['content']!.length;
      if (remaining < 0) break;
      recent.add(turn);
    }
    return recent.reversed.toList();
  }

  Future<void> _send([String mode = 'consult']) async {
    if (_sending || state.aiRunning || !state.hasAiContext) return;
    final s = state.strings;
    final typed = _draft.text.trim();
    final execute = mode != 'consult';
    if (typed.isEmpty && (!execute || _turns.isEmpty)) return;
    final prompt = typed.isEmpty ? s['chatAgreed'] : typed;
    final history = _history();
    if (typed.isEmpty && history.isEmpty) return;
    final mark = _selection;
    notifySelectedTextTruncation(context, s, mark);
    setState(() {
      _sending = true;
      _error = null;
      _draft.clear();
      _turns.add({'role': 'user', 'content': prompt});
    });
    _follow();
    try {
      final result = await state.runAgentPrompt(
        prompt,
        history: history,
        applyMode: mode,
        model: _model,
        selectedText: mark?.text ?? '',
      );
      if (!mounted) return;
      if (result == null) throw StateError('Missing workspace');
      if (state.aiCancelRequested) {
        await discardCancelledAgentRun(state, result);
        if (mounted) {
          _turns.removeLast();
          _draft.text = typed;
        }
        return;
      }
      final summary = result['summary']?.toString().trim() ?? '';
      final guide =
          (result['guide_review_ids'] as List? ?? const []).isNotEmpty;
      final reply = [
        if (summary.isNotEmpty)
          summary
        else
          s[result['applied'] == true ? 'aiAgentApplied' : 'aiAgentNoChanges'],
        if (guide) s['chatGuide'],
      ].join('\n\n');
      _turns.add({'role': 'assistant', 'content': reply});
      if (execute) {
        _selection = null;
        setState(() {});
        _follow();
        if (!guide ||
            (result['pending_review_ids'] as List? ?? const []).isNotEmpty ||
            (result['board_review_ids'] as List? ?? const []).isNotEmpty ||
            result['applied'] == true) {
          await presentAgentRunResult(
            context,
            state,
            result,
            showSummary: false,
          );
        }
      }
    } catch (e) {
      if (!mounted) return;
      if (state.aiCancelRequested) state.endAiRun();
      if (_turns.last['role'] == 'user') {
        _turns.removeLast();
        _draft.text = typed;
      }
      _error = e is StateError ? e.message : s['chatFailed'];
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        _follow();
      }
    }
  }

  Future<void> _chooseModel() async {
    final s = state.strings;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: SizedBox(
          width: 380,
          child: AgentModelField(
            strings: s,
            load: state.agentModels,
            value: _model,
            onChanged: (v) => Navigator.pop(ctx, v),
          ),
        ),
      ),
    );
    if (mounted && choice != null) setState(() => _model = choice);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final inset = math.max(media.viewInsets.bottom, media.padding.bottom);
    final width = math.max(
      0.0,
      media.size.width - media.padding.horizontal - 24,
    );
    final height = math.max(
      0.0,
      media.size.height - inset - media.padding.top - 24,
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        _ChatVisibility(open: _open, child: widget.child),
        if (_open)
          PositionedDirectional(
            end: 12 + media.padding.horizontal / 2,
            bottom: 12 + inset,
            width: math.min(414.0, width),
            height: math.min(560.0, height),
            child: Material(
              elevation: 14,
              shadowColor: Colors.black38,
              color: AppColors.mainNoteTop,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: const BorderSide(color: AppColors.noteBorder),
              ),
              clipBehavior: Clip.antiAlias,
              child: ListenableBuilder(
                listenable: state,
                builder: (_, _) => _panel(height),
              ),
            ),
          ),
      ],
    );
  }

  Widget _panel(double height) {
    final s = state.strings;
    final busy = _sending || state.aiRunning;
    final compact = height < 350;
    return Column(
      children: [
        ColoredBox(
          color: AppColors.glassTint,
          child: Row(
            children: [
              const SizedBox(width: 14),
              const Icon(
                AppIcons.consult,
                size: 20,
                color: AppColors.descriptionLink,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  s['chatTitle'],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text,
                  ),
                ),
              ),
              IconButton(
                tooltip: s['agentModel'],
                onPressed: busy ? null : _chooseModel,
                icon: const Icon(Icons.tune_rounded, size: 19),
              ),
              IconButton(
                tooltip: s['chatNew'],
                onPressed: busy ? null : _reset,
                icon: const Icon(AppIcons.add, size: 20),
              ),
              IconButton(
                tooltip: s['close'],
                onPressed: _toggle,
                icon: const Icon(AppIcons.close, size: 20),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            controller: _scroll,
            primary: false,
            padding: const EdgeInsets.all(14),
            children: [
              if (_turns.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    s['chatHint'],
                    style: const TextStyle(color: AppColors.text, height: 1.5),
                  ),
                ),
              for (final turn in _turns) _message(turn),
              if (_error != null)
                Text(
                  _error!,
                  style: const TextStyle(color: AppColors.destructive),
                ),
              if (_sending)
                Row(
                  children: [
                    const SizedBox.square(
                      dimension: 15,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        s[state.aiCancelRequested
                            ? 'aiCanceling'
                            : 'aiRunning'],
                      ),
                    ),
                    if (state.aiRunning)
                      TextButton(
                        onPressed: state.aiCancelRequested
                            ? null
                            : state.requestCancelAiRun,
                        child: Text(s['cancel']),
                      ),
                  ],
                ),
            ],
          ),
        ),
        if (_selection != null && !compact)
          Row(
            children: [
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  "${s['chatSelection']} · ${_selection!.text}",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                onPressed: busy
                    ? null
                    : () => setState(() => _selection = null),
                icon: const Icon(AppIcons.close, size: 16),
              ),
            ],
          ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: CallbackShortcuts(
                  bindings: {
                    const SingleActivator(LogicalKeyboardKey.enter): () {
                      if (!_draft.value.composing.isValid ||
                          _draft.value.composing.isCollapsed) {
                        _send();
                      }
                    },
                  },
                  child: TextField(
                    controller: _draft,
                    focusNode: _focus,
                    readOnly: _sending,
                    minLines: 1,
                    maxLines: compact ? 1 : 4,
                    keyboardType: TextInputType.multiline,
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      hintText: s['chatAsk'],
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        vertical: 13,
                        horizontal: 6,
                      ),
                    ),
                  ),
                ),
              ),
              PopupMenuButton<String>(
                tooltip: s['chatExecute'],
                enabled: !busy,
                onSelected: _send,
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'review',
                    child: Text(s['consultApplyModeReview']),
                  ),
                  PopupMenuItem(
                    value: 'direct_apply',
                    child: Text(s['consultApplyModeDirect']),
                  ),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 13,
                    horizontal: 6,
                  ),
                  child: Text(
                    s['chatExecute'],
                    style: TextStyle(
                      color: busy
                          ? AppColors.textHint
                          : AppColors.descriptionLink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              ValueListenableBuilder(
                valueListenable: _draft,
                builder: (_, value, _) => IconButton.filled(
                  tooltip: s['chatSend'],
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.primary,
                  ),
                  onPressed: busy || value.text.trim().isEmpty
                      ? null
                      : () => _send(),
                  icon: const Icon(Icons.arrow_upward_rounded, size: 20),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _message(Map<String, String> turn) {
    final mine = turn['role'] == 'user';
    return Align(
      alignment: mine
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        constraints: const BoxConstraints(maxWidth: 338),
        decoration: BoxDecoration(
          color: mine ? AppColors.glassTint : AppColors.noteTop,
          borderRadius: BorderRadius.circular(14),
        ),
        child: SelectableText(
          turn['content']!,
          style: const TextStyle(
            color: AppColors.text,
            fontSize: 15,
            height: 1.45,
          ),
        ),
      ),
    );
  }
}
