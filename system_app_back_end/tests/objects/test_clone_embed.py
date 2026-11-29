"""Clones have independent storage and atomically placed pointers."""
import pytest
from flask import Flask
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.ext.compiler import compiles
from infrastructure.persistence.models import (db, Workspace, Topic, File, ObjectEmbed, InformationPiece,
                    TaskList, Task, View, ViewTaskMembership, Tag, EntityTag, Link)
from application.registration import register_blueprints
from features.catalog.clone_topic_content import clone_topic_content
from features.documents.services.document_marker_text import embed_ids_in_text
from features.change_review.pending_reviews import archive_copy_of_document
from features.embedded_items.create_embed import create_embed_in_file


@compiles(JSONB, "sqlite")
def sqlite_jsonb(element, compiler, **kw):
    return "JSON"


@pytest.fixture
def client():
    app = Flask(__name__)
    app.config.update(TESTING=True, SQLALCHEMY_DATABASE_URI="sqlite://")
    db.init_app(app)
    register_blueprints(app)
    with app.app_context():
        for model in (Workspace, Topic, File, InformationPiece, TaskList,
                      ObjectEmbed, Task, View, ViewTaskMembership, Tag, EntityTag, Link):
            model.__table__.create(db.engine)
        db.session.add_all([Workspace(id=1, name="Test"), Topic(id=1, workspace_id=1, name="One"),
                            Topic(id=2, workspace_id=1, name="Two"),
                            File(id=1, topic_id=1, name="Source"), File(id=2, topic_id=2, name="Destination")])
        db.session.commit()
        yield app.test_client()
        db.session.remove()


def paste(client, source_id, **overrides):
    data = {"source_object_id": source_id, "block_index": 0,
            "base_revision": db.session.get(File, 2).content_revision}
    data.update(overrides)
    return client.post('/files/2/objects/clone', json=data)


def test_info_independent_and_reads_current_source(client):
    source = create_embed_in_file(db.session.get(File, 1), type_="info", title="Title", body="☐ Task\n• Item", payload={"look": "ruled"})
    info = db.session.get(InformationPiece, source.information_id)
    info.metadata_ = {"body_spans": [{"start": 0, "end": 6, "bold": True}]}
    db.session.add(Tag(id=1, workspace_id=1, name="Tag"))
    db.session.add(EntityTag(tag_id=1, entity_type="object", entity_id=source.id))
    db.session.commit()
    original_doc = db.session.get(File, 1).document_json
    first = paste(client, source.id)
    assert first.status_code == 201
    copied = first.get_json()
    assert copied['id'] != source.id and copied['information_id'] != info.id
    assert copied['information']['body'] == info.body
    assert copied['information']['metadata'] == info.metadata_
    assert copied['payload'] == source.payload
    assert copied['tags'][0]['id'] == 1
    assert f'[INFO id="{copied["id"]}"]' in db.session.get(File, 2).document_json
    info.body = "Changed after copying pointer"
    db.session.commit()
    second = paste(client, source.id).get_json()
    assert second['id'] != copied['id']
    assert second['information']['body'] == info.body
    assert db.session.get(InformationPiece, copied['information_id']).body == "☐ Task\n• Item"
    assert db.session.get(File, 1).document_json == original_doc


@pytest.mark.parametrize('type_,payload,tag', [
    ('image', {'url': '/images/a.png', 'width': .5, 'look': 'frame'}, 'IMAGE'),
    ('table', {'rows': [[{'text': 'Hello'}]], 'look': 'lined'}, 'TABLE'),
    ('graph', {'rows': [[{'text': 'X'}], [{'text': '2'}]], 'chart': {'enabled': True, 'chartType': 'bar'}}, 'GRAPH'),
])
def test_payload_objects(client, type_, payload, tag):
    source = create_embed_in_file(db.session.get(File, 1), type_=type_, payload=payload)
    db.session.commit()
    response = paste(client, source.id)
    assert response.status_code == 201
    clone = response.get_json()
    assert clone['payload'] == source.payload
    assert f'[{tag} id="{clone["id"]}"]' in db.session.get(File, 2).document_json


