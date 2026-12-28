# MCP adapter

![MCP adapter architecture](architecture.svg)

The adapter publishes the full [shared tool catalog](../../features/ai_actions/services/tool_catalog.py) over Streamable HTTP and includes [channel rules](../../../content/production_agent/mcp_instructions.md) in the authenticated instructions response. Local mode uses the fixture workspace. Hosted mode uses the same default workspace as the application's bootstrap route.

## Run locally

From the backend directory, install `requirements-mcp.txt` in a Python environment. Set `MCP_DATABASE_URL` explicitly for the database where the fixtures should live and use verified TLS for a remote database. Seed the fixture workspace and start the adapter.

```bash
python -m infrastructure.mcp_adapter.pilot
python -m infrastructure.mcp_adapter.server
```

Use MCP Inspector with Streamable HTTP and `http://127.0.0.1:8787/mcp`. The seed command adds two types, two topics and two documents to a workspace marked `[MCP TEST ONLY]`. Rerunning the command preserves existing fixture documents and their edits.

## Verify

Find the watering plan by topic and by file name. Open it and submit a patch using the returned `base_revision`. The default mode, `direct_apply`, saves immediately and returns `applied`. Reopen the document and submit another patch with `apply_mode: "review"`. Confirm the proposal appears in the existing Review and the document body stays unchanged until approval. ChatGPT selects Review only when explicitly requested for the edit. Check that stale revisions, edits on documents with pending proposals, and reads outside the fixture workspace are rejected.

## Render service

Create a Python Web Service with the repository root as its working directory. The build command is `pip install -r system_app_back_end/requirements-mcp.txt`. Set the health check path to `/health`.

Use this start command for the first deploy, which reserves the service URL and serves only its health endpoint:

```bash
cd system_app_back_end && python -m infrastructure.mcp_adapter.server --mode health-only
```

At the OAuth provider, configure a resource whose identifier is the exact public Render HTTPS URL ending in `/mcp`. Enable the `system-app:mcp` scope, RS256 access tokens, OAuth metadata discovery, and authorization-code flow with S256 PKCE. Configure a ChatGPT-compatible OAuth client or client registration method. Use the callback shown by ChatGPT for the connection. The token audience must match the resource identifier. See [the ChatGPT OAuth contract](https://developers.openai.com/plugins/build/auth).

Set these variables on the Render service before switching it to hosted mode:

- `MCP_DATABASE_URL` — connection secret for the database containing the application's default workspace.
- `MCP_PUBLIC_URL` — exact public HTTPS endpoint with `/mcp`.
- `MCP_OAUTH_ISSUER` and `MCP_OAUTH_JWKS_URL` — issuer and key URL from the provider metadata.
- `MCP_OAUTH_SUBJECT` — exact provider subject (`sub`) of the authorized user.

Then change only the mode in the start command:

```bash
cd system_app_back_end && python -m infrastructure.mcp_adapter.server --mode hosted
```

Both Render modes read `PORT`. Hosted mode binds to the application's default workspace at startup and requires a valid token for the authorized subject on every tool invocation. Verify that anonymous clients can list schemas, that calls without a token receive an OAuth challenge, and that an authenticated read returns data from the default workspace.

For a hosted OAuth denial or transport HTTP 403, check the Render logs for `subject_mismatch`, `missing_required_scope`, or the MCP transport error `Invalid Origin header`. The OAuth warnings omit tokens and claim values.

The OAuth test compares the published names against TOOL_DEFS. Classify each new tool explicitly. Existing document edits, object insertion, moves and archives require the open_file revision and reject pending reviews. These operations and create_file support review. Other writes save immediately through the shared executor.

Board tools use the shared command service. Board writes support direct_apply, review and notify_only. Deletion always produces a proposal unless previewed. Approval is available only through the app.

## System guide

The shared catalog publishes three guide reads and propose_system_guidance_update. Never expose review decisions to MCP. Even direct writes create pending suggestions.

## Agent workspace tools

Publish the shared workspace tools. The reference result includes the current catalog so clients can detect stale discovery.

MCP initialization directs clients to get_agent_instructions() or reference(section=instructions). Both read the full technical document, channel rules and current reply preferences in one workspace-scoped call. Discovery never includes private workspace data.

upload_image accepts an image via openai/fileParams or image_base64. Document revision and review rules apply. Preview skips the download and omits bytes and signed URLs.

## Show a document on Home

Call `bring_file` with a live file ID to show it on Home. The workspace operation supports direct_apply, review and notify_only. It leaves document content and ownership unchanged.
