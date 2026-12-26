"""Agent create_object tool — allocate embed id + insert pointer."""

from __future__ import annotations

from typing import Any

from infrastructure.persistence.models import File, db
from features.documents.services.document_agent_text import load_objects_by_id
from features.embedded_items.create_embed import (
    create_embed_in_file,
    normalize_create_type,
)
from features.ai_actions.services.browse_tools import (
    block_index_after_agent_line,
    file_allowed,
)
from infrastructure.media.agent_image import prepare_image
from features.ai_actions.services.write_tools import (
    WriteMode,
    compute_diff,
    resolve_write_mode,
)


def _create_result(
    *,
    file_id: int,
    object_id: int,
    type_: str,
    write_mode: WriteMode,
    payload: dict[str, Any] | None = None,
) -> dict[str, Any]:
    result: dict[str, Any] = {
        "tool": "create_object",
        "file_id": file_id,
        "object_id": object_id,
        "type": type_ if type_ != "graph" else "graph",
        "write_mode": write_mode,
    }
    if payload and payload.get("url"):
        result["url"] = payload["url"]
        if payload.get("caption"):
            result["caption"] = payload["caption"]
    if write_mode == "notify_only":
        return {**result, "applied": False}
    return {**result, "applied": write_mode != "review"}


def create_object(
    *,
    file_id: int,
    type_: str,
    scope: dict,
    write_mode: WriteMode,
    title: str = "",
    body: str = "",
    after_line: int | None = None,
    upload: dict | None = None,
) -> dict[str, Any]:
    file = db.session.get(File, file_id)
    if file is None:
        return {"error": "file not found", "tool": "create_object"}
    if not file_allowed(file, scope):
        return {"error": "file out of scope", "tool": "create_object"}
    if file.archived_at is not None:
        return {"error": "archived files are read-only", "tool": "create_object"}

    block_index: int | None = None
    if after_line is not None:
        objects_by_id = load_objects_by_id(file.id)
        block_index = block_index_after_agent_line(
            file.document_json or "",
            objects_by_id,
            int(after_line),
        )

    api_type, _is_chart = normalize_create_type(type_)
    payload: dict[str, Any] | None = None
    asset = None
    if api_type == "image":
        if upload is None:
            return {"error": "Use upload_image with an existing file", "tool": "create_object"}
        try:
            asset = prepare_image(scope["workspace_id"], upload)
        except ValueError as exc:
            return {"error": str(exc), "tool": "upload_image"}
        payload = {"url": "/images/" + asset.filename, "caption": title.strip()}

    old_document_json = file.document_json or ""
    try:
        embed = create_embed_in_file(
            file,
            type_=type_,
            title=title or "",
            body=body or "",
            payload=payload,
            block_index=block_index,
        )
    except ValueError as err:
        return {"error": str(err), "tool": "create_object"}

    if asset is not None:
        db.session.add(asset)
    result = _create_result(
        file_id=file.id,
        object_id=embed.id,
        type_=type_,
        write_mode=write_mode,
        payload=payload,
    )
    if asset is not None:
        result["tool"] = "upload_image"
    if write_mode == "review":
        # The user sees this the same way as any other edit: the new object,
        # fully rendered, appears as an added part of the file's text — not a
        # separate creation step. So the object row is real (its content has
        # to exist to be rendered), but the live file must not show it yet;
        # hold the pointer back and let it flow through the normal
        # accept/reject review like any other change.
        new_document_json = file.document_json or ""
        review = compute_diff(old_document_json, new_document_json, file_id=file.id)
        file.document_json = old_document_json
        result = {
            **result,
            "old_document_json": old_document_json,
            "new_document_json": new_document_json,
            "document_text": review["new_document_text"],
            "review": review,
        }
    return result


def create_object_write_mode(run_apply_mode: str) -> WriteMode:
    return resolve_write_mode("create_object", run_apply_mode)
