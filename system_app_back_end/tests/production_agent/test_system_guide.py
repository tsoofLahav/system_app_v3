from flask import current_app
from application.workspace_scope import register_workspace_scope
from features.system_guide.routes import guide_bp
from infrastructure.persistence.models import (
    Workspace,
    TopicType,
    Topic,
    File,
    AiAction,
    Automation,
    db,
)
from tests.production_agent.test_create_file_review import database
from features.ai_actions.services.tool_catalog import execute_tool
import pytest


def test_system_guide(database):
    pytest.importorskip("mcp")
    from infrastructure.mcp_adapter.server import _invoke
    app = current_app._get_current_object()
    app.register_blueprint(guide_bp)
    register_workspace_scope(app)
    db.session.add_all(
        [
            Workspace(id=2, name="Other"),
            TopicType(
                id=1,
                workspace_id=1,
                name="Projects",
                name_he="פרויקטים",
                template_topic_id=2,
            ),
            Topic(id=2, workspace_id=1, is_template=True, name="Model"),
            File(
                id=2,
                topic_id=2,
                name="Plan",
                meta={"template_slot": "plan"},
                document_json="PRIVATE_BODY",
            ),
            AiAction(id=1, name="Test", workspace_id=1, prompt="PRIVATE_PROMPT"),
            Automation(
                id=1,
                workspace_id=1,
                name="Weekly",
                steps=[{"kind": "ai", "prompt": "PRIVATE_STEP", "action_id": 1}],
            ),
        ]
    )
    db.session.get(Topic, 1).topic_type_id = 1
    db.session.commit()
    client = app.test_client()
    client.environ_base["HTTP_X_WORKSPACE_ID"] = "1"
    docs = client.get("/system-guide", headers={"X-Workspace-Id": "1"}).get_json()[
        "documents"
    ]
    assert len(docs) == 7 and "PRIVATE_" not in str(docs)
    assert docs["structure"][0]["facts"]["differences"][0]["missing"] == ["Plan"]
    assert _invoke(app, 1, "get_system_guide", {})["documents"] == docs
    key = "types:type:1:purpose"
    path = "/system-guide/entries/" + key
    assert (
        client.patch(path, json=dict(text="first", base_revision=1)).status_code == 200
    )
    assert (
        client.patch(path, json=dict(text="stale", base_revision=1)).status_code == 409
    )
    assert (
        client.patch(
            path, json=dict(text="x", base_revision=2), headers={"X-Workspace-Id": "2"}
        ).status_code
        == 404
    )
    args = dict(entry_key=key, text="second", base_revision=2, reason="clarify")
    assert (
        execute_tool(
            "propose_system_guidance_update",
            args,
            workspace_id=1,
            apply_mode="notify_only",
        )["status"]
        == "preview"
    )
    assert client.get("/system-guide/reviews").json == []
    result = _invoke(app, 1, "propose_system_guidance_update", args)
    assert result["status"] == "pending_review"
    assert (
        client.get("/system-guide/types").json["items"][0]["fields"][0]["text"]
        == "first"
    )
    url = "/system-guide/reviews/" + str(result["guide_review_id"])
    assert (
        client.post(
            url, json=dict(decision="accept"), headers={"X-Workspace-Id": "2"}
        ).status_code
        == 404
    )
    assert client.post(url, json=dict(decision="accept")).status_code == 200
    assert (
        client.get("/system-guide/types").json["items"][0]["fields"][0]["text"]
        == "second"
    )
    p = "/system-guide/entries/principles:workspace:0:mission"
    assert client.patch(p, json=dict(base_revision=0, text="mine")).status_code == 200
    assert (
        client.get("/system-guide/principles", headers={"X-Workspace-Id": "1"}).json[
            "items"
        ][0]["fields"][0]["text"]
        == "mine"
    )
    assert "mine" not in str(_invoke(app, 2, "get_system_guide", {}))


def test_purpose_forms_and_review_conflicts(database):
    from features.catalog.topic_type_routes import topic_types_bp
    from features.automations.routes.automations import automations_bp
    from features.ai_actions.routes.ai_actions import ai_actions_bp

    app = current_app._get_current_object()
    for bp in (topic_types_bp, automations_bp, ai_actions_bp, guide_bp):
        app.register_blueprint(bp)
    client = app.test_client()
    for path, doc, kind in [
        ("topic-types", "types", "type"),
        ("ai-actions", "actions", "action"),
        ("automations", "automations", "automation"),
    ]:
        res = client.post(
            "/" + path,
            json=dict(
                name="Organize",
                name_he="סדר",
                purpose="original",
                prompt="private",
                steps=[],
            ),
        )
        assert res.status_code == 201, res.json
        row = res.json
        assert row["purpose"] == "original"
        url = "/" + path + "/" + str(row["id"])
        key = f"{doc}:{kind}:{row['id']}:purpose"
        args = dict(entry_key=key, text="draft", base_revision=1, reason="test")
        result = execute_tool(
            "propose_system_guidance_update",
            args,
            workspace_id=1,
            apply_mode="direct_apply",
        )
        db.session.commit()
        review = "/system-guide/reviews/" + str(result["guide_review_id"])
        assert (
            client.patch(
                url, json=dict(purpose="manual", purpose_revision=1)
            ).status_code
            == 200
        )
        assert client.post(review, json=dict(decision="accept")).status_code == 409
        assert client.post(review, json=dict(decision="reject")).status_code == 200
        assert (
            client.patch(
                url, json=dict(purpose="stale", purpose_revision=1)
            ).status_code
            == 409
        )
        assert (
            client.get("/system-guide/" + doc).json["items"][0]["fields"][0]["text"]
            == "manual"
        )
        assert (
            client.patch(
                "/system-guide/entries/" + key,
                json=dict(text="from guide", base_revision=2),
            ).status_code
            == 200
        )
        updated = client.patch(url, json=dict(name="Updated")).json
        assert updated["purpose"] == "from guide"
        if kind == "action":
            assert updated["prompt"] == "private"


