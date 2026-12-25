import '../../documents/editor/editor_save_registry.dart';
import '../../documents/editor/editor_key_handoff.dart';
import '../data/app_view.dart';
import '../../../infrastructure/ui/top_tray.dart';
import '../../../infrastructure/ui/windows/window_frame.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_state.dart';
import '../../../infrastructure/platform/app_form_factor.dart';
import '../../automations/section_window_editor.dart';
import '../../../infrastructure/ui/app_colors.dart';
import '../../../infrastructure/ui/app_typography.dart';
import '../../../infrastructure/ui/confirm_dialog.dart';
import '../../../app/shell/app_bottom_bar.dart';
import '../../topics/topic/topic_appearance.dart';
import '../data/task.dart';
import '../data/view_layout.dart';
import '../tasks/task_drag_data.dart';
import '../tasks/task_zones.dart';
import '../tasks/task_save_feedback.dart';
import 'edit_view_section_dialog.dart';
import 'view_chrome_menu.dart';
import 'view_list_frame.dart';

class _ViewFrame {
  const _ViewFrame({
    required this.key,
    required this.title,
    required this.tasks,
    this.section,
    this.sectionName,
    this.sectionFlag,
    this.topicKey,
    this.accent,
    this.tintSeed = 1,
    this.isImportant = false,
    this.editableSection = false,
  });

  final String key;
  final String title;
  final List<Task> tasks;
  final ViewSectionDef? section;
  final String? sectionName;
  final String? sectionFlag;
  final String? topicKey;
  final Color? accent;
  final int tintSeed;
  final bool isImportant;
  final bool editableSection;
}

/// View page: grid of section/topic frames. Each frame hosts [TaskListSurface]
/// for file-like task interaction; this pane owns placement chrome only.
class TaskViewPane extends StatefulWidget {
  const TaskViewPane({super.key, required this.state});

  final AppState state;

  @override
  State<TaskViewPane> createState() => _TaskViewPaneState();
}

class _TaskViewPaneState extends State<TaskViewPane> with _FrameBuilder {
  var _frameReorderMode = false;
  var _taskReorderMode = false;
  ViewChromeHost? _chromeHost;

  @override
  AppState get state => widget.state;

  @override
  void initState() {
    super.initState();
    _publishChrome();
  }

  @override
  void dispose() {
    final host = _chromeHost;
    if (host != null) ViewChromeRegistry.detach(host);
    super.dispose();
  }

  void _publishChrome() {
    final host = ViewChromeHost(
      onToggleDisplayMode: _toggleDisplayMode,
      onAddSection: () => unawaited(_addSection()),
      onStartFrameReorder: _startFrameReorder,
      onToggleTaskReorder: _toggleTaskReorder,
      frameReorderMode: _frameReorderMode,
    );
    _chromeHost = host;
    ViewChromeRegistry.attach(host);
  }

  void _toggleDisplayMode() {
    setState(() {
      _frameReorderMode = false;
      _taskReorderMode = false;
    });
    _publishChrome();
    final next = state.viewDisplayMode == ViewDisplayMode.byTopic
        ? ViewDisplayMode.bySection
        : ViewDisplayMode.byTopic;
    unawaited(state.setViewDisplayMode(next));
  }

