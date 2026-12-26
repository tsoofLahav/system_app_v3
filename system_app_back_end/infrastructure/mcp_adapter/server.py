"""Serve System App over local or authenticated hosted MCP."""

import argparse
import json
import logging
import os
from contextlib import asynccontextmanager
from uuid import uuid4
from urllib.parse import urlsplit

import uvicorn
from anyio import to_thread
from mcp import types
from mcp.server.lowlevel import Server
from mcp.server.streamable_http_manager import StreamableHTTPSessionManager
from mcp.server.transport_security import TransportSecuritySettings
from starlette.applications import Starlette
from starlette.routing import Route
from starlette.requests import Request
from starlette.responses import JSONResponse

from application.bootstrap import default_workspace_id
from application.run_config import DEFAULT_MANUAL_APPLY_MODE
from features.ai_actions.services.tool_catalog import TOOL_DEFS, execute_tool, workspace_tools
from features.change_review.pending_reviews import upsert_pending_from_proposals
from infrastructure.persistence.models import AgentPendingReview, File, Topic, Workspace, db

from .oauth import METADATA_PATH, SCOPE, OAuthResource
from .pilot import PILOT_NAME, database_app, pilot_workspace

from features.information_boards.tools import READ_NAMES, WRITE_NAMES

from features.system_guide import tools as guide_tools
READ_NAMES = READ_NAMES | guide_tools.READ_NAMES
WRITE_NAMES = WRITE_NAMES | guide_tools.WRITE_NAMES | workspace_tools.WRITES | workspace_tools.LEGACY | {"views", "connect"}
_READ = READ_NAMES | frozenset({
    "get_object", "list", "list_archived", "list_topic_types", "find_topic", "open_topic",
    "find_file", "open_file", "find_object", "reference", "get_agent_instructions",
})
_FILE_WRITES = frozenset({"patch_file", "rewrite_file", "create_object", "upload_image", "move_file", "archive_file"})
_WRITE = WRITE_NAMES | _FILE_WRITES | frozenset({
    "create_file", "create_topic", "create_topic_type", "set_topic_type",
    "views", "connect", "rename",
})


def mcp_instructions():
    # Initialization and tool discovery precede OAuth. Never include workspace data here.
    return (
        "Before each System App request, call get_agent_instructions() and follow its "
        "full instructions. If unavailable, call reference(section=instructions)."
    )


logger = logging.getLogger(__name__)


def _save_review(workspace_id, result):
    ids = upsert_pending_from_proposals(
        workspace_id=workspace_id, run_key=f"mcp:{uuid4()}", proposed_changes=[result],
    )
    if not ids:
        return {"status": "no_changes"}
    db.session.commit()
    return {"status": "pending_review", "review_id": ids[0], "file_id": result.get("file_id")}


