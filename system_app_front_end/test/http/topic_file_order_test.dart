import 'package:flutter_test/flutter_test.dart';
import 'package:system_app_front_end/features/documents/data/file_service.dart';
import 'package:system_app_front_end/infrastructure/http/api_service.dart';

class _OrderApi extends ApiService {
  final writes = <Map<String, dynamic>>[];
  static const path = '/topics/8/file-order';

  @override
  Future<dynamic> get(String path) async {
    expect(path, _OrderApi.path);
    return {
      'revision': 2,
      'file_ids': [1, 2],
    };
  }

  @override
  Future<dynamic> put(String path, Map<String, dynamic> body) async {
    expect(path, _OrderApi.path);
    writes.add(body);
    if (writes.length == 1) {
      throw ApiException(
        'revision conflict',
        statusCode: 409,
        body: {
          'current': {
            'revision': 4,
            'file_ids': [1, 2],
          },
        },
      );
    }
    return {
      'revision': 5,
      'operation_id': body['operation_id'],
      'file_ids': body['file_ids'],
    };
  }
}

void main() {
  test(
    'topic arrangement retries a full order against the current revision',
    () async {
      final api = _OrderApi();
      final writer = FileService(api).topicOrderWriter(8);

      await writer.submit([2, 1]);

      expect(api.writes, hasLength(2));
      expect(api.writes.first['base_revision'], 2);
      expect(api.writes.last['base_revision'], 4);
      expect(api.writes.last['file_ids'], [2, 1]);
      expect(
        api.writes.last['operation_id'],
        isNot(api.writes.first['operation_id']),
      );
      expect(writer.revision, 5);
    },
  );
}
