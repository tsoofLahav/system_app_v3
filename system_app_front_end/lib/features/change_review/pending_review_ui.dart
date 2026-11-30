import 'package:flutter/material.dart';

import '../../app/app_state.dart';
import '../topics/topic/topic_appearance.dart';
import 'lookalike_review_dialog.dart';
import 'pending_review_service.dart';

/// Open the lookalike pending dialog for [fileId], guarded against double-open.
///
/// After the dialog closes (Finish or Discard), opens the next on-screen file
/// that still has a pending review (multi-file runs).
Future<bool> openPendingReviewForFile(
  BuildContext context,
  AppState state,
  int fileId, {
  List<int>? preferOrder,
  bool automationQueue = false,
  String? fileName,
  String? topicName,
  Color? topicAccent,
}) async {
  if (state.complimentaryReviewQueueOpen && !automationQueue) return false;
  if (!state.tryBeginPendingReviewDialog(fileId)) return false;
  var showed = false;
  try {
    final PendingReview? pending = await state.pendingReviewForFile(fileId);
    if (!context.mounted || pending == null) return false;
    showed = true;
    final detail = state.selectedDetail;
    final file = detail?.files.where((f) => f.id == fileId).firstOrNull;
    if (pending.operation != null) {
      return await openDocumentLifecycleReview(
        context, state, pending.id, topicName: topicName, topicAccent: topicAccent,
      );
    }
    await LookalikeReviewDialog.show(
      context,
      pending: pending,
      strings: state.strings,
      fileName: fileName ?? file?.name,
      topicName: topicName,
      topicAccent:
          topicAccent ??
          (detail == null ? null : TopicAppearance.accentFor(detail.topic)),
      onFinish: (decisions) => state.finishPendingReview(fileId, decisions),
      onDiscard: () => state.discardPendingReview(fileId),
    );
  } catch (_) {
    if (automationQueue) rethrow;
    return false;
  } finally {
    state.endPendingReviewDialog(fileId);
  }

  if (showed && context.mounted && !automationQueue) {
    await _openNextOnScreenPending(
      context,
      state,
      preferOrder: preferOrder,
      skipFileId: fileId,
    );
  }
  return showed;
}

Future<bool> openDocumentLifecycleReview(
  BuildContext context,
  AppState state,
  int reviewId, {
  String? topicName,
  Color? topicAccent,
}) async {
  // Review IDs and file IDs can overlap. Use a distinct guard for drafts.
  final guard = -reviewId;
  if (!state.tryBeginPendingReviewDialog(guard)) return false;
  try {
    final pending = await state.documentLifecycleReview(reviewId);
    if (!context.mounted || pending == null) return false;
    await LookalikeReviewDialog.show(
      context,
      pending: pending,
      strings: state.strings,
      fileName: pending.lifecycle['name'] as String?,
      topicName: topicName,
      topicAccent: topicAccent,
      onFinish: (decisions) => state.finishDocumentLifecycleReview(reviewId, decisions),
      onDiscard: () => state.discardDocumentLifecycleReview(reviewId),
    );
    return true;
  } finally {
    state.endPendingReviewDialog(guard);
  }
}

Future<bool> openReviewQueueEntry(
  BuildContext context,
  AppState state,
  Map entry, {
  required String topicName,
  required Color? topicAccent,
}) {
  final reviewId = entry['review_id'];
  if (reviewId is int) {
    return openDocumentLifecycleReview(
      context, state, reviewId, topicName: topicName, topicAccent: topicAccent,
    );
  }
  return openPendingReviewForFile(
    context, state, entry['id'] as int, automationQueue: true,
    fileName: '${entry['name'] ?? ''}', topicName: topicName, topicAccent: topicAccent,
  );
}

/// Start the on-screen pending queue (agent result or multi-pane).
///
/// Opens the first pending file; [openPendingReviewForFile] chains the rest.
Future<void> openPendingReviewsQueue(
  BuildContext context,
  AppState state, {
  List<int>? preferOrder,
}) async {
  await _openNextOnScreenPending(context, state, preferOrder: preferOrder);
}

Future<void> _openNextOnScreenPending(
  BuildContext context,
  AppState state, {
  List<int>? preferOrder,
  int? skipFileId,
}) async {
  for (final id in _orderedOnScreenFileIds(state, preferOrder)) {
    if (id == skipFileId) continue;
    if (!context.mounted) return;
    if (!state.isFileOnScreen(id)) continue;
    try {
      final pending = await state.pendingReviewForFile(id);
      if (pending == null) continue;
    } catch (_) {
      continue;
    }
    if (!context.mounted) return;
    await openPendingReviewForFile(
      context,
      state,
      id,
      preferOrder: preferOrder,
    );
    return;
  }
}

List<int> _orderedOnScreenFileIds(AppState state, List<int>? preferOrder) {
  final ordered = <int>[];
  final seen = <int>{};
  void add(int id) {
    if (seen.add(id)) ordered.add(id);
  }

  for (final id in preferOrder ?? const <int>[]) {
    add(id);
  }
  for (final f in state.selectedDetail?.files ?? const []) {
    add(f.id);
  }
  return ordered;
}

/// File ids from a review/pending agent result that have proposals.
List<int> pendingFileIdsFromAgentResult(Map<dynamic, dynamic> result) {
  final ids = <int>{};
  final changes = result['proposed_changes'];
  if (changes is List) {
    for (final c in changes) {
      if (c is! Map) continue;
      if (c['review'] == null) continue;
      final id = c['file_id'];
      if (id is int) ids.add(id);
      if (id is num) ids.add(id.toInt());
    }
  }
  return ids.toList();
}
