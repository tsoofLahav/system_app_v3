"""HTTP adapter for Home visit membership and canvas order."""

from flask import Blueprint, jsonify, request

from infrastructure.persistence.models import Workspace, db
from infrastructure.persistence.versioned_writes import (
    find_receipt,
    record_receipt,
    request_fingerprint,
    write_identity,
)
from .home_visits import canvas_ids_of, live_visit_ids, set_canvas_ids, set_visit_ids

_RESOURCE = "home-visits"


def register_home_routes(blueprint: Blueprint) -> None:
    blueprint.add_url_rule("/home-visits", view_func=list_home_visits, methods=["GET"])
    blueprint.add_url_rule("/home-visits", view_func=replace_home_visits, methods=["PUT"])


def _workspace_for_visits():
    from application.bootstrap import default_workspace_id

    data = request.get_json(silent=True) or {}
    workspace_id = (
        data.get("workspace_id")
        or request.args.get("workspace_id", type=int)
        or default_workspace_id()
    )
    if workspace_id is None:
        return None
    # Serialize receipt lookup, revision checks and visit pruning for this row.
    return db.session.get(Workspace, int(workspace_id), with_for_update=True, populate_existing=True)


def _response(workspace, file_ids):
    return {
        "file_ids": file_ids,
        "canvas_order": canvas_ids_of(workspace),
        "revision": workspace.revision,
    }


def list_home_visits():
    workspace = _workspace_for_visits()
    if workspace is None:
        return jsonify({"error": "workspace not found"}), 404
    ids = live_visit_ids(workspace)
    db.session.flush()
    response = _response(workspace, ids)
    db.session.commit()
    return jsonify(response)


def _parse_ids(data, key):
    raw = data.get(key) or []
    if not isinstance(raw, list):
        raise ValueError(f"{key} must be a list")
    try:
        return [int(item) for item in raw]
    except (TypeError, ValueError, OverflowError):
        raise ValueError(f"{key} must be integers") from None


def replace_home_visits():
    workspace = _workspace_for_visits()
    if workspace is None:
        return jsonify({"error": "workspace not found"}), 404
    data = request.get_json(silent=True) or {}
    try:
        operation_id, revision = write_identity(data)
        ids = _parse_ids(data, "file_ids")
        order = _parse_ids(data, "canvas_order") if "canvas_order" in data else None
    except ValueError as error:
        return jsonify({"error": str(error)}), 400

    if operation_id is not None:
        fingerprint = request_fingerprint({"file_ids": ids, "canvas_order": order, "base_revision": revision})
        previous = find_receipt(workspace.id, _RESOURCE, operation_id)
        if previous is not None:
            if previous.request_hash != fingerprint:
                return jsonify({"error": "operation_id already used for different input"}), 400
            return jsonify(previous.response)
        if revision != workspace.revision:
            current = _response(workspace, live_visit_ids(workspace))
            db.session.flush()
            current["revision"] = workspace.revision
            db.session.commit()
            return jsonify({"error": "revision conflict", "current": current}), 409

    set_visit_ids(workspace, ids)
    if order is not None:
        set_canvas_ids(workspace, order)
    pruned = live_visit_ids(workspace)
    db.session.flush()
    response = _response(workspace, pruned)
    if operation_id is not None:
        response["operation_id"] = operation_id
        record_receipt(workspace.id, _RESOURCE, operation_id, fingerprint, response)
    db.session.commit()
    return jsonify(response)
