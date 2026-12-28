import 'package:system_app_front_end/features/automations/automation.dart';
import 'package:system_app_front_end/features/tasks/data/task.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:system_app_front_end/app/app_state.dart';
import 'package:system_app_front_end/features/tasks/data/app_view.dart';
import 'package:system_app_front_end/features/tasks/views/view_chrome_menu.dart';
import 'package:system_app_front_end/infrastructure/ui/app_icons.dart';

void main() {
  test('skip requires an active task in an enabled unexpired section', () {
    final now = DateTime.utc(2030, 1, 1);
    final state = AppState(clock: () => now);
    addTearDown(state.dispose);
    state.selectedView = const AppView(
      id: 1,
      workspaceId: 1,
      name: 'Daily',
      layoutConfig: {
        'sections': [
          {'key': 'am', 'name': 'Morning'},
        ],
      },
    );
    state.viewMemberships = const [
      ViewMembership(id: 1, viewId: 1, taskId: 1, sectionName: 'Morning'),
    ];
    const task = Task(id: 1, title: 'Work', status: 'active');
    for (final enabled in [true, false]) {
      for (final minutes in [-1, 0, 1]) {
        state.automations = [
          Automation(
            id: 1,
            workspaceId: 1,
            name: 'Morning',
            kind: 'section_window',
            viewId: 1,
            sectionKey: 'am',
            enabled: enabled,
            windowOpen: true,
            windowClosesAt: now.add(Duration(minutes: minutes)),
          ),
        ];
        expect(state.activeWindowForTask(task) != null, enabled && minutes > 0);
        expect(
          state.activeWindowForTask(task.copyWith(status: 'inactive')),
          isNull,
        );
      }
    }
  });
  testWidgets('view calendar lists only its pending tasks in date order', (
    tester,
  ) async {
    final state = AppState();
    addTearDown(state.dispose);
    state.selectedView = const AppView(id: 1, workspaceId: 1, name: 'Daily');
    state.viewMemberships = [
      for (final id in [1, 2, 3, 4])
        ViewMembership(
          id: id,
          taskId: id,
          viewId: id == 4 ? 2 : 1,
          sectionName: 'Window $id',
          task: {
            'id': id,
            'title': 'Task $id',
            'status': id == 3 ? 'active' : 'pending',
            'due_date': '2030-02-0${5 - id}T00:00:00',
          },
        ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ViewChromeMenu(
            state: state,
            displayMode: ViewDisplayMode.byTopic,
            frameReorderMode: false,
            onAddSection: () {},
            onStartFrameReorder: () {},
            onToggleDisplayMode: () {},
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(AppIcons.scheduledTasks));
    await tester.pumpAndSettle();
    expect(find.text('Window 1'), findsOneWidget);
    expect(find.text('3/2/2030'), findsOneWidget);
    expect(find.text('Task 3'), findsNothing);
    expect(find.text('Task 4'), findsNothing);
    expect(
      tester.getTopLeft(find.text('Task 2')).dy,
      lessThan(tester.getTopLeft(find.text('Task 1')).dy),
    );
  });
}
