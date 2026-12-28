import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_state.dart';
import '../../infrastructure/ui/app_colors.dart';
import '../../infrastructure/ui/app_icons.dart';
import '../documents/editor/document_editor_controller.dart';
import '../../infrastructure/ui/adaptive_dialog.dart';
import '../../infrastructure/ui/app_segmented_toggle.dart';
import '../../infrastructure/ui/app_typography.dart';
import '../../infrastructure/ui/windows/window_frame.dart';
import '../../infrastructure/ui/windows/window_bar.dart';
import '../system_guide/production_page.dart';
import 'chat_message_text.dart';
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

  static const panelWidth = 414.0;
  static bool _aboveBar(BuildContext context) =>
      MediaQuery.sizeOf(context).width < panelWidth + 440;
  static double reservedWidth(BuildContext context) =>
      isOpen(context) && !_aboveBar(context) ? panelWidth + 12 : 0;

  static void toggle(BuildContext context) =>
      context.findAncestorStateOfType<_AgentChatHostState>()?._toggle();

  @override
  State<AgentChatHost> createState() => _AgentChatHostState();
}

class _AgentChatHostState extends State<AgentChatHost> {
  final _discussion = TextEditingController();
  final _execution = TextEditingController();
  bool _execute = false;
  String _writeMode = 'review';
  TextEditingController get _draft => _execute ? _execution : _discussion;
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
    _discussion.dispose();
    _execution.dispose();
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
      _discussion.clear();
      _execution.clear();
      _execute = false;
      _writeMode = "review";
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

  Future<void> _send() async {
    if (_sending || state.aiRunning || !state.hasAiContext) return;
    final s = state.strings;
    final typed = _draft.text.trim();
    if (typed.isEmpty) return;
    final mode = _execute ? _writeMode : 'consult';
    final execute = _execute;
    final history = _history();
    final mark = _selection;
    notifySelectedTextTruncation(context, s, mark);
    setState(() {
      _sending = true;
      _error = null;
      _draft.clear();
      _turns.add({'role': 'user', 'content': typed});
    });
    _follow();
    try {
      final result = await state.runAgentPrompt(
        typed,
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
        _execute = false;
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
    await showAppDialog<void>(
      context: context,
      builder: (ctx) => AppAdaptiveDialogShell(
        width: 460,
        title: Text(s['chatSettings']),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(s['close']),
          ),
        ],
        child: StatefulBuilder(
          builder: (_, refresh) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AgentModelField(
                strings: s,
                load: state.agentModels,
                value: _model,
                onChanged: (v) => refresh(() => _model = v),
              ),
              const Divider(height: 24),
              AgentPreferencesEditor(state),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final inset = math.max(media.viewInsets.bottom, media.padding.bottom);
    final bar = AgentChatHost._aboveBar(context) ? 72.0 : 0.0;
    final width = math.max(
      0.0,
      media.size.width - media.padding.horizontal - 24,
    );
    final height = math.max(
      0.0,
      media.size.height - bar - inset - media.padding.top - 24,
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        _ChatVisibility(open: _open, child: widget.child),
        if (_open)
          PositionedDirectional(
            end: 12 + media.padding.horizontal / 2,
            bottom: 12 + inset + bar,
            width: math.min(AgentChatHost.panelWidth, width),
            height: math.min(560.0, height),
            child: Material(
              type: MaterialType.transparency,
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
    return WindowFrame(
      bodyScrollController: _scroll,
      header: Row(
        children: [
          const Icon(AppIcons.consult, size: 19, color: AppColors.text),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              s['chatTitle'],
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.noteTitleStyle,
            ),
          ),
          WindowBarButton(
            icon: AppIcons.preferences,
            tooltip: s['chatSettings'],
            enabled: !busy,
            onPressed: _chooseModel,
          ),
          WindowBarButton(
            icon: AppIcons.add,
            tooltip: s['chatNew'],
            enabled: !busy,
            onPressed: _reset,
          ),
          WindowBarButton(
            icon: AppIcons.close,
            tooltip: s['close'],
            onPressed: _toggle,
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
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
            Text(_error!, style: const TextStyle(color: AppColors.destructive)),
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
                    s[state.aiCancelRequested ? 'aiCanceling' : 'aiRunning'],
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
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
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
            padding: const EdgeInsets.symmetric(vertical: 3),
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
                        hintText: s[_execute ? 'chatCommand' : 'chatAsk'],
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 13,
                          horizontal: 6,
                        ),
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
                    icon: const Icon(AppIcons.arrowUp, size: 20),
                  ),
                ),
              ],
            ),
          ),
          Row(
            children: [
              Expanded(
                child: _execute
                    ? PopupMenuButton<String>(
                        enabled: !busy,
                        initialValue: _writeMode,
                        onSelected: (v) => setState(() => _writeMode = v),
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
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                s[_writeMode == 'review'
                                    ? 'chatReview'
                                    : 'consultApplyModeDirect'],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.metaStyle,
                              ),
                            ),
                            const Icon(AppIcons.chevronDown, size: 16),
                          ],
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
              AppSegmentedToggle<bool>(
                selected: _execute,
                enabled: !busy,
                options: [
                  AppSegmentedOption(value: false, label: s['chatDiscuss']),
                  AppSegmentedOption(value: true, label: s['chatExecute']),
                ],
                onSelected: (v) {
                  setState(() {
                    _execute = v;
                    _error = null;
                  });
                  _focus.requestFocus();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _message(Map<String, String> turn) {
    final mine = turn['role'] == 'user';
    return Align(
      alignment: mine
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: mine
            ? const EdgeInsets.symmetric(horizontal: 12, vertical: 8)
            : EdgeInsets.zero,
        decoration: mine
            ? BoxDecoration(
                color: AppColors.sidebarBg,
                borderRadius: BorderRadius.circular(10),
              )
            : null,
        child: mine
            ? SelectableText(
                turn['content']!,
                style: AppTypography.noteBodyStyle,
              )
            : ChatMessageText(turn['content']!),
      ),
    );
  }
}
