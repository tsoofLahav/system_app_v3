from unittest.mock import patch
import pytest
from flask import current_app
from features.ai_actions.services.tool_catalog import execute_tool, TOOL_DEFS
from features.system_guide.routes import guide_bp
from infrastructure.persistence.models import (
    db,
    Topic,
    File,
    Workspace,
    AiAction,
    Automation,
    SystemGuideReview,
)
from infrastructure.mcp_adapter.server import _invoke
from tests.production_agent.test_create_file_review import database


def call(n, mode="direct_apply", **data):
    r = execute_tool(n, data, workspace_id=1, apply_mode=mode)
    assert "error" not in r, r
    return r.get("result", r)


def decide(id, choice):
    with patch("features.system_guide.routes.default_workspace_id", return_value=1):
        return current_app.test_client().post(
            f"/system-guide/reviews/{id}", json={"decision": choice}
        )


def test_management(database):
    typ = call("manage_topic_types", action="create", name="Work", name_he="עבודה")
    before = call(
        "create_topic", name="Before", topic_type_id=typ["id"], color="#112233"
    )["topic"]
    template = call(
        "manage_templates", action="create", topic_type_id=typ["id"], name="Notes"
    )["files"][0]
    assert template["template_slot"]
    oid = call(
        "create_object", file_id=template["id"], type="info", title="Sample", body="One"
    )["object_id"]
    obj = call("get_object", object_id=oid)
    call("update_object", object_id=oid, body="Two", base_revision=obj["base_revision"])
    assert call("get_object", object_id=oid)["object"]["information"]["body"] == "Two"
    assert not call("open_topic", topic_id=before["id"])["files"]
    copy = call("duplicate_object", file_id=1, object_id=oid, base_revision=1)
    assert copy["object"]["id"] != oid
    after = call("create_topic", name="After", topic_type_id=typ["id"])["topic"]
    assert call("open_topic", topic_id=after["id"])["files"]
    call("update_topic", topic_id=after["id"], color="#221144", icon="🌱")
    assert call("open_topic", topic_id=after["id"])["topic"]["icon"] == "🌱"
    db.session.add(Workspace(id=2, name="Other"))
    db.session.flush()
    assert "error" in execute_tool(
        "get_object", {"object_id": oid}, workspace_id=2, apply_mode="direct_apply"
    )
    assert "error" in execute_tool(
        "update_topic",
        {"topic_id": 1, "name": "no"},
        workspace_id=1,
        apply_mode="direct_apply",
        scope={"_automation_run": True},
    )


def test_tasks(database):
    oid = call("create_object", file_id=1, type="task_list", title="A", body="")[
        "object_id"
    ]
    v = call("views", action="create", name="Daily")
    t = call(
        "manage_tasks",
        action="create",
        object_id=oid,
        view_id=v["id"],
        title="Hello",
        status="pending",
    )
    assert t["status"] == "pending"
    opened = call("open_file", file_id=1)
    assert opened["object_extras"][0]["tasks"][0]["task_id"] == t["id"]
    assert call("views", action="get", view_id=v["id"])["tasks"][0]["title"] == "Hello"
    call(
        "manage_tasks",
        action="update",
        task_id=t["id"],
        base_revision=t["revision"],
        status="done",
    )
    assert "error" in execute_tool(
        "manage_tasks",
        dict(
            action="update", task_id=t["id"], base_revision=t["revision"], title="old"
        ),
        workspace_id=1,
        apply_mode="direct_apply",
    )


def test_config_review(database):
    current_app.register_blueprint(guide_bp)
    settings = dict(name="Sample", name_he="דוגמה", prompt="test")
    args = dict(action="create", settings=settings)
    assert call("manage_ai_actions", "notify_only", **args)["status"] == "preview"
    assert not SystemGuideReview.query.count()
    result = _invoke(current_app._get_current_object(), 1, "manage_ai_actions", args)
    assert result["status"] == "pending_review" and not AiAction.query.count()
    assert decide(result["review_id"], "reject").status_code == 200
    id = call("manage_ai_actions", **args)["review_id"]
    db.session.commit()
    assert decide(id, "accept").status_code == 200
    assert AiAction.query.one().prompt == "test"
    assert decide(id, "accept").status_code == 404
    auto = call(
        "manage_automations",
        action="create",
        settings=dict(name="Morning", name_he="בוקר", enabled=False, steps=[]),
    )
    db.session.commit()
    assert not Automation.query.count()
    assert decide(auto["review_id"], "accept").status_code == 200
    a = Automation.query.one()
    id = call("manage_automations", action="run", automation_id=a.id)["review_id"]
    db.session.commit()
    with patch("features.automations.routes.automations.run_automation") as run:
        run.return_value.to_dict.return_value = {"id": 4}
        assert decide(id, "accept").status_code == 200
        assert decide(id, "accept").status_code == 404
        run.assert_called_once()


