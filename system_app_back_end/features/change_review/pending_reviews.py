"""Persist and finish agent pending reviews (per-hunk lookalike diff)."""

from __future__ import annotations

import copy
from datetime import datetime
from difflib import SequenceMatcher
from typing import Any

from infrastructure.persistence.models import (
    AgentPendingReview,
    File,
    ObjectEmbed,
    Topic,
    db,
)
from features.documents.services.document_agent_text import apply_agent_text_to_file
from features.documents.services.document_marker_text import embed_ids_in_text, rewrite_pointer_ids
from features.documents.services.document_v3 import sync_object_anchors
from features.ai_actions.services.write_tools import (
    _known_object_ids,
    _object_updates_from_json,
    commit_agent_file_apply,
)

from features.embedded_items.clone_embed import clone_embed_for_document_copy


# Opcode tuple: (tag, i1, i2, j1, j2) — same shape as SequenceMatcher.
_Opcode = tuple[str, int, int, int, int]


def _coalesce_opcodes(opcodes: list[_Opcode]) -> list[_Opcode]:
    """Merge adjacent delete+insert (either order) into a single replace.

    Prevents a conceptual line edit from applying as “keep old + insert new”
    when difflib emits separate delete/insert instead of replace.
    """
    if not opcodes:
        return []
    out: list[_Opcode] = []
    i = 0
    while i < len(opcodes):
        tag, i1, i2, j1, j2 = opcodes[i]
        if i + 1 < len(opcodes):
            ntag, ni1, ni2, nj1, nj2 = opcodes[i + 1]
            if tag == "delete" and ntag == "insert" and i2 == ni1 and j2 == nj1:
                out.append(("replace", i1, i2, j1, nj2))
                i += 2
                continue
            if tag == "insert" and ntag == "delete" and i2 == ni1 and j2 == nj1:
                out.append(("replace", i1, ni2, j1, j2))
                i += 2
                continue
        out.append((tag, i1, i2, j1, j2))
        i += 1
    return out


def _split_opcodes_to_lines(opcodes: list[_Opcode]) -> list[_Opcode]:
    """One opcode per changed line so the reviewer decides each line alone."""
    out: list[_Opcode] = []
    for tag, i1, i2, j1, j2 in opcodes:
        if tag == "equal":
            out.append((tag, i1, i2, j1, j2))
            continue
        if tag == "insert":
            for j in range(j1, j2):
                out.append(("insert", i1, i2, j, j + 1))
            continue
        if tag == "delete":
            for i in range(i1, i2):
                out.append(("delete", i, i + 1, j1, j2))
            continue
        old_n = i2 - i1
        new_n = j2 - j1
        paired = min(old_n, new_n)
        for k in range(paired):
            out.append(("replace", i1 + k, i1 + k + 1, j1 + k, j1 + k + 1))
        cursor_j = j1 + paired
        for i in range(i1 + paired, i2):
            out.append(("delete", i, i + 1, cursor_j, cursor_j))
        cursor_i = i1 + paired
        for j in range(j1 + paired, j2):
            out.append(("insert", cursor_i, cursor_i, j, j + 1))
    return out


def normalized_opcodes(old_text: str, new_text: str) -> list[_Opcode]:
    old_lines = (old_text or "").splitlines()
    new_lines = (new_text or "").splitlines()
    raw = list(
        SequenceMatcher(a=old_lines, b=new_lines, autojunk=False).get_opcodes()
    )
    return _split_opcodes_to_lines(_coalesce_opcodes(raw))


def build_hunks(old_text: str, new_text: str) -> list[dict[str, Any]]:
    old_lines = (old_text or "").splitlines()
    new_lines = (new_text or "").splitlines()
    hunks: list[dict[str, Any]] = []
    for tag, i1, i2, j1, j2 in normalized_opcodes(old_text, new_text):
        if tag == "equal":
            continue
        op = {"insert": "add", "delete": "remove", "replace": "change"}.get(tag, tag)
        hunks.append(
            {
                "id": f"{op}-{i1}-{j1}",
                "op": op,
                "old_start": i1 + 1,
                "old_end": i2,
                "new_start": j1 + 1,
                "new_end": j2,
                "old_lines": old_lines[i1:i2],
                "new_lines": new_lines[j1:j2],
            }
        )
    return hunks


