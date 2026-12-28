# Document operations · Flask

[Parent guide](../AREA.md)

![File edits → Marker and file operations → Snapshots and revisions](architecture.svg)

Keep agent-facing text separate from stored marker text. Preserve embedded references when producing snapshots.

Start with [file_ops.py](file_ops.py), [document_marker_text.py](document_marker_text.py), [file_versions.py](file_versions.py).

## Verification

Round-trip an edited document containing an embed and inspect its version.

[Agent text conversion](document_agent_text.py) exposes mixed SE runs as span data-se and restores their attributes on rewrite. See test_se_style_round_trip.