def test_format(database):
    text = '##כותרת\n**שלום** <color value="#29866B">😀</color> <u>word</u> ~~cut~~'
    call("rewrite_file", file_id=1, document_text=text)
    body = db.session.get(File, 1).document_json
    assert "## כותרת\n\n**שלום** ⟦color:#29866B⟧😀⟦/color⟧ ¬word¬ ~cut~" in body
    assert (
        '<color value="#29866B">😀</color>'
        in call("open_file", file_id=1)["document_plain"]
    )


def test_links_review_and_stale_changes(database):
    current_app.register_blueprint(guide_bp)
    src, dst = [
        call(
            "create_object",
            file_id=1,
            type="info",
            title=name,
            body="repeat repeat end",
        )["object_id"]
        for name in ("a", "b")
    ]
    args = dict(action="description", source_object_id=src, target_object_id=dst)
    err = execute_tool(
        "connect", {**args, "text": "repeat"}, workspace_id=1, apply_mode="direct_apply"
    )
    assert len(err["matches"]) == 2
    call("connect", **args, text="end")
    link = call("connect", action="list", source_object_id=src)[0]
    result = call("connect", action="remove", link_id=link["id"])
    db.session.commit()
    assert decide(result["review_id"], "accept").status_code == 200
    assert not call("connect", action="list", source_object_id=src)
    result = call("update_topic", "review", topic_id=1, name="Proposed")
    call("update_topic", topic_id=1, name="Concurrent")
    db.session.commit()
    assert decide(result["review_id"], "accept").status_code == 409
    assert db.session.get(Topic, 1).name == "Concurrent"


def test_mcp_template_and_task_removal(database):
    app = current_app._get_current_object()

    def mcp(n, **d):
        r = _invoke(app, 1, n, d)
        assert "error" not in r, r
        return r.get("result", r)

    assert set(mcp("reference", section="tools")["catalog"]) == {
        t["name"] for t in TOOL_DEFS
    }
    typ = mcp("manage_topic_types", action="create", name="Reading", name_he="קריאה")
    f = mcp("manage_templates", action="create", topic_type_id=typ["id"], name="Book")[
        "files"
    ][0]
    mcp(
        "rewrite_file",
        file_id=f["id"],
        base_revision=f["base_revision"],
        document_text="## Title",
    )
    assert mcp("open_file", file_id=f["id"])["document_plain"] == "## Title"
    oid = mcp(
        "create_object",
        file_id=1,
        base_revision=1,
        type="task_list",
        title="Tasks",
        body="",
    )["object_id"]
    mcp("manage_tasks", action="create", title="Keep", object_id=oid)
    doc = mcp("open_file", file_id=1)
    edited = "\n".join(x for x in doc["document_plain"].splitlines() if "Keep" not in x)
    proposal = mcp(
        "rewrite_file",
        file_id=1,
        base_revision=doc["base_revision"],
        document_text=edited,
    )
    assert proposal["status"] == "pending_review"
    assert len(mcp("manage_tasks", action="list", object_id=oid)) == 1


@pytest.mark.parametrize("kind", ["task_list", "image", "table"])
def test_cloning_existing_embeds(database, kind):
    from features.embedded_items.create_embed import create_embed_in_file

    f = db.session.get(File, 1)
    source = create_embed_in_file(
        f,
        type_=kind,
        title="Copy",
        body="",
        payload={"url": "/images/sample.png"} if kind == "image" else {},
    )
    if kind == "task_list":
        call("manage_tasks", action="create", object_id=source.id, title="Read")
    copy = call(
        "duplicate_object",
        object_id=source.id,
        file_id=1,
        base_revision=f.content_revision,
    )["object"]
    assert copy["id"] != source.id
    if kind == "image":
        assert copy["payload"]["url"] == "/images/sample.png"
    if kind == "task_list":
        assert copy["task_list_id"] != source.task_list_id
        assert (
            call("manage_tasks", action="list", object_id=copy["id"])[0]["title"]
            == "Read"
        )


