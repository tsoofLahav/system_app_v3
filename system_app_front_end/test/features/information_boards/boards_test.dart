import 'package:flutter/material.dart';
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

void main() {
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
