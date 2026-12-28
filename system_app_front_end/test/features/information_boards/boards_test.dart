import 'package:system_app_front_end/app/arrange/topic_tray.dart';
import 'package:system_app_front_end/app/layout/topic_presentation.dart';
import 'package:system_app_front_end/features/topics/topic/topic_view.dart';
import 'package:system_app_front_end/app/shell/phone_top_bar.dart';
import 'package:system_app_front_end/infrastructure/ui/top_tray.dart';
import 'package:system_app_front_end/features/topics/data/topic.dart';
import 'package:system_app_front_end/app/widgets/topic_emoji.dart';
import 'package:flutter/material.dart';
import 'package:system_app_front_end/infrastructure/ui/app_icons.dart';
import 'package:system_app_front_end/infrastructure/ui/windows/window_bar.dart';
import 'package:system_app_front_end/app/widgets/app_context_menu.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:system_app_front_end/app/app_state.dart';
import 'package:system_app_front_end/features/information_boards/board_page.dart';
import 'package:system_app_front_end/features/information_boards/board_store.dart';
import 'package:system_app_front_end/features/tasks/views/view_list_frame.dart';
import 'package:system_app_front_end/features/tasks/data/task.dart';
import 'package:system_app_front_end/infrastructure/http/api_service.dart';
import 'package:system_app_front_end/infrastructure/ui/windows/window_frame.dart';

class _Api extends ApiService {
  final row = <String, dynamic>{
    'id': 2,
    'board_id': 1,
    'title': 'Notes',
    'body': 'first',
    'content_revision': 1,
    'metadata': <String, dynamic>{},
  };
  bool conflict = false;
  @override
  Future<dynamic> get(String path) async {
    if (path.endsWith('reviews')) return <BoardData>[];
    if (path.endsWith('boards'))
      return <BoardData>[
        {'id': 1, 'name': 'Personal'},
      ];
    return <BoardData>[
      {...row},
    ];
  }

  @override
  Future<dynamic> patch(String path, BoardData data) async {
    if (conflict) throw ApiException('conflict', statusCode: 409);
    expect(data['base_revision'], row['content_revision']);
    row.addAll(data);
    row['content_revision']++;
    return {...row};
  }
}

class _SortApi extends _Api {
  List<int> ids = [2, 3];

  @override
  Future<dynamic> get(String path) async {
    if (!path.endsWith('/windows')) return super.get(path);
    return [
      for (final id in ids) {...row, 'id': id, 'title': 'Win $id'},
    ];
  }

  @override
  Future<dynamic> put(String path, BoardData body) async {
    expect(path, '/information-boards/1/windows/order');
    ids = List<int>.from(body['ids']);
    return {};
  }
}

class _Navigation extends AppState {
  _Navigation(_Api api) : super(api: api);
  int? destination;
  @override
  Future<void> selectTopic(Topic topic, {bool preservePainted = false}) async {
    destination = topic.id;
  }
}

