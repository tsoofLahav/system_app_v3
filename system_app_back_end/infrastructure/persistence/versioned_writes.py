"""Receipts for idempotent writes. Lock the resource before lookup and commit."""

import re
from collections.abc import Callable
from hashlib import sha256
from json import dumps

from .models import Workspace, WriteReceipt, db


def lock_workspace_for_write(workspace_id: int) -> Workspace | None:
    """Lock the row and refresh any workspace already loaded in this session."""
    return db.session.get(
        Workspace, workspace_id, with_for_update=True, populate_existing=True
    )


def write_identity(data):
    """Read optional write metadata. Legacy clients can omit both fields."""
    operation_id = data.get("operation_id")
    revision = data.get("base_revision")
    if operation_id is None and revision is None:
        return None, None
    if not isinstance(operation_id, str) or not re.fullmatch(r"[0-9a-f]{32}", operation_id):
        raise ValueError("operation_id must be a 32-character hexadecimal ID")
    if type(revision) is not int or revision < 1:
        raise ValueError("base_revision must be a positive integer")
    return operation_id, revision


def request_fingerprint(data):
    return sha256(dumps(data, sort_keys=True, separators=(",", ":")).encode()).hexdigest()


def find_receipt(workspace_id, resource, operation_id):
    return db.session.get(WriteReceipt, (workspace_id, resource, operation_id))


def record_receipt(workspace_id, resource, operation_id, request_hash, response):
    db.session.add(WriteReceipt(
        workspace_id=workspace_id,
        resource=resource,
        operation_id=operation_id,
        request_hash=request_hash,
        response=response,
    ))

def apply_snapshot_write(
    workspace: Workspace,
    resource: str,
    data: dict,
    snapshot: Callable[[], dict],
    update: Callable[[], None],
) -> tuple[dict, int]:
    """Apply under the caller's workspace lock, with a replayable receipt."""
    operation_id, revision = write_identity(data)
    if operation_id is not None:
        fingerprint = request_fingerprint(
            {key: value for key, value in data.items() if key != "operation_id"}
        )
        previous = find_receipt(workspace.id, resource, operation_id)
        if previous is not None:
            if previous.request_hash != fingerprint:
                return {"error": "operation_id already used for different input"}, 400
            return previous.response, 200
        if revision != workspace.revision:
            current = snapshot()
            db.session.commit()
            return {"error": "revision conflict", "current": current}, 409

    update()
    db.session.flush()
    response = snapshot()
    if operation_id is not None:
        response["operation_id"] = operation_id
        record_receipt(workspace.id, resource, operation_id, fingerprint, response)
    db.session.commit()
    return response, 200
