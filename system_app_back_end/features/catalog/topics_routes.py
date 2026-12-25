from datetime import datetime

from features.documents.services.file_ops import archive_file
from flask import Blueprint, jsonify, request

from infrastructure.persistence.models import EntityTag, File, ObjectEmbed, Tag, TaskList, Topic, db
from infrastructure.http.helpers import active_query, apply_updates, get_or_404
from application.bootstrap import default_workspace_id
from features.catalog import topic_operations
from features.catalog.system_topics import (
    ensure_system_reports_topic,
    is_system_topic,
)
from features.home_workspace.home_visits import is_home_topic, restore_home_topic
from areas.objects.services.delete_cascade import delete_topic_cascade

topics_bp = Blueprint("topics", __name__)


def _tags_for_topic(topic_id: int) -> list[dict]:
    rows = (
        db.session.query(Tag)
        .join(EntityTag, EntityTag.tag_id == Tag.id)
        .filter(EntityTag.entity_type == "topic", EntityTag.entity_id == topic_id)
        .all()
    )
    return [t.to_dict() for t in rows]


@topics_bp.route("/topics", methods=["GET"])
def list_topics():
    query = active_query(Topic)
    workspace_id = request.args.get("workspace_id", type=int)
    if workspace_id:
        restore_home_topic(workspace_id)
        query = query.filter_by(workspace_id=workspace_id)
        ensure_system_reports_topic(workspace_id)
        db.session.commit()
        query = active_query(Topic).filter_by(workspace_id=workspace_id)
    topics = query.order_by(Topic.order_index, Topic.id).all()
    result = []
    for topic in topics:
        data = topic.to_dict()
        data["tags"] = _tags_for_topic(topic.id)
        result.append(data)
    return jsonify(result)


@topics_bp.route("/topics/<int:topic_id>", methods=["GET"])
def get_topic(topic_id):
    topic = get_or_404(Topic, topic_id)
    data = topic.to_dict()
    data["tags"] = _tags_for_topic(topic.id)
    return jsonify(data)


@topics_bp.route("/topics", methods=["POST"])
def create_topic():
    data = request.get_json(silent=True) or {}
    if not data.get("name"):
        return jsonify({"error": "name is required"}), 400
    workspace_id = data.get("workspace_id") or default_workspace_id()
    if not workspace_id:
        return jsonify({"error": "workspace_id is required"}), 400

    try:
        topic = topic_operations.create_topic(int(workspace_id), data)
    except (ValueError, TypeError) as error:
        db.session.rollback()
        return jsonify({"error": str(error)}), getattr(error, "status", 400)
    db.session.commit()
    result = topic.to_dict()
    result["tags"] = _tags_for_topic(topic.id)
    return jsonify(result), 201


@topics_bp.route("/topics/<int:topic_id>", methods=["PATCH"])
def update_topic(topic_id):
    result = apply_update_topic(topic_id, request.get_json(silent=True) or {})
    if isinstance(result, tuple) and result[1] >= 400:
        db.session.rollback()
    else:
        db.session.commit()
    return result


def apply_update_topic(topic_id, data):
    topic = get_or_404(Topic, topic_id)
    if is_system_topic(topic):
        return jsonify({"error": "system topics cannot be edited"}), 400
    if is_home_topic(topic) and any(
        key in data for key in ("name", "icon", "color", "topic_type_id", "archived_at", "tag_ids")
    ):
        return jsonify({"error": "Home identity and appearance cannot be edited"}), 400
    apply_updates(
        topic,
        data,
        {"name", "icon", "color", "order_index", "file_layout", "archived_at"},
        datetime_fields={"archived_at"},
    )

    if topic.archived_at:
        from features.information_boards.service import detach_topic
        detach_topic(topic.id)
    if "topic_type_id" in data:
        try:
            topic_operations.set_topic_type(topic, data["topic_type_id"])
        except (ValueError, TypeError) as error:
            return jsonify({"error": str(error)}), getattr(error, "status", 400)

    if "tag_ids" in data:
        EntityTag.query.filter_by(entity_type="topic", entity_id=topic.id).delete(
            synchronize_session=False
        )
        for tag_id in data.get("tag_ids") or []:
            db.session.add(
                EntityTag(tag_id=int(tag_id), entity_type="topic", entity_id=topic.id)
            )

    db.session.flush()
    result = topic.to_dict()
    result["tags"] = _tags_for_topic(topic.id)
    return jsonify(result)


@topics_bp.route("/topics/<int:topic_id>/archive", methods=["POST"])
def archive_topic(topic_id):
    result = apply_archive_topic(topic_id)
    if not isinstance(result, tuple):
        db.session.commit()
    return result


def apply_archive_topic(topic_id):
    topic = get_or_404(Topic, topic_id)
    if is_home_topic(topic) or is_system_topic(topic) or topic.is_template:
        return jsonify({"error": "cannot archive this topic"}), 400
    from features.information_boards.service import detach_topic
    detach_topic(topic.id)
    topic.archived_at = topic.archived_at or datetime.utcnow()
    for file in File.query.filter_by(topic_id=topic.id, archived_at=None).all():
        archive_file(file, when=topic.archived_at)
    db.session.flush()
    return jsonify(topic.to_dict())


@topics_bp.route("/topics/<int:topic_id>", methods=["DELETE"])
def delete_topic(topic_id):
    topic = get_or_404(Topic, topic_id)
    if is_system_topic(topic):
        return jsonify({"error": "system topics cannot be deleted"}), 400
    if is_home_topic(topic):
        return jsonify({"error": "Home cannot be deleted"}), 400
    delete_topic_cascade(topic_id)
    db.session.commit()
    return "", 204


@topics_bp.route("/topics/<int:topic_id>/task-lists", methods=["GET"])
def list_topic_task_lists(topic_id):
    """Task-list objects in live (non-archived) files of this topic."""
    get_or_404(Topic, topic_id)
    rows = (
        db.session.query(ObjectEmbed, TaskList)
        .join(File, File.id == ObjectEmbed.file_id)
        .join(TaskList, TaskList.id == ObjectEmbed.task_list_id)
        .filter(
            File.topic_id == topic_id,
            File.archived_at.is_(None),
            ObjectEmbed.type == "task_list",
            ObjectEmbed.task_list_id.isnot(None),
        )
        .order_by(File.order_index, File.id, ObjectEmbed.sort_key, ObjectEmbed.id)
        .all()
    )
    seen = set()
    result = []
    for obj, task_list in rows:
        if task_list.id in seen:
            continue
        seen.add(task_list.id)
        result.append(
            {
                "id": task_list.id,
                "title": task_list.title or "",
                "object_id": obj.id,
                "file_id": obj.file_id,
            }
        )
    return jsonify(result)
