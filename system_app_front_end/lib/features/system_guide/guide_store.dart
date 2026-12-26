import 'package:flutter/foundation.dart';
import '../../app/layout/file_layouts.dart';
import '../../infrastructure/http/api_service.dart';

class GuideStore extends ChangeNotifier {
  GuideStore(this.api, this.sync);
  final ApiService api;
  final Future<void> Function(String) sync;
  ({String text, int revision})? responseDraft;
  Map<String, dynamic> docs = {};
  List<dynamic> reviews = [];
  String layout = FileLayouts.split;
  bool browsing = false;
  VoidCallback? toggleBrowse;
  void setLayout(String value) {
    layout = value;
    browsing = false;
    notifyListeners();
  }

  void setBrowsing(bool value) {
    browsing = value;
    notifyListeners();
  }

  bool failed = false, closed = false;
  int version = 0;
  Future<void> refresh() async {
    if (closed) return;
    final token = ++version;
    try {
      final result = await Future.wait([
        api.get('/system-guide'),
        api.get('/system-guide/reviews'),
      ]);
      if (closed || version != token) return;
      docs = result[0]['documents'];
      reviews = result[1];
      failed = false;
    } catch (_) {
      if (closed || token != version) return;
      failed = true;
    }
    notifyListeners();
  }

  Future<void> save(Map entry, String text, List spans) async {
    final key = entry['key'];
    await api.patch('/system-guide/entries/$key', {
      'text': text,
      'base_revision': entry['revision'],
      'metadata': {'spans': spans},
    });
    await after(key);
  }

  Future<void> decide(int id, String decision) async {
    final key = reviews.firstWhere((r) => r['id'] == id)['entry_key'];
    await api.post('/system-guide/reviews/$id', {'decision': decision});
    await after(key);
  }

  Future<void> after(String key) async {
    await refresh();
    if (!closed && key.startsWith('operation:')) {
      final kind = {
        'manage_ai_actions': 'action',
        'manage_automations': 'automation',
        'manage_topic_types': 'type',
        'create_topic_type': 'type',
      }[key.split(':').last];
      if (kind != null) {
        try {
          await sync(kind);
        } catch (_) {
          if (!closed) {
            failed = true;
            notifyListeners();
          }
        }
      }
    }
    if (!closed && key.endsWith(':purpose')) {
      try {
        await sync(key.split(':')[1]);
      } catch (_) {
        if (!closed) {
          failed = true;
          notifyListeners();
        }
      }
    }
  }

  @override
  void dispose() {
    closed = true;
    super.dispose();
  }
}
