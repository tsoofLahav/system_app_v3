import '../../infrastructure/http/api_service.dart';

class AgentService {
  AgentService(this._api);

  final ApiService _api;

  Future<List<String>> models() async =>
      (await _api.get('/agent/models') as List).cast<String>();

  Future<Map<String, dynamic>> run({
    required String prompt,
    required int workspaceId,
    Map<String, dynamic>? scope,
    Map<String, dynamic>? hints,
    String? applyMode,
    String model = '',
    List<Map<String, String>>? history,
  }) async {
    final data =
        await _api.post(history == null ? '/agent/run' : '/agent/chat', {
              'history': ?history,
              'prompt': prompt,
              if (model.isNotEmpty) 'model': model,
              'workspace_id': workspaceId,
              'scope': scope ?? {},
              'hints': hints ?? {},
              // Chat defaults to consultation. Saved actions use the run default.
              'apply_mode': ?applyMode,
            })
            as Map<String, dynamic>;
    return Map<String, dynamic>.from(data);
  }
}
