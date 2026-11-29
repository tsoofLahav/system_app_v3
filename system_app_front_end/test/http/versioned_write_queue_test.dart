import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:system_app_front_end/infrastructure/http/versioned_write_queue.dart';

void main() {
  Future<void> tick() => Future<void>.delayed(Duration.zero);

  test('a late add acknowledgment leaves a later dismissal queued', () async {
    final responses = <Completer<int>>[];
    final writes = <VersionedWrite<List<int>>>[];
    final acknowledged = <List<int>>[];
    var serial = 0;
    final writer = VersionedWriteQueue<List<int>>(
      readRevision: () async => 1,
      newOperationId: () => '${serial++}',
      onAcknowledged: acknowledged.add,
      send: (write) {
        writes.add(write);
        final response = Completer<int>();
        responses.add(response);
        return response.future;
      },
    );

    final added = writer.submit([42]);
    await tick();
    final dismissed = writer.submit([]);
    await tick();
    expect(writes, hasLength(1));
    responses.first.complete(2);
    await tick();
    expect(acknowledged, [
      [42],
    ]);
    expect(writer.hasPending, isTrue);
    expect(writes[1].value, isEmpty);
    expect(writes[1].baseRevision, 2);
    expect(writes[1].operationId, isNot(writes[0].operationId));
    responses.last.complete(3);
    await Future.wait([added, dismissed]);
    expect(acknowledged, [
      [42],
      [],
    ]);
    expect(writer.hasPending, isFalse);
  });

  test(
    'a lost response retries the identical envelope before a newer write',
    () async {
      final writes = <VersionedWrite<int>>[];
      final writer = VersionedWriteQueue<int>(
        readRevision: () async => 1,
        onAcknowledged: (_) {},
        send: (write) async {
          writes.add(write);
          if (writes.length == 1) throw TimeoutException('response lost');
          return write.baseRevision + 1;
        },
      );
      await expectLater(writer.submit(10), throwsA(isA<TimeoutException>()));
      await writer.submit(20);
      expect(writes, hasLength(3));
      expect(writes[1], same(writes[0]));
      expect(writes[2].value, 20);
      expect(writes[2].baseRevision, 2);
      expect(writes[2].operationId, isNot(writes[0].operationId));
    },
  );

  test(
    'a version conflict rebases intent and changes the operation ID',
    () async {
      final writes = <VersionedWrite<int>>[];
      final writer = VersionedWriteQueue<int>(
        readRevision: () async => 1,
        onAcknowledged: (_) {},
        send: (write) async {
          writes.add(write);
          if (writes.length == 1) {
            throw VersionedWriteConflict<int>(4, (local) => local + 10);
          }
          return write.baseRevision + 1;
        },
      );
      await writer.submit(2);
      expect(writes[1].value, 12);
      expect(writes[1].baseRevision, 4);
      expect(writes[1].operationId, isNot(writes[0].operationId));
    },
  );
}
