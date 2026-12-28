import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../infrastructure/http/api_service.dart';

typedef BoardData = Map<String, dynamic>;

List<int> linkedTopicIds(BoardData row) =>
    (row['topic_ids'] as List? ?? [row['topic_id']]).whereType<int>().toList();

class BoardStore extends ChangeNotifier {
  BoardStore(this.api, {this.onInformation});
  final ValueChanged<BoardData>? onInformation;

  void applyDocumentSave(BoardData info) {
    for (final id in _rows.keys.toList()) {
      if (_rows[id]!['information_id'] != info['id'] ||
          _pending.containsKey(id))
        continue;
      if (revision(id) >= info['content_revision']) continue;
      _rows[id] = {
        ..._rows[id]!,
        for (final k in ['title', 'body', 'metadata', 'content_revision'])
          k: info[k],
      };
      _emit();
    }
  }

  final ApiService api;
  List<BoardData> boards = [], reviews = [];
  final Map<String, List<int>> _order = {};
  final Map<int, BoardData> _rows = {};
  final Map<int, BoardData> _pending = {};
  final Map<int, Future<void>> _writes = {};
  final Map<int, Timer> _timers = {};
  final Map<int, Object> errors = {};
  final Map<String, int> _requests = {};
  final Set<String> _visible = {};
  Object? loadError;
  int? activeWindow;
  bool loaded(String path) => _order.containsKey(path);
  final arranging = ValueNotifier<int?>(null);
  bool _closed = false;
  int _epoch = 0;

  List<BoardData> rows(String path) => [
    for (final id in _order[path] ?? <int>[])
      if (_rows.containsKey(id)) {..._rows[id]!, ...?_pending[id]},
  ];
  BoardData? board(int? id) => boards.where((b) => b['id'] == id).firstOrNull;
  int revision(int id) => _rows[id]!['content_revision'] as int;

  void _emit() {
    if (!_closed) notifyListeners();
  }

  Future<List<BoardData>> _list(String path) async =>
      (await api.get(path) as List).cast<BoardData>();
  Future<void> refresh() async {
    final epoch = ++_epoch;
    try {
      final data = await Future.wait([
        _list('/information-boards'),
        _list('/information-board-reviews'),
      ]);
      if (_closed || epoch != _epoch) return;
      boards = data.first;
      reviews = data.last;
      loadError = null;
      _emit();
      await Future.wait(_visible.toList().map(load));
    } catch (e) {
      if (epoch == _epoch) {
        loadError = e;
        _emit();
      }
    }
  }

  void watch(String path) {
    _visible.add(path);
    unawaited(load(path));
  }

  void unwatch(String path) {
    _visible.remove(path);
  }

  Future<void> load(String path) async {
    final token = (_requests[path] ?? 0) + 1;
    _requests[path] = token;
    try {
      final data = await _list(path);
      if (_closed || token != _requests[path]) return;
      _order[path] = [for (final row in data) row['id'] as int];
      for (final row in data) {
        final id = row['id'] as int;
        if (!_pending.containsKey(id) &&
            (!_rows.containsKey(id) ||
                revision(id) <= row['content_revision'])) {
          _rows[id] = row;
          onInformation?.call(row);
        }
      }
      loadError = null;
    } catch (e) {
      loadError = e;
    }
    _emit();
  }

  void edit(int id, BoardData patch) {
    _pending[id] = {...?_pending[id], ...patch};
    _timers.remove(id)?.cancel();
    if (errors[id] == null) {
      _timers[id] = Timer(
        const Duration(milliseconds: 450),
        () => unawaited(_save(id)),
      );
    }
  }

  Future<void> _save(int id) async {
    if (_writes.containsKey(id)) return _writes[id]!;
    Future<void> drain() async {
      while (_pending.containsKey(id) && !_closed) {
        final draft = _pending[id]!;
        try {
          final row =
              await api.patch('/information-windows/$id', {
                    ...draft,
                    'base_revision': revision(id),
                  })
                  as BoardData;
          _rows[id] = row;
          if (identical(_pending[id], draft)) {
            _pending.remove(id);
            onInformation?.call(row);
          }
          errors.remove(id);
        } catch (e) {
          errors[id] = e;
          break;
        }
      }
    }

    _writes[id] = drain();
    await _writes[id];
    _writes.remove(id);
    _emit();
  }

  Future<void> flush() async {
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
    for (final id in _pending.keys.toList()) {
      if (errors[id] == null) await _save(id);
    }
    if (errors.isNotEmpty) throw errors.values.first;
  }

  Future<void> resolve(int id, {required bool useServer}) async {
    if (useServer) {
      _pending.remove(id);
      errors.remove(id);
      await refresh();
      return;
    }
    errors.remove(id);
    await _save(id);
  }

  Future<BoardData> change(
    String path,
    BoardData data, {
    String method = 'POST',
  }) async {
    await flush();
    dynamic result;
    switch (method) {
      case 'DELETE':
        await api.delete(path, body: {...data, 'confirmed': true});
      case 'PUT':
        result = await api.put(path, data);
      case 'PATCH':
        result = await api.patch(path, data);
      default:
        result = await api.post(path, data);
    }
    await refresh();
    return result is BoardData ? result : {};
  }

  @override
  void dispose() {
    _closed = true;

    arranging.dispose();
    for (final t in _timers.values) {
      t.cancel();
    }
    super.dispose();
  }
}