def _invoke(app, workspace_id, name, args):
    with app.app_context():
        if db.session.get(Workspace, workspace_id) is None:
            return {"error": "MCP workspace is unavailable"}
        if name in WRITE_NAMES and name != "rename":
            args = dict(args)
            mode = args.pop("apply_mode", "direct_apply")
            result = execute_tool(name, args, workspace_id=workspace_id, apply_mode=mode)
            if "error" in result:
                db.session.rollback()
            else:
                db.session.commit()
            return result
        if name in _FILE_WRITES:
            args = dict(args)
            base_revision = args.pop("base_revision", None)
            apply_mode = args.pop("apply_mode", DEFAULT_MANUAL_APPLY_MODE)
            if apply_mode not in ("direct_apply", "review", "notify_only"):
                return {"error": "Invalid file apply_mode"}
            file = db.session.query(File).join(Topic, File.topic_id == Topic.id).filter(
                File.id == args["file_id"], Topic.workspace_id == workspace_id,
                Topic.archived_at.is_(None), File.archived_at.is_(None),
                Topic.is_system.is_(False),
            ).with_for_update(of=File).one_or_none()
            if file is None or (db.session.get(Topic, file.topic_id).is_template and name in {"move_file", "archive_file"}):
                return {"error": "Live file not found in the connected workspace"}
            if file.content_revision != base_revision:
                return {"error": "Document changed. Call open_file again before writing."}
            if AgentPendingReview.query.filter_by(file_id=file.id).first() is not None:
                return {"error": "This document already has a pending review"}
            result = execute_tool(name, args, workspace_id=workspace_id, apply_mode=apply_mode)
            if result.get("error"):
                return {"error": result["error"]}
            if apply_mode=="notify_only":
                db.session.rollback()
                if name == "upload_image":
                    args = {k: v for k, v in args.items() if k in ("file_id", "caption", "after_line")}
                return {"status":"preview","file_id":args["file_id"],"proposed":args}
            if result.get("required_review"):
                return _save_review(workspace_id, result)
            if apply_mode == "direct_apply":
                db.session.commit()
                status = "applied" if result["applied"] else "no_changes"
                response = {"status": status, "file_id": file.id}
                if "object_id" in result:
                    response["object_id"] = result["object_id"]
                return response
            return _save_review(workspace_id, result)
        if name == "create_file" and args.get("apply_mode") == "notify_only":
            result = execute_tool(name, args, workspace_id=workspace_id, apply_mode="notify_only")
            return result if "error" in result else {**result, "status":"preview"}
        if name == "create_file" and args.get("apply_mode") == "review":
            result = execute_tool(name, args, workspace_id=workspace_id, apply_mode="review")
            return result if "error" in result else _save_review(workspace_id, result)
        if name == "rename":
            if args.get("target") == "file":
                live = db.session.query(File).join(Topic).filter(
                    File.id == args.get("file_id"), Topic.workspace_id == workspace_id,
                    File.archived_at.is_(None), Topic.archived_at.is_(None),
                    Topic.is_system.is_(False), Topic.is_template.is_(False),
                ).one_or_none()
                if live is None:
                    return {"error": "Live file not found in the connected workspace"}
            elif args.get("target") in ("topic", "topic_type"):
                if not Topic.query.filter_by(id=args.get("topic_id"), workspace_id=workspace_id,
                                             archived_at=None, is_template=False).first():
                    return {"error": "Live topic not found in the connected workspace"}
        if name in _WRITE:
            mode = args.pop("apply_mode","direct_apply") if name=="rename" else "direct_apply"
            result = execute_tool(name, args, workspace_id=workspace_id, apply_mode=mode)
            if "error" in result:
                db.session.rollback()
                return result
            db.session.commit()
            return result
        if name not in _READ:
            return {"error": "Tool is unavailable over MCP"}
        result = execute_tool(name, args, workspace_id=workspace_id, apply_mode="notify_only")
        if name == "open_file" and not result.get("error"):
            result["base_revision"] = db.session.get(File, result["id"]).content_revision
        return result


