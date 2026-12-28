import 'package:flutter/material.dart';

import '../../app/app_state.dart';
import '../ai_actions/agent_result_ui.dart';
import '../ai_actions/ai_action.dart';
import '../ai_actions/ai_action_bar.dart';
import '../ai_actions/ai_action_edit_dialog.dart';
import '../../infrastructure/ui/action_icons.dart';
import '../../infrastructure/ui/adaptive_dialog.dart';
import '../../infrastructure/ui/app_colors.dart';
import '../../infrastructure/ui/app_icons.dart';
import '../../infrastructure/ui/app_typography.dart';
import '../../infrastructure/ui/confirm_dialog.dart';
import '../../infrastructure/ui/dialog_metrics.dart';

/// The saved AI actions, and nothing else.
///
/// Opened from the ⋯ beside the AI bar. Lists every saved action; scope is
/// only for which of them also sit on the bar. Create and edit actions here, while automations live in their own dialog.
Future<void> showAiActionsDialog({
  required BuildContext context,
  required AppState state,
}) async {
  await showAppDialog<void>(
    context: context,
    builder: (ctx) => _AiActionsDialog(state: state),
  );
}

class _AiActionsDialog extends StatefulWidget {
  const _AiActionsDialog({required this.state});

  final AppState state;

  @override
  State<_AiActionsDialog> createState() => _AiActionsDialogState();
}

class _AiActionsDialogState extends State<_AiActionsDialog> {
  AppState get state => widget.state;

  @override
  void initState() {
    super.initState();
    state.loadAiActions();
  }

  Future<void> _edit([AiAction? action]) async {
    final saved = await showAiActionEditDialog(
      context: context,
      state: state,
      action: action,
    );
    if (saved != null && mounted) setState(() {});
  }

  Future<void> _togglePin(AiAction action) async {
    if (action.topicId != null) {
      if (action.isOnBar) {
        await state.setAiActionSlot(action, slot: null);
      } else {
        final extra = firstFreeTopicExtraSlot(state.aiActions, action.topicId!);
        if (extra == null) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(state.strings['actionTopicSlotsFull'])),
          );
          return;
        }
        await state.setAiActionSlot(action, slot: extra);
      }
      if (mounted) setState(() {});
      return;
    }
    if (!action.isOnBar && state.firstFreeAiBarSlot == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(state.strings['aiBarFull'])),
      );
      return;
    }
    await state.setAiActionSlot(
      action,
      slot: action.isOnBar ? null : state.firstFreeAiBarSlot,
    );
    if (mounted) setState(() {});
  }

  Future<void> _delete(AiAction action) async {
    final s = state.strings;
    final confirmed = await showAppConfirmDialog(
      context: context,
      title: s['delete'],
      message: s.deleteActionMessage(state.aiActionDisplayName(action)),
      confirmLabel: s['delete'],
      cancelLabel: s['cancel'],
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await state.deleteAiAction(action);
    if (mounted) setState(() {});
  }

  Future<void> _run(AiAction action) async {
    Navigator.pop(context);
    await runSavedAgentAction(context, state, action);
  }

  @override
  Widget build(BuildContext context) {
    final s = state.strings;
    final actions = state.visibleAiActions;

    return AppAdaptiveDialogShell(
      title: Text(s['aiActions']),
      width: AppDialogMetrics.wideWidth,
      actions: [
        TextButton.icon(
          onPressed: () => _edit(),
          icon: const Icon(AppIcons.add),
          label: Text(s['createAiAction']),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s['close']),
        ),
      ],
      child: SizedBox(
        height: 260,
        child: actions.isEmpty
            ? Center(
                child: Text(
                  s['noAiActionsHint'],
                  textAlign: TextAlign.center,
                  style: AppTypography.metaStyle,
                ),
              )
            : ListView.separated(
                itemCount: actions.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final action = actions[index];
                  return ListTile(
                    dense: true,
                    onTap: () => _edit(action),
                    leading: AppIcon(actionIcon(action.icon), size: 18),
                    title: Text(state.aiActionDisplayName(action)),
                    subtitle: Text(
                      action.prompt,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (action.isOnBar)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: 4),
                            child: Text(
                              '${action.barSlot}',
                              style: AppTypography.metaStyle.copyWith(
                                color: AppColors.text.withValues(alpha: 0.5),
                              ),
                            ),
                          ),
                        IconButton(
                          tooltip: action.isOnBar
                              ? s['takeOffBar']
                              : s['putOnBar'],
                          icon: AppIcon(
                            action.isOnBar
                                ? AppIcons.unpinFromBar
                                : AppIcons.pinToBar,
                            size: 18,
                          ),
                          onPressed: () => _togglePin(action),
                        ),
                        IconButton(
                          tooltip: s['edit'],
                          icon: const AppIcon(AppIcons.edit, size: 18),
                          onPressed: () => _edit(action),
                        ),
                        IconButton(
                          tooltip: s['runNow'],
                          icon: const AppIcon(AppIcons.runNow, size: 18),
                          onPressed: () => _run(action),
                        ),
                        IconButton(
                          tooltip: s['delete'],
                          icon: const AppIcon(AppIcons.trash, size: 18),
                          onPressed: () => _delete(action),
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}
