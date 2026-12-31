import 'package:shared_preferences/shared_preferences.dart';
import 'package:super_editor/super_editor.dart';
import 'package:system_app_front_end/features/documents/data/app_file.dart';
import 'package:flutter/services.dart';
import 'package:system_app_front_end/app/shortcuts/app_shortcuts.dart';
import 'package:system_app_front_end/app/sidebar/app_sidebar.dart';
import 'package:system_app_front_end/features/tasks/tasks/task_save_feedback.dart';
import 'package:flutter/material.dart';
import 'package:system_app_front_end/features/tasks/views/view_frame_task_list_bridge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:system_app_front_end/app/app_state.dart';
import 'package:system_app_front_end/app/arrange/work_source.dart';
import 'package:system_app_front_end/app/layout/topic_presentation.dart';
import 'package:system_app_front_end/features/automations/automation.dart';
import 'package:system_app_front_end/features/tasks/data/app_view.dart';
import 'package:system_app_front_end/features/tasks/views/view_list_frame.dart';
import 'package:system_app_front_end/features/topics/topic/topic_view.dart';
import 'package:system_app_front_end/infrastructure/http/api_service.dart';
import 'topic_presentation_test.dart' show home;

class _Api extends ApiService {
  final failed = <int>{};
  Map<String, dynamic>? patchBody;
  @override
  Future<dynamic> patch(String path, Map<String, dynamic> data) async {
    if (path == '/files/77')
      return {
        'id': 77,
        'topic_id': 1,
        'name': 'Test',
        ...data,
        'content_revision': 2,
      };
    expect(path, '/views/1/memberships');
    patchBody = data;
    return get(path);
  }

  int running = 0, peak = 0;
  @override
  Future<dynamic> get(String path) async {
    if (path == '/files/77')
      return {
        'id': 77,
        'topic_id': 1,
        'name': 'Test',
        'document_json': '%%system_app_document v4\n\nDestination',
      };
    if (!path.endsWith('/memberships')) return [];
    final id = int.parse(path.split('/')[2]);
    running++;
    if (running > peak) peak = running;
    await Future<void>.delayed(const Duration(milliseconds: 10));
    running--;
    if (failed.contains(id)) throw StateError('offline');
    return [
      for (final i in [1, 2, 3])
        <String, dynamic>{
          'id': i,
          'view_id': id,
          'task_id': 10 * id + i,
          'section_name': 'Morning',
          'order_index': i,
          'task': <String, dynamic>{
            'id': 10 * id + i,
            'title': 'Task $id-$i',
            'status': i == 2 ? 'done' : 'active',
            if (i == 3) 'archived_at': '2026-01-01',
          },
        },
    ];
  }
}

