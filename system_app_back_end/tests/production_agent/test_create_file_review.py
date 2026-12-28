"""Create-file review drafts are hidden until acceptance."""

from unittest.mock import patch

import pytest
from flask import Flask
from sqlalchemy.ext.compiler import compiles
from sqlalchemy.dialects.postgresql import JSONB

from infrastructure.persistence.models import db, Workspace, Topic, File, AgentPendingReview
from features.documents.services.document_v3 import empty_document_json
from features.ai_actions.services import runner
from features.change_review.lifecycle import finish_lifecycle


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
        db.session.add(File(id=1, topic_id=1, name="Source", document_json=empty_document_json()))
        db.session.commit()
        yield
        db.session.remove()
        db.drop_all()


def test_review_draft_can_be_filled_and_accepted_once(database):
    stage = 0

    def function_calls(_):
        nonlocal stage
        stage += 1
        if stage == 1:
            return [
                {"name": "create_topic", "arguments": {"name": "Catalog change", "topic_type_id": None}, "call_id": "topic"},
                {"name": "create_file", "arguments": {"topic_id": 1, "name": "Split A"}, "call_id": "file"},
            ]
        if stage == 2:
            draft = File.query.filter_by(name="Split A").one()
            return [
                {"name": "rewrite_file", "arguments": {"file_id": draft.id, "document_text": "Draft content."}, "call_id": "fill"},
                {"name": "create_object", "arguments": {"file_id": draft.id, "type": "info", "title": "Draft card", "body": "Card content"}, "call_id": "object"},
            ]
        return []

    with (
        patch.object(runner, "system_prompt_for_workspace", return_value="test"),
        patch.object(runner, "_model_for_workspace", return_value="test"),
        patch.object(runner, "create_conversation", return_value="conv-1"),
        patch.object(runner, "delete_conversation"),
        patch.object(runner, "create_response", return_value={}),
        patch.object(runner, "function_calls_from_response", side_effect=function_calls),
        patch.object(runner, "output_text_from_response", return_value="Done"),
    ):
        result = runner.run_agent(prompt="Split it out", workspace_id=1, scope={}, apply_mode="review")

    assert result["status"] == "ok"
    assert not Topic.query.filter_by(name="Catalog change").count()
    assert result["guide_review_ids"]
    assert File.query.filter_by(name="Split A").count() == 0
    review_id, = result["lifecycle_review_ids"]
    review = db.session.get(AgentPendingReview, review_id)
    assert review.file_id is None
    assert "Draft content." in review.new_agent_text
    assert "Card content" in review.new_agent_text

    from features.automations.services.review_tracking import topic_review_state
    from features.automations.services.section_windows import review_status
    from infrastructure.persistence.models import Automation, AutomationRun
    entry = topic_review_state(db.session.get(Topic, 1))["files"][0]
    assert entry["review_id"] == review_id and entry["id"] is None
    automation = Automation(workspace_id=1, name="Review drafts", scope={"kind": "topic", "topic_id": 1})
    db.session.add(automation)
    db.session.flush()
    db.session.add(AutomationRun(
        automation_id=automation.id, status="completed",
        result={"steps": [{"pending_review_ids": [review_id]}]},
    ))
    db.session.flush()
    status = review_status(automation)
    assert status["has_pending_review"]
    assert status["topics"][0]["files"][0] == entry

    outcome, status = finish_lifecycle(review_id, 1, [])
    assert status == 200
    db.session.commit()
    from features.documents.services.document_agent_text import load_objects_by_id
    file = db.session.get(File, outcome["file_id"])
    assert "Draft content." in file.document_json
    assert len(load_objects_by_id(file.id)) == 1
    assert finish_lifecycle(review_id, 1, [])[1] == 404
    assert File.query.filter_by(name="Split A").count() == 1


def test_partial_draft_keeps_only_selected_rows_and_objects(database):
    from features.change_review.pending_reviews import review_payload
    from features.documents.services.document_agent_text import load_objects_by_id
    text = ('Keep\nOmit\n[TABLE id="91"]\nA\\tB\nC\\tD\n[/TABLE]\n'
            '[TASK_LIST id="92"]\nACTIVE:\n- [ ] Buy\n- [ ] Skip\nDONE:\n[/TASK_LIST]\n'
            '[INFO id="93"]\nUnwanted\n[/INFO]')
    row = AgentPendingReview(workspace_id=1, topic_id=1, new_agent_text=text,
        lifecycle={'kind': 'added', 'name': 'Partial', 'destination_topic_id': 1,
                   'snapshot': {'objects': [
                       {'id': 91, 'type': 'table', 'payload': {'rows': [
                           [{'text': 'A'}, {'text': 'B'}], [{'text': 'C'}, {'text': 'D'}]]}},
                       {'id': 92, 'type': 'task_list', 'tasks': [
                           {'id': 5, 'title': 'Buy', 'status': 'active'},
                           {'id': 6, 'title': 'Skip', 'status': 'active'}]},
                       {'id': 93, 'type': 'info', 'information': {'title': 'Unwanted'}}]}})
    db.session.add(row)
    db.session.flush()
    hunks = review_payload(row)['hunks']
    assert len(hunks) == 7
    decisions = [{'hunk_id': h['id'], 'choice': 'accept' if h['new_start'] in (1, 4, 9)
                  else 'reject'} for h in hunks]
    assert finish_lifecycle(row.id, 1, decisions[:-1])[1] == 409
    assert File.query.filter_by(name='Partial').count() == 0
    result, status = finish_lifecycle(row.id, 1, decisions)
    assert status == 200, result
    file = db.session.get(File, result['file_id'])
    assert 'Keep' in file.document_json and 'Omit' not in file.document_json
    objects = {obj['type']: obj for obj in load_objects_by_id(file.id).values()}
    assert set(objects) == {'table', 'task_list'}
    assert len(objects['table']['payload']['rows']) == 1
    assert [t['title'] for t in objects['task_list']['tasks']] == ['Buy']