def test_runner_persists_configuration_proposal(database):
    from features.ai_actions.services import runner

    args = {
        "action": "create",
        "settings": {"name": "Read", "name_he": "קריאה", "prompt": "test"},
    }
    with (
        patch.object(runner, "system_prompt_for_workspace", return_value="test"),
        patch.object(runner, "_model_for_workspace", return_value="test"),
        patch.object(runner, "create_conversation", return_value="test"),
        patch.object(runner, "delete_conversation"),
        patch.object(runner, "create_response", return_value={}),
        patch.object(
            runner,
            "function_calls_from_response",
            side_effect=[
                [{"name": "manage_ai_actions", "arguments": args, "call_id": "one"}],
                [],
            ],
        ),
        patch.object(runner, "output_text_from_response", return_value="Review"),
    ):
        result = runner.run_agent(
            prompt="Create", workspace_id=1, scope={}, apply_mode="direct_apply"
        )
    assert result["guide_review_ids"] == [SystemGuideReview.query.one().id]
    assert not AiAction.query.count()


def test_bring_file_modes_and_mcp(database):
    current_app.register_blueprint(guide_bp)
    workspace = db.session.get(Workspace, 1)
    assert call("bring_file", "notify_only", file_id=1)["status"] == "preview"
    assert not SystemGuideReview.query.count()
    pending = call("bring_file", "review", file_id=1)
    assert not workspace.home_visit_file_ids
    db.session.commit()
    assert decide(pending["review_id"], "accept").status_code == 200
    db.session.expire_all()
    assert workspace.home_visit_file_ids == workspace.home_canvas_file_ids == [1]
    assert db.session.get(File, 1).topic_id == 1
    assert not _invoke(current_app, 1, "bring_file", {"file_id": 1})["result"]["added"]


def test_bring_file_restrictions(database):
    db.session.add(Workspace(id=2, name="Other"))
    db.session.commit()
    for w, args, scope in [
        (2, {"file_id": 1}, {}),
        (1, {"file_id": True}, {}),
        (1, {"file_id": 1}, {"_draft_file_ids": {1}}),
        (1, {"file_id": 1}, {"_automation_run": True, "topic_ids": []}),
    ]:
        assert "error" in execute_tool("bring_file", args, workspace_id=w,
                                       apply_mode="direct_apply", scope=scope)
    topic = db.session.get(Topic, 1)
    topic.is_template = True
    db.session.flush()
    assert "error" in execute_tool("bring_file", {"file_id": 1}, workspace_id=1,
                                   apply_mode="direct_apply")
    assert not db.session.get(Workspace, 1).home_visit_file_ids


def test_agent_projects_existing_file_to_home(database):
    from flask import Blueprint
    from features.ai_actions.services import runner
    from features.home_workspace.routes import register_home_routes

    bp = Blueprint("home_test", __name__)
    register_home_routes(bp)
    current_app.register_blueprint(bp)
    with (
        patch.object(runner, "system_prompt_for_workspace", return_value="test"),
        patch.object(runner, "create_conversation", return_value="test"),
        patch.object(runner, "delete_conversation"),
        patch.object(runner, "create_response", return_value={}) as response,
        patch.object(runner, "function_calls_from_response", side_effect=[
            [{"name": "bring_file", "arguments": {"file_id": 1}, "call_id": "one"}], []
        ]),
        patch.object(runner, "output_text_from_response", return_value="Done"),
    ):
        result = runner.run_agent(prompt="שדר את המסמך לעמוד הראשי", workspace_id=1,
                                  scope={}, model_override="test", apply_mode="direct_apply")
    assert "bring_file" in {t["name"] for t in response.call_args_list[0].kwargs["tools"]}
    assert result["applied"]
    payload = current_app.test_client().get("/home-visits?workspace_id=1").get_json()
    assert payload["file_ids"] == payload["canvas_order"] == [1]
    assert File.query.one().topic_id == 1


def test_se_style_round_trip(database):
    text = '<span data-se="b,size=19.5,#cc3366">שלום </span>עולם'
    call("rewrite_file", file_id=1, document_text=text)
    assert '⟦style:b,size=19.5,#cc3366⟧שלום ⟦/style⟧עולם' in db.session.get(File, 1).document_json
    assert text in call("open_file", file_id=1)["document_plain"]
