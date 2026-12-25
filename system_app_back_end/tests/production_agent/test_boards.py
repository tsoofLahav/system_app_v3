import pytest
from flask import current_app
from tests.production_agent.test_create_file_review import database
from features.information_boards.routes import board_bp
from features.ai_actions.services.tool_catalog import execute_tool
from infrastructure.persistence.models import (
    db,
    InformationPiece,
    Workspace,
    BoardReview,
)
from application.workspace_scope import register_workspace_scope


def call(name, mode="direct_apply", /, **args):
    return execute_tool(name, args, workspace_id=1, apply_mode=mode)


def test_window_http_and_concurrency(database):
    current_app.register_blueprint(board_bp)
    register_workspace_scope(current_app)
    c = current_app.test_client()
    c.environ_base["HTTP_X_WORKSPACE_ID"] = "1"
    b = c.post("/information-boards", json={"name": "Board"}).json
    path = f"/information-boards/{b['id']}/windows"
    w = c.post(
        path, json={"topic_id": 1, "body": "hello", "custom_color": "#112233"}
    ).json
    assert c.get("/topics/1/information-windows").json == [w]
    url = f"/information-windows/{w['id']}"
    change = {"base_revision": w["content_revision"], "body": "new", "topic_id": None}
    assert c.patch(url, json=change).json["custom_color"] == "#112233"
    assert c.patch(url, json=change).status_code == 409
    assert c.get("/topics/1/information-windows").json == []
    other = c.post(path, json={}).json
    assert (
        c.put(path + "/order", json={"ids": [other["id"], w["id"]]}).status_code == 200
    )
    assert c.get(path).json[0]["id"] == other["id"]
    assert c.put(path + "/order", json={"ids": [w["id"]]}).status_code == 409
    assert c.delete(f"/information-boards/{b['id']}", json={}).status_code == 400
    assert (
        c.delete(
            f"/information-boards/{b['id']}",
            json={"confirmed": True, "window_count": 2},
        ).status_code
        == 200
    )
    assert not InformationPiece.query.all()


def test_mcp_reviews(database):
    pytest.importorskip("mcp")
    from infrastructure.mcp_adapter.server import _invoke

    app = current_app._get_current_object()
    app.register_blueprint(board_bp)
    c = app.test_client()
    args = dict(name="Board", windows=[dict(title="A", topic_id=1)])
    preview = _invoke(
        app, 1, "create_information_board", dict(**args, apply_mode="notify_only")
    )
    assert preview["preview"]["windows"][0]["title"] == "A"
    assert not c.get("/information-boards").json
    review = _invoke(
        app, 1, "create_information_board", dict(**args, apply_mode="review")
    )
    assert not c.get("/information-boards").json
    assert (
        c.post(
            f"/information-board-reviews/{review['board_review_id']}",
            json={"decision": "accept"},
        ).status_code
        == 200
    )
    w = call("find_information_windows", query="A")["windows"][0]
    db.session.add(Workspace(id=2, name="Other"))
    db.session.commit()
    assert "error" in _invoke(app, 2, "get_information_window", {"window_id": w["id"]})
    args = dict(window_id=w["id"], base_revision=w["content_revision"])
    delete = _invoke(app, 1, "delete_information_window", args)
    assert delete["status"] == "pending_review"
    assert call("update_information_window", **args, body="changed")["applied"]
    db.session.commit()
    url = f"/information-board-reviews/{delete['board_review_id']}"
    assert c.post(url, json={"decision": "accept"}).status_code == 409
    assert c.post(url, json={"decision": "reject"}).status_code == 200
    assert not BoardReview.query.all()
    assert call("get_information_window", window_id=w["id"])["body"] == "changed"


@pytest.mark.parametrize("mode", ["direct_apply", "review", "notify_only"])
def test_agent_board_transaction(database, mode):
    from unittest.mock import patch
    from features.ai_actions.services import runner
    from infrastructure.persistence.models import InformationBoard

    calls = [
        {
            "name": "create_information_board",
            "call_id": "c",
            "arguments": {"name": "Planning", "windows": [{"body": "draft"}]},
        }
    ]
    with (
        patch.object(runner, "system_prompt_for_workspace", return_value="test"),
        patch.object(runner, "_model_for_workspace", return_value="test"),
        patch.object(runner, "create_conversation", return_value="test"),
        patch.object(runner, "delete_conversation"),
        patch.object(runner, "create_response", return_value={}),
        patch.object(runner, "function_calls_from_response", side_effect=[calls, []]),
        patch.object(runner, "output_text_from_response", return_value="Done"),
    ):
        result = runner.run_agent(
            prompt="create", workspace_id=1, scope={}, apply_mode=mode
        )
    if mode == "direct_apply":
        assert result["applied"] and InformationBoard.query.one().name == "Planning"
        assert not BoardReview.query.all()
        return
    if mode == "notify_only":
        assert not result["applied"] and not InformationBoard.query.all()
        assert not BoardReview.query.all()
        return
    assert result["board_review_ids"] == [BoardReview.query.one().id]
    assert result["has_pending_review"] and not result["applied"]
    assert not InformationBoard.query.all()