def create_server(app, workspace_id, *, port, oauth=None):
    instructions = mcp_instructions()
    if oauth is None:
        instructions += "\nThis local connection uses synthetic test data.\n"
    server = Server("System App MCP", instructions=instructions)

    @server.list_tools()
    async def list_tools():
        tools = []
        for schema in TOOL_DEFS:
            name = schema["name"]
            if name not in _READ | _WRITE:
                continue
            parameters = schema["parameters"]
            description = schema["description"]
            if name in WRITE_NAMES:
                parameters = {**parameters, "properties": {
                    **parameters["properties"], "apply_mode": {
                        "type": "string", "enum": ["direct_apply", "review", "notify_only"],
                        "default": "direct_apply"}}}
            elif name in _FILE_WRITES or name == "create_file":
                revision = {"base_revision": {"type": "integer", "minimum": 1}} if name in _FILE_WRITES else {}
                parameters = {
                    **parameters,
                    "properties": {
                        **parameters["properties"],
                        **revision,
                        "apply_mode": {
                            "type": "string",
                            "enum": ["direct_apply", "review", "notify_only"],
                            "default": DEFAULT_MANUAL_APPLY_MODE,
                            "description": "Use review only when the user explicitly asks to approve the edit before saving.",
                        },
                    },
                    "required": [*parameters["required"], *revision],
                }
                if revision:
                    description += " Use base_revision from open_file."
                description += (
                    " Saves directly by default."
                    " Set apply_mode to review only when the user explicitly requests review."
                )
            elif name in _WRITE:
                description += " Changes are saved immediately."
            auth_fields = {}
            if oauth is not None:
                schemes = [{"type": "oauth2", "scopes": [SCOPE]}]
                auth_fields = {"securitySchemes": schemes, "_meta": {"securitySchemes": schemes}}
            if name == "upload_image":
                # ChatGPT resolves this file parameter after the user grants access.
                auth_fields.setdefault("_meta", {})["openai/fileParams"] = ["image"]
                parameters = {
                    **parameters,
                    "required": ["file_id", "base_revision"],
                    "properties": {**parameters["properties"], "image": {
                        "type": "object",
                        "properties": {k: {"type": "string"} for k in (
                            "file_id", "download_url", "mime_type", "file_name"
                        )},
                        "required": ["file_id", "download_url"],
                    }},
                }
            tools.append(types.Tool(
                **auth_fields,
                name=name, description=description, inputSchema=parameters,
                annotations=types.ToolAnnotations(readOnlyHint=name in _READ, openWorldHint=False),
            ))
        return tools

    @server.call_tool()
    async def call_tool(name, arguments):
        if oauth is not None:
            request = server.request_context.request
            header = request.headers.get("authorization", "") if isinstance(request, Request) else ""
            scheme, _, token = header.partition(" ")
            if not header:
                return auth_required(oauth)
            error = await to_thread.run_sync(oauth.verify, token) if (
                scheme.lower() == "bearer" and token
            ) else "invalid_token"
            if error is not None:
                return auth_required(oauth, error)
        try:
            result = await to_thread.run_sync(_invoke, app, workspace_id, name, arguments)
        except Exception:
            logger.exception("Local MCP tool failed: %s", name)
            result = {"error": "The tool could not complete"}
        return types.CallToolResult(
            isError="error" in result, structuredContent=result,
            content=[types.TextContent(type="text", text=json.dumps(result, ensure_ascii=False))],
        )

    host = urlsplit(oauth.resource).netloc if oauth else None
    manager = StreamableHTTPSessionManager(
        app=server, stateless=True, json_response=True,
        security_settings=TransportSecuritySettings(
            enable_dns_rebinding_protection=True,
            allowed_hosts=[host, f"{host}:443"] if host else [f"127.0.0.1:{port}", f"localhost:{port}"],
            allowed_origins=[oauth.origin] if oauth else [f"http://127.0.0.1:{port}", f"http://localhost:{port}"],
        ),
    )

    @asynccontextmanager
    async def lifespan(_app):
        async with manager.run():
            yield

    class Endpoint:
        async def __call__(self, scope, receive, send):
            await manager.handle_request(scope, receive, send)

    routes = [
        Route("/health", health),
        Route("/mcp", Endpoint(), methods=["GET", "POST", "DELETE"]),
    ]
    if oauth is not None:
        async def metadata(_request):
            return JSONResponse(oauth.metadata)

        routes.append(Route(METADATA_PATH, metadata))
    return Starlette(routes=routes, lifespan=lifespan)


def auth_required(oauth, error=None):
    return types.CallToolResult(
        isError=True,
        _meta={"mcp/www_authenticate": [oauth.challenge(error)]},
        content=[types.TextContent(type="text", text="Connect your authorized System App account.")],
    )


async def health(_request):
    return JSONResponse({"status": "ok"}, headers={"X-System-Tool-Count": str(len(TOOL_DEFS))})


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mode", choices=("local", "health-only", "hosted"), default="local")
    parser.add_argument("--port", type=int)
    args = parser.parse_args(argv)
    port = args.port if args.port is not None else int(os.environ.get("PORT", "8787"))
    if args.mode == "health-only":
        uvicorn.run(Starlette(routes=[Route("/health", health)]), host="0.0.0.0", port=port)
        return

    oauth = OAuthResource.from_environment() if args.mode == "hosted" else None
    app = database_app()
    with app.app_context():
        if args.mode == "hosted":
            default_id = default_workspace_id()
            workspace = db.session.get(Workspace, default_id) if default_id is not None else None
            if workspace is None or workspace.name == PILOT_NAME:
                parser.error("The application default workspace must exist and cannot be the MCP fixture.")
        else:
            workspace = pilot_workspace()
            if workspace is None:
                parser.error("Run python -m infrastructure.mcp_adapter.pilot to seed the fixture workspace.")
        workspace_id = workspace.id
    uvicorn.run(create_server(app, workspace_id, port=port, oauth=oauth),
                host="0.0.0.0" if oauth else "127.0.0.1", port=port)


if __name__ == "__main__":
    main()