  Future<void> _onForeignDrop({
    required _ViewFrame frame,
    required TaskDragPayload payload,
    required bool targetDone,
    required int indexInZone,
  }) async {
    final viewId = state.selectedView?.id;
    if (viewId == null || payload.sourceListId != viewId) return;
    final byTopic = state.viewDisplayMode == ViewDisplayMode.byTopic;
    try {
      if (byTopic) {
        await state.updateViewTaskPlacement(
          taskId: payload.task.id,
          topicKey: frame.topicKey,
          clearTopic: frame.topicKey == null,
          notify: false,
        );
      } else {
        await state.updateViewTaskPlacement(
          taskId: payload.task.id,
          sectionName: frame.sectionName,
          sectionFlag: frame.sectionFlag ?? frame.section?.flag,
          clearSection: frame.sectionName == null,
          notify: false,
        );
      }
      if (!mounted || state.selectedView?.id != viewId) return;
      if (payload.task.isDone != targetDone) {
        await state.toggleTaskStatus(payload.task, notify: false);
      }

      if (!mounted || state.selectedView?.id != viewId) return;
      final moved = payload.task.copyWith(
        status: targetDone ? 'done' : 'active',
      );
      final others = [
        for (final t in frame.tasks)
          if (t.id != moved.id) t,
      ];
      final next = TaskZones.fromOrdered(
        others,
      ).inserted(task: moved, targetDone: targetDone, indexInZone: indexInZone);
      final frameOrdered = next.orderedIds;
      final frameIndex = {
        for (var i = 0; i < frameOrdered.length; i++) frameOrdered[i]: i,
      };

      final memberships = <Map<String, dynamic>>[];
      for (final m in state.viewMemberships) {
        final isDropped = m.taskId == moved.id;
        final at = m.taskId == null ? null : frameIndex[m.taskId];
        memberships.add({
          ...m.toReplaceJson(),
          if (isDropped && !byTopic) 'section_name': frame.sectionName,
          if (isDropped && !byTopic)
            'section_flag': frame.sectionFlag ?? frame.section?.flag,
          if (isDropped && byTopic) 'topic_key': frame.topicKey,
          if (!byTopic && at != null) 'order_index': at,
          if (byTopic && at != null) 'topic_order_index': at,
        });
      }
      await state.reorderViewMemberships(memberships, notify: false);
      await state.refreshOpenTaskSurfaces(notify: true);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(state.strings['reorderFailed'])));
      await state.refreshOpenTaskSurfaces(notify: true);
    }
  }

  Future<void> _addSection() async {
    final viewType = state.selectedViewType;
    if (viewType == null) return;
    final next = await showViewSectionDialog(
      context: context,
      state: state,
      viewLabel: state.viewLabel(viewType),
    );
    if (next == null || next.name.trim().isEmpty) return;
    await state.createViewSection(
      viewType,
      next.name,
      flag: next.flag,
      colorHex: next.colorHex,
      key: next.key,
      isDefault: next.isDefault,
    );
  }

  Future<void> _editSection(ViewSectionDef section) async {
    final next = await showViewSectionDialog(
      context: context,
      state: state,
      section: section,
    );
    if (next == null) return;
    await state.updateViewSection(oldName: section.name, next: next);
  }

  Future<void> _openSectionAutomation(ViewSectionDef section) async {
    final view = state.selectedView;
    final key = section.key;
    if (view == null || key == null || key.isEmpty) return;
    await state.loadAutomations();
    if (!mounted) return;
    final window = state.sectionWindowFor(viewId: view.id, sectionKey: key);
    if (window == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(state.strings['sectionAutomationMissing'])),
      );
      return;
    }
    await showSectionWindowEditor(
      context: context,
      state: state,
      automation: window,
    );
  }

  Future<void> _deleteSection(ViewSectionDef section) async {
    final s = state.strings;
    final ok = await showAppConfirmDialog(
      context: context,
      title: s['deleteSectionTitle'],
      message: s['deleteSectionBody'],
      confirmLabel: s['delete'],
      cancelLabel: s['cancel'],
      destructive: true,
    );
    if (!ok || !mounted) return;
    await state.deleteViewSection(section.name);
  }

  Future<void> _applyFrameOrder(List<_ViewFrame> ordered) async {
    if (state.viewDisplayMode == ViewDisplayMode.byTopic) {
      final seen = <String>{};
      final keys = <String>[
        for (final f in ordered)
          if (f.key.startsWith('topic:'))
            if (seen.add(f.key.substring('topic:'.length)))
              f.key.substring('topic:'.length),
      ];
      await state.reorderViewTopicKeys(keys);
      return;
    }
    // Frame keys (`section:<name>`, `section:` for uncategorized) — own order
    // from topic mode's `topic_order`.
    final seen = <String>{};
    final keys = <String>[
      for (final f in ordered)
        if (f.key.startsWith('section:') && seen.add(f.key)) f.key,
    ];
    await state.reorderViewSectionKeys(keys);
  }

  void _exitFrameReorder() {
    if (!_frameReorderMode) return;
    setState(() => _frameReorderMode = false);
    _publishChrome();
  }

  void _startFrameReorder() {
    setState(() {
      _taskReorderMode = false;
      _frameReorderMode = true;
    });
    _publishChrome();
  }

  void _toggleTaskReorder() {
    setState(() {
      _frameReorderMode = false;
      _taskReorderMode = !_taskReorderMode;
    });
    _publishChrome();
  }

  void _moveFrame(List<_ViewFrame> frames, String fromKey, String toKey) {
    final from = frames.indexWhere((f) => f.key == fromKey);
    final to = frames.indexWhere((f) => f.key == toKey);
    if (from < 0 || to < 0 || from == to) return;
    final next = [...frames];
    final item = next.removeAt(from);
    next.insert(to, item);
    unawaited(_applyFrameOrder(next));
  }

  @override
  Widget build(BuildContext context) {
    final viewType = state.selectedViewType;
    if (viewType == null) {
      return Center(child: Text(state.strings['selectView']));
    }

    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final label = state.viewLabel(viewType);
        final tasks = _membershipTasks;
        final byTopic = state.viewDisplayMode == ViewDisplayMode.byTopic;
        final frames = byTopic
            ? _framesForTopics(tasks)
            : _framesForSections(tasks);

        Widget grid = _FrameGrid(
          frames: frames,
          frameReorderMode: _frameReorderMode,
          taskReorderMode: _taskReorderMode,
          state: state,
          onForeignDrop: _onForeignDrop,
          onTaskReorderModeChanged: (value) {
            setState(() => _taskReorderMode = value);
          },
          onEditSection: _editSection,
          onOpenSectionAutomation: _openSectionAutomation,
          onDeleteSection: _deleteSection,
          onMoveFrame: (fromKey, toKey) => _moveFrame(frames, fromKey, toKey),
          onExitFrameReorder: _exitFrameReorder,
        );

        // Task reorder: tap outside the grid ends the mode.
        if (_taskReorderMode && !_frameReorderMode) {
          grid = TapRegion(
            onTapOutside: (_) => setState(() => _taskReorderMode = false),
            child: grid,
          );
        }

        return Stack(
          children: [
            Positioned.fill(
              child: ListView(
                physics: _frameReorderMode
                    ? const NeverScrollableScrollPhysics()
                    : null,
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.canvasPadding.left,
                  isPhoneLayout
                      ? MediaQuery.paddingOf(context).top +
                            AppBottomBarMetrics.phoneBarHeight +
                            AppSpacing.md
                      : AppSpacing.canvasPadding.top,
                  AppSpacing.canvasPadding.right,
                  AppSpacing.canvasPadding.bottom +
                      (isPhoneLayout
                          ? AppBottomBarMetrics.phoneBarHeight +
                                AppBottomBarMetrics.phoneOmbreFade +
                                AppSpacing.md +
                                AppBottomBarMetrics.phoneViewEndBreath(
                                  MediaQuery.sizeOf(context).height,
                                )
                          : AppBottomBarMetrics.scrollInset + 52),
                ),
                children: [
                  // Frame reorder exits on empty canvas (title / space around
                  // frames), not via the chrome button — and not TapRegion,
                  // which used to cancel mid-drag drops.
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _frameReorderMode ? _exitFrameReorder : null,
                    child: Text(label, style: AppTypography.pageTitleStyle),
                  ),
                  SizedBox(
                    height: 16,
                    child: _frameReorderMode
                        ? GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: _exitFrameReorder,
                          )
                        : null,
                  ),
                  grid,
                  if (_frameReorderMode)
                    SizedBox(
                      height: MediaQuery.sizeOf(context).height,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _exitFrameReorder,
                      ),
                    ),
                ],
              ),
            ),
            // Dimmed full-bleed catcher behind chrome only — taps on the bar
            // outside its icons still fall through to ListView below when the
            // bar doesn't fill width; center chrome stays tappable to *start*
            // reorder without acting as the exit control.
            if (!isPhoneLayout)
              Positioned(
                left: 0,
                right: 0,
                bottom: AppBottomBarMetrics.scrollInset + 4,
                child: Center(
                  child: ViewChromeMenu(
                    state: state,
                    displayMode: state.viewDisplayMode,
                    frameReorderMode: _frameReorderMode,
                    onToggleDisplayMode: _toggleDisplayMode,
                    onAddSection: () => unawaited(_addSection()),
                    onStartFrameReorder: _startFrameReorder,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _FrameGrid extends StatelessWidget {
  const _FrameGrid({
    required this.frames,
    required this.frameReorderMode,
    required this.taskReorderMode,
    required this.state,
    required this.onForeignDrop,
    required this.onTaskReorderModeChanged,
    required this.onEditSection,
    required this.onOpenSectionAutomation,
    required this.onDeleteSection,
    required this.onMoveFrame,
    required this.onExitFrameReorder,
  });

  final List<_ViewFrame> frames;
  final bool frameReorderMode;
  final bool taskReorderMode;
  final AppState state;
  final void Function({
    required _ViewFrame frame,
    required TaskDragPayload payload,
    required bool targetDone,
    required int indexInZone,
  })
  onForeignDrop;
  final ValueChanged<bool> onTaskReorderModeChanged;
  final Future<void> Function(ViewSectionDef) onEditSection;
  final Future<void> Function(ViewSectionDef) onOpenSectionAutomation;
  final Future<void> Function(ViewSectionDef) onDeleteSection;
  final void Function(String fromKey, String toKey) onMoveFrame;
  final VoidCallback onExitFrameReorder;

  static const frameWidth = WindowMetrics.size;

  @override
  Widget build(BuildContext context) {
    final wrap = WindowGrid(
      children: [
        for (final frame in frames)
          SizedBox(
            key: ValueKey(frame.key),
            width: frameWidth,
            child: _DraggableFrame(
              frame: frame,
              frameReorderMode: frameReorderMode,
              taskReorderMode: taskReorderMode,
              state: state,
              onForeignDrop: onForeignDrop,
              onTaskReorderModeChanged: onTaskReorderModeChanged,
              onEditSection: onEditSection,
              onOpenSectionAutomation: onOpenSectionAutomation,
              onDeleteSection: onDeleteSection,
              onMoveFrame: onMoveFrame,
            ),
          ),
      ],
    );
    if (!frameReorderMode) return wrap;
    // Gaps / empty space inside the grid bounds exit reorder; frames sit
    // above and absorb their own pointer events (including mid-drag).
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onExitFrameReorder,
          ),
        ),
        wrap,
      ],
    );
  }
}

