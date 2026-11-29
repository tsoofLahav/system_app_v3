"""What an automation is allowed to look at, and where its work lands.

Scope is one of three shapes:

    {"kind": "all"}                                   the whole workspace
    {"kind": "topic", "topic_id": 3}                  one topic
    {"kind": "topic_type", "topic_type_id": 2}        every topic of that type

A single-topic scope is also the **target**: a step that has to put something
somewhere (create a file) uses it, so the user does not name the same topic
twice. Any broader scope leaves the step to carry its own `topic_id`, except
create-from-slot which runs once per topic in a type scope.

Rows written before this vocabulary existed hold `{"topic_ids": [...]}` and
still resolve, so nothing has to be migrated to be readable. One-release
fallback: `{"kind": "topic_type", "tag": "process"}` still resolves by tag
name if `topic_type_id` is missing.
"""

from __future__ import annotations

from infrastructure.persistence.models import EntityTag, Tag, Topic, db

ALL = "all"
TOPIC = "topic"
TOPIC_TYPE = "topic_type"
SCOPE_KINDS = (ALL, TOPIC, TOPIC_TYPE)


def _live_topic_filter():
    return (
        Topic.archived_at.is_(None),
        Topic.is_template.is_(False),
        Topic.is_system.is_(False),
    )


def live_topic_ids(workspace_id: int, ids=None) -> list[int]:
    query = Topic.query.filter(
        Topic.workspace_id == int(workspace_id),
        *_live_topic_filter(),
    )
    if ids is not None:
        query = query.filter(Topic.id.in_([int(i) for i in ids]))
    return [row.id for row in query.order_by(Topic.order_index, Topic.id).all()]


def topic_ids_for_tag(workspace_id: int, tag_name: str) -> list[int]:
    rows = (
        db.session.query(Topic.id)
        .join(EntityTag, EntityTag.entity_id == Topic.id)
        .join(Tag, Tag.id == EntityTag.tag_id)
        .filter(
            EntityTag.entity_type == "topic",
            Tag.name == tag_name,
            Topic.workspace_id == workspace_id,
            *_live_topic_filter(),
        )
        .order_by(Topic.id)
        .all()
    )
    return [row[0] for row in rows]


def topic_ids_for_type(workspace_id: int, type_id: int) -> list[int]:
    rows = (
        db.session.query(Topic.id)
        .filter(
            Topic.workspace_id == workspace_id,
            Topic.topic_type_id == int(type_id),
            *_live_topic_filter(),
        )
        .order_by(Topic.id)
        .all()
    )
    return [row[0] for row in rows]


def resolve_scope(scope: dict | None, *, workspace_id: int) -> dict:
    """Stored scope → the `{workspace_id, topic_ids, file_ids}` shape the agent
    tools and the actions both read."""
    scope = dict(scope or {})
    resolved: dict = {"workspace_id": int(workspace_id)}
    kind = scope.get("kind")

    if kind == TOPIC and scope.get("topic_id") is not None:
        resolved["topic_ids"] = live_topic_ids(workspace_id, [int(scope["topic_id"])])
    elif kind == TOPIC_TYPE:
        resolved["topic_ids"] = []
        if scope.get("topic_type_id") is not None:
            resolved["topic_ids"] = topic_ids_for_type(
                workspace_id, int(scope["topic_type_id"])
            )
        elif scope.get("tag"):
            resolved["topic_ids"] = topic_ids_for_tag(workspace_id, str(scope["tag"]))
    elif kind in (None, ALL):
        # Legacy rows: explicit ids, no kind.
        if "topic_ids" in scope:
            resolved["topic_ids"] = [int(i) for i in scope["topic_ids"]]
        if "file_ids" in scope:
            resolved["file_ids"] = [int(i) for i in scope["file_ids"]]

    return resolved


def target_topic_id(resolved: dict) -> int | None:
    """The topic a placeless step should use — only when scope names exactly
    one, because "somewhere in these five" is not a destination."""
    topic_ids = resolved.get("topic_ids") or []
    return int(topic_ids[0]) if len(topic_ids) == 1 else None


def describe(scope: dict | None) -> str:
    """Short label for logs and run records."""
    scope = dict(scope or {})
    kind = scope.get("kind")
    if kind == TOPIC:
        return f"topic {scope.get('topic_id')}"
    if kind == TOPIC_TYPE:
        if scope.get("topic_type_id") is not None:
            return f"topics of type {scope.get('topic_type_id')}"
        return f"topics tagged {scope.get('tag')!r}"
    if "topic_ids" in scope:
        return f"topics {list(scope['topic_ids'])}"
    return "the whole workspace"
