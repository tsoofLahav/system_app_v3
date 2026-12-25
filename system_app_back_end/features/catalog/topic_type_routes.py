"""User-defined topic types: name, optional hidden template topic."""

from features.system_guide.purpose import set_purpose
from flask import Blueprint, jsonify, request

from infrastructure.persistence.models import Automation, Topic, TopicType, db
from application.bootstrap import default_workspace_id
from features.catalog import topic_operations
from features.catalog.topic_operations import clean_name as _clean_name, name_clash as _name_clash, workspace_types as _workspace_types
from infrastructure.http.helpers import apply_updates, get_or_404
from features.catalog.template_slots import stamp_template_slots
from features.catalog.type_templates import (
    detach_live_templates,
    ensure_hidden_template,
)
from areas.objects.services.delete_cascade import delete_topic_cascade

topic_types_bp = Blueprint("topic_types", __name__)


@topic_types_bp.route("/topic-types", methods=["GET"])
def list_topic_types():
    workspace_id = request.args.get("workspace_id", type=int) or default_workspace_id()
    if not workspace_id:
        return jsonify({"error": "workspace_id is required"}), 400
    if detach_live_templates(workspace_id):
        db.session.commit()
    return jsonify([row.to_dict() for row in _workspace_types(workspace_id)])


@topic_types_bp.route("/topic-types", methods=["POST"])
def create_topic_type():
    data = request.get_json(silent=True) or {}
    workspace_id = data.get("workspace_id") or default_workspace_id()
    if not workspace_id:
        return jsonify({"error": "workspace_id is required"}), 400
    try:
        row = topic_operations.create_topic_type(int(workspace_id), data)
    except (ValueError, TypeError) as error:
        db.session.rollback()
        return jsonify({"error": str(error)}), getattr(error, "status", 400)
    set_purpose(row, data, create=True)
    db.session.commit()
    return jsonify(row.to_dict()), 201


@topic_types_bp.route("/topic-types/<int:type_id>", methods=["PATCH"])
def update_topic_type(type_id):
    result = apply_update_topic_type(type_id, request.get_json(silent=True) or {})
    if isinstance(result, tuple) and result[1] >= 400:
        db.session.rollback()
    else:
        db.session.commit()
    return result


def apply_update_topic_type(type_id, data):
    row = get_or_404(TopicType, type_id)
    set_purpose(row, data)

    if "name" in data or "name_he" in data:
        name = _clean_name(data["name"]) if "name" in data else row.name
        name_he = (
            _clean_name(data["name_he"]) if "name_he" in data else (row.name_he or "")
        )
        if not name or not name_he:
            return jsonify({"error": "english and hebrew names are required"}), 400
        if _name_clash(row.workspace_id, name, name_he, skip_id=row.id):
            return jsonify({"error": "a type with that name already exists"}), 409
        row.name = name
        row.name_he = name_he

    apply_updates(row, data, {"order_index"})

    if "template_topic_id" in data:
        raw = data.get("template_topic_id")
        if raw in (None, ""):
            row.template_topic_id = None
        else:
            topic = db.session.get(Topic, int(raw))
            if topic is None or int(topic.workspace_id) != int(row.workspace_id):
                return jsonify({"error": "template topic not found"}), 400
            if topic.topic_type_id not in (None, row.id):
                return jsonify({"error": "template must be a topic of this type"}), 400
            if not topic.is_template:
                return jsonify({"error": "template must be a hidden template topic"}), 400
            if topic.topic_type_id is None:
                topic.topic_type_id = row.id
            row.template_topic_id = topic.id
            stamp_template_slots(topic)

    db.session.flush()
    return jsonify(row.to_dict())


@topic_types_bp.route("/topic-types/<int:type_id>/template", methods=["POST"])
def open_type_template(type_id):
    row = get_or_404(TopicType, type_id)
    topic = ensure_hidden_template(row)
    db.session.commit()
    data = topic.to_dict()
    data["tags"] = []
    return jsonify(data)


@topic_types_bp.route("/topic-types/<int:type_id>", methods=["DELETE"])
def delete_topic_type(type_id):
    row = get_or_404(TopicType, type_id)
    in_use = Topic.query.filter_by(topic_type_id=row.id, is_template=False).count()
    if in_use:
        return jsonify({"error": "type is still used by topics"}), 409

    for automation in Automation.query.filter_by(workspace_id=row.workspace_id).all():
        scope = automation.scope or {}
        if (
            scope.get("kind") == "topic_type"
            and scope.get("topic_type_id") is not None
            and int(scope["topic_type_id"]) == row.id
        ):
            return jsonify({"error": "type is still used by automations"}), 409
    template_id = row.template_topic_id
    row.template_topic_id = None
    db.session.flush()
    if template_id is not None:
        delete_topic_cascade(template_id)
    db.session.delete(row)
    db.session.commit()
    return "", 204
    return "", 204
