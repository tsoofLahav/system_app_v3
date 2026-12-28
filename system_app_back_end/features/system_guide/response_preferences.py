"""App-only response preferences, outside the agent-editable guide catalog."""

from werkzeug.exceptions import BadRequest, Conflict
from infrastructure.persistence.models import db, InformationPiece, SystemGuideEntry

KEYS = {
    "execution": "production:workspace:0:response_style",
    "chat": "production:workspace:0:chat_style",
}


def _note(workspace_id, kind):
    entry = db.session.get(SystemGuideEntry, (workspace_id, KEYS[kind]))
    return db.session.get(InformationPiece, entry.information_id) if entry else None


def preferences(workspace_id, kind="execution"):
    note = _note(workspace_id, kind)
    return dict(text=note.body, revision=note.content_revision) if note else dict(text="", revision=0)


def save_preferences(workspace_id, data):
    if not isinstance(data, dict):
        raise BadRequest("Invalid preferences")
    data = data.copy()
    kind = data.pop("kind", "execution")
    if not isinstance(kind, str) or kind not in KEYS or set(data) != {"text", "base_revision"}:
        raise BadRequest("Only response preferences can be changed")
    text, base = data["text"], data["base_revision"]
    if type(base) is not int or not isinstance(text, str) or len(text) > 4000 or "\x00" in text:
        raise BadRequest("Invalid response preferences")
    from infrastructure.persistence.versioned_writes import lock_workspace_for_write
    lock_workspace_for_write(workspace_id)
    note = _note(workspace_id, kind)
    if base != (note.content_revision if note else 0):
        raise Conflict("Response preferences changed")
    if not note:
        note = InformationPiece(body=text)
        db.session.add(note)
        db.session.flush()
        db.session.add(SystemGuideEntry(workspace_id=workspace_id, entry_key=KEYS[kind], information_id=note.id))
    else:
        note.body = text
    db.session.flush()
    return dict(text=note.body, revision=note.content_revision)
