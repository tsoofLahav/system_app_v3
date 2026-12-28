# Task and view data · Flutter

[Parent guide](../AREA.md)

![Flask responses → Task and view services → Membership and layout](architecture.svg)

Map task records and view sections separately. Membership relates existing tasks to their display contexts.

Start with [task_service.dart](task_service.dart), [view_service.dart](view_service.dart), [task_view_membership.dart](task_view_membership.dart).

## Verification

Reload a view and compare task IDs with the source list.