AppState setup(_Api api, int count) {
  return AppState(api: api, clock: () => DateTime.utc(2026))
    ..selectedTopic = home
    ..selectedDetail = const TopicDetail(topic: home, files: [])
    ..userViews = [
      for (int i = 1; i <= count; i++)
        AppView(
          id: i,
          workspaceId: 1,
          name: 'View $i',
          layoutConfig: const {
            'display_mode': 'by_topic',
            'sections': [
              {'key': 'start', 'name': 'Morning'},
            ],
          },
        ),
    ]
    ..automations = [
      for (int i = 1; i <= count; i++)
        Automation(
          id: i,
          workspaceId: 1,
          name: 'a',
          viewId: i,
          kind: AutomationKinds.sectionWindow,
          sectionKey: 'start',
          enabled: i != 4,
          windowOpen: i != 5,
          windowClosesAt: i == 1
              ? null
              : DateTime.utc(i == 3 ? 2025 : 2027, 1, i),
        ),
    ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Command V pastes in the Home document under a task view', (
    tester,
  ) async {
    final app = setup(_Api(), 2);
    SharedPreferences.setMockInitialValues({
      'shortcut_bindings': '{"browse_files":{"keyId":8589934854,"meta":true}}',
    });
    await app.shortcutBindings.restore();
    addTearDown(() => SharedPreferences.setMockInitialValues({}));
    const file = AppFile(
      id: 77,
      topicId: 1,
      name: 'Test',
      documentJson: '%%system_app_document v4\n\nDestination',
    );
    app.filesById[77] = file;
    app.selectedTopic = home.copyWith(fileLayout: 'single');
    app.selectedDetail = TopicDetail(
      topic: app.selectedTopic!,
      files: [
        file,
        AppFile(id: 78, topicId: 1, name: 'Next'),
      ],
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.getData') return {'text': 'pasted'};
        return null;
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AppShortcutsScope(
          state: app,
          child: Scaffold(body: TopicView(state: app)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await app.openInTray(TopicMode.taskView, 1);
    await tester.pumpAndSettle();
    expect(app.canBrowse, isTrue);
    final tray = find.byKey(const ValueKey('close-work-tray'));
    expect(tray, findsOneWidget);
    final surface = tester.widget<SuperEditor>(find.byType(SuperEditor).first);
    final node = surface.editor.document.getNodeAt(0)! as ParagraphNode;
    surface.focusNode!.requestFocus();
    await tester.pump();
    surface.editor.execute([
      ChangeSelectionRequest(
        DocumentSelection.collapsed(
          position: DocumentPosition(
            nodeId: node.id,
            nodePosition: node.endPosition,
          ),
        ),
        SelectionChangeType.placeCaret,
        SelectionReason.userInteraction,
      ),
    ]);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tray, findsOneWidget);
    expect(
      (surface.editor.document.getNodeAt(0)! as ParagraphNode).text
          .toPlainText()
          .trim(),
      'Destinationpasted',
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.backquote);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(app.presentation.browsing, isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });
  testWidgets('editing keeps Home view open until Escape', (tester) async {
    final app = setup(_Api(), 2);
    await tester.pumpWidget(
      MaterialApp(
        home: AppShortcutsScope(
          state: app,
          child: const Scaffold(body: TextField(autofocus: true)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await app.openInTray(TopicMode.taskView, 1);
    await tester.pumpAndSettle();
    for (final modifier in [
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.metaLeft,
    ]) {
      await tester.sendKeyDownEvent(modifier);
      for (final key in [LogicalKeyboardKey.keyC, LogicalKeyboardKey.keyV]) {
        await tester.sendKeyEvent(key);
        await tester.pump();
        expect(app.presentation.mode, TopicMode.taskView);
      }
      await tester.sendKeyUpEvent(modifier);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(app.presentation.mode, TopicMode.normal);
  });
  testWidgets('sidebar keeps actionable pages visible exactly once', (
    tester,
  ) async {
    final state = setup(_Api(), 2)
      ..automations = [
        Automation(
          id: 1,
          workspaceId: 1,
          name: 'a',
          viewId: 1,
          kind: AutomationKinds.sectionWindow,
          sectionKey: 'start',
          enabled: true,
          windowOpen: true,
          attention: true,
        ),
      ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AppSidebar(state: state)),
      ),
    );
    expect(find.text('View 1'), findsOneWidget);
    expect(find.text('View 2'), findsNothing);
    await tester.tap(find.text(state.strings['taskPages']));
    await tester.pump();
    expect(find.text('View 1'), findsOneWidget);
    expect(find.text('View 2'), findsOneWidget);
  });
  testWidgets('only failed navigation shows save feedback', (tester) async {
    final state = setup(_Api(), 0);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Placeholder())),
    );
    final context = tester.element(find.byType(Placeholder));
    final saving = navigateAfterTaskSaves(
      context,
      state,
      () => Future<void>.delayed(const Duration(seconds: 3)),
    );
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.byType(SnackBar), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await saving;
    await navigateAfterTaskSaves(
      context,
      state,
      () async => throw StateError('offline'),
    );
    await tester.pumpAndSettle();
    expect(find.text(state.strings['taskSaveFailed']), findsOneWidget);
  });
  test(
    'open sections only, close order, concurrency and partial retry',
    () async {
      final api = _Api()..failed.add(6);
      final app = setup(api, 10);
      await app.taskViews.refresh();
      expect(api.peak, 4);
      expect(app.taskViews.active.map((w) => w.viewId), [2, 7, 8, 9, 10, 1]);
      expect(app.taskViews.failures, {6});
      api.failed.clear();
      await app.taskViews.refresh(only: 6);
      expect(app.taskViews.active.map((w) => w.viewId), [2, 6, 7, 8, 9, 10, 1]);
      app.dispose();
    },
  );
  test(
    'Tasks Now reorders visible slots only, regardless of topic grouping',
    () async {
      final api = _Api();
      final app = setup(api, 1);
      await app.taskViews.refresh();
      app.presentation.mode = TopicMode.tasksNow;
      final bridge = ViewFrameTaskListBridge(
        state: app,
        source: 1,
        frameTasks: [],
        sectionName: 'Morning',
        sectionFlag: null,
        topicKey: null,
      );
      await bridge.reorder([13, 11]);
      final changes = api.patchBody!['changes'] as List;
      expect(changes.map((m) => m['task_id']), [11, 13]);
      expect(changes.map((m) => m['patch']), [
        {'order_index': 3},
        {'order_index': 1},
      ]);
      expect(app.selectedView, isNull);
      app.dispose();
    },
  );
  for (final rtl in [true, false]) {
    testWidgets('Home drop, source grouping and tasks now rtl=$rtl', (
      tester,
    ) async {
      final app = setup(_Api(), 2);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Directionality(
              textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
              child: Row(
                children: [
                  dragSource(
                    app,
                    TopicMode.taskView,
                    1,
                    'Example',
                    const Text('Drag me'),
                  ),
                  Expanded(child: TopicView(state: app)),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.drag(find.text('Drag me'), Offset(rtl ? -280 : 280, 0));
      await tester.pumpAndSettle();
      expect(app.presentation.mode, TopicMode.taskView);
      expect(tester.getSize(find.byType(ViewListFrame)), const Size(232, 232));
      expect(find.byIcon(Icons.drag_indicator), findsNothing);
      expect(find.byIcon(Icons.open_in_new), findsNothing);
      expect(app.selectedView, isNull);
      expect(
        tester.widget<ViewListFrame>(find.byType(ViewListFrame)).tasks.length,
        2,
      );
      await tester.tap(find.byKey(const ValueKey('close-work-tray')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(nowLabel(app.strings.isRtl)));
      await tester.pumpAndSettle();
      final cards = tester.widgetList<ViewListFrame>(
        find.byType(ViewListFrame),
      );
      expect(cards.map((c) => c.source), [2, 1]);
      expect(cards.map((c) => c.tasks.single.id), [21, 11]);
      expect(app.selectedDetail!.topic, home);
      final field = find
          .descendant(
            of: find.byType(ViewListFrame).first,
            matching: find.byType(EditableText),
          )
          .first;
      await tester.tap(field);
      await tester.pump();
      app.automations = [];
      await app.taskViews.refresh();
      await tester.pumpAndSettle();
      expect(find.byType(ViewListFrame), findsOneWidget);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(find.byType(ViewListFrame), findsNothing);
      await tester.pumpWidget(const SizedBox());
      app.dispose();
    });
  }
}