def test_runner_stages_guidance_in_both_modes(database, monkeypatch):
    from features.ai_actions.services import runner
    from infrastructure.persistence.models import SystemGuideReview

    for name in [
        "system_prompt_for_workspace",
        "_model_for_workspace",
        "create_conversation",
        "delete_conversation",
        "output_text_from_response",
    ]:
        monkeypatch.setattr(runner, name, lambda *a, **kw: "ok")
    monkeypatch.setattr(runner, "create_response", lambda **kw: {})
    for mode in ["direct_apply", "review"]:
        args = dict(
            entry_key="principles:workspace:0:mission",
            base_revision=0,
            text="proposed",
            reason="test",
        )
        calls = iter(
            [
                [
                    dict(
                        name="propose_system_guidance_update",
                        arguments=args,
                        call_id="proposal",
                    )
                ],
                [],
            ]
        )
        monkeypatch.setattr(
            runner, "function_calls_from_response", lambda _: next(calls)
        )
        result = runner.run_agent(
            prompt="suggest", workspace_id=1, scope={}, apply_mode=mode
        )
        assert result["has_pending_review"] and not result["applied"]
        assert (
            db.session.get(SystemGuideReview, result["guide_review_ids"][0]).proposed
            == "proposed"
        )
        assert (
            execute_tool(
                "get_system_guide", {}, workspace_id=1, apply_mode="notify_only"
            )["documents"]["principles"][0]["fields"][0]["text"]
            == ""
        )


def test_production_preferences(database):
    from features.ai_actions.services.prompt import system_prompt_for_workspace, sync_prompt_from_file
    app = current_app._get_current_object()
    app.register_blueprint(guide_bp)
    db.session.add(Workspace(id=2, name="Other"))
    db.session.commit()
    client = app.test_client()
    path = "/system-guide/production"
    original = client.get(path).get_json()
    assert original["fixed"] == system_prompt_for_workspace(1)
    assert original["revision"] == 0
    payload = dict(base_revision=0, text="תענה בקצרה")
    assert client.patch(path, json=dict(payload, fixed="replace")).status_code == 400
    updated = client.patch(path, json=payload)
    assert updated.status_code == 200
    assert client.patch(path, json=payload).status_code == 409
    sync_prompt_from_file(1, overwrite=True)
    assert payload["text"] in system_prompt_for_workspace(1)
    assert payload["text"] not in system_prompt_for_workspace(2)
    assert payload["text"] not in str(client.get("/system-guide").get_json())
    assert client.get(path).get_json()["fixed"] == original["fixed"]
    assert client.patch(path, json=dict(base_revision=updated.json["revision"], text="")).status_code == 200
    assert system_prompt_for_workspace(1) == original["fixed"]


def test_mcp_style_is_current_and_workspace_scoped(database):
    pytest.importorskip("mcp")
    from infrastructure.mcp_adapter.server import _invoke, mcp_instructions
    from features.system_guide.response_preferences import save_preferences
    app = current_app._get_current_object()
    db.session.add(Workspace(id=2, name="Other"))
    db.session.commit()
    def style(wid):
        return _invoke(app, wid, "reference", {"section": "preferences"})["content"]
    assert style(1) == ""
    saved = save_preferences(1, {"text": "STYLE_ONE", "base_revision": 0})
    db.session.commit()
    assert style(1) == "STYLE_ONE"
    assert style(2) == ""
    assert "STYLE_ONE" not in mcp_instructions()
    save_preferences(1, {"text": "STYLE_TWO", "base_revision": saved["revision"]})
    db.session.commit()
    assert style(1) == "STYLE_TWO"


def test_full_instruction_tool_and_reference_fallback(database):
    pytest.importorskip("mcp")
    from infrastructure.mcp_adapter.server import _invoke
    from features.ai_actions.services.prompt import load_prompt_file, operational_suffix
    from features.system_guide.response_preferences import save_preferences
    app = current_app._get_current_object()
    db.session.add(Workspace(id=2, name="Other"))
    save_preferences(1, {"text": "STYLE_ONE", "base_revision": 0})
    db.session.commit()
    result = _invoke(app, 1, "get_agent_instructions", {})
    assert result == _invoke(app, 1, "reference", {"section": "instructions"})
    assert result["instructions"].startswith(load_prompt_file().strip())
    assert result["instructions"].endswith(operational_suffix().strip())
    assert "## Execution" in result["instructions"]
    assert "## MCP" in result["instructions"]
    assert "## App" in result["instructions"]
    assert result["response_preferences"] == "STYLE_ONE"
    assert _invoke(app, 2, "get_agent_instructions", {})["response_preferences"] == ""
