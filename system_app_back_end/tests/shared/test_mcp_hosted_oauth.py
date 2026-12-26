import time
from types import SimpleNamespace

import jwt
import pytest

pytest.importorskip("mcp")

from cryptography.hazmat.primitives.asymmetric import rsa
from flask import Flask
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.ext.compiler import compiles
from starlette.testclient import TestClient

from infrastructure.mcp_adapter import server
from infrastructure.mcp_adapter.oauth import METADATA_PATH, SCOPE, OAuthResource
from infrastructure.mcp_adapter.pilot import database_app, seed
from infrastructure.persistence.models import File, Topic, Workspace, db


def test_hosted_mcp_checks_tokens_and_advertises_oauth(monkeypatch, caplog):
    issuer = "https://issuer.example/"
    resource = "https://mcp.example/mcp"
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    keys = SimpleNamespace(get_signing_key_from_jwt=lambda _: SimpleNamespace(key=key.public_key()))
    oauth = OAuthResource(resource, issuer, "pilot-user", keys)
    monkeypatch.setattr(server, "_invoke", lambda *_: {"fixture": True})
    app = server.create_server(Flask(__name__), 3, port=10000, oauth=oauth)

    def signed(**changes):
        claims = {
            "iss": issuer, "aud": resource, "sub": "pilot-user",
            "scope": SCOPE, "exp": int(time.time()) + 60, **changes,
        }
        return jwt.encode(claims, key, algorithm="RS256")

    def call(client, method, token=None, params=None):
        headers = {"Accept": "application/json, text/event-stream"}
        if token:
            headers["Authorization"] = f"Bearer {token}"
        return client.post("/mcp", headers=headers, json={
            "jsonrpc": "2.0", "method": method, "params": params or {}, "id": 1,
        })

    with TestClient(app, base_url="https://mcp.example") as client:
        assert client.get(METADATA_PATH).json() == oauth.metadata
        init = call(client, "initialize", params={
            "protocolVersion": "2025-03-26", "capabilities": {},
            "clientInfo": {"name": "test", "version": "1"},
        }).json()["result"]
        assert len(init["instructions"]) < 200
        assert "get_agent_instructions()" in init["instructions"][:80]
        assert "reference(section=instructions)" in init["instructions"]
        assert "## System structure" not in init["instructions"]
        tools = call(client, "tools/list").json()["result"]["tools"]
        assert {t["name"] for t in tools} == {t["name"] for t in server.TOOL_DEFS}
        for tool in tools:
            assert tool["annotations"]["readOnlyHint"] == (tool["name"] in server._READ)
            if tool["name"] == "upload_image":
                assert tool["_meta"]["openai/fileParams"] == ["image"]
                assert tool["inputSchema"]["properties"]["image"]["required"] == ["file_id", "download_url"]
                assert tool["_meta"]["securitySchemes"]
            if tool["name"] in server._FILE_WRITES:
                assert "base_revision" in tool["inputSchema"]["required"]
        assert tools[0]["securitySchemes"][0]["scopes"] == [SCOPE]
        assert tools[0]["_meta"]["securitySchemes"] == tools[0]["securitySchemes"]

        def invoke(token=None, name="list_topic_types", arguments=None):
            return call(client, "tools/call", token, {
                "name": name, "arguments": arguments or {},
            }).json()["result"]

        for name, arguments in (
            ("list_topic_types", {}),
            ("get_agent_instructions", {}),
            ("reference", {"section": "instructions"}),
            ("reference", {"section": "preferences"}),
            ("create_file", {"topic_id": 1, "name": "Test"}),
            ("patch_file", {"file_id": 1, "base_revision": 1, "edits": []}),
        ):
            result = invoke(name=name, arguments=arguments)
            assert result["isError"]
            challenge, = result["_meta"]["mcp/www_authenticate"]
            assert METADATA_PATH in challenge
            assert "error=" not in challenge
            assert "structuredContent" not in result

        for bad in ("invalid", signed(aud="https://other.example/mcp"), signed(exp=1),
                    signed(iss="https://other.example/")):
            result = invoke(bad)
            assert result["isError"]
            assert 'error="invalid_token"' in result["_meta"]["mcp/www_authenticate"][0]
        for bad in ({"sub": "other-user"}, {"scope": "openid"}):
            result = invoke(signed(**bad))
            assert result["isError"]
            assert 'error="insufficient_scope"' in result["_meta"]["mcp/www_authenticate"][0]
        assert "subject_mismatch" in caplog.text
        assert "missing_required_scope" in caplog.text
        assert "other-user" not in caplog.text
        assert invoke(signed())["structuredContent"] == {"fixture": True}


