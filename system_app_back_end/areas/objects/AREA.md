# Cross-area cascade coordination

The [Tasks feature](../../features/tasks/AREA.md) owns task, list and view routes and services. [Embedded items](../../features/embedded_items/AREA.md) owns embedded content. This area retains [cascade coordination](services/delete_cascade.py) used by task, file, topic, view, automation, tag and workspace deletion.

![Cascade coordination](architecture.svg)

See the [service guide](services/AREA.md) for transaction ownership and verification.