def test_tools_call_roundtrip(database):
    pytest.importorskip("mcp")
    from starlette.testclient import TestClient
    from infrastructure.mcp_adapter.server import create_server

    server = create_server(current_app._get_current_object(), 1, port=8787)
    with TestClient(server, base_url="http://127.0.0.1:8787") as client:

        def invoke(tool, **args):
            resp = client.post(
                "/mcp",
                headers={"Accept": "application/json, text/event-stream"},
                json={
                    "jsonrpc": "2.0",
                    "id": 1,
                    "method": "tools/call",
                    "params": {"name": tool, "arguments": args},
                },
            )
            result = resp.json()["result"]
            assert not result["isError"], result
            return result["structuredContent"]

        bid = invoke("create_information_board", name="Sample")["result"]["id"]
        w = invoke("create_information_window", board_id=bid, title="Example")["result"]
        pending = invoke(
            "delete_information_window",
            window_id=w["id"],
            base_revision=w["content_revision"],
        )
        assert pending["status"] == "pending_review"
        assert invoke("open_information_board", board_id=bid)["windows"] == [w]


def test_scoped_automation_and_topic_detach(database):
    from features.information_boards.service import detach_topic

    board = call(
        "create_information_board",
        name="Mixed",
        windows=[{"title": "shared", "topic_id": 1}, {"title": "private"}],
    )["result"]
    shared, private = board["windows"]

    def scoped(name, **args):
        return execute_tool(
            name,
            args,
            workspace_id=1,
            apply_mode="direct_apply",
            scope={"_board_topics": [1]},
        )

    assert scoped("find_information_windows")["windows"] == [shared]
    assert "error" in scoped("get_information_window", window_id=private["id"])
    assert "error" in scoped(
        "delete_information_board", board_id=board["id"], window_count=2
    )
    detach_topic(1)
    assert call("get_information_window", window_id=shared["id"])["topic_id"] is None


def test_multiple_topics_review_scope_archive_and_clear(database):
    from features.information_boards.service import Boards, detach_topic
    from infrastructure.persistence.models import Topic, InformationWindowTopic

    db.session.add(Topic(id=2, workspace_id=1, name="Second"))
    db.session.commit()
    board = call("create_information_board", name="Shared")["result"]
    w = call(
        "create_information_window",
        board_id=board["id"],
        topic_ids=[2, 1],
        body="One copy",
    )["result"]
    assert w["topic_id"] == 2 and w["topic_ids"] == [2, 1]
    for topic in (1, 2):
        assert call("find_information_windows", topic_id=topic)["windows"] == [w]
    args = {"window_id": w["id"], "base_revision": w["content_revision"]}
    for bad in ([1, 1], [1, 999], [None]):
        assert "error" in call("update_information_window", **args, topic_ids=bad)
    assert "error" in call("update_information_window", **args, topic_id=None)
    assert "error" in execute_tool(
        "delete_information_window",
        args,
        workspace_id=1,
        apply_mode="direct_apply",
        scope={"_board_topics": [1]},
    )
    pending = call("update_information_window", "review", **args, topic_ids=[1, 2])
    assert Boards(1).find(board_id=board["id"]) == [w]
    Boards(1).decide(pending["board_review_id"], "accept")
    detach_topic(1)
    new = Boards(1).find(topic_id=2)[0]
    assert new["topic_ids"] == [2] and new["topic_id"] == 2
    assert not Boards(1).find(topic_id=1)
    cleared = call(
        "update_information_window",
        window_id=w["id"],
        base_revision=new["content_revision"],
        topic_ids=[],
    )["result"]
    assert cleared["body"] == "One copy" and not cleared["topic_ids"]
    assert not InformationWindowTopic.query.all()


def test_home_cannot_receive_window_links(database):
    from infrastructure.persistence.models import Topic

    db.session.add(Topic(id=9, workspace_id=1, name="Home"))
    db.session.commit()
    board = call("create_information_board", name="Test")["result"]
    for mode in ("direct_apply", "review"):
        assert "error" in call(
            "create_information_window", mode, board_id=board["id"], topic_ids=[1, 9]
        )
    current_app.register_blueprint(board_bp)
    client = current_app.test_client()
    client.environ_base["HTTP_X_WORKSPACE_ID"] = "1"
    path = f"/information-boards/{board['id']}/windows"
    assert client.post(path, json={"topic_id": 9}).status_code == 400
    assert client.get(path).json == []
