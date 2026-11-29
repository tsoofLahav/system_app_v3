"""File lifecycle as plain functions, callable without a request.

The HTTP routes used to be the only way to create or archive a file, which is
fine until a background job wants the same thing. These take arguments instead
of `request`, raise `ValueError` instead of aborting, and leave the commit to
the caller — the automation runner commits once for a whole series.
"""

from __future__ import annotations

from datetime import datetime

from infrastructure.persistence.models import File, Topic, db
from features.documents.services.document_v3 import empty_document_json


def create_file(
    *,
    topic_id: int,
    name: str,
    document_json: str | None = None,
    order_index: int = 0,
    meta: dict | None = None,
    place_first: bool = False,
) -> File:
    name = (name or "").strip()
    if not name:
        raise ValueError("file name is required")
    topic = db.session.get(Topic, int(topic_id))
    if topic is None:
        raise ValueError("topic not found")

    file = File(
        topic_id=topic.id,
        name=name,
        document_json=document_json or empty_document_json(),
        order_index=order_index,
        meta=meta or {},
    )
    db.session.add(file)
    db.session.flush()
    if place_first:
        place_file_first(file)
    return file


def archive_file(file: File, *, when: datetime | None = None) -> File:
    """Archiving is a timestamp, not a move: the file stays in its topic and
    becomes read-only."""
    if file.archived_at is None:
        file.archived_at = when or datetime.utcnow()
        # A pending review can't ever finish against a read-only file — drop
        # it now instead of letting it dangle and fail at Finish time.
        from features.change_review.pending_reviews import discard_pending
        discard_pending(file.id)
    return file


def unarchive_file(file: File) -> File:
    """Clear the archive stamp and put the file first so it is on screen."""
    file.archived_at = None
    place_file_first(file)
    return file


def place_file_first(file: File) -> None:
    """Shift live siblings so this file is first on screen."""
    siblings = (
        File.query.filter_by(topic_id=file.topic_id)
        .filter(File.archived_at.is_(None))
        .filter(File.id != file.id)
        .order_by(File.order_index, File.id)
        .all()
    )
    file.order_index = 0
    for index, sibling in enumerate(siblings):
        sibling.order_index = index + 1


def move_file_to_topic(file: File, *, topic_id: int) -> File:
    topic = db.session.get(Topic, int(topic_id))
    if topic is None:
        raise ValueError("topic not found")
    file.topic_id = topic.id
    return file


def bump_content_revision(file: File) -> None:
    """Every document_json write advances the optimistic-concurrency token."""
    file.content_revision = int(file.content_revision or 1) + 1


def check_base_revision(file: File, data: dict) -> tuple[bool, str | None]:
    """Return (ok, error). Missing base_revision is allowed only when the body
    is not changing — callers gate on document_changed first."""
    raw = data.get("base_revision")
    if raw is None:
        return False, "base_revision is required when updating document_json"
    try:
        expected = int(raw)
    except (TypeError, ValueError):
        return False, "base_revision must be an integer"
    current = int(file.content_revision or 1)
    if expected != current:
        return False, "revision conflict"
    return True, None


def reorder_live_files(topic_id: int, ids: list[int]) -> bool:
    """Validate the whole topic order before changing any file positions."""
    files = (
        File.query.filter_by(topic_id=topic_id, archived_at=None)
        .order_by(File.id)
        .populate_existing()
        .with_for_update()
        .all()
    )
    by_id = {file.id: file for file in files}
    if len(ids) != len(by_id) or set(ids) != set(by_id):
        raise ValueError("file_ids must contain each live file in the topic once")
    changed = False
    for index, file_id in enumerate(ids):
        file = by_id[file_id]
        if file.order_index != index:
            file.order_index = index
            changed = True
    return changed
