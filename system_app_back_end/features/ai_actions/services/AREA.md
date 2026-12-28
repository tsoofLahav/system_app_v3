# Agent execution · Flask

[Parent guide](../AREA.md)

![Run context → Prompt and tool catalog → Provider and tool results](architecture.svg)

The runner coordinates provider rounds. MCP also uses the catalog. Image attachments use upload_image with an existing file.

Start with [runner.py](runner.py), [tool_catalog.py](tool_catalog.py), [prompt.py](prompt.py).

## Verification

Check the catalog rejects image creation through create_object.

## Show a document on Home

[workspace_tools.py](workspace_tools.py) validates live workspace ownership and excludes templates and unapproved drafts. Direct calls use the locked Home service. Review calls snapshot identity and membership for System approval. Run tests/production_agent/test_workspace_tools.py.

## Agent chat

Consult mode filters schemas in every provider round, rejects unlisted calls at dispatch and rolls back the tool savepoint. Explicit execution reuses the existing review and direct apply paths. Test with pytest tests/production_agent/test_agent_chat.py.

Consultation excludes reference and get_agent_instructions from both schema exposure and dispatch. Execution reads the synced prompt and operational suffix. External clients receive technical rules only.
