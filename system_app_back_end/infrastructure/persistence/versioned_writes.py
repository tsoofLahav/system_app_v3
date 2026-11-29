"""Receipts for idempotent writes. Lock the resource before lookup and commit."""

import re
from hashlib import sha256
from json import dumps

from .models import WriteReceipt, db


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
