import 'package:flutter/widgets.dart';
import '../../app/layout/file_layouts.dart';
import '../../infrastructure/http/api_service.dart';

class GuideStore extends ChangeNotifier {
  GuideStore(this.api, this.sync);
  final ApiService api;
  final Future<void> Function(String) sync;
  late final preferences = AgentPreferences(api);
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
    preferences.dispose();
    super.dispose();
  }
}

class PreferenceField {
  final editor = TextEditingController();
  String saved = '', fixed = '';
  int revision = 0;
  int? draftRevision;
  bool get dirty => draftRevision != null;
  bool get conflict => dirty && draftRevision != revision;

  void receive(Map data) {
    saved = data['text'];
    revision = data['revision'];
    fixed = data['fixed'] ?? fixed;
    if (!dirty || editor.text == saved) {
      draftRevision = null;
      if (editor.text != saved) editor.text = saved;
    }
  }
}

/// Both editing surfaces share drafts. Only saved revisions reach the agent.
class AgentPreferences extends ChangeNotifier {
  AgentPreferences(this.api);
  final ApiService api;
  static const path = '/system-guide/production';
  final execution = PreferenceField();
  final chat = PreferenceField();
  bool busy = false, loaded = false, failed = false, closed = false;

  void changed(PreferenceField field) {
    field.draftRevision = field.editor.text == field.saved
        ? null
        : field.draftRevision ?? field.revision;
    notifyListeners();
  }

  void resolve(PreferenceField field, {required bool keep}) {
    if (!keep) field.editor.text = field.saved;
    field.draftRevision = keep ? field.revision : null;
    notifyListeners();
  }

  Future<void> _read() async {
    final data = await api.get(path);
    if (closed) return;
    execution.receive(data);
    chat.receive(data['chat']);
    loaded = true;
  }

  Future<void> load() => _perform(_read);
  Future<void> save(PreferenceField field) async {
    if (!field.dirty || field.conflict) return;
    await _perform(() async {
      try {
        final data = await api.patch(path, {
          if (field == chat) 'kind': 'chat',
          'text': field.editor.text,
          'base_revision': field.draftRevision,
        });
        if (!closed) field.receive(data);
      } on ApiException catch (error) {
        if (error.statusCode != 409) rethrow;
        await _read();
      }
    });
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (busy || closed) return;
    busy = true;
    failed = false;
    notifyListeners();
    try {
      await action();
    } catch (_) {
      failed = true;
    } finally {
      busy = false;
      if (!closed) notifyListeners();
    }
  }

  @override
  void dispose() {
    closed = true;
    execution.editor.dispose();
    chat.editor.dispose();
    super.dispose();
  }
}
