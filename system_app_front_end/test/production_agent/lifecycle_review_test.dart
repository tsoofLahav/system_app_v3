import 'package:system_app_front_end/features/documents/data/app_file.dart';
import 'package:system_app_front_end/features/topics/data/topic.dart';
import 'package:system_app_front_end/infrastructure/http/api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:system_app_front_end/app/app_state.dart';
import 'package:system_app_front_end/features/change_review/pending_review_ui.dart';
import 'package:system_app_front_end/features/change_review/pending_review_service.dart';
import 'package:system_app_front_end/features/documents/editor/file_preview.dart';
import 'package:system_app_front_end/infrastructure/localization/app_strings.dart';

class ReviewState extends AppState {
  ReviewState(this.pending);
  final PendingReview pending;
  final saves = <List<Map<String, String>>>[];
  bool refreshed = false;
  @override
  AppStrings get strings => AppStrings.en;
  @override
  Future<PendingReview?> pendingReviewForFile(int id) async => pending;
  @override
  Future<PendingReview?> documentLifecycleReview(int id) async => pending;
  @override
  Future<void> finishDocumentLifecycleReview(
    int id,
    List<Map<String, String>> decisions,
  ) async {
    saves.add(decisions);
  }

  @override
  Future<void> refreshAfterLifecycleReview(PendingReview review) async {
    expect(find.byType(FilePreview, skipOffstage: false), findsNothing);
    refreshed = true;
  }
}

class ArchiveApi extends ApiService {
  final ids = [1, 2];
  @override
  Future<dynamic> get(String path) async {
    if (path == '/topics/1/files')
      return [
        for (final id in ids) {'id': id, 'topic_id': 1, 'name': 'Doc $id'},
      ];
    if (path.endsWith('/pending-review')) {
      final id = int.parse(path.split('/')[2]);
      return {
        'pending': {
          'id': id,
          'file_id': id,
          'old_agent_text': 'Document $id',
          'lifecycle': {'kind': 'archived'},
        },
      };
    }
    return [];
  }

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    expect(path, '/document-reviews/${ids.first}/finish');
    expect(body['decisions'], isEmpty);
    ids.removeAt(0);
    return {'ok': true};
  }
}

void main() {
  testWidgets(
    'archive queue refreshes the open topic through its last document',
    (tester) async {
      final api = ArchiveApi();
      final state = AppState(api: api);
      const topic = Topic(id: 1, workspaceId: 1, name: 'Test');
      state.selectedTopic = topic;
      state.selectedDetail = TopicDetail(
        topic: topic,
        files: [
          for (final id in api.ids)
            AppFile(id: id, topicId: 1, name: 'Doc $id'),
        ],
      );
      state.pendingFocusFileId = 1;
      state.presentation.anchor = 1;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () => openPendingReviewForFile(ctx, state, 1),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      for (final id in [1, 2]) {
        expect(find.text('Document $id'), findsOneWidget);
        await tester.tap(find.text(state.strings['reviewConfirmArchive']));
        await tester.pumpAndSettle();
        expect(state.selectedDetail!.files.length, 2 - id);
      }
      expect(state.pendingFocusFileId, isNull);
      expect(state.presentation.anchor, isNull);
      expect(state.reviewInteractionActive, isFalse);
      expect(api.ids, isEmpty);
      state.dispose();
      await tester.pump(const Duration(seconds: 1));
    },
  );

  for (final archive in [true, false]) {
    testWidgets(
      archive
          ? 'archive from open file closes before refresh'
          : 'draft accepts remaining lines without overriding rejection',
      (tester) async {
        final state = ReviewState(
          PendingReview(
            id: 2,
            fileId: archive ? 1 : 0,
            lifecycle: {
              'kind': archive ? 'archived' : 'added',
              'name': 'Example',
            },
            oldAgentText: archive ? 'Existing text' : '',
            newAgentText: archive ? '' : 'First\nSecond',
            hunks: [
              if (!archive)
                for (int i = 0; i < 2; i++)
                  PendingReviewHunk(
                    id: 'add-0-$i',
                    op: 'add',
                    oldLines: const [],
                    newLines: [i == 0 ? 'First' : 'Second'],
                    oldStart: 1,
                    oldEnd: 0,
                    newStart: i + 1,
                    newEnd: i + 1,
                  ),
            ],
          ),
        );
        addTearDown(state.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => TextButton(
                  onPressed: () => archive
                      ? openPendingReviewForFile(ctx, state, 1)
                      : openDocumentLifecycleReview(ctx, state, 2),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(find.byType(FilePreview), findsOneWidget);
        if (archive) {
          expect(find.text('Existing text'), findsOneWidget);
          await tester.tap(find.text('Confirm deletion'));
        } else {
          expect(find.text('Accept all'), findsOneWidget);
          await tester.tap(find.byTooltip('Reject'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Accept remaining'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Finish'));
        }
        await tester.pumpAndSettle();
        expect(state.refreshed, isTrue);
        expect(
          state.saves.single.map((d) => d['choice']),
          archive ? [] : ['reject', 'accept'],
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
