# File transport · Flutter

[Parent guide](../AREA.md)

![File request → File service → AppFile and revision](architecture.svg)

Map server file data to editor-facing records. Preserve the revision used for conflict detection.

Start with [file_service.dart](file_service.dart), [app_file.dart](app_file.dart).

## Verification

Load and save a file and compare revisions.
