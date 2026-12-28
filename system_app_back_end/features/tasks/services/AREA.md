# Task operations · Flask

[Parent guide](../AREA.md)

![Task mutation → Creation and ordering → Shared task state](architecture.svg)

Use the creation helpers for new records and list ordering for placement. Skipped-task handling lives separately in skipped_tasks.py.

Start with [task_creation.py](task_creation.py), [task_ops.py](task_ops.py), [task_list_order.py](task_list_order.py).

## Verification

Reorder a list and verify task identities survive.
