import 'package:flutter/foundation.dart';
import '../../features/documents/data/app_file.dart';
import '../../features/documents/editor/editor_key_handoff.dart';
import 'file_layouts.dart';
import 'topic_file_slots.dart';

enum TopicMode { normal, browse, windows, bring, arrange }

class TopicPresentationController extends ChangeNotifier {
  TopicMode mode = TopicMode.normal;
  int? topicId;
  int? anchor;
  int? _before;
  bool _busy = false;
  int _generation = 0;
  bool _disposed = false;
  Future<bool> Function()? beforeLeave;
  bool get browsing => mode == TopicMode.browse;
  bool get hasTray => mode != TopicMode.normal && !browsing;
  Future<bool> leave() async {
    if (_busy || _disposed) return false;
    _busy = true;
    try {
      if (beforeLeave != null && !await beforeLeave!()) return false;
      await whenKeyboardIdle();
      if (_disposed) return false;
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
    Future<void> Function()? flush,
    required bool Function() current,
  }) async {
    final token = ++_generation;
    final closing = mode == next && topicId == id;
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
    _generation++;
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
    if (files.length == cap || anchor == null) return files.take(cap).toList();
    final hero = effectiveLayoutId(layout, files.length) == FileLayouts.hero;
    final i = start(files, layout);
    return [if (hero) files.first, ...files.skip(i).take(hero ? 2 : cap)];
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
