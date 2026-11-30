# MCP adapter

![Local MCP pilot architecture](architecture.svg)

The pilot serves Streamable HTTP on `127.0.0.1:8787/mcp`. It publishes a subset of the [shared tool catalog](../../features/ai_actions/services/tool_catalog.py), binds calls to the named fixture workspace, and loads [client instructions](../../../content/production_agent/mcp_instructions.md) when it starts.

## Run locally

From the backend directory, install `requirements-mcp.txt` in a Python environment. Set `MCP_DATABASE_URL` explicitly for the database where the fixtures should live and use verified TLS for a remote database. Seed the fixture workspace and start the adapter.

```bash
python -m infrastructure.mcp_adapter.pilot
python -m infrastructure.mcp_adapter.server
```

Use MCP Inspector with Streamable HTTP and `http://127.0.0.1:8787/mcp`. The seed command adds two types, two topics and two documents to a workspace marked `[MCP TEST ONLY]`. Rerunning the command preserves existing fixture documents and their edits.

## Verify

Find the watering plan by topic and by file name. Open it and submit a patch using the returned `base_revision`. The default mode, `direct_apply`, saves immediately and returns `applied`. Reopen the document and submit another patch with `apply_mode: "review"`. Confirm the proposal appears in the existing Review and the document body stays unchanged until approval. ChatGPT selects Review only when explicitly requested for the edit. Check that stale revisions, edits on documents with pending proposals, and reads outside the fixture workspace are rejected.

## Render pilot

Create a Python Web Service with the repository root as its working directory. The build command is `pip install -r system_app_back_end/requirements-mcp.txt`. Set the health check path to `/health`.

Use this start command for the first deploy, which reserves the service URL and serves only its health endpoint:

```bash
cd system_app_back_end && python -m infrastructure.mcp_adapter.server --mode health-only
```

At the OAuth provider, configure a resource whose identifier is the exact public Render HTTPS URL ending in `/mcp`. Enable the `system-app:mcp` scope, RS256 access tokens, OAuth metadata discovery, and authorization-code flow with S256 PKCE. Configure a ChatGPT-compatible OAuth client or client registration method. Use the callback shown by ChatGPT for the connection. The token audience must match the resource identifier. See [the ChatGPT OAuth contract](https://developers.openai.com/plugins/build/auth).

Set these variables on the Render service before switching it to hosted mode:

- `MCP_DATABASE_URL` — database connection secret used to find the existing fixture workspace.
- `MCP_PUBLIC_URL` — exact public HTTPS endpoint with `/mcp`.
- `MCP_OAUTH_ISSUER` and `MCP_OAUTH_JWKS_URL` — issuer and key URL from the provider metadata.
- `MCP_OAUTH_SUBJECT` — exact provider subject (`sub`) of the one user authorized for this pilot.

Then change only the mode in the start command:

```bash
cd system_app_back_end && python -m infrastructure.mcp_adapter.server --mode hosted
```

Both Render modes read `PORT`. Hosted mode exposes tool descriptions and schemas for discovery. Every tool invocation requires a valid token for the authorized subject and resolves data only within the fixture workspace. Verify that anonymous clients can list schemas and receive an OAuth challenge when they try to call a tool.

For a hosted OAuth denial or transport HTTP 403, check the Render logs for `subject_mismatch`, `missing_required_scope`, or the MCP transport error `Invalid Origin header`. The OAuth warnings omit tokens and claim values.
