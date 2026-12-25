part of 'app_state.dart';

/// Home reads memberships independently of the selected full-page view.
class TaskViewStore extends ChangeNotifier {
  TaskViewStore(this.app);
  final AppState app;
  final rows = <int, List<ViewMembership>>{};
  final failures = <int>{};
  final _pending = <int>{};
  final _loading = <int>{};
  final _versions = <int, int>{};
  AppView? view(int? id) => app.userViews
      .where((v) => v.id == id && v.archivedAt == null)
      .firstOrNull;
  bool byTopic(AppView v) =>
      app._displayModeFromConfig(v.layoutConfig) == ViewDisplayMode.byTopic;
  ViewSectionDef? section(Automation w) {
    final v = view(w.viewId);
    if (v == null || w.sectionKey == null) return null;
    return ViewLayoutConfig.sections(
      v.layoutConfig,
    ).where((s) => s.key == w.sectionKey).firstOrNull;
  }

  List<Automation> get open {
    final found = <(int, String), Automation>{};
    for (final w in app.sectionWindowAutomations) {
      if (w.enabled &&
          w.windowOpen &&
          (w.windowClosesAt?.isAfter(app._clock()) ?? true) &&
          section(w) != null) {
        found[(w.viewId!, w.sectionKey!)] = w;
      }
    }
    return found.values.toList();
  }

  // Keep the last confirmed status visible while the save queue owns a draft.
  Task? displayTask(ViewMembership m) {
    final task = app.taskForMembership(m);
    if (task == null || m.task == null || !app.isTaskWritePending(task.id)) {
      return task;
    }
    return task.copyWith(status: Task.fromJson(m.task!).status);
  }

  List<Automation> get active {
    final list = open.where((w) {
      final name = section(w)!.name;
      return (rows[w.viewId] ?? []).any((m) {
        if (m.sectionName != name) return false;
        final t = displayTask(m);
        return t != null && t.archivedAt == null && t.isActive;
      });
    }).toList();
    list.sort((a, b) {
      final time =
          (a.windowClosesAt?.millisecondsSinceEpoch ?? 8640000000000000)
              .compareTo(
                b.windowClosesAt?.millisecondsSinceEpoch ?? 8640000000000000,
              );
      if (time != 0) return time;
      final source = app.userViews
          .indexOf(view(a.viewId)!)
          .compareTo(app.userViews.indexOf(view(b.viewId)!));
      if (source != 0) return source;
      final sections = ViewLayoutConfig.sections(view(a.viewId)!.layoutConfig);
      return sections
          .indexWhere((s) => s.key == a.sectionKey)
          .compareTo(sections.indexWhere((s) => s.key == b.sectionKey));
    });
    return list;
  }

  bool busy(int id) => _loading.contains(id) || _pending.contains(id);
  final _waiters = <int, Completer<void>>{};
  Future<void> refresh({int? only, bool poll = false}) async {
    if (app._retired ||
        app.selectedDetail?.topic.isMain != true ||
        app.isViewMode) {
      return;
    }
    final ids = only != null
        ? {only}
        : {
            for (final w in open) w.viewId!,
            if (app.presentation.mode == TopicMode.taskView)
              app.presentation.sourceId!,
          };
    if (ids.isEmpty) {
      notifyListeners();
      return;
    }
    final reads = <Future<void>>[];
    for (final id in ids) {
      reads.add(_waiters.putIfAbsent(id, Completer<void>.new).future);
      if (poll && busy(id)) continue;
      _versions[id] = (_versions[id] ?? 0) + 1;
      _pending.add(id);
    }
    _pump();
    await Future.wait(reads);
  }

  void _pump() {
    if (app._retired) return;
    while (_loading.length < 4) {
      final id = _pending.where((i) => !_loading.contains(i)).firstOrNull;
      if (id == null) break;
      _pending.remove(id);
      _loading.add(id);
      unawaited(_read(id, _versions[id]!));
    }
    runWhenKeyboardIdle(() {
      if (!app._retired) notifyListeners();
    });
  }

  Future<void> _read(int id, int version) async {
    final versions = Map<int, int>.of(app._taskCacheVersions);
    try {
      final result = await app._views.listMemberships(id);
      if (app._retired || _versions[id] != version || view(id) == null) return;
      rows[id] = result;
      failures.remove(id);
      for (final m in result) {
        if (m.task == null) continue;
        final t = Task.fromJson(m.task!);
        if (!app.isTaskWritePending(t.id) &&
            versions[t.id] == app._taskCacheVersions[t.id]) {
          app._ingestTask(t);
        }
      }
    } catch (_) {
      if (_versions[id] == version) failures.add(id);
    } finally {
      _loading.remove(id);
      if (!_pending.contains(id)) _waiters.remove(id)?.complete();
      _pump();
    }
  }

  Future<void> order(AppView v, List<String> keys) async {
    var config = v.layoutConfig;
    if (byTopic(v)) {
      config = ViewLayoutConfig.withTopicOrder(
        config,
        keys.map((k) => k.substring(6)).toList(),
      );
    } else {
      final defs = app.sectionsForSelectedView(v);
      final ordered = [
        for (final key in keys)
          for (final s in defs)
            if ('section:${s.name}' == key) s,
      ];
      config = ViewLayoutConfig.withSectionOrder(config, keys);
      config = ViewLayoutConfig.withSections(config, [
        for (var i = 0; i < ordered.length; i++)
          ordered[i].copyWith(orderIndex: i),
      ]);
    }
    final updated = await app._views.updateView(v.id, layoutConfig: config);
    if (app._retired) return;
    app.userViews = [
      for (final item in app.userViews) item.id == v.id ? updated : item,
    ];
    notifyListeners();
  }

  @override
  void dispose() {
    for (final waiter in _waiters.values) {
      waiter.complete();
    }
    _waiters.clear();
    super.dispose();
  }
}
