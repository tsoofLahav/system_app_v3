"""Archive applies directly or becomes a document lifecycle proposal."""

from unittest.mock import patch

import pytest
from flask import Flask
from sqlalchemy.ext.compiler import compiles
from sqlalchemy.dialects.postgresql import JSONB

from infrastructure.persistence.models import db, Workspace, Topic, File, AgentPendingReview
from features.documents.services.document_v3 import empty_document_json
from features.ai_actions.services import runner
from features.ai_actions.services.archive_file_tool import archive_file_tool


@compiles(JSONB, "sqlite")
def jsonb_sqlite(type_, compiler, **kw):
    return "JSON"


@pytest.fixture
def database():
    app = Flask(__name__)
    app.config.update(SQLALCHEMY_DATABASE_URI="sqlite://", TESTING=True)
    db.init_app(app)
    with app.app_context():
        db.create_all()
        db.session.add(Workspace(id=1, name="Personal"))
        db.session.add(Topic(id=1, workspace_id=1, name="Notes"))
        db.session.add(File(id=1, topic_id=1, name="Doc", document_json=empty_document_json()))
        db.session.commit()
        yield
        db.session.remove()
        db.drop_all()


def test_archive_file_tool_archives_and_drops_pending_review(database):
    db.session.add(
        AgentPendingReview(
            file_id=1, workspace_id=1, topic_id=1,
            old_agent_text="old", new_agent_text="new",
        )
    )
    db.session.commit()

    result = archive_file_tool(
        file_id=1, scope={"workspace_id": 1}, write_mode="direct_apply"
    )
    assert result["applied"] is True

    file = db.session.get(File, 1)
    assert file.archived_at is not None
    assert AgentPendingReview.query.filter_by(file_id=1).first() is None


def test_archive_file_tool_notify_only_does_nothing(database):
    result = archive_file_tool(
        file_id=1, scope={"workspace_id": 1}, write_mode="notify_only"
    )
    assert result["applied"] is False
    assert db.session.get(File, 1).archived_at is None


def test_review_mode_run_proposes_archive_until_approved(database):
    with (
        patch.object(runner, "system_prompt_for_workspace", return_value="test"),
        patch.object(runner, "_model_for_workspace", return_value="test"),
        patch.object(runner, "create_conversation", return_value="conv-1"),
        patch.object(runner, "delete_conversation"),
        patch.object(runner, "create_response", return_value={}),
        patch.object(
            runner,
            "function_calls_from_response",
            side_effect=[
                [
                    {
                        "name": "archive_file",
                        "arguments": {"file_id": 1},
                        "call_id": "1",
                    }
                ],
                [],
            ],
        ),
        patch.object(runner, "output_text_from_response", return_value="Done"),
    ):
        result = runner.run_agent(
            prompt="Archive it",
            workspace_id=1,
            scope={},
            apply_mode="review",
            commit=False,
        )

    assert result["status"] == "ok"
    db.session.commit()
    db.session.expire_all()
    assert db.session.get(File, 1).archived_at is None
    from features.change_review.lifecycle import finish_lifecycle
    review_id, = result["lifecycle_review_ids"]
    outcome, status = finish_lifecycle(review_id, 1, [])
    assert status == 200 and outcome["ok"]
    db.session.commit()
    assert db.session.get(File, 1).archived_at is not None


def test_archive_http_previews_original_and_never_merges_text(database):
    from flask import Blueprint, current_app
    from features.change_review.routes import register_review_routes
    from features.documents.services.document_marker_text import wrap_editor_text
    bp = Blueprint("review_test", __name__)
    register_review_routes(bp)
    current_app.register_blueprint(bp)
    file = db.session.get(File, 1)
    original = file.document_json = wrap_editor_text("Original page")
    db.session.flush()
    row = AgentPendingReview(file_id=1, workspace_id=1, topic_id=1,
        lifecycle={"kind": "archived", "source_topic_id": 1, "base_revision": file.content_revision},
        old_agent_text="Original page", new_agent_text="Unrelated replacement")
    db.session.add(row)
    db.session.commit()
    client = current_app.test_client()
    path = f"/document-reviews/{row.id}"
    data = client.get(path).json['pending']
    assert data['hunks'] == [] and 'Original page' in data['old_agent_text']
    assert data['new_agent_text'] == ''
    assert client.post(path + '/finish', json={'decisions': []}).status_code == 200
    assert file.archived_at and file.document_json == original
    assert client.post(path + '/finish', json={'decisions': []}).status_code == 404
