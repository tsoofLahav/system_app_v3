"""HTTP adapter for Home visit membership and canvas order."""

from flask import Blueprint, jsonify, request

from infrastructure.persistence.models import db
from infrastructure.persistence.versioned_writes import (
    apply_snapshot_write,
    lock_workspace_for_write,
)
from features.documents.services.file_ops import reorder_live_files
from .home_visits import (
    canvas_ids_of,
    home_topic_for_workspace,
    live_visit_ids,
    set_canvas_ids,
    set_visit_ids,
)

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
    return lock_workspace_for_write(int(workspace_id))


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
        ids = _parse_ids(data, "file_ids")
        order = _parse_ids(data, "canvas_order") if "canvas_order" in data else None
        owned = _parse_ids(data, "owned_file_order") if "owned_file_order" in data else None

        def snapshot():
            pruned = live_visit_ids(workspace)
            db.session.flush()
            return _response(workspace, pruned)

        def update():
            if owned is not None:
                home = home_topic_for_workspace(workspace.id)
                if home is None:
                    raise ValueError("Home topic not found")
                reorder_live_files(home.id, owned)
            set_visit_ids(workspace, ids)
            if order is not None:
                set_canvas_ids(workspace, order)

        write = {
            "file_ids": ids,
            "canvas_order": order,
            "base_revision": data.get("base_revision"),
            "operation_id": data.get("operation_id"),
        }
        if owned is not None:
            write["owned_file_order"] = owned
        response, status = apply_snapshot_write(workspace, _RESOURCE, write, snapshot, update)
        return jsonify(response), status
    except ValueError as error:
        db.session.rollback()
        return jsonify({"error": str(error)}), 400
