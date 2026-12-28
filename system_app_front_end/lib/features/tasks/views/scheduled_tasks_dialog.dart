import 'package:flutter/material.dart';

import '../../../app/app_state.dart';
import '../../../infrastructure/ui/adaptive_dialog.dart';
import '../data/task.dart';

typedef ScheduledRow = ({Task task, String window});

List<ScheduledRow> scheduledRows(AppState state) {
  final rows = <ScheduledRow>[];
  for (final member in state.viewMemberships) {
    if (member.viewId != state.selectedView?.id) continue;
    final task = state.taskForMembership(member);
    if (task == null || !task.isPending || task.archivedAt != null) continue;
    rows.add((task: task, window: member.sectionName ?? '—'));
  }
  return rows..sort((a, b) {
    final order = (a.task.dueDate ?? '9999').compareTo(
      b.task.dueDate ?? '9999',
    );
    return order != 0 ? order : a.task.title.compareTo(b.task.title);
  });
}

Future<void> showScheduledTasks(BuildContext context, AppState state) async {
  await showAppDialog<void>(
    context: context,
    builder: (ctx) => ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final s = state.strings;
        final rows = scheduledRows(state);
        Widget row(
          String title,
          String date,
          String window, {
          bool header = false,
        }) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: DefaultTextStyle.merge(
            style: TextStyle(
              fontWeight: header ? FontWeight.bold : FontWeight.normal,
            ),
            child: Row(
              children: [
                Expanded(flex: 3, child: Text(title)),
                const SizedBox(width: 8),
                SizedBox(width: 100, child: Text(date)),
                const SizedBox(width: 8),
                Expanded(flex: 2, child: Text(window)),
              ],
            ),
          ),
        );
        String day(Task task) {
          final d = DateTime.tryParse(task.dueDate ?? '');
          return d == null ? '—' : '${d.day}/${d.month}/${d.year}';
        }

        return AppAdaptiveDialogShell(
          title: Text(s['scheduledTasks']),
          width: 520,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(s['close']),
            ),
          ],
          child: rows.isEmpty
              ? Text(s['noScheduledTasks'])
              : ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(ctx).height * .5,
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: rows.length + 1,
                    separatorBuilder: (_, i) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      if (i == 0)
                        return row(
                          s['scheduledTitle'],
                          s['taskPendingDate'],
                          s['scheduledWindow'],
                          header: true,
                        );
                      final entry = rows[i - 1];
                      return row(
                        entry.task.title,
                        day(entry.task),
                        entry.window,
                      );
                    },
                  ),
                ),
        );
      },
    ),
  );
}
