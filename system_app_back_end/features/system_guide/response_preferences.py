"""App-only response preferences, outside the agent-editable guide catalog."""

from werkzeug.exceptions import BadRequest, Conflict
from infrastructure.persistence.models import db, InformationPiece, SystemGuideEntry

KEY = "production:workspace:0:response_style"


def _note(workspace_id):
    entry = db.session.get(SystemGuideEntry, (workspace_id, KEY))
    return db.session.get(InformationPiece, entry.information_id) if entry else None


def preferences(workspace_id):
    note = _note(workspace_id)
    return dict(text=note.body, revision=note.content_revision) if note else dict(text="", revision=0)


def save_preferences(workspace_id, data):
    if not isinstance(data, dict) or set(data) != {"text", "base_revision"}:
        raise BadRequest("Only response preferences can be changed")
    text, base = data["text"], data["base_revision"]
    if type(base) is not int or not isinstance(text, str) or len(text) > 4000 or "\x00" in text:
        raise BadRequest("Invalid response preferences")
    note = _note(workspace_id)
    if base != (note.content_revision if note else 0):
        raise Conflict("Response preferences changed")
    if not note:
        note = InformationPiece(body=text)
        db.session.add(note)
        db.session.flush()
        db.session.add(SystemGuideEntry(workspace_id=workspace_id, entry_key=KEY, information_id=note.id))
    else:
        note.body = text
    db.session.flush()
    return dict(text=note.body, revision=note.content_revision)
