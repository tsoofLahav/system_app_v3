# Agent execution · Flask

[Parent guide](../AREA.md)

![Run context → Prompt and tool catalog → Provider and tool results](architecture.svg)

The runner coordinates provider rounds. MCP also uses the catalog. Image attachments use upload_image with an existing file.

Start with [runner.py](runner.py), [tool_catalog.py](tool_catalog.py), [prompt.py](prompt.py).

## Verification

Check the catalog rejects image creation through create_object.