def merge_agent_text(
    old_text: str,
    new_text: str,
    decisions: list[dict[str, Any]],
) -> tuple[str | None, str | None]:
    """Return (chosen_text, error). Every hunk must appear in decisions.

    Walks the same normalized opcodes as ``build_hunks`` so Accept on a change
    replaces (never keeps old + inserts new). Opcodes are one line each.
    """
    old_lines = (old_text or "").splitlines()
    new_lines = (new_text or "").splitlines()
    opcodes = normalized_opcodes(old_text, new_text)
    hunks = build_hunks(old_text, new_text)
    if any(not isinstance(d, dict) for d in decisions):
        return None, "invalid decision"
    by_id = {str(d.get("hunk_id")): d for d in decisions}
    if len(by_id) != len(decisions):
        return None, "duplicate hunk decision"
    if len(hunks) != len(by_id) or any(h["id"] not in by_id for h in hunks):
        return None, "every hunk must have accept or reject"
    for h in hunks:
        decision = by_id[h["id"]]
        choice = decision.get("choice")
        if choice not in {"accept", "reject"}:
            return None, f"invalid choice for hunk {h['id']}"

        if "replacement_text" in decision:
            if choice != "accept" or not isinstance(decision["replacement_text"], str):
                return None, "replacement_text requires an accepted hunk and text"

    out: list[str] = []
    hunk_iter = iter(hunks)
    for tag, i1, i2, j1, j2 in opcodes:
        if tag == "equal":
            out.extend(old_lines[i1:i2])
            continue
        hunk = next(hunk_iter)
        decision = by_id[hunk["id"]]
        accept = decision["choice"] == "accept"
        if "replacement_text" in decision:
            out.extend(decision["replacement_text"].splitlines())
            continue
        if tag == "insert":
            if accept:
                out.extend(new_lines[j1:j2])
        elif tag == "delete":
            if not accept:
                out.extend(old_lines[i1:i2])
        elif tag == "replace":
            # Accept → only new; reject → only old. Never concatenate.
            out.extend(new_lines[j1:j2] if accept else old_lines[i1:i2])
    text = "\n".join(out)
    if (old_text or "").endswith("\n") or (new_text or "").endswith("\n"):
        if text and not text.endswith("\n"):
            text += "\n"
    return text, None


def upsert_pending_from_proposals(
    *,
    workspace_id: int,
    run_key: str,
    proposed_changes: list[dict],
) -> list[int]:
    """Replace open pending per file. Caller commits."""
    from .lifecycle import lifecycle_proposals

    saved_ids: list[int] = []
    for change in lifecycle_proposals(proposed_changes):
        if change.get("tool") in {"views", "connect"} and not change.get("lifecycle"):
            continue
        lifecycle = change.get("lifecycle") or {}
        review = change.get("review") or {}
        if not review and not lifecycle:
            continue
        file_id = change.get("file_id")
        file = db.session.get(File, int(file_id)) if file_id is not None else None
        topic_id = file.topic_id if file else change.get("topic_id")
        topic = db.session.get(Topic, topic_id) if topic_id is not None else None
        if (topic is None or int(topic.workspace_id) != int(workspace_id)
                or (file is None and lifecycle.get("kind") != "added")):
            continue

        old_agent = str(review.get("old_document_text") or "")
        new_agent = str(review.get("new_document_text") or change.get("document_text") or "")
        old_doc = str(change.get("old_document_json") or "")
        new_doc = str(change.get("new_document_json") or "")
        if not old_agent and not new_agent and not lifecycle:
            continue

        existing = AgentPendingReview.query.filter_by(file_id=file.id).first() if file else None
        if existing is None:
            existing = AgentPendingReview(file_id=file.id if file else None)
            db.session.add(existing)
        existing.workspace_id = int(workspace_id)
        existing.topic_id = topic.id
        existing.lifecycle = lifecycle
        existing.run_key = run_key or ""
        existing.old_agent_text = old_agent
        existing.new_agent_text = new_agent
        existing.old_document_json = old_doc
        existing.new_document_json = new_doc
        existing.object_updates = change.get("object_updates") or {}
        existing.tool = str(change.get("tool") or "patch_file")
        existing.created_at = datetime.utcnow()
        db.session.flush()
        saved_ids.append(int(existing.id))
    return saved_ids


