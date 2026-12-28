# Task list editing · Flutter

[Parent guide](../AREA.md)

![Row edit → List bridge and queue → Saved task](architecture.svg)

Share list controls between contexts. Let the bridge supply context and the save queue coordinate pending writes.

Start with [task_list_surface.dart](task_list_surface.dart), [file_task_list_bridge.dart](file_task_list_bridge.dart), [task_save_queue.dart](task_save_queue.dart).

## Verification

Edit a row twice quickly and verify the last value after reload.
