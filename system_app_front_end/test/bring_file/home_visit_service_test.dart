import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:system_app_front_end/features/home_workspace/home_visit_merge.dart';
import 'package:system_app_front_end/features/home_workspace/home_visit_service.dart';
import 'package:system_app_front_end/infrastructure/http/api_service.dart';

class _HomeApi extends ApiService {
  final requests = <Map<String, dynamic>>[];
  final firstResponse = Completer<Map<String, dynamic>>();
  var revision = 1;
  var visits = <int>[7];

  @override
  Future<dynamic> get(String path) async => {
    'revision': revision,
    'file_ids': visits,
    'canvas_order': [1, ...visits],
  };

  @override
  Future<dynamic> put(String path, Map<String, dynamic> body) async {
    requests.add(body);
    expect(path, '/home-visits');
    expect(body['workspace_id'], 9);
    expect(body['base_revision'], revision);
    visits = List<int>.from(body['file_ids'] as List);
    final receipt = {
      'operation_id': body['operation_id'],
      'revision': ++revision,
      'file_ids': visits,
      'canvas_order': [1, ...visits],
    };
    if (requests.length == 1) return firstResponse.future;
    return receipt;
  }
}

void main() {
  test(
    'a Home arrangement sends owned positions with the mixed canvas',
    () async {
      final api = _HomeApi();
      final token = Object();
      final writer = HomeVisitService(api).writerFor(
        9,
        (_) {},
        isPending: (_) => false,
        isReorderPending: (candidate) => identical(token, candidate),
      );
      final arranging = writer.submit(
        HomeVisitEdit(
          fileIds: [7],
          canvasOrder: [7, 1],
          ops: [],
          reorder: true,
          reorderToken: token,
          ownedFileOrder: [1],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      final request = api.requests.single;
      api.firstResponse.complete({
        'operation_id': request['operation_id'],
        'revision': 2,
        'file_ids': [7],
        'canvas_order': [7, 1],
      });
      await arranging;
      expect(request['canvas_order'], [7, 1]);
      expect(request['owned_file_order'], [1]);
    },
  );

  test('a late Home acknowledgment keeps the later dismissal intact', () async {
    final api = _HomeApi();
    final service = HomeVisitService(api);
    // Use the same pending-operation behavior as the app's session.
    final add = HomeVisitOp.add(42);
    final remove = HomeVisitOp.remove(42);
    final pending = [add];
    final writer = service.writerFor(
      9,
      (sent) => pending.removeWhere(sent.ops.contains),
      isPending: pending.contains,
      isReorderPending: (_) => false,
    );

    final added = writer.submit(
      HomeVisitEdit(fileIds: [42], canvasOrder: [42, 1], ops: pending),
    );
    await Future<void>.delayed(Duration.zero);
    expect(api.requests.single['file_ids'], [42, 7]);

    pending.add(remove);
    final dismissed = writer.submit(
      HomeVisitEdit(fileIds: [], canvasOrder: [], ops: pending),
    );
    expect(api.requests, hasLength(1));
    api.firstResponse.complete({
      'operation_id': api.requests.first['operation_id'],
      'revision': 2,
      'file_ids': [42, 7],
      'canvas_order': [42, 1, 7],
    });
    await Future.wait([added, dismissed]);

    expect(api.requests, hasLength(2));
    expect(api.requests.last['base_revision'], 2);
    expect(
      api.requests.last['operation_id'],
      isNot(api.requests.first['operation_id']),
    );
    expect(api.visits, [7]);
    expect(pending, isEmpty);
  });
}
