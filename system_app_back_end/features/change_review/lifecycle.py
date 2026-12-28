"""Stage document lifecycle changes independently of the live document catalog."""

from areas.objects.services.delete_cascade import delete_file_cascade
from features.catalog.topic_operations import live_topic
from features.documents.services import file_ops, file_snapshot
from features.documents.services.document_agent_text import (
    document_to_agent_text,
    load_objects_by_id,
)
from infrastructure.persistence.models import AgentPendingReview, File, Topic, db


def capture_drafts(changes, draft_ids):
    """Capture final draft state and remove transaction-local documents before commit."""
    staged = []
    for file_id in sorted(draft_ids):
        file = db.session.get(File, file_id)
        if file is None:
            continue
        objects = load_objects_by_id(file.id)
        staged.append({
            "tool": "create_file", "topic_id": file.topic_id, "write_mode": "review",
            "review": {"new_document_text": document_to_agent_text(
                file.document_json or "", objects_by_id=objects)},
            "lifecycle": {"kind": "added", "name": file.name,
                          "destination_topic_id": file.topic_id,
                          "destination_topic": db.session.get(Topic, file.topic_id).name,
                          "snapshot": {"document_json": file.document_json,
                                       "objects": list(objects.values())}},
        })
        delete_file_cascade(file.id)
    db.session.flush()
    return [change for change in changes if isinstance(change, dict) and change.get("file_id") not in draft_ids] + staged


def lifecycle_proposals(changes):
    """Combine a placement proposal with the same document's final text proposal."""
    by_file = {}
    additions = []
    for change in changes:
        if not isinstance(change, dict):
            continue
        file_id = change.get("file_id")
        if file_id is None:
            if (change.get("lifecycle") or {}).get("kind") == "added":
                additions.append(change)
        elif change.get("write_mode") != "notify_only":
            aggregate = by_file.setdefault(file_id, {})
            if change.get("review") or change.get("lifecycle"):
                aggregate.update(change)
    return additions + list(by_file.values())


def finish_lifecycle(review_id, workspace_id, decisions):
    from .pending_reviews import finish_pending

    row = db.session.get(AgentPendingReview, review_id)
    if row is None or row.workspace_id != workspace_id or not row.lifecycle:
        return {"error": "review not found"}, 404
    file_id = row.file_id
    # File mutations and archive cleanup acquire the file before the pending row.
    file = (db.session.get(File, file_id, with_for_update=True, populate_existing=True)
            if file_id is not None else None)
    row = db.session.get(AgentPendingReview, review_id, with_for_update=True, populate_existing=True)
    if row is None or row.workspace_id != workspace_id or row.file_id != file_id:
        return {"error": "review not found"}, 404
    if not row.lifecycle:
        return {"error": "review changed while it was being accepted"}, 409
    change = row.lifecycle
    kind = change["kind"]
    if kind not in {"added", "moved", "archived"}:
        return {"error": "unsupported lifecycle operation"}, 409
    try:
        if kind == "added":
            from .draft_review import selected_snapshot
            snapshot = selected_snapshot(row, decisions)
            topic = live_topic(workspace_id, change["destination_topic_id"], lock=True)
            file = file_ops.create_file(topic_id=topic.id, name=change["name"], place_first=True)
            file_snapshot.apply_snippet_to_file(file, snapshot, append=False)
            db.session.delete(row)
        else:
            if (file is None or file.archived_at is not None
                    or file.topic_id != change["source_topic_id"]
                    or file.content_revision != change["base_revision"]):
                return {"error": "document changed since the review was created"}, 409
            live_topic(workspace_id, file.topic_id)
            target = (live_topic(workspace_id, change["destination_topic_id"], lock=True)
                      if kind == "moved" else None)
            if kind == "moved" and row.old_agent_text != row.new_agent_text:
                result = finish_pending(file.id, decisions=decisions)
                if result.get("error"):
                    return result, 409
            else:
                db.session.delete(row)
            if target is None:
                # Flush the reviewed proposal deletion before archive removes pending rows.
                db.session.flush()
                file_ops.archive_file(file)
            else:
                file_ops.move_file_to_topic(file, topic_id=target.id)
                file_ops.place_file_first(file)
    except ValueError as error:
        return {"error": str(error)}, 409
    return {"ok": True, "file_id": file.id}, 200
