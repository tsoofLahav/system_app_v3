"""Home visit membership on the workspace."""

from flask import Flask
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.ext.compiler import compiles
from infrastructure.persistence.models import File, Topic, Workspace, db
from features.home_workspace import home_visits
from features.catalog.topics_routes import topics_bp


def test_home_topic_name_is_case_insensitive():
    assert home_visits.is_home_topic(Topic(name="Home", workspace_id=1))
    assert home_visits.is_home_topic(Topic(name="HOME", workspace_id=1))
    assert not home_visits.is_home_topic(Topic(name="Work", workspace_id=1))
    assert not home_visits.is_home_topic(None)


@compiles(JSONB, "sqlite")
def jsonb_sqlite(type_, compiler, **kw):
    return "JSON"


def test_translated_home_is_found_and_repaired_by_daily_anchor():
    app = Flask(__name__)
    app.config.update(SQLALCHEMY_DATABASE_URI="sqlite://", TESTING=True)
    db.init_app(app)
    app.register_blueprint(topics_bp)
    with app.app_context():
        db.create_all()
        db.session.add(Workspace(id=1, name="Personal"))
        db.session.add(Topic(id=1, workspace_id=1, name="בית", color="#6366F1"))
        db.session.add(Topic(id=2, workspace_id=1, name="Other"))
        db.session.add(File(id=1, topic_id=1, name="Journal", document_json="{}", meta={"automation_anchor": "daily"}))
        db.session.add(File(id=2, topic_id=2, name="Copied journal", document_json="{}", meta={"automation_anchor": "daily"}))
        db.session.commit()

        home = db.session.get(Topic, 1)
        assert home_visits.is_home_topic(home)
        assert not home_visits.is_home_topic(db.session.get(Topic, 2))
        response = app.test_client().get("/topics?workspace_id=1")
        assert response.status_code == 200
        db.session.expire_all()
        assert db.session.get(Topic, 1).name == "Home"
        assert db.session.get(Topic, 1).color is None
        db.session.remove()
        db.drop_all()


def test_translated_home_without_daily_anchor_uses_house_icon():
    app = Flask(__name__)
    app.config.update(SQLALCHEMY_DATABASE_URI="sqlite://", TESTING=True)
    db.init_app(app)
    with app.app_context():
        db.create_all()
        db.session.add(Workspace(id=1, name="Personal"))
        db.session.add(Topic(id=1, workspace_id=1, name="בית", icon="🏠"))
        db.session.add(Topic(id=2, workspace_id=1, name="Other", icon="🏠"))
        db.session.commit()

        assert home_visits.is_home_topic(db.session.get(Topic, 1))
        assert not home_visits.is_home_topic(db.session.get(Topic, 2))
        home_visits.restore_home_topic(1)
        db.session.commit()
        assert db.session.get(Topic, 1).name == "Home"
        db.session.remove()
        db.drop_all()


def test_visit_ids_dedupe_and_skip_junk():
    workspace = Workspace(name="Default")
    workspace.home_visit_file_ids = [3, "3", 7, "x", None]
    assert home_visits.visit_ids_of(workspace) == [3, 7]


def test_canvas_ids_dedupe_and_skip_junk():
    workspace = Workspace(name="Default")
    workspace.home_canvas_file_ids = [1, "1", 99, "x", None]
    assert home_visits.canvas_ids_of(workspace) == [1, 99]


def test_set_canvas_ids_dedupes_and_keeps_order():
    workspace = Workspace(name="Default")
    assert home_visits.set_canvas_ids(workspace, [99, 1, 99, 2]) == [99, 1, 2]
    assert home_visits.canvas_ids_of(workspace) == [99, 1, 2]


def test_versioned_home_write_replays_receipt_without_overwriting_newer_state():
    from features.documents.routes.files import files_bp
    from infrastructure.persistence.models import WriteReceipt

    app = Flask(__name__)
    app.config.update(SQLALCHEMY_DATABASE_URI="sqlite://", TESTING=True)
    db.init_app(app)
    app.register_blueprint(files_bp)
    with app.app_context():
        db.create_all()
        db.session.add(Workspace(id=1, name="Personal"))
        db.session.add(Topic(id=1, workspace_id=1, name="Home"))
        db.session.add(Topic(id=2, workspace_id=1, name="Other"))
        db.session.add(File(id=42, topic_id=2, name="Visit"))
        db.session.commit()
        client = app.test_client()
        assert client.get("/home-visits?workspace_id=1").json["revision"] == 1

        add = {
            "workspace_id": 1, "base_revision": 1, "operation_id": "a" * 32,
            "file_ids": [42], "canvas_order": [42],
        }
        first = client.put("/home-visits", json=add)
        assert first.status_code == 200
        assert first.json["revision"] == 2
        assert first.json["operation_id"] == add["operation_id"]

        stale = client.put("/home-visits", json={**add, "operation_id": "b" * 32, "file_ids": []})
        assert stale.status_code == 409
        assert stale.json["current"]["file_ids"] == [42]
        assert stale.json["current"]["revision"] == 2
        remove = {
            **add, "base_revision": 2, "operation_id": "b" * 32,
            "file_ids": [], "canvas_order": [],
        }
        assert client.put("/home-visits", json=remove).json["revision"] == 3
        assert client.put("/home-visits", json=add).json == first.json
        assert client.put("/home-visits", json={**add, "file_ids": []}).status_code == 400
        assert client.get("/home-visits?workspace_id=1").json == {
            "file_ids": [], "canvas_order": [], "revision": 3,
        }
        assert WriteReceipt.query.count() == 2
        db.session.remove()
        db.drop_all()
