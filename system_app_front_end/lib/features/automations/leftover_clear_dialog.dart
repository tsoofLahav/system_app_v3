import 'package:flutter/material.dart';

import '../../app/app_state.dart';
import '../../infrastructure/ui/adaptive_dialog.dart';
import '../../infrastructure/ui/app_typography.dart';
import 'automation.dart';

/// Blocking leftover confirm after a section window ends with unfinished tasks.
Future<void> showLeftoverClearDialogs(BuildContext context, AppState state) async {
  final pending = [...state.pendingClearWindows];
  for (final window in pending) {
    if (!context.mounted) return;
    await showLeftoverClearDialog(context: context, state: state, window: window);
  }
}

Future<void> showLeftoverClearDialog({
  required BuildContext context,
  required AppState state,
  required Automation window,
}) async {
  final payload = window.pendingClear;
  if (payload == null) return;
  final s = state.strings;
  final leftovers = payload['leftovers'];
  final titles = <String>[
    if (leftovers is List)
      for (final item in leftovers)
        if (item is Map && item['title'] != null) '${item['title']}',
  ];
  final viewName = '${payload['view_name'] ?? ''}';
  final sectionName = '${payload['section_name'] ?? ''}';

  final choice = await showAppDialog<String>(
    context: context,
    useBottomSheet: false,
    isDismissible: false,
    builder: (ctx) => PopScope(
      canPop: false,
      child: AppAdaptiveDialogShell(
        title: Text(s['leftoverClearTitle']),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              s.leftoverClearMessage(viewName, sectionName),
              style: AppTypography.metaStyle,
            ),
            if (titles.isNotEmpty) ...[
              const SizedBox(height: 12),
              for (final title in titles)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text('• $title', style: AppTypography.taskRowStyle),
                ),
            ],
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx, 'dismiss'),
              child: Text(s['leftoverClearDismiss']),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'continue'),
              child: Text(s['leftoverClearContinue']),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx, 'report'),
              child: Text(s['leftoverClearReport']),
            ),
          ],
        ),
      ),
    ),
  );
  if (!['report', 'dismiss', 'continue'].contains(choice)) return;
  try {
    await state.resolveLeftoverClear(disposition: choice!, windowId: window.id);
  } catch (_) {
    // pending_clear stays; the next poll shows the modal again.
  }
}
