"""Agent archive_file tool with review and preview modes."""

from __future__ import annotations

from typing import Any

from infrastructure.persistence.models import File, db
from features.documents.services import file_ops
from features.ai_actions.services.browse_tools import file_allowed


def archive_file_tool(*, file_id: int | None, scope: dict, write_mode: str) -> dict[str, Any]:
    if not file_id:
        return {"error": "file_id required", "tool": "archive_file"}
    file = db.session.get(File, int(file_id))
    if file is None:
        return {"error": "file not found", "tool": "archive_file"}
    if not file_allowed(file, scope):
        return {"error": "file out of scope", "tool": "archive_file"}

    if file.archived_at is not None:
        return {"error": "file is already archived", "tool": "archive_file"}
    result = {"tool": "archive_file", "file_id": file.id, "topic_id": file.topic_id,
              "write_mode": write_mode}
    if write_mode == "review":
        return {**result, "applied": False,
                "lifecycle": {"kind": "archived", "source_topic_id": file.topic_id,
                              "base_revision": file.content_revision, "name": file.name}}
    if write_mode == "notify_only":
        return {**result, "applied": False}
    file_ops.archive_file(file)
    db.session.flush()
    return {**result, "applied": True}
