import 'app_file.dart';
import '../../../infrastructure/http/api_service.dart';
import '../../../infrastructure/http/versioned_write_queue.dart';

/// Server rejected a document PATCH because [baseRevision] was stale.
class FileRevisionConflict implements Exception {
  FileRevisionConflict(this.server);

  /// Current server file (new revision + body).
  final AppFile server;

  @override
  String toString() =>
      'FileRevisionConflict(file=${server.id}, rev=${server.contentRevision})';
}

class FileService {
  FileService(this._api);

  final ApiService _api;

  VersionedWriteQueue<List<int>> topicOrderWriter(int topicId) {
    final path = '/topics/$topicId/file-order';
    const timeout = Duration(seconds: 20);
    return VersionedWriteQueue(
      readRevision: () async {
        final data =
            await _api.get(path).timeout(timeout) as Map<String, dynamic>;
        return data['revision'] as int;
      },
      send: (write) async {
        try {
          final data =
              await _api
                      .put(path, {
                        'file_ids': write.value,
                        'base_revision': write.baseRevision,
                        'operation_id': write.operationId,
                      })
                      .timeout(timeout)
                  as Map<String, dynamic>;
          if (data['operation_id'] != write.operationId ||
              data['revision'] is! int) {
            throw StateError('Invalid acknowledgment for topic file order');
          }
          return data['revision'] as int;
        } on ApiException catch (error) {
          final current = error.body?['current'];
          if (error.statusCode == 409 && current is Map<String, dynamic>) {
            throw VersionedWriteConflict<List<int>>(
              current['revision'] as int,
              (order) => order,
            );
          }
          if (error.isDefinitiveWriteRejection) {
            throw VersionedWriteRejected(error.message);
          }
          rethrow;
        }
      },
      onAcknowledged: (_) {},
    );
  }

  Future<List<AppFile>> listFilesForTopic(int topicId) async {
    final data = await _api.get('/topics/$topicId/files') as List<dynamic>;
    return data.map((e) => AppFile.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<AppFile>> listAllFiles() async {
    final data = await _api.get('/files') as List<dynamic>;
    return data.map((e) => AppFile.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<AppFile> getFile(int id) async {
    final data = await _api.get('/files/$id') as Map<String, dynamic>;
    return AppFile.fromJson(data);
  }

  Future<AppFile> createFile({
    required int topicId,
    required String name,
    String documentJson = '',
    int? orderIndex,
    Map<String, dynamic>? meta,
  }) async {
    final data =
        await _api.post('/files', {
              'topic_id': topicId,
              'name': name,
              'document_json': documentJson,
              if (orderIndex != null) 'order_index': orderIndex,
              if (meta != null) 'meta': meta,
            })
            as Map<String, dynamic>;
    return AppFile.fromJson(data);
  }

  Future<AppFile> updateFile(int id, Map<String, dynamic> body) async {
    try {
      final data = await _api.patch('/files/$id', body) as Map<String, dynamic>;
      return AppFile.fromJson(data);
    } on ApiException catch (e) {
      if (e.statusCode == 409) {
        final raw = e.body?['file'];
        if (raw is Map) {
          throw FileRevisionConflict(
            AppFile.fromJson(Map<String, dynamic>.from(raw)),
          );
        }
      }
      rethrow;
    }
  }

  Future<AppFile> applyAgentText(
    int id, {
    required String documentJson,
    Map<String, dynamic>? objectUpdates,
    String? tool,
  }) async {
    final data = await _api.post('/files/$id/apply-agent-text', {
          'document_json': documentJson,
          if (objectUpdates != null) 'object_updates': objectUpdates,
          if (tool != null) 'tool': tool,
        }) as Map<String, dynamic>;
    return AppFile.fromJson(data);
  }

  Future<void> deleteFile(int id) async {
    await _api.delete('/files/$id');
  }

  Future<AppFile> applySnippet(
    int id, {
    required String documentJson,
    List<Map<String, dynamic>> objects = const [],
    bool append = false,
  }) async {
    final data = await _api.post('/files/$id/apply-snippet', {
          'document_json': documentJson,
          'objects': objects,
          'append': append,
        }) as Map<String, dynamic>;
    return AppFile.fromJson(data);
  }

  Future<String> agentTextForFile(int id) async {
    final data = await _api.get('/files/$id/agent-text') as Map<String, dynamic>;
    return data['agent_text'] as String? ?? '';
  }
}