class _DraggableFrame extends StatelessWidget {
  const _DraggableFrame({
    required this.frame,
    required this.frameReorderMode,
    required this.taskReorderMode,
    required this.state,
    required this.onForeignDrop,
    required this.onTaskReorderModeChanged,
    required this.onEditSection,
    required this.onOpenSectionAutomation,
    required this.onDeleteSection,
    required this.onMoveFrame,
  });

  final _ViewFrame frame;
  final bool frameReorderMode;
  final bool taskReorderMode;
  final AppState state;
  final void Function({
    required _ViewFrame frame,
    required TaskDragPayload payload,
    required bool targetDone,
    required int indexInZone,
  })
  onForeignDrop;
  final ValueChanged<bool> onTaskReorderModeChanged;
  final Future<void> Function(ViewSectionDef) onEditSection;
  final Future<void> Function(ViewSectionDef) onOpenSectionAutomation;
  final Future<void> Function(ViewSectionDef) onDeleteSection;
  final void Function(String fromKey, String toKey) onMoveFrame;

  @override
  Widget build(BuildContext context) {
    final section = frame.section;
    final canEditSection = frame.editableSection && section != null;
    final card = ViewListFrame(
      state: state,
      title: frame.title,
      tasks: frame.tasks,
      sectionName: frame.sectionName,
      sectionFlag: frame.sectionFlag,
      topicKey: frame.topicKey,
      onEditSection: canEditSection ? () => onEditSection(section) : null,
      onOpenSectionAutomation: canEditSection
          ? () => onOpenSectionAutomation(section)
          : null,
      onDeleteSection: canEditSection ? () => onDeleteSection(section) : null,
      accent: frame.accent,
      tintSeed: frame.tintSeed,
      isImportant: frame.isImportant,
      attention:
          frame.section != null &&
          state.selectedView != null &&
          state.sectionHasAttention(
            viewId: state.selectedView!.id,
            sectionKey: frame.section!.key,
          ),
      frameReorderMode: frameReorderMode,
      taskReorderMode: taskReorderMode,
      onTaskReorderModeChanged: onTaskReorderModeChanged,
      onForeignDrop:
          ({required payload, required targetDone, required indexInZone}) =>
              onForeignDrop(
                frame: frame,
                payload: payload,
                targetDone: targetDone,
                indexInZone: indexInZone,
              ),
    );

    if (!frameReorderMode) return card;

    return DragTarget<ViewFrameDragPayload>(
      onWillAcceptWithDetails: (d) => d.data.frameKey != frame.key,
      onAcceptWithDetails: (d) => onMoveFrame(d.data.frameKey, frame.key),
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
          child: Draggable<ViewFrameDragPayload>(
            data: ViewFrameDragPayload(frameKey: frame.key),
            feedback: Material(
              color: Colors.transparent,
              elevation: 6,
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: _FrameGrid.frameWidth,
                child: Opacity(opacity: 0.94, child: card),
              ),
            ),
            childWhenDragging: Opacity(opacity: 0.3, child: card),
            child: MouseRegion(cursor: SystemMouseCursors.grab, child: card),
          ),
        );
      },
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

