"""Workspace catalog operations shared by HTTP and agent tools."""

from infrastructure.persistence.models import EntityTag, Topic, TopicType, Workspace, db
from features.catalog.clone_topic_content import clone_topic_content
from features.catalog.system_topics import is_system_topic
from features.home_workspace.home_visits import is_home_topic


class CatalogError(ValueError):
    def __init__(self, message, status=400):
        super().__init__(message)
        self.status = status


def workspace_type(workspace_id, type_id):
    row = db.session.get(TopicType, int(type_id))
    if row is None or row.workspace_id != int(workspace_id):
        raise CatalogError("topic type not found")
    return row


def live_topic(workspace_id, topic_id, *, editable=False, lock=False):
    topic = db.session.get(Topic, int(topic_id), with_for_update=lock, populate_existing=lock)
    if (topic is None or topic.workspace_id != int(workspace_id)
            or topic.archived_at is not None or topic.is_template):
        raise CatalogError("topic not found", 404)
    if is_system_topic(topic) or (editable and is_home_topic(topic)):
        raise CatalogError("protected topic")
    return topic


def create_topic(workspace_id, data, *, preview=False):
    name = data.get("name")
    if not isinstance(name, str) or not name.strip():
        raise CatalogError("name is required")
    raw_type = data.get("topic_type_id")
    type_row = workspace_type(workspace_id, raw_type) if raw_type not in (None, "") else None
    clone_from = data.get("clone_from_topic_id")
    source = None
    if clone_from not in (None, ""):
        source = db.session.get(Topic, int(clone_from))
        if source is None or source.workspace_id != int(workspace_id):
            raise CatalogError("topic to copy from not found")
    elif type_row is not None and type_row.template_topic_id:
        source = db.session.get(Topic, type_row.template_topic_id)
        if source is not None and source.workspace_id != int(workspace_id):
            raise CatalogError("topic template outside workspace")
    if preview:
        return None
    topic = Topic(
        workspace_id=int(workspace_id), name=name, icon=data.get("icon"),
        color=data.get("color"), order_index=data.get("order_index", 0),
        file_layout=data.get("file_layout") or "auto",
        topic_type_id=type_row.id if type_row else (source.topic_type_id if source else None),
    )
    db.session.add(topic)
    db.session.flush()
    for tag_id in data.get("tag_ids") or []:
        db.session.add(EntityTag(tag_id=int(tag_id), entity_type="topic", entity_id=topic.id))
    if source is not None:
        clone_topic_content(topic, source)
    return topic


def set_topic_type(topic, type_id, *, preview=False):
    if is_system_topic(topic) or is_home_topic(topic):
        raise CatalogError("protected topic")
    target = workspace_type(topic.workspace_id, type_id) if type_id not in (None, "") else None
    if not preview:
        topic.topic_type_id = target.id if target else None


def clean_name(value):
    return str(value or "").strip()


def workspace_types(workspace_id):
    return TopicType.query.filter_by(workspace_id=workspace_id).order_by(TopicType.order_index, TopicType.id).all()


def name_clash(workspace_id, name, name_he, *, skip_id=None):
    return any(
        row.id != skip_id and ((name and row.name == name)
                               or (name_he and clean_name(row.name_he) == name_he))
        for row in workspace_types(workspace_id)
    )


def create_topic_type(workspace_id, data, *, preview=False):
    name, name_he = clean_name(data.get("name")), clean_name(data.get("name_he"))
    if not name or not name_he:
        raise CatalogError("english and hebrew names are required")
    if not preview and db.session.get(Workspace, workspace_id, with_for_update=True) is None:
        raise CatalogError("workspace not found", 404)
    if name_clash(workspace_id, name, name_he):
        raise CatalogError("a type with that name already exists", 409)
    if preview:
        return None
    rows = workspace_types(workspace_id)
    order = data.get("order_index")
    if order is None:
        order = rows[-1].order_index + 1 if rows else 0
    row = TopicType(workspace_id=workspace_id, name=name, name_he=name_he, order_index=int(order))
    db.session.add(row)
    db.session.flush()
    return row
