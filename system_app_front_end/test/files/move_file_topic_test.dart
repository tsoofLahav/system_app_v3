import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:system_app_front_end/features/documents/data/app_file.dart';
import 'package:system_app_front_end/features/topics/data/topic.dart';
import 'package:system_app_front_end/features/topics/move_file_topic_dialog.dart';
import 'package:system_app_front_end/app/app_state.dart';
import 'package:system_app_front_end/infrastructure/http/api_service.dart';

class MoveApi extends ApiService {
  Map<String, dynamic>? patchBody;
  @override
  Future<dynamic> get(String path) async => [
    {'id': 9, 'topic_id': 2, 'name': 'Last', 'order_index': 12},
    {'id': 8, 'topic_id': 2, 'name': 'First', 'order_index': 3},
  ];
  @override
  Future<dynamic> patch(String path, Map<String, dynamic> body) async {
    patchBody = body;
    return {'id': 7, 'name': 'Moving', 'document_json': 'kept', ...body};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const source = Topic(id: 1, workspaceId: 1, name: 'Source');
  const target = Topic(id: 2, workspaceId: 1, name: 'Projects');
  test(
    'move appends after the destination files and preserves identity',
    () async {
      final api = MoveApi();
      final state = AppState(api: api);
      const file = AppFile(
        id: 7,
        topicId: 1,
        name: 'Moving',
        documentJson: 'kept',
      );
      state.selectedDetail = const TopicDetail(topic: source, files: [file]);
      await state.moveFileToTopic(file, target);
      expect(api.patchBody, {'topic_id': 2, 'order_index': 13});
      expect(state.filesById[7]!.documentJson, 'kept');
      expect(state.selectedDetail!.topic.id, 1);
      expect(state.selectedDetail!.files, isEmpty);
      state.dispose();
    },
  );
  testWidgets('search filters Hebrew and English names and can be cleared', (
    tester,
  ) async {
    final state = AppState();
    state.allTopics = [
      source,
      target,
      const Topic(id: 3, workspaceId: 1, name: 'עבודה'),
      const Topic(id: 4, workspaceId: 1, name: 'Hidden', isTemplate: true),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MoveFileTopicDialog(state: state, currentTopicId: 1),
        ),
      ),
    );
    expect(find.text('Source'), findsNothing);
    expect(find.text('Hidden'), findsNothing);
    await tester.enterText(find.byType(TextField), ' PROJ ');
    await tester.pump();
    expect(find.text('Projects'), findsOneWidget);
    expect(find.text('עבודה'), findsNothing);
    await tester.enterText(find.byType(TextField), 'עבו');
    await tester.pump();
    expect(find.text('Projects'), findsNothing);
    expect(find.text('עבודה'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'missing');
    await tester.pump();
    expect(
      find.text(state.strings['noTopicMatches']),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField), '');
    await tester.pump();
    expect(find.text('Projects'), findsOneWidget);
    expect(find.text('עבודה'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });
}