def test_health_only_has_no_mcp_or_database(monkeypatch):
    def database_called():
        pytest.fail("Health-only mode must start without database access")

    def serve(app, **kwargs):
        assert kwargs == {"host": "0.0.0.0", "port": 10000}
        with TestClient(app) as client:
            assert client.get("/health").json() == {"status": "ok"}
            assert client.post("/mcp").status_code == 404

    monkeypatch.setenv("PORT", "10000")
    monkeypatch.setattr(server, "database_app", database_called)
    monkeypatch.setattr(server.uvicorn, "run", serve)
    server.main(["--mode", "health-only"])


def test_hosted_uses_default_workspace_and_local_uses_fixture(monkeypatch):
    @compiles(JSONB, "sqlite")
    def sqlite_jsonb(*_args, **_kwargs):
        return "JSON"

    monkeypatch.setenv("MCP_DATABASE_URL", "sqlite://")
    app = database_app()
    with app.app_context():
        db.create_all()
        primary = Workspace(name="Default")
        db.session.add(primary)
        db.session.flush()
        primary_id = primary.id
        fixture_id = seed()
        fixture_file_id = db.session.query(File.id).join(Topic).filter(
            Topic.workspace_id == fixture_id
        ).first()[0]

    monkeypatch.setattr(server, "database_app", lambda: app)
    oauth = object()
    monkeypatch.setattr(server.OAuthResource, "from_environment", lambda: oauth)
    bindings = []
    monkeypatch.setattr(server, "create_server", lambda app, workspace_id, *, port, oauth:
                        bindings.append((workspace_id, oauth)))
    monkeypatch.setattr(server.uvicorn, "run", lambda *_args, **_kwargs: None)

    server.main(["--mode", "hosted"])
    server.main(["--mode", "local"])
    assert bindings == [(primary_id, oauth), (fixture_id, None)]
    assert "error" in server._invoke(app, primary_id, "open_file", {"file_id": fixture_file_id})
    assert "error" in server._invoke(app, primary_id, "patch_file", {
        "file_id": fixture_file_id, "base_revision": 1, "edits": [],
    })


def test_mcp_document_lifecycle(monkeypatch):
    @compiles(JSONB, "sqlite")
    def sqlite_jsonb(*_args, **_kwargs):
        return "JSON"

    monkeypatch.setenv("MCP_DATABASE_URL", "sqlite://")
    app = database_app()
    with app.app_context():
        db.create_all()
        wid = seed()
        other = Workspace(name="Other")
        db.session.add(other)
        db.session.commit()
        other_id = other.id

    def run(tool, **args):
        return server._invoke(app, wid, tool, args)

    topic = run("create_topic", name="בדיקה", topic_type_id=None)["topic"]["id"]
    args = {"topic_id": topic, "name": "מסמך חדש"}
    assert "error" in server._invoke(app, other_id, "create_file", args)
    assert "error" in run("create_file", topic_id=topic, name=" ")
    proposal = run("create_file", **args, apply_mode="review")
    assert proposal["status"] == "pending_review"
    assert not run("open_topic", topic_id=topic)["files"]
    fid = run("create_file", **args)["file_id"]
    assert run("open_topic", topic_id=topic)["files"] == [{"id": fid, "name": args["name"]}]
    rev = run("open_file", file_id=fid)["base_revision"]
    assert run("rewrite_file", file_id=fid, base_revision=rev, document_text="שלום")["status"] == "applied"
    assert "error" in run("archive_file", file_id=fid, base_revision=rev)
    rev = run("open_file", file_id=fid)["base_revision"]
    assert run("archive_file", file_id=fid, base_revision=rev)["status"] == "applied"
    assert not run("open_topic", topic_id=topic)["files"]
    assert "error" in run("rename", target="file", file_id=fid, name="Archived")
