"""Idempotent fixtures for the local MCP pilot."""

import argparse
import os

from flask import Flask

from features.catalog import topic_operations
from features.documents.services.document_marker_text import wrap_editor_text
from features.documents.services.file_ops import create_file
from infrastructure.persistence.models import File, Topic, Workspace, db

PILOT_NAME = "[MCP TEST ONLY] System App fixture workspace"
FIXTURES = (
    ("MCP Demo Project", "פרויקט דמה", "MCP Demo Garden", "MCP Demo Watering Plan"),
    ("MCP Demo Routine", "שגרה לדוגמה", "MCP Demo Reading", "MCP Demo Reading Log"),
)


def database_app():
    url = os.environ.get("MCP_DATABASE_URL")
    if not url:
        raise RuntimeError("Set MCP_DATABASE_URL explicitly before running the local pilot.")
    app = Flask(__name__)
    app.config["SQLALCHEMY_DATABASE_URI"] = url
    app.config["SQLALCHEMY_ENGINE_OPTIONS"] = {"pool_pre_ping": True}
    db.init_app(app)
    from infrastructure.persistence.guide_migration import ensure_guide_schema
    ensure_guide_schema(app)
    return app


def pilot_workspace():
    return Workspace.query.filter_by(name=PILOT_NAME).one_or_none()


def seed():
    if db.engine.dialect.name == "postgresql":
        from sqlalchemy import text

        db.session.execute(text("SELECT pg_advisory_xact_lock(97110231)"))
    workspace = pilot_workspace()
    if workspace is None:
        workspace = Workspace(name=PILOT_NAME)
        db.session.add(workspace)
        db.session.flush()
    for name, name_he, topic_name, file_name in FIXTURES:
        # Stable source identifiers are fixture names, always scoped to this workspace.
        topic_type = next((row for row in topic_operations.workspace_types(workspace.id)
                           if row.name == name), None)
        if topic_type is None:
            topic_type = topic_operations.create_topic_type(workspace.id, {
                "name": name, "name_he": name_he,
            })
        topic = Topic.query.filter_by(workspace_id=workspace.id, name=topic_name).one_or_none()
        if topic is None:
            topic = topic_operations.create_topic(workspace.id, {
                "name": topic_name, "topic_type_id": topic_type.id,
            })
        if File.query.filter_by(topic_id=topic.id, name=file_name).first() is None:
            create_file(
                topic_id=topic.id,
                name=file_name,
                document_json=wrap_editor_text("Synthetic fixture for the local MCP pilot.\n"),
            )
    db.session.commit()
    return workspace.id


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.parse_args()
    with database_app().app_context():
        print(f"MCP test workspace ID: {seed()}")
