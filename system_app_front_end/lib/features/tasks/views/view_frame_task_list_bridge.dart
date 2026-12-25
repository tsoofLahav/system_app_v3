import '../../../app/app_state.dart';
import '../../../app/layout/topic_presentation.dart';
import '../data/task.dart';
import '../tasks/task_list_bridge.dart';
import '../tasks/task_drag_data.dart';
import '../tasks/task_zones.dart';

/// Persistence for one view frame's task list (section or topic bucket).
class ViewFrameTaskListBridge extends TaskListBridge {
  ViewFrameTaskListBridge({
    required this.state,
    required this.frameTasks,
    required this.sectionName,
    required this.sectionFlag,
    required this.topicKey,
    this.confirmDeleteFn,
    this.source,
  }) : byTopic =
           source != null &&
           state.presentation.mode == TopicMode.taskView &&
           state.taskViews.view(source) != null &&
           state.taskViews.byTopic(state.taskViews.view(source)!),
       viewId = source ?? state.selectedView?.id;
  final bool byTopic;
  final int? source;

  final int? viewId;
  bool get _ownsView => source != null
      ? state.taskViews.view(source) != null
      : viewId != null && state.selectedView?.id == viewId;

  final AppState state;
  List<Task> frameTasks;
  String? sectionName;
  String? sectionFlag;
  String? topicKey;
  Future<bool> Function(Task task)? confirmDeleteFn;

  @override
  List<Task> get remoteTasks => [
    for (final task in frameTasks) state.hydrateTask(task),
  ];

  @override
  int get dragGroupId =>
      source == null ? viewId ?? 0 : -identityHashCode(this) - 1;

  @override
  bool acceptsDrag(TaskDragPayload payload) =>
      super.acceptsDrag(payload) &&
      (source == null || frameTasks.any((task) => task.id == payload.task.id));

  @override
  bool get showListTitle => false;

  @override
  bool get sortRemoteByListOrder => false;

  @override
  String get createStatus => 'active';

  @override
  String get listTitle => '';

  @override
  Future<void> refresh() => source == null
      ? state.refreshOpenTaskSurfaces(notify: true)
      : state.refreshTraySource(source!);

  @override
  Future<Task> createAfter({
    String? creationKey,
    required String title,
    required String status,
    int? afterTaskId,
  }) {
    if (!_ownsView) throw StateError('View changed; reopen the task list.');
    return state.createTaskInView(
      source: source,
      title: title,
      creationKey: creationKey,
      status: status,
      afterTaskId: afterTaskId,
      sectionName: sectionName,
      sectionFlag: sectionFlag,
      topicKey: topicKey,
      notify: false,
    );
  }

  @override
  Future<Task?> ensureSeed() async {
    // Keep a local unsaved seed row only — do not create orphans in every
    // empty section/topic frame when the view opens.
    return null;
  }

  @override
  Future<void> delete(Task task) => state.deleteTask(task, notify: false);

  @override
  Future<bool> confirmDelete(Task task) async {
    if (confirmDeleteFn != null) return confirmDeleteFn!(task);
    return true;
  }

  @override
  Future<void> updateTitle(
    Task task,
    String title, {
    List<Map<String, dynamic>> titleSpans = const [],
  }) =>
      state.updateTaskTitle(task, title, titleSpans: titleSpans, notify: false);

  @override
  Future<void> moveInZone({
    required Task task,
    required bool targetDone,
    required int insertIndexInZone,
  }) async {
    if (!_ownsView) return;
    final zones = TaskZones.fromOrdered(remoteTasks);
    final next = zones.moved(
      taskId: task.id,
      targetDone: targetDone,
      indexInZone: insertIndexInZone,
    );
    if (task.isDone != targetDone) {
      await state.toggleTaskStatus(task, notify: false);
    }
    await _persistFrameOrder(next.orderedIds);
  }

  @override
  Future<void> reorder(List<int> orderedIds) => _persistFrameOrder(orderedIds);

  @override
  Future<void> markAll({required bool done}) async {
    for (final task in List<Task>.of(remoteTasks)) {
      if (task.isDone == done) continue;
      if (!task.canToggleMark) continue;
      await state.toggleTaskStatus(task, notify: false);
    }
  }

  Future<void> _persistFrameOrder(List<int> frameOrderedIds) async {
    if (!_ownsView) return;
    if (source != null) {
      final rows = state.taskViews.rows[source]!;
      final topic = this.byTopic;
      final slots = [
        for (final m in rows)
          if (frameOrderedIds.contains(m.taskId))
            topic ? m.topicOrderIndex : m.orderIndex,
      ]..sort();
      if (slots.length != frameOrderedIds.length) return;
      await state.reorderViewMemberships(
        [
          for (final m in rows)
            if (frameOrderedIds.contains(m.taskId))
              {
                ...m.toReplaceJson(),
                (topic ? 'topic_order_index' : 'order_index'):
                    slots[frameOrderedIds.indexOf(m.taskId!)],
              },
        ],
        source: source,
        notify: false,
      );
      return;
    }
    final byTopic = state.viewDisplayMode == ViewDisplayMode.byTopic;
    final frameIndex = {
      for (var i = 0; i < frameOrderedIds.length; i++) frameOrderedIds[i]: i,
    };
    final memberships = <Map<String, dynamic>>[];
    for (final m in state.viewMemberships) {
      final id = m.taskId;
      final at = id == null ? null : frameIndex[id];
      memberships.add({
        ...m.toReplaceJson(),
        if (!byTopic && at != null) 'order_index': at,
        if (byTopic && at != null) 'topic_order_index': at,
      });
    }
    await state.reorderViewMemberships(memberships, notify: false);
  }
}