void main() {
  for (final direction in TextDirection.values) {
    testWidgets('drag from middle of board card persists order $direction', (
      tester,
    ) async {
      final api = _SortApi();
      final state = AppState(api: api);
      await state.boards.refresh();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Directionality(
              textDirection: direction,
              child: BoardPage(state: state, id: 1),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(state.strings['boardSort']));
      await tester.pumpAndSettle();
      final cards = find.byType(WindowFrame);
      final from = tester.getCenter(cards.first);
      final to = tester.getCenter(cards.last);
      final gesture = await tester.startGesture(from);
      await gesture.moveTo(Offset.lerp(from, to, .3)!);
      await tester.pump();
      await gesture.moveTo(to);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(api.ids, [3, 2]);
      expect(state.boards.rows('/information-boards/1/windows').first['id'], 3);
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    });
  }

  testWidgets('Home board saves edits on close without navigating', (
    tester,
  ) async {
    final api = _Api();
    final app = AppState(api: api);
    const home = Topic(id: 1, workspaceId: 1, name: 'Home');
    app.selectedDetail = const TopicDetail(topic: home, files: []);
    app.selectedTopic = home;
    await app.boards.refresh();
    await tester.binding.setSurfaceSize(const Size(350, 620));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              const SizedBox.expand(),
              TopicTray(state: app, topicId: 1, phone: true),
            ],
          ),
        ),
      ),
    );
    await app.openInTray(TopicMode.board, 1);
    await tester.pumpAndSettle();
    expect(find.text('Personal'), findsOneWidget);
    expect(tester.getSize(find.byType(WindowFrame)), const Size(232, 232));
    expect(find.byType(BoardBar), findsNothing);
    expect(find.byIcon(Icons.open_in_new), findsNothing);
    await tester.enterText(find.byType(EditableText).last, 'עודכן בבית');
    await tester.tap(find.byKey(const ValueKey('close-work-tray')));
    await tester.pumpAndSettle();
    expect(api.row['body'], 'עודכן בבית');
    expect(app.selectedBoardId, isNull);
    expect(app.presentation.hasTray, isFalse);
    await tester.pumpWidget(const SizedBox());
    app.dispose();
  });

  for (final phone in [false, true]) {
    testWidgets(
      'header toggles tray without moving topic, horizontal links phone=$phone',
      (tester) async {
        final api = _Api();
        api.row['topic_ids'] = [for (int i = 1; i <= 10; i++) i];
        final state = AppState(api: api)
          ..allTopics = [
            for (int i = 1; i <= 10; i++)
              Topic(id: i, workspaceId: 1, name: 'Topic number $i'),
          ];
        final topic = state.allTopics.first;
        state.selectedTopic = topic;
        state.selectedDetail = TopicDetail(topic: topic, files: const []);
        if (phone) {
          await tester.binding.setSurfaceSize(const Size(350, 620));
          addTearDown(() => tester.binding.setSurfaceSize(null));
        }
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: phone
                  ? Stack(
                      children: [
                        const SizedBox.expand(),
                        PhoneTopBar(
                          state: state,
                          title: topic.name,
                          onOpenMenu: () {},
                          showAddFile: true,
                          showBringFile: false,
                          onAddFile: () {},
                          onBringFile: () {},
                        ),
                        TopicTray(state: state, topicId: topic.id, phone: true),
                      ],
                    )
                  : TopicView(state: state),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final button = find.byTooltip(state.strings['boardWindows']);
        final add = find.byTooltip(state.strings['addFile']);
        expect(tester.getSize(button), tester.getSize(add));
        final position = tester.getCenter(add);
        expect(find.byType(WindowFrame), findsNothing);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(tester.getCenter(add), position);
        expect(find.byType(TopTray), findsOneWidget);
        expect(find.byType(WindowFrame), findsOneWidget);
        final footer = find.descendant(
          of: find.byType(WindowFrame),
          matching: find.byType(HorizontalStrip),
        );
        final scroll = tester.state<ScrollableState>(
          find.descendant(of: footer, matching: find.byType(Scrollable)),
        );
        expect(scroll.position.maxScrollExtent, greaterThan(0));
        expect(axisDirectionToAxis(scroll.axisDirection), Axis.horizontal);
        await tester.drag(
          footer,
          Offset(scroll.axisDirection == AxisDirection.right ? -140 : 140, 0),
        );
        await tester.pumpAndSettle();
        expect(scroll.position.pixels, greaterThan(0));
        await tester.tap(find.byKey(const ValueKey('close-work-tray')));
        await tester.pumpAndSettle();
        expect(find.byType(WindowFrame), findsNothing);
        await tester.pumpWidget(const SizedBox());
        state.dispose();
      },
    );
  }

  testWidgets('window links persist across filters and navigate individually', (
    tester,
  ) async {
    final api = _Api();
    final state = _Navigation(api)
      ..allTopics = const [
        Topic(id: 11, workspaceId: 1, name: 'Alpha', icon: '🍎'),
        Topic(id: 12, workspaceId: 1, name: 'Beta', icon: '🌿'),
      ];
    await state.boards.refresh();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: BoardPage(state: state, id: 1)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(AppIcons.more));
    await tester.pumpAndSettle();
    await tester.tap(find.text(state.strings['windowTopic']));
    await tester.pumpAndSettle();
    expect(find.byType(TopicEmoji), findsNWidgets(2));
    await tester.tap(find.text('Beta'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'ALP');
    await tester.pumpAndSettle();
    expect(find.text('Beta'), findsNothing);
    await tester.tap(find.text('Alpha'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(state.strings['save']));
    await tester.pumpAndSettle();
    expect(api.row['topic_ids'], [12, 11]);
    expect(tester.getSize(find.byType(WindowFrame)), const Size(260, 260));
    await tester.tap(find.text('Alpha'));
    await tester.pumpAndSettle();
    expect(state.destination, 11);
    await tester.tap(find.text('Beta'));
    await tester.pumpAndSettle();
    expect(state.destination, 12);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  for (final direction in TextDirection.values) {
    testWidgets(
      'board aligns at start, with floating controls and context menu $direction',
      (tester) async {
        final state = AppState(api: _Api());
        await state.boards.refresh();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Directionality(
                textDirection: direction,
                child: BoardPage(state: state, id: 1),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final rect = tester.getRect(find.byType(WindowFrame));
        expect(
          direction == TextDirection.rtl ? 800 - rect.right : rect.left,
          12,
        );
        expect(rect.top, lessThan(100));
        expect(tester.getCenter(find.byType(WindowBar)).dy, greaterThan(400));
        expect(
          find.descendant(
            of: find.byType(WindowBar),
            matching: find.byTooltip(state.strings['windowNew']),
          ),
          findsOneWidget,
        );
        await tester.tap(find.byTooltip(state.strings['boardSort']));
        await tester.pumpAndSettle();
        expect(state.boards.arranging.value, 1);
        await tester.tapAt(const Offset(400, 350));
        await tester.pumpAndSettle();
        expect(state.boards.arranging.value, isNull);
        await tester.tap(find.byIcon(AppIcons.more));
        await tester.pumpAndSettle();
        expect(find.text(state.strings['windowColor']), findsOneWidget);
        expect(find.text(state.strings['delete']), findsOneWidget);
        AppContextMenu.dismissActive();
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
        state.dispose();
      },
    );
  }

  testWidgets('task frames keep their size and header while scrolling', (
    tester,
  ) async {
    final state = AppState(api: _Api());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WindowGrid(
            children: [
              for (final n in [0, 30])
                ViewListFrame(
                  state: state,
                  title: 'Section $n',
                  tasks: [
                    for (var i = 0; i < n; i++)
                      Task(id: i + 1, title: 'Task $i', status: 'active'),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    final frames = find.byType(WindowFrame);
    expect(tester.getSize(frames.first), const Size(260, 260));
    expect(tester.getSize(frames.last), const Size(260, 260));
    final pos = tester.getTopLeft(find.text('Section 30'));
    await tester.dragFrom(tester.getCenter(frames.last), const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Section 30')), pos);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });
  testWidgets('mobile RTL board edits persist through a refresh', (
    tester,
  ) async {
    final api = _Api(), state = AppState(api: api);
    await state.boards.refresh();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Directionality(
            textDirection: TextDirection.rtl,
            child: SizedBox(width: 320, child: BoardPage(state: state, id: 1)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(WindowFrame)), const Size(260, 260));
    await tester.enterText(find.byType(EditableText).last, 'טקסט חדש');
    await tester.pump(const Duration(milliseconds: 500));
    expect(api.row['body'], 'טקסט חדש');
    await state.boards.refresh();
    await tester.pumpAndSettle();
    expect(find.text('טקסט חדש'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });
  test('stale edits block navigation and keep the draft', () async {
    final api = _Api(), store = BoardStore(api);
    const path = '/information-boards/1/windows';
    await store.load(path);
    api.conflict = true;
    store.edit(2, {'body': 'mine'});
    await expectLater(store.flush(), throwsA(isA<ApiException>()));
    await store.load(path);
    expect(store.rows(path).first['body'], 'mine');
    store.dispose();
  });
}