def test_task_ids_styles_and_memberships(client):
    source = create_embed_in_file(db.session.get(File, 1), type_="task_list", title="Work")
    task = Task(task_list_id=source.task_list_id, title="Do it", status="active", title_spans=[{'start': 0, 'end': 2, 'bold': True}])
    db.session.add(task)
    db.session.flush()
    db.session.add(View(id=1, workspace_id=1, name="Today"))
    db.session.add(ViewTaskMembership(view_id=1, task_id=task.id, section_name="Work", order_index=3, topic_order_index=4, topic_key="topic_1"))
    db.session.commit()
    response = paste(client, source.id)
    assert response.status_code == 201
    clone = response.get_json()
    copied = clone['tasks'][0]
    assert clone['task_list_id'] != source.task_list_id
    assert clone['task_list']['title'] == "Work"
    assert copied['id'] != task.id and copied['status'] == 'active'
    assert copied['title_spans'] == task.title_spans
    membership = ViewTaskMembership.query.filter_by(task_id=copied['id']).one()
    assert (membership.view_id, membership.topic_key, membership.order_index) == (1, 'topic_2', 4)
    db.session.get(Task, copied['id']).title = 'Changed copy'
    db.session.commit()
    assert task.title == 'Do it'


def test_invalid_requests_create_nothing(client):
    source = create_embed_in_file(db.session.get(File, 1), type_='info')
    db.session.commit()
    before = ObjectEmbed.query.count()
    assert paste(client, 9999).status_code == 404
    assert paste(client, source.id, base_revision=0).status_code == 409
    assert paste(client, source.id, block_index=-1).status_code == 400
    db.session.get(Topic, 2).workspace_id = 2
    db.session.commit()
    assert paste(client, source.id).status_code == 400
    assert ObjectEmbed.query.count() == before


def test_document_copies_keep_the_callers_diagram_and_tag_policy(client):
    live = db.session.get(File, 1)
    source = create_embed_in_file(live, type_="info", title="Source", body="Content")
    source.diagram_x, source.diagram_y = 12.5, 42.0
    db.session.get(InformationPiece, source.information_id).metadata_ = {"format": ["bold"]}
    db.session.add(Tag(id=1, workspace_id=1, name="Tagged"))
    db.session.add(EntityTag(tag_id=1, entity_type="object", entity_id=source.id))

    clone_topic_content(db.session.get(Topic, 2), db.session.get(Topic, 1))
    copied = File.query.filter_by(topic_id=2, name=live.name).one()
    archived = archive_copy_of_document(
        live_file=live, old_document_json=live.document_json, archive_name="Before review",
    )

    copies = [ObjectEmbed.query.filter_by(file_id=file.id).one() for file in (copied, archived)]
    assert len({source.id, *(item.id for item in copies)}) == 3
    assert len({source.information_id, *(item.information_id for item in copies)}) == 3
    for file, item in zip((copied, archived), copies):
        assert embed_ids_in_text(file.document_json) == {item.id}
        assert db.session.get(InformationPiece, item.information_id).metadata_ == {"format": ["bold"]}
    assert (copies[0].diagram_x, copies[0].diagram_y) == (12.5, 42.0)
    assert (copies[1].diagram_x, copies[1].diagram_y) == (None, None)
    assert EntityTag.query.filter_by(entity_type="object", entity_id=copies[0].id).count() == 1
    assert EntityTag.query.filter_by(entity_type="object", entity_id=copies[1].id).count() == 0


def test_document_copies_keep_task_title_styles_without_copying_view_memberships(client):
    live = db.session.get(File, 1)
    source = create_embed_in_file(live, type_="task_list", title="Work")
    styles = [{"start": 0, "end": 2, "bold": True}]
    task = Task(task_list_id=source.task_list_id, title="Do it", title_spans=styles)
    view = View(id=1, name="Now", workspace_id=1)
    db.session.add_all([task, view])
    db.session.flush()
    db.session.add(ViewTaskMembership(task_id=task.id, view_id=view.id))

    clone_topic_content(db.session.get(Topic, 2), db.session.get(Topic, 1))
    copied = File.query.filter_by(topic_id=2, name=live.name).one()
    archived = archive_copy_of_document(
        live_file=live, old_document_json=live.document_json, archive_name="Before review",
    )

    for document in (copied, archived):
        embedded = ObjectEmbed.query.filter_by(file_id=document.id).one()
        copied_task = Task.query.filter_by(task_list_id=embedded.task_list_id).one()
        assert copied_task.id != task.id
        assert copied_task.title_spans == styles
        assert copied_task.title_spans is not task.title_spans
        assert ViewTaskMembership.query.filter_by(task_id=copied_task.id).count() == 0
