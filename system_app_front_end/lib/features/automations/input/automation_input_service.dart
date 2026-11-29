import '../../../infrastructure/http/api_service.dart';

/// Input transport and in-memory drafts retained after unconfirmed submissions.
class AutomationInputService {
  AutomationInputService(this._api);

  final ApiService _api;
  final _retryDrafts = <int, Map<String, dynamic>>{};

  Map<String, dynamic>? retryDraft(int automationId) =>
      _retryDrafts[automationId];

  Future<Map<String, dynamic>> loadFields(int automationId) async {
    final data = await _api.get('/automations/$automationId/input-fields');
    return Map<String, dynamic>.from(data as Map);
  }

  Future<void> submit(int automationId, Map<String, dynamic> body) async {
    _retryDrafts[automationId] = body;
    await _api
        .post('/automations/$automationId/submit-input', body)
        .timeout(const Duration(seconds: 20));
    _retryDrafts.remove(automationId);
  }
}
