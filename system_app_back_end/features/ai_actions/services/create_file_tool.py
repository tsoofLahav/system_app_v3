"""Agent create_file tool — a new empty file in a topic, then patch to fill."""

from __future__ import annotations

from typing import Any

from infrastructure.persistence.models import Topic, db
from features.documents.services import file_ops
from features.documents.services.document_v3 import empty_document_json
from features.ai_actions.services.write_tools import WriteMode


def create_file(
    *,
    topic_id: int,
    name: str,
    scope: dict,
    write_mode: WriteMode,
) -> dict[str, Any]:
    topic = db.session.get(Topic, topic_id)
    if topic is None:
        return {"error": "topic not found", "tool": "create_file"}
    workspace_id = scope.get("workspace_id")
    if workspace_id is not None and int(topic.workspace_id) != int(workspace_id):
        return {"error": "topic out of scope", "tool": "create_file"}
    if topic.archived_at is not None:
        return {"error": "archived topics are read-only", "tool": "create_file"}

    if topic.is_template or topic.is_system:
        return {"error": "protected topic", "tool": "create_file"}
    if not name.strip():
        return {"error": "file name is required", "tool": "create_file"}
    if write_mode == "notify_only":
        return {"tool": "create_file", "topic_id": topic.id, "name": name,
                "write_mode": write_mode, "applied": False}

    if write_mode == "review" and "_draft_file_ids" not in scope:
        return {"tool": "create_file", "topic_id": topic.id, "write_mode": write_mode,
                "applied": False,
                "lifecycle": {"kind": "added", "name": name.strip(),
                              "destination_topic_id": topic.id,
                              "snapshot": {"document_json": empty_document_json(), "objects": []}}}

    try:
        file = file_ops.create_file(
            topic_id=topic.id,
            name=name,
            place_first=write_mode != "review",
        )
    except ValueError as err:
        return {"error": str(err), "tool": "create_file"}

    result: dict[str, Any] = {
        "tool": "create_file",
        "file_id": file.id,
        "topic_id": topic.id,
        "name": file.name,
        "topic": topic.name or "",
        "write_mode": write_mode,
    }
    if write_mode == "review":
        return {**result, "applied": False, "lifecycle": {"kind": "added"}}
    return {**result, "applied": True}
