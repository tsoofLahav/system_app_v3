from types import SimpleNamespace
from unittest.mock import Mock, patch

import pytest
from flask import Flask

from features.catalog import topics_routes as routes


@pytest.mark.parametrize("count", [0, 2])
def test_archive_topic_only_processes_live_files_in_one_commit(count):
    topic = Mock(id=4, archived_at=None, is_template=False)
    topic.to_dict.return_value = {"id": 4}
    files = [SimpleNamespace(id=i) for i in range(count)]
    with Flask(__name__).app_context(), patch("features.information_boards.service.detach_topic"), patch.multiple(
        routes, get_or_404=Mock(return_value=topic), is_home_topic=Mock(return_value=False),
        is_system_topic=Mock(return_value=False), File=Mock(), db=Mock(), archive_file=Mock(),
    ):
        query = routes.File.query.filter_by
        query.return_value.all.return_value = files
        assert routes.archive_topic(4).status_code == 200
        query.assert_called_once_with(topic_id=4, archived_at=None)
        assert topic.archived_at is not None
        assert routes.archive_file.call_count == count
        for file in files:
            routes.archive_file.assert_any_call(file, when=topic.archived_at)
        routes.db.session.commit.assert_called_once_with()


@pytest.mark.parametrize("kind", ["home", "system", "template"])
def test_protected_topics_cannot_be_archived(kind):
    topic = SimpleNamespace(is_template=kind == "template", archived_at=None)
    with Flask(__name__).app_context(), patch("features.information_boards.service.detach_topic"), patch.multiple(
        routes, get_or_404=Mock(return_value=topic), is_home_topic=Mock(return_value=kind == "home"),
        is_system_topic=Mock(return_value=kind == "system"), db=Mock(),
    ):
        assert routes.archive_topic(4)[1] == 400
        assert topic.archived_at is None
        routes.db.session.commit.assert_not_called()


def test_archive_and_restore_one_file():
    from datetime import datetime
    from sqlalchemy.dialects.postgresql import JSONB
    from sqlalchemy.ext.compiler import compiles
    from infrastructure.persistence.models import File, Topic, Workspace, db
    from features.documents.routes.files import files_bp

    @compiles(JSONB, "sqlite")
    def json_type(*args, **kwargs):
        return "JSON"

    app = Flask(__name__)
    app.config.update(SQLALCHEMY_DATABASE_URI="sqlite://", TESTING=True)
    db.init_app(app)
    app.register_blueprint(routes.topics_bp)
    app.register_blueprint(files_bp)
    with app.app_context():
        db.create_all()
        old = datetime(2020, 1, 1)
        db.session.add_all([
            Workspace(id=1, name="Personal"),
            Topic(id=1, workspace_id=1, name="Home"),
            Topic(id=2, workspace_id=1, name="Work"),
            File(id=1, topic_id=1, name="Other"),
            File(id=2, topic_id=2, name="First"),
            File(id=3, topic_id=2, name="Second"),
            File(id=4, topic_id=2, name="Old", archived_at=old),
        ])
        db.session.commit()
        client = app.test_client()
        assert client.post("/topics/2/archive").status_code == 200
        stamp = db.session.get(Topic, 2).archived_at
        assert stamp is not None
        assert db.session.get(File, 1).archived_at is None
        assert db.session.get(File, 2).archived_at == stamp
        assert db.session.get(File, 3).archived_at == stamp
        assert db.session.get(File, 4).archived_at == old
        assert 2 not in [t["id"] for t in client.get("/topics").json]
        assert 2 in [t["id"] for t in client.get("/topics?include_archived=true").json]
        assert client.patch("/files/2", json={"archived_at": None}).status_code == 200
        assert db.session.get(Topic, 2).archived_at is None
        assert db.session.get(File, 2).archived_at is None
        assert db.session.get(File, 3).archived_at == stamp
