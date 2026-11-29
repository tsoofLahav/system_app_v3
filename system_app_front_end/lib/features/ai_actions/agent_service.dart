import '../../infrastructure/http/api_service.dart';

class AgentService {
  AgentService(this._api);

  final ApiService _api;

  Future<Map<String, dynamic>> run({
    required String prompt,
    required int workspaceId,
    Map<String, dynamic>? scope,
    Map<String, dynamic>? hints,
    String? applyMode,
  }) async {
    final data =
        await _api.post('/agent/run', {
              'prompt': prompt,
              'workspace_id': workspaceId,
              'scope': scope ?? {},
              'hints': hints ?? {},
              // Omit apply_mode so backend `DEFAULT_MANUAL_APPLY_MODE` wins.
              if (applyMode != null) 'apply_mode': applyMode,
            })
            as Map<String, dynamic>;
    return Map<String, dynamic>.from(data);
  }
}
