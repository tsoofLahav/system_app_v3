# HTTP (Flutter)

Owns API base URL, JSON requests, workspace headers and transport errors. Feature services own paths, payloads and response interpretation.

![HTTP (Flutter) architecture](architecture.svg)

## Versioned writes

[VersionedWriteQueue](versioned_write_queue.dart) coordinates snapshot writes for one resource. It keeps one request in flight, supersedes unsent snapshots and reuses the exact operation ID and payload after an uncertain response. A feature can rebase a definitively rejected write on the server's current revision. Explicit commands that must each execute need a FIFO adapter.

The first adapter is [Home visits](../../features/home_workspace/AREA.md). The queue retains drafts in memory for the current app session.
