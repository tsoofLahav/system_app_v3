import 'file_drop.dart';
import 'package:flutter/foundation.dart';
import '../../features/documents/data/app_file.dart';
import '../../features/documents/editor/editor_key_handoff.dart';
import 'file_layouts.dart';
import 'topic_file_slots.dart';

enum TopicMode {
  normal,
  browse,
  windows,
  bring,
  arrange,
  taskView,
  board,
  tasksNow,
}

class TopicPresentationController extends ChangeNotifier {
  TopicMode mode = TopicMode.normal;
  int? topicId, sourceId;
  int? anchor;
  bool _dismissed = false;
  Duration? _lastScroll;
  int? _scrollFile;
  double _scrollDistance = 0;

  // Ignore the remainder of a trackpad gesture after the next pane moves in.
  bool shouldDismiss(int id, Duration time, double delta) {
    final previous = _lastScroll;
    _lastScroll = time;
    final continued =
        previous != null && time - previous < const Duration(milliseconds: 200);
    if (!continued) {
      _dismissed = false;
    }
    if (_dismissed) return false;
    if (!continued || _scrollFile != id || _scrollDistance.sign != delta.sign) {
      _scrollDistance = 0;
    }
    _scrollFile = id;
    _scrollDistance += delta;
    if (_scrollDistance.abs() < 90) return false;
    _dismissed = true;
    return true;
  }

  final drops = FileDropController();
  bool placingVisit = false;
  bool get holdPhoneSlot => placingVisit || _draft != null;

  List<int>? _draft;
  int? _draftStart;
  void preview(List<AppFile> files, int startIndex) {
    _draft = files.map((f) => f.id).toList();
    _draftStart = startIndex;
    notifyListeners();
  }

  List<AppFile> previewOrder(List<AppFile> files) {
    final ids = _draft;
    if (ids == null || ids.length != files.length) return files;
    final map = {for (final file in files) file.id: file};
    if (!ids.every(map.containsKey)) return files;
    return [for (final id in ids) map[id]!];
  }

  void _clearPreview() {
    drops.clear();
    placingVisit = false;
    _draft = null;
    _draftStart = null;
  }

  int? _before;
  bool _busy = false;
  int _generation = 0;
  bool _disposed = false;
  Future<bool> Function()? beforeLeave;
  bool get browsing => mode == TopicMode.browse;
  bool get hasWorkTray =>
      mode == TopicMode.taskView ||
      mode == TopicMode.board ||
      mode == TopicMode.tasksNow ||
      mode == TopicMode.windows;
  bool get hasTray => mode != TopicMode.normal && !browsing;
  Future<bool> leave() async {
    if (_busy || _disposed) return false;
    _busy = true;
    try {
      if (beforeLeave != null && !await beforeLeave!()) return false;
      await whenKeyboardIdle();
      if (_disposed) return false;
      _clearPreview();
      sourceId = null;
      if (browsing) anchor = _before;
      mode = TopicMode.normal;
      beforeLeave = null;
      notifyListeners();
      return true;
    } finally {
      _busy = false;
    }
  }

  Future<void> toggle(
    int id,
    TopicMode next, {
    int? source,
    Future<void> Function()? flush,
    required bool Function() current,
  }) async {
    final token = ++_generation;
    final closing = mode == next && sourceId == source && topicId == id;
    if (!await leave() || closing || !current()) return;
    if (flush != null) await flush();
    await whenKeyboardIdle();
    if (_disposed ||
        token != _generation ||
        !current() ||
        mode != TopicMode.normal) {
      return;
    }
    if (topicId != id) anchor = null;
    topicId = id;
    _before = anchor;
    sourceId = source;
    mode = next;
    notifyListeners();
  }

  void pin(int id) {
    anchor = id;
    mode = TopicMode.normal;
    notifyListeners();
  }

  void reset() {
    if (_disposed) return;
    _clearPreview();
    _generation++;
    sourceId = null;
    topicId = null;
    anchor = null;
    _before = null;
    mode = TopicMode.normal;
    beforeLeave = null;
    notifyListeners();
  }

  int start(List<AppFile> files, String layout) {
    final cap = shownFileCount(layout, files.length);
    final first = effectiveLayoutId(layout, files.length) == FileLayouts.hero
        ? 1
        : 0;
    if (cap == files.length) return first;
    return files
        .indexWhere((f) => f.id == anchor)
        .clamp(first, files.length - cap + first);
  }

  List<AppFile> visible(List<AppFile> files, String layout) {
    final cap = shownFileCount(layout, files.length);
    files = previewOrder(files);
    if (files.length == cap || (anchor == null && _draftStart == null)) {
      return files.take(cap).toList();
    }
    final hero = effectiveLayoutId(layout, files.length) == FileLayouts.hero;
    final i = (_draftStart ?? start(files, layout)).clamp(
      hero ? 1 : 0,
      files.length - cap + (hero ? 1 : 0),
    );
    return [if (hero) files.first, ...files.skip(i).take(hero ? 2 : cap)];
  }

  @override
  void dispose() {
    _disposed = true;
    drops.dispose();
    super.dispose();
  }
}
