# Task views · Flutter

[Parent guide](../AREA.md)

![View sections → View frame bridge → Shared task surface](architecture.svg)

Compose section layouts and placement dialogs around shared task records. Use the view bridge for list interaction.

Start with [task_view_pane.dart](task_view_pane.dart), [view_frame_task_list_bridge.dart](view_frame_task_list_bridge.dart), [place_task_dialog.dart](place_task_dialog.dart).

## Verification

Place a task in a section and check its original identity.

ViewChromeMenu opens [scheduled tasks](scheduled_tasks_dialog.dart) from desktop and phone. Filter current memberships by pending status and sort by activation date. No additional fetch is required.