def review_payload(row: AgentPendingReview) -> dict:
    payload = row.to_dict()
    lifecycle = payload.get("lifecycle") or {}
    payload["lifecycle"] = {key: value for key, value in lifecycle.items() if key != "snapshot"}
    if lifecycle.get("kind") == "added":
        from .draft_review import draft_hunks
        payload["hunks"] = draft_hunks(row.new_agent_text)
    elif lifecycle.get("kind") == "archived":
        from features.documents.services.document_agent_text import document_to_agent_text, load_objects_by_id
        file = db.session.get(File, row.file_id)
        if file is not None and file.topic_id == row.topic_id:
            payload["old_agent_text"] = document_to_agent_text(
                file.document_json or "", objects_by_id=load_objects_by_id(file.id))
        payload["new_agent_text"] = ""
        payload["hunks"] = []
    else:
        payload["hunks"] = build_hunks(row.old_agent_text, row.new_agent_text)
    return payload


def get_pending_for_file(file_id: int) -> dict[str, Any] | None:
    row = AgentPendingReview.query.filter_by(file_id=int(file_id)).first()
    return review_payload(row) if row else None


def discard_pending(file_id: int) -> bool:
    row = AgentPendingReview.query.filter_by(file_id=int(file_id)).first()
    if row is None:
        return False
    db.session.delete(row)
    return True


def archive_copy_name(file_name: str, created_at: datetime | None) -> str:
    """Archived pre-AI copy: live file name plus its creation date."""
    created = created_at or datetime.utcnow()
    return f"{file_name} {created.strftime('%Y-%m-%d')}"


def archive_copy_of_document(
    *,
    live_file: File,
    old_document_json: str,
    archive_name: str,
) -> File:
    """Deep-copy embeds into a new archived file in the same topic."""
    archived = File(
        topic_id=live_file.topic_id,
        name=archive_name,
        document_json=old_document_json or "",
        order_index=live_file.order_index,
        meta=copy.deepcopy(live_file.meta) if live_file.meta else {},
        archived_at=datetime.utcnow(),
    )
    db.session.add(archived)
    db.session.flush()

    ids = embed_ids_in_text(old_document_json or "")
    id_map: dict[int, int] = {}
    for old_id in sorted(ids):
        src = db.session.get(ObjectEmbed, old_id)
        if src is None:
            continue
        clone = clone_embed_for_document_copy(
            src, archived.id, preserve_diagram_position=False
        )
        id_map[old_id] = clone.id

    rewritten = rewrite_pointer_ids(old_document_json or "", id_map)
    archived.document_json = rewritten
    embeds = ObjectEmbed.query.filter_by(file_id=archived.id).all()
    sync_object_anchors(archived.document_json or "", embeds)
    db.session.flush()
    return archived


def finish_pending(
    file_id: int,
    *,
    decisions: list[dict[str, Any]],
    archive_name: str | None = None,
) -> dict[str, Any]:
    live = db.session.get(File, int(file_id))
    if live is None:
        return {"error": "file not found"}
    if live.archived_at is not None:
        return {"error": "archived files are read-only"}
    pending = AgentPendingReview.query.filter_by(file_id=live.id).first()
    if pending is None:
        return {"error": "no pending review"}

    chosen, err = merge_agent_text(
        pending.old_agent_text,
        pending.new_agent_text,
        decisions,
    )
    if err or chosen is None:
        return {"error": err or "merge failed"}

    name = archive_name or archive_copy_name(live.name, live.created_at)
    archive_copy_of_document(
        live_file=live,
        old_document_json=pending.old_document_json or live.document_json or "",
        archive_name=name,
    )

    known_ids = _known_object_ids(live.id)
    new_document_json, object_updates, errors = apply_agent_text_to_file(
        live.id,
        live.document_json or "",
        chosen,
        known_object_ids=known_ids,
    )
    if errors:
        return {"error": "; ".join(errors)}

    apply_errors = commit_agent_file_apply(
        live,
        new_document_json=new_document_json or "",
        object_updates=object_updates,
        source="agent",
    )
    if apply_errors:
        return {"error": "; ".join(apply_errors)}

    db.session.delete(pending)
    db.session.flush()
    return {
        "ok": True,
        "file_id": live.id,
        "archived_name": name,
        "chosen_agent_text": chosen,
    }
