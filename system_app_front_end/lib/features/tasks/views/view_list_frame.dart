import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_state.dart';
import '../../documents/editor/drag_mode_frame.dart';
import '../../../infrastructure/ui/app_colors.dart';
import '../../../infrastructure/ui/app_icons.dart';
import '../../../infrastructure/ui/app_typography.dart';
import '../../../infrastructure/ui/windows/window_frame.dart';
import '../../../app/widgets/app_context_menu.dart';
import '../data/task.dart';
import '../tasks/task_drag_data.dart';
import '../tasks/task_list_surface.dart';
import 'view_frame_task_list.dart';

/// One file-like frame holding a section or topic task list.
class ViewListFrame extends StatefulWidget {
  const ViewListFrame({
    super.key,
    required this.state,
    this.source,
    this.onOpenSource,
    required this.title,
    required this.tasks,
    this.onForeignDrop,
    this.sectionName,
    this.sectionFlag,
    this.topicKey,
    this.onEditSection,
    this.onOpenSectionAutomation,
    this.onDeleteSection,
    this.accent,
    this.tintSeed = 1,
    this.isImportant = false,
    this.attention = false,
    this.frameReorderMode = false,
    this.taskReorderMode = false,
    this.onTaskReorderModeChanged,
  });

  final AppState state;
  final int? source;
  final VoidCallback? onOpenSource;
  final String title;
  final List<Task> tasks;
  final TaskListForeignDrop? onForeignDrop;
  final String? sectionName;
  final String? sectionFlag;
  final String? topicKey;

  /// Named-section chrome (null on topic frames / Uncategorized).
  final Future<void> Function()? onEditSection;
  final Future<void> Function()? onOpenSectionAutomation;
  final Future<void> Function()? onDeleteSection;
  final Color? accent;
  final int tintSeed;
  final bool isImportant;
  final bool attention;
  final bool frameReorderMode;
  final bool taskReorderMode;
  final ValueChanged<bool>? onTaskReorderModeChanged;

  @override
  State<ViewListFrame> createState() => _ViewListFrameState();
}

class _ViewListFrameState extends State<ViewListFrame> {
  final _listKey = GlobalKey<ViewFrameTaskListState>();

  bool get _hasSectionChrome =>
      widget.onEditSection != null ||
      widget.onOpenSectionAutomation != null ||
      widget.onDeleteSection != null;

  bool _acceptsTask(TaskDragPayload payload) =>
      payload.sourceListId == widget.state.selectedView?.id;

  void _dropOnFrame(TaskDragPayload payload) {
    final drop = widget.onForeignDrop;
    if (drop == null) return;
    final targetDone = payload.sourceDone;
    final indexInZone = widget.tasks
        .where((t) => t.isDone == targetDone && t.id != payload.task.id)
        .length;
    drop(payload: payload, targetDone: targetDone, indexInZone: indexInZone);
  }

  Future<void> _addTask() async {
    await _listKey.currentState?.addTask();
  }

  Future<void> _onTitleMenu(TapDownDetails details) async {
    final s = widget.state.strings;
    final action = await AppContextMenu.show(
      context: context,
      globalPosition: details.globalPosition,
      isRtl: s.isRtl,
      entries: [
        AppContextMenuItem(value: 'add_task', label: s['addTask']),
        if (_hasSectionChrome) ...[
          const AppContextMenuDivider(),
          if (widget.onEditSection != null)
            AppContextMenuItem(value: 'edit', label: s['editSection']),
          if (widget.onOpenSectionAutomation != null)
            AppContextMenuItem(
              value: 'automation',
              label: s['openSectionAutomation'],
            ),
          if (widget.onDeleteSection != null)
            AppContextMenuItem(
              value: 'delete',
              label: s['deleteSection'],
              destructive: true,
            ),
        ],
      ],
    );
    if (!mounted || action == null) return;
    if (action == 'add_task') {
      await _addTask();
      return;
    }
    if (action == 'edit') {
      await widget.onEditSection?.call();
      return;
    }
    if (action == 'automation') {
      await widget.onOpenSectionAutomation?.call();
      return;
    }
    if (action == 'delete') {
      await widget.onDeleteSection?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final card = WindowFrame(
      accent: widget.accent,
      seed: widget.accent == null ? null : widget.tintSeed,
      draggingTasks: widget.taskReorderMode,
      header: GestureDetector(
        onDoubleTap: () => unawaited(_addTask()),
        onSecondaryTapDown: (d) => unawaited(_onTitleMenu(d)),
        child: Row(
          children: [
            if (widget.isImportant) ...[
              AppIcon(
                AppIcons.flag,
                size: 14,
                color: AppColors.primary.withValues(alpha: 0.85),
              ),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text(
                widget.title,
                style: AppTypography.noteTitleStyle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (widget.onOpenSource != null)
              IconButton(
                onPressed: widget.onOpenSource,
                icon: const Icon(Icons.open_in_new, size: 15),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 24,
                  height: 24,
                ),
              ),
            if (widget.attention)
              Tooltip(
                message: widget.state.strings['sectionAttention'],
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: AppColors.destructive,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
      ),
      body: IgnorePointer(
        ignoring: widget.frameReorderMode,
        child: ViewFrameTaskList(
          source: widget.source,
          key: _listKey,
          state: widget.state,
          tasks: widget.tasks,
          sectionName: widget.sectionName,
          sectionFlag: widget.sectionFlag,
          topicKey: widget.topicKey,
          reorderMode: widget.taskReorderMode,
          onReorderModeChanged: widget.onTaskReorderModeChanged,
          onForeignDrop: widget.onForeignDrop,
          enabled: !widget.frameReorderMode,
        ),
      ),
    );

    Widget body = card;
    if (widget.taskReorderMode &&
        !widget.frameReorderMode &&
        widget.onForeignDrop != null) {
      body = DragTarget<TaskDragPayload>(
        onWillAcceptWithDetails: (d) => _acceptsTask(d.data),
        onAcceptWithDetails: (d) => _dropOnFrame(d.data),
        builder: (context, candidate, rejected) {
          final hot = candidate.isNotEmpty;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 100),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: hot
                  ? Border.all(
                      color: AppColors.primary.withValues(alpha: 0.45),
                      width: 1.5,
                    )
                  : null,
            ),
            child: card,
          );
        },
      );
    }

    if (widget.frameReorderMode) {
      return DragModeFrame(padding: EdgeInsets.zero, child: body);
    }
    return body;
  }
}

/// Payload when dragging a view frame in section/topic reorder mode.
class ViewFrameDragPayload {
  const ViewFrameDragPayload({required this.frameKey});

  final String frameKey;
}