mixin _FrameBuilder {
  AppState get state;
  AppView? get sourceView => null;
  AppView? get _view => sourceView ?? state.selectedView;
  bool get _byTopic => state.viewDisplayMode == ViewDisplayMode.byTopic;
  List<ViewMembership> get _members => sourceView == null
      ? state.viewMemberships
      : state.taskViews.rows[sourceView!.id] ?? [];
  List<Task> get _membershipTasks {
    return [
      for (final m in _members)
        if ((sourceView == null
                ? state.taskForMembership(m)
                : state.taskViews.displayTask(m))
            case final task?)
          if (task.appearsInView) task,
    ];
  }

  List<Task> _sortFrameTasks(List<Task> tasks) {
    if (tasks.length <= 1) return tasks;
    final byTopic = _byTopic;
    final byId = {
      for (final m in _members)
        if (m.taskId != null) m.taskId!: m,
    };
    final sorted = [...tasks];
    sorted.sort((a, b) {
      final ma = byId[a.id];
      final mb = byId[b.id];
      final oa = byTopic ? (ma?.topicOrderIndex ?? 0) : (ma?.orderIndex ?? 0);
      final ob = byTopic ? (mb?.topicOrderIndex ?? 0) : (mb?.orderIndex ?? 0);
      final c = oa.compareTo(ob);
      if (c != 0) return c;
      return a.id.compareTo(b.id);
    });
    return sorted;
  }

  int _stableSeed(String key) {
    var h = 0;
    for (final c in key.codeUnits) {
      h = 0x1fffffff & (h * 31 + c);
    }
    return h == 0 ? 1 : h.abs();
  }

  String? _sectionNameForTask(Task task) {
    for (final m in _members) {
      if (m.taskId == task.id) return m.sectionName;
    }
    return task.sectionName;
  }

  String _topicKeyFor(Task task) {
    final membership = _members.where((m) => m.taskId == task.id).firstOrNull;
    return ViewLayoutConfig.topicBucketKey(
      hasMembership: membership != null,
      membershipTopicKey: membership?.topicKey,
      taskTopicKey: task.topicKey,
      homeTopicId: task.topicId,
    );
  }

  String _topicTitle(String key, List<Task> tasksInFrame) {
    final s = state.strings;
    if (key == 'no_topic') return s['noTopic'];
    for (final t in tasksInFrame) {
      final name = t.topicName?.trim();
      if (name != null && name.isNotEmpty) {
        return state.strings.displayTopicName(name);
      }
    }
    final id = int.tryParse(key.replaceFirst('topic_', ''));
    final topic = state.allTopics.where((t) => t.id == id).firstOrNull;
    if (topic != null) return state.topicDisplayName(topic);
    return key;
  }

  Color? _topicAccent(String key, List<Task> tasksInFrame) {
    if (key == 'no_topic') return null;
    for (final t in tasksInFrame) {
      if (t.topicColor != null && t.topicColor!.isNotEmpty) {
        return TopicAppearance.colorFromHex(t.topicColor);
      }
    }
    final id = int.tryParse(key.replaceFirst('topic_', ''));
    final topic = state.allTopics.where((t) => t.id == id).firstOrNull;
    return topic == null ? null : TopicAppearance.accentFor(topic);
  }

  List<_ViewFrame> _framesForSections(List<Task> tasks) {
    final s = state.strings;
    final sections = state.sectionsForSelectedView(sourceView);
    final bySection = <String, List<Task>>{};
    final uncategorized = <Task>[];

    for (final t in tasks) {
      final name = _sectionNameForTask(t)?.trim();
      if (name == null || name.isEmpty) {
        uncategorized.add(t);
      } else {
        (bySection[name] ??= []).add(t);
      }
    }

    final byKey = <String, _ViewFrame>{};
    for (final section in sections) {
      final key = 'section:${section.name}';
      byKey[key] = _ViewFrame(
        key: key,
        title: section.name,
        tasks: _sortFrameTasks(bySection[section.name] ?? const []),
        section: section,
        sectionName: section.name,
        sectionFlag: section.flag,
        accent: state.sectionAccent(section),
        tintSeed: _stableSeed(section.name),
        isImportant: section.isImportant,
        editableSection: true,
      );
      bySection.remove(section.name);
    }
    for (final entry in bySection.entries) {
      final key = 'section:${entry.key}';
      byKey[key] = _ViewFrame(
        key: key,
        title: entry.key,
        tasks: _sortFrameTasks(entry.value),
        section: ViewSectionDef(name: entry.key),
        sectionName: entry.key,
        tintSeed: _stableSeed(entry.key),
        editableSection: true,
      );
    }
    if (uncategorized.isNotEmpty) {
      byKey['section:'] = _ViewFrame(
        key: 'section:',
        title: s['uncategorized'],
        tasks: _sortFrameTasks(uncategorized),
        tintSeed: 1,
      );
    }

    final preferred = _view == null
        ? const <String>[]
        : ViewLayoutConfig.sectionOrder(_view!.layoutConfig);
    final keys = <String>[];
    final seen = <String>{};
    for (final k in preferred) {
      if (!byKey.containsKey(k)) continue;
      if (seen.add(k)) keys.add(k);
    }
    // Fallback: defined/orphan section order, then uncategorized once.
    for (final section in sections) {
      final k = 'section:${section.name}';
      if (seen.add(k)) keys.add(k);
    }
    for (final k in byKey.keys) {
      if (k == 'section:') continue;
      if (seen.add(k)) keys.add(k);
    }
    if (byKey.containsKey('section:') && seen.add('section:')) {
      keys.add('section:');
    }

    return [for (final k in keys) byKey[k]!];
  }

  List<_ViewFrame> _framesForTopics(List<Task> tasks) {
    final byTopic = <String, List<Task>>{};
    for (final t in tasks) {
      (byTopic[_topicKeyFor(t)] ??= []).add(t);
    }

    final preferred = _view == null
        ? const <String>[]
        : ViewLayoutConfig.topicOrder(_view!.layoutConfig);
    // Dedupe. Prefer saved order (including no_topic if the user moved it);
    // append no_topic once at the end only when it was never listed.
    final keys = <String>[];
    final seen = <String>{};
    for (final k in preferred) {
      if (k == 'no_topic') {
        if (byTopic['no_topic']?.isEmpty ?? true) continue;
      } else if (!byTopic.containsKey(k)) {
        continue;
      }
      if (seen.add(k)) keys.add(k);
    }
    for (final k in byTopic.keys) {
      if (k == 'no_topic') continue;
      if (seen.add(k)) keys.add(k);
    }
    if ((byTopic['no_topic']?.isNotEmpty ?? false) && seen.add('no_topic')) {
      keys.add('no_topic');
    }

    return [
      for (final key in keys)
        _ViewFrame(
          key: 'topic:$key',
          title: _topicTitle(key, byTopic[key] ?? const []),
          tasks: _sortFrameTasks(byTopic[key] ?? const []),
          topicKey: key == 'no_topic' ? null : key,
          accent: _topicAccent(key, byTopic[key] ?? const []),
          tintSeed: key == 'no_topic'
              ? 1
              : ((byTopic[key]?.isNotEmpty ?? false)
                        ? byTopic[key]!.first.topicId
                        : null) ??
                    _stableSeed(key),
        ),
    ];
  }
}

