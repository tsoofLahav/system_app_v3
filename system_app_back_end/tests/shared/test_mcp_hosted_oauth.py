import time
from types import SimpleNamespace

import jwt
import pytest

pytest.importorskip("mcp")

from cryptography.hazmat.primitives.asymmetric import rsa
from flask import Flask
from starlette.testclient import TestClient

from infrastructure.mcp_adapter import server
from infrastructure.mcp_adapter.oauth import METADATA_PATH, SCOPE, OAuthResource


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
        tools = call(client, "tools/list").json()["result"]["tools"]
        assert len(tools) == 10
        assert tools[0]["securitySchemes"][0]["scopes"] == [SCOPE]
        assert tools[0]["_meta"]["securitySchemes"] == tools[0]["securitySchemes"]

        def invoke(token=None, name="list_topic_types", arguments=None):
            return call(client, "tools/call", token, {
                "name": name, "arguments": arguments or {},
            }).json()["result"]

        for name, arguments in (
            ("list_topic_types", {}),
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
