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
  Future<dynamic> get(String path) async => [];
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
}
