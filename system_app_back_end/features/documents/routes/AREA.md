# Document endpoints · Flask

[Parent guide](../AREA.md)

![File or version request → Route handlers → Document services](architecture.svg)

Keep file lifecycle and version endpoints distinct. A stale document revision must reach the client as a conflict.

Start with [files.py](files.py), [file_versions.py](file_versions.py).

## Verification

Send a stale save and check for HTTP 409.
