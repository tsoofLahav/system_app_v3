# System guide · Flask

![Architecture](architecture.svg)

Seven virtual documents are derived at read time from workspace-owned records. Compare live names with [unique_by_name](../catalog/file_names.py) without loading bodies. Each exact name must occur once on each side. Ignore slot metadata. Reading never relinks files. Keys use document, entity kind, stable id and field. Purpose lives on its entity. Other notes use revisioned InformationPiece records with no embed. Entries without a live source stay outside the guide. PostgreSQL preserves deleted purposes under archive keys.

Agent and MCP edits use Guide.write in direct_apply mode. Review mode or explicit request_review=true queues a proposal. Only the app can approve a proposal. Validate the workspace and revision on approval. Notify-only previews are transient. Scoped automation runs may read principles only. Run tests/production_agent/test_system_guide.py with MCP dependencies installed.

## Agent workspace tools

Operation reviews share the approval queue. Compare the saved snapshot under lock and consume once before applying. Only the application can accept.


## Show a document on Home

A `bring_file` operation compares file identity, name, topic and Home membership on acceptance. A stale proposal cannot change the canvas. Preview creates no review.

The production endpoint stores independent chat and execution preferences using versioned workspace entries outside the agent-editable catalog. Execution retains the response_style key. Chat uses chat_style.
