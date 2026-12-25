"""Guards for user-defined topic types — inspect models and route source."""

import ast
import inspect
import textwrap

from features.catalog import topic_operations
from features.catalog import topic_type_routes as type_routes
from features.catalog import topics_routes as topics_routes
from features.catalog import type_templates
from features.documents.services.document_marker_text import (
    iter_embed_pointers,
    wrap_editor_text,
)
from features.catalog.template_slots import slot_key_from_name
from infrastructure.persistence.models import AiAction, Topic, TopicType
from application import bootstrap


def test_topic_type_table_shape():
    columns = {c.name for c in TopicType.__table__.columns}
    assert {
        "id",
        "workspace_id",
        "name",
        "name_he",
        "order_index",
        "template_topic_id",
    } <= columns


def test_topic_carries_its_type():
    assert "topic_type_id" in Topic.__table__.columns
    assert "topic_type_id" in inspect.getsource(Topic.to_dict)
    assert "is_template" in Topic.__table__.columns
    assert "is_system" in Topic.__table__.columns
    assert "is_template" in inspect.getsource(Topic.to_dict)
    assert "is_system" in inspect.getsource(Topic.to_dict)


def test_create_topic_accepts_a_type_and_a_clone():
    source = inspect.getsource(topic_operations.create_topic)
    assert "topic_type_id" in source
    assert "clone_from_topic_id" in source
    assert "clone_topic_content" in source
    assert "clone_topic_skeleton" not in source


def test_duplicate_and_type_create_copy_content():
    source = inspect.getsource(topic_operations.create_topic)
    clone_branch = source.split("clone_from_topic_id", 1)[1]
    assert "db.session.get(Topic, int(clone_from))" in clone_branch.split("elif type_row", 1)[0]
    template_branch = source.split("template_topic_id", 1)[1]
    assert "clone_topic_content" in template_branch
    assert "clone_topic_skeleton" not in template_branch


def test_ai_action_can_be_typed():
    assert "topic_type_id" in AiAction.__table__.columns
    assert "topic_type_id" in inspect.getsource(AiAction.to_dict)


def test_changing_type_does_not_reapply_the_template():
    source = inspect.getsource(topics_routes.apply_update_topic)
    assert "clone_topic_skeleton" not in source
    assert "topic_type_id" in source


def test_type_routes_exist():
    source = inspect.getsource(type_routes)
    assert '"/topic-types"' in source
    assert '"/topic-types/<int:type_id>/template"' in source
    assert "ensure_hidden_template" in source
    assert "detach_live_templates" in source


def test_hidden_template_is_not_a_live_topic():
    source = inspect.getsource(type_templates)
    assert "is_template=True" in source
    assert "copy_identity=False" in source
    assert "detach_live_templates" in source


def test_create_type_requires_english_and_hebrew_names():
    source = inspect.getsource(topic_operations.create_topic_type)
    assert "name_he" in source
    assert "english and hebrew names are required" in source


def test_bootstrap_does_not_seed_classification_tags():
    source = inspect.getsource(bootstrap.bootstrap_if_empty)
    assert "project" not in source
    assert "process" not in source


def test_empty_or_hebrew_file_names_still_get_a_slot_key():
    assert slot_key_from_name("Doc", file_id=9) == "doc"
    assert slot_key_from_name("Weekly Plan", file_id=9) == "weekly-plan"
    assert slot_key_from_name("מסמך", file_id=12) == "file-12"
    assert slot_key_from_name("   ", file_id=4) == "file-4"


def test_pointers_are_walked_in_document_order():
    body = wrap_editor_text('[TABLE id="3"]\n\nHello\n\n[TASK_LIST id="8"]')
    assert list(iter_embed_pointers(body)) == [("table", 3), ("task_list", 8)]


def test_topic_types_blueprint_is_registered():
    from application.registration import register_blueprints

    tree = ast.parse(textwrap.dedent(inspect.getsource(register_blueprints)))
    names = []
    for node in ast.walk(tree):
        if isinstance(node, ast.ImportFrom) and node.module == "features.catalog.topic_type_routes":
            names.extend(alias.name for alias in node.names)
    assert "topic_types_bp" in names
