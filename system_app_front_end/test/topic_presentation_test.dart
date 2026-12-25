import 'package:system_app_front_end/features/home_workspace/home_visit_layout.dart';
import 'package:flutter/gestures.dart';
import 'package:system_app_front_end/infrastructure/http/api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:system_app_front_end/app/app_state.dart';
import 'package:system_app_front_end/app/layout/file_browse_surface.dart';

import 'package:system_app_front_end/app/layout/topic_presentation.dart';
import 'package:system_app_front_end/features/documents/data/app_file.dart';
import 'package:system_app_front_end/features/documents/editor/document_pane.dart';
import 'package:system_app_front_end/features/home_workspace/bring_file_catalog.dart';
import 'package:system_app_front_end/features/topics/data/topic.dart';
import 'package:system_app_front_end/features/topics/topic/topic_view.dart';
import 'package:system_app_front_end/features/topics/topic_picker.dart';
import 'package:system_app_front_end/infrastructure/ui/overlay_file_preview_card.dart';

final files = [
  for (int i = 1; i <= 6; i++)
    AppFile(id: i, topicId: 2, name: 'Paper $i', orderIndex: i),
];
const home = Topic(id: 1, workspaceId: 1, name: 'Home');
const work = Topic(id: 2, workspaceId: 1, name: 'Work', fileLayout: 'split');

class _Api extends ApiService {
  @override
  Future<dynamic> get(String path) async {
    if (path == '/files/42') {
      return <String, dynamic>{'id': 42, 'name': 'Visit', 'topic_id': 2};
    }
    return [];
  }
}

class FakeState extends AppState {
  FakeState(Topic topic) : super(api: _Api()) {
    allTopics = [home, work];
    selectedTopic = topic;
    selectedDetail = TopicDetail(
      topic: topic,
      files: topic.isMain ? [] : files,
    );
  }
  List<int>? saved;
  int? brought;
  int? destination;
  final visits = <int>{};
  @override
  bool isBroughtFile(int id) => visits.contains(id);
  @override
  Future<void> dismissBroughtFile(int id) async {
    visits.remove(id);
  }

  @override
  Future<void> placeBroughtFile(BrowseFileEntry entry, int targetId) async {
    brought = entry.file.id;
    destination = targetId;
  }

  bool fail = false;
  @override
  Future<String> loadPreviewAgentText(int fileId) async => 'sample';
  @override
  Future<List<BrowseFileEntry>> loadBringFileCatalog() async => [
    for (final f in files) BrowseFileEntry(topic: work, file: f),
  ];
  @override
  Future<void> setBroughtFile(BrowseFileEntry entry) async {
    brought = entry.file.id;
  }

  @override
  Future<String?> reorderTopicFiles(
    Topic topic, {
    required List<AppFile> ordered,
  }) async {
    if (fail) return 'failed';
    saved = ordered.map((f) => f.id).toList();
    return null;
  }
}

