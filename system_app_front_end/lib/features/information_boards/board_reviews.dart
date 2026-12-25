import 'package:flutter/material.dart';
import '../../app/app_state.dart';
import '../../infrastructure/ui/adaptive_dialog.dart';
import 'board_store.dart';

String _describe(BoardData row, AppState state) {
  final s = state.strings;
  if (row.containsKey('deleted_window_id') ||
      row.containsKey('deleted_board_id'))
    return s['delete'];
  if (row.containsKey('ids')) return (row['ids'] as List).join(' → ');
  final children = row['windows'] ?? row['boards'] ?? [];
  final names = {
    for (final t in state.activeTopics) t.id: state.topicDisplayName(t),
  };
  final links = linkedTopicIds(row);
  return [
    if (row['id'] != null) '#${row['id']}',
    if (row['name'] != null) row['name'],
    if (row['title'] != null) row['title'],
    if (links.isNotEmpty)
      links.map((id) => names[id] ?? '#$id').join(', ')
    else if (row['custom_color'] != null)
      row['custom_color'],
    if (row['body'] != null) row['body'],
    for (final item in children) _describe(item, state),
  ].join('\n');
}

Future<void> showBoardReviews(
  BuildContext context,
  AppState state, {
  Set<int>? ids,
}) async {
  final store = state.boards, s = state.strings;
  final messenger = ScaffoldMessenger.of(context);
  for (final review in [...store.reviews]) {
    if (ids != null && !ids.contains(review["id"])) continue;
    if (!context.mounted) return;
    final decision = await showAppDialog<String>(
      context: context,
      builder: (ctx) => AppAdaptiveDialogShell(
        title: Text(s['boardReviews']),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in {
              'previous': s['boardBefore'],
              'proposed': s['boardAfter'],
            }.entries) ...[
              Text(entry.value, style: Theme.of(ctx).textTheme.titleMedium),
              SelectableText(_describe(review[entry.key], state)),
              const SizedBox(height: 12),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(s['cancel']),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'reject'),
            child: Text(s['boardReject']),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'accept'),
            child: Text(s['boardAccept']),
          ),
        ],
      ),
    );
    if (decision == null) return;
    try {
      await store.change('/information-board-reviews/${review['id']}', {
        'decision': decision,
      });
      if (state.selectedBoardId != null &&
          store.board(state.selectedBoardId) == null)
        await state.goHome();
    } catch (e) {
      if (messenger.mounted)
        messenger.showSnackBar(SnackBar(content: Text(e.toString())));
      return;
    }
  }
}
