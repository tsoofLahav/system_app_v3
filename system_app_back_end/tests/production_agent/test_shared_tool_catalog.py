from features.ai_actions.services.tool_catalog import TOOL_DEFS, execute_tool
from features.automations.services.review_tracking import topic_review_state
from features.change_review.lifecycle import finish_lifecycle
from features.change_review.pending_reviews import build_hunks, upsert_pending_from_proposals
from infrastructure.persistence.models import AgentPendingReview, File, Topic, Workspace, db
from tests.production_agent.test_create_file_review import database


def call(name, mode="review", /, **args):
    return execute_tool(name, args, workspace_id=1, apply_mode=mode)


def test_adapter_browses_and_writes_through_shared_catalog(database):
    assert len({schema["name"] for schema in TOOL_DEFS}) == len(TOOL_DEFS)
    db.session.add_all([Workspace(id=2, name="Other"),
                        Topic(id=2, workspace_id=2, name="Other notes"),
                        Topic(id=3, workspace_id=1, name="Home")])
    db.session.flush()

    preview = call("create_topic", "notify_only", name="Preview", topic_type_id=None)
    assert not preview["applied"]
    assert Topic.query.filter_by(name="Preview").count() == 0

    result = call("create_topic_type", "direct_apply", name="Projects", name_he="פרויקטים")
    type_id = result["topic_type"]["id"]
    assert call("create_topic_type", "direct_apply", name="Projects", name_he="עבודה").get("error")
    assert call("set_topic_type", "direct_apply", topic_id=3, topic_type_id=type_id).get("error")
    assert call("open_topic", topic_id=2).get("error")

    topic_type = db.session.get(Topic, 1)
    topic_type.is_template = True
    from infrastructure.persistence.models import TopicType
    db.session.get(TopicType, type_id).template_topic_id = topic_type.id
    created = call("create_topic", "direct_apply", name="New Project", topic_type_id=type_id)
    topic_id = created["topic"]["id"]
    assert call("open_topic", topic_id=topic_id)["files"][0]["name"] == "Source"
    assert call("find_topic", name="project")["topics"][0]["id"] == topic_id


def test_move_review_with_text_applies_once_and_checks_destination(database):
    destination = Topic(workspace_id=1, name="Destination")
    db.session.add(destination)
    db.session.flush()
    move = call("move_file", file_id=1, topic_id=destination.id)
    text = call("rewrite_file", file_id=1, document_text="Updated content")
    review_id, = upsert_pending_from_proposals(
        workspace_id=1, run_key="run", proposed_changes=[text, move],
    )
    row = db.session.get(AgentPendingReview, review_id)
    state = topic_review_state(db.session.get(Topic, 1))
    assert state["files"][0]["operation"] == "moved"
    assert state["files"][0]["review_id"] == review_id
    assert db.session.get(File, 1).topic_id == 1
    decisions = [{"hunk_id": item["id"], "choice": "accept"}
                 for item in build_hunks(row.old_agent_text, row.new_agent_text)]

    from datetime import datetime
    destination.archived_at = datetime.utcnow()
    assert finish_lifecycle(review_id, 1, decisions)[1] == 409
    destination.archived_at = None
    assert finish_lifecycle(review_id, 1, decisions)[1] == 200
    db.session.commit()
    file = db.session.get(File, 1)
    assert file.topic_id == destination.id
    assert "Updated content" in file.document_json
    assert finish_lifecycle(review_id, 1, decisions)[1] == 404