void main() {
  test(
    'temporary selection respects all layouts, cancel and agent scope',
    () async {
      final app = FakeState(work);
      await app.toggleTopicMode(TopicMode.browse);
      final p = app.presentation;
      p.pin(3);
      expect(app.agentRunScope()['file_ids'], [3, 4]);
      expect(p.visible(files, 'hero').map((f) => f.id), [1, 3, 4]);
      expect(p.visible(files, 'single').single.id, 3);
      expect(p.visible(files, 'grid'), files);
      await app.toggleTopicMode(TopicMode.browse);
      p.anchor = 4;
      await p.leave();
      expect(p.anchor, 3);
      expect(app.saved, isNull);
      expect(app.orderedFilesFor(work, files).map((f) => f.id), [
        1,
        2,
        3,
        4,
        5,
        6,
      ]);
      app.dispose();
    },
  );
  for (final direction in TextDirection.values) {
    for (final layout in ['single', 'split', 'hero']) {
      testWidgets('same pane geometry and stable primary $layout $direction', (
        tester,
      ) async {
        final topic = Topic(
          id: 2,
          workspaceId: 1,
          name: 'Work',
          fileLayout: layout,
        );
        final app = FakeState(topic);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Directionality(
                textDirection: direction,
                child: TopicView(state: app),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        Finder pane(int i) =>
            find.byWidgetPredicate((w) => w is DocumentPane && w.file.id == i);
        final first = layout == 'hero' ? 2 : 1;
        final primary = tester.state(pane(1));
        final rect = tester.getRect(pane(first));
        await app.toggleTopicMode(TopicMode.browse);
        await tester.pumpAndSettle();
        expect(find.byType(FileBrowseSurface), findsOneWidget);
        expect(tester.getRect(pane(first)), rect);
        await tester.sendKeyEvent(
          layout == 'hero'
              ? LogicalKeyboardKey.arrowDown
              : direction == TextDirection.rtl
              ? LogicalKeyboardKey.arrowLeft
              : LogicalKeyboardKey.arrowRight,
        );
        await tester.pumpAndSettle();
        expect(tester.getRect(pane(first + 1)), rect);
        await tester.tapAt(rect.center);
        await tester.pumpAndSettle();
        expect(app.presentation.browsing, isFalse);
        expect(tester.getRect(pane(first + 1)), rect);
        if (layout == 'hero') expect(tester.state(pane(1)), same(primary));
        expect(app.saved, isNull);
        await tester.pumpWidget(const SizedBox());
        app.dispose();
      });
    }
  }
  testWidgets('Home opens search in the tray and accepts a filename alone', (
    tester,
  ) async {
    final app = FakeState(home);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TopicView(state: app)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip(app.strings['boardWindows']), findsNothing);
    await tester.tap(find.byTooltip(app.strings['bringFile']));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Paper 4');
    await tester.pumpAndSettle();
    expect(find.byType(OverlayFilePreviewCard), findsOneWidget);
    await tester.tap(find.byType(OverlayFilePreviewCard));
    await tester.pumpAndSettle();
    expect(app.brought, 4);
    expect(app.presentation.hasTray, isFalse);
    await tester.pumpWidget(const SizedBox());
    app.dispose();
  });
  testWidgets('Home excluded by shared picker', (tester) async {
    final app = FakeState(home);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TopicPicker<Topic>(
            state: app,
            title: 'choose',
            items: app.allTopics,
            topicOf: (t) => t,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(app.topicDisplayName(home)), findsNothing);
    expect(find.text('Work'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    app.dispose();
  });
  testWidgets('reorder draft stays on error, then saves entire order', (
    tester,
  ) async {
    final app = FakeState(work);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TopicView(state: app)),
      ),
    );
    await tester.pumpAndSettle();
    await app.toggleTopicMode(TopicMode.arrange);
    await tester.pumpAndSettle();
    final view = tester.widget<ReorderableListView>(
      find.byType(ReorderableListView),
    );
    view.onReorder(0, 4);
    await tester.pumpAndSettle();
    expect(app.saved, isNull);
    app.fail = true;
    await tester.tap(find.text(app.strings['save']));
    await tester.pumpAndSettle();
    expect(find.byType(ReorderableListView), findsOneWidget);
    app.fail = false;
    await tester.tap(find.text(app.strings['save']));
    await tester.pumpAndSettle();
    expect(app.saved, [2, 3, 4, 1, 5, 6]);
    expect(app.presentation.hasTray, isFalse);
    await tester.pumpWidget(const SizedBox());
    app.dispose();
  });

  testWidgets('switching away from a dirty tray asks before discarding', (
    tester,
  ) async {
    final app = FakeState(work);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TopicView(state: app)),
      ),
    );
    await tester.pumpAndSettle();
    await app.toggleTopicMode(TopicMode.arrange);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(app.strings['boardWindows']));
    await tester.pumpAndSettle();
    expect(find.text(app.strings['saveOrderQuestion']), findsOneWidget);
    await tester.tap(find.text(app.strings['discardOrder']));
    await tester.pumpAndSettle();
    expect(app.saved, isNull);
    expect(app.presentation.mode, TopicMode.windows);
    await tester.pumpWidget(const SizedBox());
    app.dispose();
  });
  testWidgets(
    'wheel scroll advances a single slot, Escape restores the entry anchor',
    (tester) async {
      final app = FakeState(work);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TopicView(state: app)),
        ),
      );
      await tester.pumpAndSettle();
      await app.toggleTopicMode(TopicMode.browse);
      await tester.pumpAndSettle();
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: tester.getCenter(find.byType(FileBrowseSurface)),
          scrollDelta: const Offset(0, 80),
        ),
      );
      await tester.pumpAndSettle();
      expect(app.agentRunScope()['file_ids'], [2, 3]);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(app.agentRunScope()['file_ids'], [1, 2]);
      expect(app.saved, isNull);
      await tester.pumpWidget(const SizedBox());
      app.dispose();
    },
  );

  for (final edge in [false, true]) {
    testWidgets(
      'dragging a preview reorders the complete list, edge scroll=$edge',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(edge ? 800 : 1150, 650));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final app = FakeState(work);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: TopicView(state: app)),
          ),
        );
        await tester.pumpAndSettle();
        await app.toggleTopicMode(TopicMode.arrange);
        await tester.pumpAndSettle();
        final cards = find.byType(OverlayFilePreviewCard);
        final start = tester.getCenter(cards.first);
        final end = tester.getCenter(cards.at(2));
        final gesture = await tester.startGesture(start);
        final drop = end + Offset(edge ? 90 : 15, 0);
        for (var i = 1; i <= 24; i++) {
          await gesture.moveTo(Offset.lerp(start, drop, i / 24)!);
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pumpAndSettle();
        await gesture.up();
        await tester.pumpAndSettle();
        expect(app.saved, isNull);
        await tester.tap(find.text(app.strings['save']));
        await tester.pumpAndSettle();
        expect(app.saved, edge ? [2, 3, 4, 5, 6, 1] : [2, 3, 1, 4, 5, 6]);
        await tester.pumpWidget(const SizedBox());
        app.dispose();
      },
    );
  }

  test(
    'placing a visit interleaves owned files and visits without copying',
    () {
      const layout = BroughtFileLayout(visitIds: [8], order: [1, 8, 2]);
      final result = layout.addVisit(9, layout.order, targetId: 8);
      expect(result.order, [1, 9, 8, 2]);
      expect(result.visitIds, [9, 8]);
      expect(result.removeVisit(9, result.order).order, layout.order);
    },
  );
  for (final bring in [false, true]) {
    testWidgets('drop preview on a document, bring=$bring', (tester) async {
      final app = FakeState(
        bring
            ? const Topic(
                id: 1,
                workspaceId: 1,
                name: 'Home',
                fileLayout: 'split',
              )
            : work,
      );
      if (bring) {
        app.selectedDetail = TopicDetail(
          topic: app.selectedTopic!,
          files: [
            AppFile(id: 21, topicId: 1, name: 'First'),
            AppFile(id: 22, topicId: 1, name: 'Second'),
          ],
        );
      }
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TopicView(state: app)),
        ),
      );
      await tester.pumpAndSettle();
      await app.toggleTopicMode(bring ? TopicMode.bring : TopicMode.arrange);
      await tester.pumpAndSettle();
      final card = find.byType(OverlayFilePreviewCard).first;
      final rect = tester.getRect(find.byType(DocumentPane).last);
      final target = Offset(rect.center.dx, rect.bottom - 75);
      final start = tester.getCenter(card);
      final gesture = await tester.startGesture(start);
      for (var i = 1; i <= 15; i++) {
        await gesture.moveTo(Offset.lerp(start, target, i / 15)!);
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(app.presentation.drops.hover.value, bring ? 22 : 2);
      await gesture.up();
      await tester.pumpAndSettle();
      if (bring) {
        expect(app.brought, 1);
        expect(app.destination, 22);
        expect(app.presentation.hasTray, isFalse);
      } else {
        expect(app.saved, isNull);
        expect(app.agentRunScope()['file_ids'], [2, 1]);
        await tester.tap(find.text(app.strings['save']));
        await tester.pumpAndSettle();
        expect(app.saved, [2, 1, 3, 4, 5, 6]);
      }
      await tester.pumpWidget(const SizedBox());
      app.dispose();
    });
  }
  for (final layout in ['split', 'hero']) {
    testWidgets('only visits can be dismissed across the $layout paging axis', (
      tester,
    ) async {
      final topic = Topic(
        id: 1,
        workspaceId: 1,
        name: 'Home',
        fileLayout: layout,
      );
      final app = FakeState(topic)..visits.add(2);
      app.selectedDetail = TopicDetail(topic: topic, files: files);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TopicView(state: app)),
        ),
      );
      await tester.pumpAndSettle();
      await app.toggleTopicMode(TopicMode.browse);
      await tester.pumpAndSettle();
      final pane = find.byWidgetPredicate(
        (w) => w is DocumentPane && w.file.id == 2,
      );
      final rect = tester.getRect(pane);
      final delta = layout == 'hero'
          ? Offset(rect.width * .65, 0)
          : Offset(0, -rect.height * .65);
      await tester.dragFrom(rect.center, delta * .14);
      await tester.pumpAndSettle();
      expect(app.visits, {2});
      await tester.dragFrom(rect.center, delta);
      await tester.pumpAndSettle();
      expect(app.visits, isEmpty);
      await tester.pumpWidget(const SizedBox());
      app.dispose();
    });
  }

  for (final layout in ['split', 'hero']) {
    testWidgets(
      'Home $layout places a live visit then removes it without touching the source',
      (tester) async {
        final topic = Topic(
          id: 1,
          workspaceId: 1,
          name: 'Home',
          fileLayout: layout,
        );
        final app = AppState(api: _Api())
          ..allTopics = [topic, work]
          ..selectedTopic = topic;
        final owned = [
          for (int i = 1; i <= 2; i++)
            AppFile(id: i, topicId: 1, name: 'Local $i', orderIndex: i),
        ];
        app.selectedDetail = TopicDetail(topic: topic, files: owned);
        final entry = BrowseFileEntry(
          topic: work,
          file: AppFile(id: 42, topicId: 2, name: 'Visit'),
        );
        final hero = layout == 'hero';
        await app.placeBroughtFile(entry, hero ? 1 : 2);
        expect(
          app.orderedFilesFor(topic, owned).map((f) => f.id),
          hero ? [42, 1, 2] : [1, 42, 2],
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: TopicView(state: app)),
          ),
        );
        await tester.pumpAndSettle();
        final pane = find.byWidgetPredicate(
          (w) => w is DocumentPane && w.file.id == 42,
        );
        final original = tester.state(pane);
        expect(app.canBrowse, isTrue);
        await app.toggleTopicMode(TopicMode.browse);
        await tester.pumpAndSettle();
        if (hero) expect(tester.state(pane), same(original));
        final rect = tester.getRect(pane);
        await tester.dragFrom(
          rect.center,
          hero ? Offset(-rect.width * .7, 0) : Offset(0, -rect.height * .65),
        );
        await tester.pumpAndSettle();
        expect(app.broughtFiles, isEmpty);
        expect(app.filesById[42]!.topicId, 2);
        expect(app.orderedFilesFor(topic, owned), owned);
        expect(app.presentation.browsing, isFalse);
        await tester.pumpWidget(const SizedBox());
        app.dispose();
      },
    );
  }
  test('trackpad momentum cannot remove the next visit', () {
    final p = TopicPresentationController();
    expect(p.shouldDismiss(1, Duration.zero, -25), isFalse);
    expect(p.shouldDismiss(1, const Duration(milliseconds: 40), -70), isTrue);
    expect(p.shouldDismiss(2, const Duration(milliseconds: 70), -150), isFalse);
    expect(p.shouldDismiss(2, const Duration(milliseconds: 420), -100), isTrue);
    p.dispose();
  });
}
