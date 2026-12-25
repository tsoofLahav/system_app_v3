"""Agent-facing access to workspace catalog and document placement."""

from infrastructure.persistence.models import File, Topic, db
from features.catalog import topic_operations as catalog
from features.documents.services import file_ops

_INTEGER = {"type": "integer"}
_STRING = {"type": "string"}
_OPTIONAL_ID = {"type": ["integer", "null"]}


def _schema(name, description, /, **fields):
    return {
        "type": "function", "name": name, "description": description, "strict": True,
        "parameters": {
            "type": "object", "properties": fields, "required": list(fields),
            "additionalProperties": False,
        },
    }


CATALOG_TOOL_DEFS = [
    _schema("find_topic", "Find live workspace topics by name, returning matching IDs and types. Use an empty name to browse.", name=_STRING),
    _schema("open_topic", "Read a topic and list its live documents before opening a file.", topic_id=_INTEGER),
    _schema("list_topic_types", "List the workspace's topic types with English and Hebrew names."),
    _schema("create_topic", "Create a topic. Its type template, if any, supplies the initial content. Use null for no type.",
            name=_STRING, topic_type_id=_OPTIONAL_ID),
    _schema("create_topic_type", "Create a topic type with both English and Hebrew names.",
            name=_STRING, name_he=_STRING),
    _schema("set_topic_type", "Change a topic's type. Use null to clear the assignment.",
            topic_id=_INTEGER, topic_type_id=_OPTIONAL_ID),
    _schema("move_file", "Move a live document to a different topic. Review mode proposes the move.",
            file_id=_INTEGER, topic_id=_INTEGER),
]
CATALOG_TOOL_NAMES = frozenset(tool["name"] for tool in CATALOG_TOOL_DEFS)


def _topic_summary(topic):
    type_id = topic.topic_type_id
    type_info = catalog.workspace_type(topic.workspace_id, type_id).to_dict() if type_id else None
    from features.catalog.topics_routes import _tags_for_topic
    return {**topic.to_dict(), "tags": _tags_for_topic(topic.id), "topic_type": type_info}


def run_catalog_tool(tool, args, workspace_id, mode, *, draft=False):
    preview = mode == "notify_only"
    result = {"tool": tool}
    if tool == "find_topic":
        topics = Topic.query.filter_by(workspace_id=workspace_id, is_system=False,
                                       is_template=False, archived_at=None)
        name = str(args.get("name") or "").strip()
        if name:
            topics = topics.filter(Topic.name.icontains(name, autoescape=True))
        rows = topics.order_by(Topic.order_index, Topic.id).limit(101).all()
        return {**result, "topics": [_topic_summary(t) for t in rows[:100]],
                "truncated": len(rows) > 100}
    if tool == "list_topic_types":
        return {**result, "topic_types": [row.to_dict() for row in catalog.workspace_types(workspace_id)]}
    if tool == "open_topic":
        topic = catalog.live_topic(workspace_id, args.get("topic_id"))
        files = File.query.filter_by(topic_id=topic.id, archived_at=None).order_by(File.order_index, File.id).all()
        return {**result, "topic": _topic_summary(topic),
                "files": [{"id": file.id, "name": file.name} for file in files]}
    if tool == "create_topic":
        data = {"name": args.get("name"), "topic_type_id": args.get("topic_type_id")}
        topic = catalog.create_topic(workspace_id, data, preview=preview)
        return {**result, "applied": not preview, "topic": _topic_summary(topic) if topic else data}
    if tool == "create_topic_type":
        data = {"name": args.get("name"), "name_he": args.get("name_he")}
        row = catalog.create_topic_type(workspace_id, data, preview=preview)
        return {**result, "applied": not preview, "topic_type": row.to_dict() if row else data}
    if tool == "set_topic_type":
        topic = catalog.live_topic(workspace_id, args.get("topic_id"), editable=True)
        if "topic_type_id" not in args:
            raise ValueError("topic_type_id is required; use null to clear it")
        catalog.set_topic_type(topic, args["topic_type_id"], preview=preview)
        return {**result, "applied": not preview, "topic_id": topic.id,
                "topic_type_id": args["topic_type_id"]}

    file = db.session.get(File, int(args.get("file_id")))
    destination = catalog.live_topic(workspace_id, args.get("topic_id"))
    if file is None or file.archived_at is not None:
        raise ValueError("live file not found")
    source = catalog.live_topic(workspace_id, file.topic_id)
    if source.id == destination.id:
        raise ValueError("file already belongs to the destination topic")
    result.update(file_id=file.id, topic_id=source.id, name=file.name)
    if mode == "direct_apply":
        file_ops.move_file_to_topic(file, topic_id=destination.id)
        if not draft:
            file_ops.place_file_first(file)
        return {**result, "applied": not draft}
    return {**result, "applied": False, "write_mode": mode,
            "lifecycle": {"kind": "moved", "source_topic_id": source.id,
                          "destination_topic_id": destination.id,
                          "base_revision": file.content_revision, "name": file.name,
                          "source_topic": source.name, "destination_topic": destination.name}}
