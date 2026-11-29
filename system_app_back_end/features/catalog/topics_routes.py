from flask import Blueprint, jsonify, request

from infrastructure.persistence.models import EntityTag, File, ObjectEmbed, Tag, TaskList, Topic, TopicType, db
from infrastructure.http.helpers import active_query, apply_updates, get_or_404
from application.bootstrap import default_workspace_id
from features.catalog.clone_topic_content import clone_topic_content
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


def _type_in_workspace(type_id: int, workspace_id: int) -> TopicType | None:
    row = db.session.get(TopicType, int(type_id))
    if row is None or int(row.workspace_id) != int(workspace_id):
        return None
    return row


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

    topic_type_id = data.get("topic_type_id")
    type_row = None
    if topic_type_id not in (None, ""):
        type_row = _type_in_workspace(int(topic_type_id), workspace_id)
        if type_row is None:
            return jsonify({"error": "topic type not found"}), 400

    topic = Topic(
        workspace_id=workspace_id,
        name=data["name"],
        icon=data.get("icon"),
        color=data.get("color"),
        order_index=data.get("order_index", 0),
        file_layout=data.get("file_layout") or "auto",
        topic_type_id=type_row.id if type_row else None,
    )
    db.session.add(topic)
    db.session.flush()

    tag_ids = data.get("tag_ids") or []
    for tag_id in tag_ids:
        db.session.add(
            EntityTag(tag_id=int(tag_id), entity_type="topic", entity_id=topic.id)
        )

    source = None
    clone_from = data.get("clone_from_topic_id")
    if clone_from not in (None, ""):
        source = db.session.get(Topic, int(clone_from))
        if source is None or int(source.workspace_id) != int(workspace_id):
            return jsonify({"error": "topic to copy from not found"}), 400
        if topic.topic_type_id is None:
            topic.topic_type_id = source.topic_type_id
        clone_topic_content(topic, source)
    elif type_row is not None and type_row.template_topic_id:
        source = db.session.get(Topic, type_row.template_topic_id)
        if source is not None:
            clone_topic_content(topic, source)

    db.session.commit()
    result = topic.to_dict()
    result["tags"] = _tags_for_topic(topic.id)
    return jsonify(result), 201


@topics_bp.route("/topics/<int:topic_id>", methods=["PATCH"])
def update_topic(topic_id):
    topic = get_or_404(Topic, topic_id)
    if is_system_topic(topic):
        return jsonify({"error": "system topics cannot be edited"}), 400
    data = request.get_json(silent=True) or {}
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

    if "topic_type_id" in data:
        raw = data.get("topic_type_id")
        if raw in (None, ""):
            topic.topic_type_id = None
        else:
            type_row = _type_in_workspace(int(raw), topic.workspace_id)
            if type_row is None:
                return jsonify({"error": "topic type not found"}), 400
            topic.topic_type_id = type_row.id

    if "tag_ids" in data:
        EntityTag.query.filter_by(entity_type="topic", entity_id=topic.id).delete(
            synchronize_session=False
        )
        for tag_id in data.get("tag_ids") or []:
            db.session.add(
                EntityTag(tag_id=int(tag_id), entity_type="topic", entity_id=topic.id)
            )

    db.session.commit()
    result = topic.to_dict()
    result["tags"] = _tags_for_topic(topic.id)
    return jsonify(result)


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
