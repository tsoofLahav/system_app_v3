import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:system_app_front_end/features/documents/data/app_file.dart';
import 'package:system_app_front_end/features/home_workspace/brought_file_store.dart';
import 'package:system_app_front_end/app/layout/file_layouts.dart';
import 'package:system_app_front_end/app/layout/topic_file_slots.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('visit layout owns inclusion, removal and mixed order', () {
    const initial = BroughtFileLayout(visitIds: [42], order: [1, 42, 2]);
    final added = initial.addVisit(7, [1, 42, 2]);
    expect(added.visitIds, [7, 42]);
    expect(added.order, [7, 1, 42, 2]);

    final reordered = added.reorder([2, 42, 1, 7]);
    expect(reordered.visitIds, [42, 7]);
    expect(reordered.order, [2, 42, 1, 7]);

    final remaining = reordered.removeVisit(42, reordered.order);
    expect(remaining.visitIds, [7]);
    expect(remaining.order, [2, 1, 7]);
    final empty = remaining.removeVisit(7, remaining.order);
    expect(empty.visitIds, isEmpty);
    expect(empty.order, isEmpty);
  });

  test('save and load restore visit ids and mixed canvas order', () async {
    final store = BroughtFileStore();
    await store.save(
      1,
      const BroughtFileLayout(visitIds: [42, 7], order: [42, 1, 7, 2]),
    );
    final loaded = await store.load(1);
    expect(loaded.visitIds, [42, 7]);
    expect(loaded.order, [42, 1, 7, 2]);
    expect((await store.load(2)).isEmpty, isTrue);
  });

  test('save empty clears visiting file ids', () async {
    final store = BroughtFileStore();
    await store.save(
      1,
      const BroughtFileLayout(visitIds: [42], order: [42, 1]),
    );
    await store.save(1, const BroughtFileLayout());
    expect((await store.load(1)).isEmpty, isTrue);
  });

  test('load migrates a legacy single id', () async {
    SharedPreferences.setMockInitialValues({
      BroughtFileStore.legacyKeyFor(1): 9,
    });
    final store = BroughtFileStore();
    final loaded = await store.load(1);
    expect(loaded.visitIds, [9]);
    expect(loaded.order, isEmpty);
  });

  test('load migrates a legacy visit-id list', () async {
    SharedPreferences.setMockInitialValues({
      BroughtFileStore.keyFor(1): '[42, 7]',
    });
    final store = BroughtFileStore();
    final loaded = await store.load(1);
    expect(loaded.visitIds, [42, 7]);
    expect(loaded.order, isEmpty);
  });

  test('visits sit first until a mixed order is stored', () {
    final homeFiles = [
      AppFile(id: 1, topicId: 1, name: 'Daily', orderIndex: 0),
      AppFile(id: 2, topicId: 1, name: 'Inbox', orderIndex: 1),
    ];
    final visiting = [
      AppFile(id: 99, topicId: 2, name: 'Plan'),
      AppFile(id: 98, topicId: 3, name: 'Notes'),
    ];

    expect(
      mergeHomeCanvasFiles(
        homeFiles: homeFiles,
        visits: visiting,
      ).map((f) => f.id),
      [99, 98, 1, 2],
    );
    expect(
      shownFiles(
        mergeHomeCanvasFiles(homeFiles: homeFiles, visits: [visiting.first]),
        FileLayouts.split,
      ).map((f) => f.id),
      [99, 1],
    );
  });

  test('stored order interleaves visits among Home files', () {
    final homeFiles = [
      AppFile(id: 1, topicId: 1, name: 'Daily', orderIndex: 0),
      AppFile(id: 2, topicId: 1, name: 'Inbox', orderIndex: 1),
    ];
    final visiting = [AppFile(id: 99, topicId: 2, name: 'Plan')];

    expect(
      mergeHomeCanvasFiles(
        homeFiles: homeFiles,
        visits: visiting,
        storedOrder: [1, 99, 2],
      ).map((f) => f.id),
      [1, 99, 2],
    );
  });

  test('canvas merge keeps the visit as the same AppFile instance', () {
    final visit = AppFile(
      id: 99,
      topicId: 2,
      name: 'Plan',
      documentJson: '%%system_app_document v4\nHello',
    );
    final merged = mergeHomeCanvasFiles(
      homeFiles: [AppFile(id: 1, topicId: 1, name: 'Daily')],
      visits: [visit],
    );
    expect(identical(merged.first, visit), isTrue);
    expect(merged.first.documentJson, visit.documentJson);
  });
}