class _TrayFrames with _FrameBuilder {
  _TrayFrames(this.state, this.sourceView, this._byTopic);
  @override
  final AppState state;
  @override
  final AppView sourceView;
  @override
  final bool _byTopic;
  List<_ViewFrame> get frames => _byTopic
      ? _framesForTopics(_membershipTasks)
      : _framesForSections(_membershipTasks);
}

class TaskStrip extends StatefulWidget {
  const TaskStrip(this.app, this.id, {super.key});
  final AppState app;
  final int? id;
  @override
  State<TaskStrip> createState() => _TaskStripState();
}

class _TaskStripState extends State<TaskStrip> {
  final sorting = <(int, String)>{};
  // Let a focused editor finish even if its schedule closes during a poll.
  (AppView, _ViewFrame)? editing;

  @override
  Widget build(BuildContext context) {
    final app = widget.app, store = app.taskViews;
    final source = store.view(widget.id);
    final now = widget.id == null;
    final ids = now ? {for (final w in store.open) w.viewId!} : {widget.id!};
    final cards = <Widget>[];
    final frames = <int, List<_ViewFrame>>{};
    Widget card(AppView v, _ViewFrame f) {
      final key = (v.id, f.key);
      final tasks = now ? f.tasks.where((t) => t.isActive).toList() : f.tasks;
      return Focus(
        key: ValueKey(key),
        canRequestFocus: false,
        onFocusChange: (focused) async {
          if (!now || !mounted) return;
          if (focused) {
            editing = (v, f);
            return;
          }
          final previous = editing;
          if (previous == null ||
              previous.$1.id != v.id ||
              previous.$2.key != f.key) {
            return;
          }
          try {
            await EditorSaveRegistry.flushAll();
          } catch (error) {
            if (context.mounted) {
              await showTaskSaveError(
                context,
                app,
                error,
                EditorSaveRegistry.flushAll,
              );
            }
            return;
          }
          await whenKeyboardIdle();
          if (mounted && identical(editing, previous)) {
            setState(() => editing = null);
          }
        },
        child: ViewListFrame(
          state: app,
          source: v.id,
          title: now ? '${v.name} · ${f.title}' : f.title,
          tasks: tasks,
          sectionName: f.sectionName,
          sectionFlag: f.sectionFlag,
          topicKey: f.topicKey,
          accent: f.accent,
          tintSeed: f.tintSeed,
          isImportant: f.isImportant,
          onOpenSource: now ? () => app.selectView(v.type) : null,
          taskReorderMode: sorting.contains(key),
          onTaskReorderModeChanged: (on) {
            if (mounted) {
              setState(() {
                if (on) {
                  sorting.add(key);
                } else {
                  sorting.remove(key);
                }
              });
            }
          },
        ),
      );
    }

    if (now) {
      for (final w in store.active) {
        final v = store.view(w.viewId)!;
        final list = frames.putIfAbsent(
          v.id,
          () => _TrayFrames(app, v, false).frames,
        );
        final f = list
            .where((f) => f.sectionName == store.section(w)?.name)
            .firstOrNull;
        if (f != null) cards.add(card(v, f));
      }
      final held = editing;
      if (held != null &&
          !store.open.any(
            (w) =>
                w.viewId == held.$1.id && w.sectionKey == held.$2.section?.key,
          ) &&
          !cards.any((c) => c.key == ValueKey((held.$1.id, held.$2.key)))) {
        cards.add(card(held.$1, held.$2));
      }
    } else if (source != null) {
      final list = _TrayFrames(app, source, store.byTopic(source)).frames;
      for (final f in list) {
        final child = card(source, f);
        cards.add(
          DragTarget<String>(
            key: ValueKey(f.key),
            onWillAcceptWithDetails: (d) =>
                list.any((e) => e.key == d.data) && d.data != f.key,
            onAcceptWithDetails: (d) async {
              final keys = list.map((e) => e.key).toList();
              final to = keys.indexOf(f.key);
              keys.remove(d.data);
              keys.insert(to, d.data);
              try {
                await store.order(source, keys);
              } catch (_) {
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(app.strings['retry'])));
                }
              }
            },
            builder: (_, candidate, _) => Opacity(
              opacity: candidate.isEmpty ? 1 : .55,
              child: Stack(
                children: [
                  child,
                  PositionedDirectional(
                    top: 0,
                    end: 0,
                    child: Draggable<String>(
                      data: f.key,
                      feedback: Material(child: Chip(label: Text(f.title))),
                      child: const Padding(
                        padding: EdgeInsets.all(8),
                        child: Icon(Icons.drag_indicator, size: 16),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }
    }
    for (final id in ids) {
      if (store.failures.contains(id)) {
        cards.add(
          TextButton.icon(
            icon: const Icon(Icons.refresh),
            onPressed: () => store.refresh(only: id),
            label: Text(
              "${store.view(id)?.name ?? ''} · ${app.strings['retry']}",
            ),
          ),
        );
      } else if (store.busy(id) && !store.rows.containsKey(id)) {
        cards.add(
          const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(),
          ),
        );
      }
    }
    return AnimatedSize(
      duration: const Duration(milliseconds: 160),
      alignment: Alignment.topCenter,
      child: cards.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                now
                    ? (app.strings.isRtl
                          ? 'אין כרגע משימות לביצוע'
                          : 'No tasks right now')
                    : (app.strings.isRtl
                          ? 'אין חלונות בתצוגה'
                          : 'No windows in this view'),
              ),
            )
          : HorizontalStrip(children: cards),
    );
  }
}
