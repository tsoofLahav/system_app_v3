from flask import abort
from infrastructure.persistence.models import db


def set_purpose(row, data, *, create=False):
    if "purpose" not in data:
        return
    if not isinstance(data["purpose"], str):
        abort(400, description="Invalid purpose")
    if not create:
        db.session.refresh(row, ["purpose", "purpose_revision"], with_for_update=True)
        if data.get("purpose_revision") != row.purpose_revision:
            abort(409, description="Purpose changed. Reopen to review.")
        row.purpose_revision += 1
    row.purpose = data["purpose"].strip()
