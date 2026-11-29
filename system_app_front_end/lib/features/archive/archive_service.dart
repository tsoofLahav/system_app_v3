import '../documents/data/app_file.dart';
import '../../infrastructure/http/api_service.dart';
import 'archive_files_page.dart';

class ArchiveService {
  ArchiveService(this._api);

  final ApiService _api;

  Future<ArchiveFilesPage> listArchivedForTopic(
    int topicId, {
    int limit = 24,
    int offset = 0,
    String? query,
  }) async {
    final params = <String>[
      'limit=$limit',
      'offset=$offset',
      if (query != null && query.trim().isNotEmpty)
        'q=${Uri.encodeQueryComponent(query.trim())}',
    ];
    final data = await _api.get(
      '/topics/$topicId/archive/files?${params.join('&')}',
    );
    if (data is List) {
      final files = data
          .map((e) => AppFile.fromJson(e as Map<String, dynamic>))
          .toList();
      return ArchiveFilesPage(
        files: files,
        total: files.length,
        hasMore: false,
        headerTextsByFileId: const {},
      );
    }
    return ArchiveFilesPage.fromJson(data as Map<String, dynamic>);
  }
}
