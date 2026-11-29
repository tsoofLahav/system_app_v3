"""HTTP adapter for Home visit membership and canvas order."""

from flask import Blueprint, jsonify, request

from infrastructure.persistence.models import db
from .home_visits import canvas_ids_of, live_visit_ids, set_canvas_ids, set_visit_ids


def register_home_routes(blueprint: Blueprint) -> None:
    # Use the existing blueprint to preserve the Flask endpoint names.
    blueprint.add_url_rule("/home-visits", view_func=list_home_visits, methods=["GET"])
    blueprint.add_url_rule("/home-visits", view_func=replace_home_visits, methods=["PUT"])


def _workspace_for_visits():
    from application.bootstrap import default_workspace_id
    from infrastructure.persistence.models import Workspace

    data = request.get_json(silent=True) or {}
    workspace_id = (
        data.get("workspace_id")
        or request.args.get("workspace_id", type=int)
        or default_workspace_id()
    )
    if workspace_id is None:
        return None
    return db.session.get(Workspace, int(workspace_id))


def list_home_visits():
    workspace = _workspace_for_visits()
    if workspace is None:
        return jsonify({"error": "workspace not found"}), 404
    ids = live_visit_ids(workspace)
    db.session.commit()
    return jsonify({"file_ids": ids, "canvas_order": canvas_ids_of(workspace)})


def replace_home_visits():
    workspace = _workspace_for_visits()
    if workspace is None:
        return jsonify({"error": "workspace not found"}), 404
    data = request.get_json(silent=True) or {}
    raw = data.get("file_ids") or []
    if not isinstance(raw, list):
        return jsonify({"error": "file_ids must be a list"}), 400
    ids = []
    for item in raw:
        try:
            ids.append(int(item))
        except (TypeError, ValueError):
            return jsonify({"error": "file_ids must be integers"}), 400
    set_visit_ids(workspace, ids)
    if "canvas_order" in data:
        raw_order = data.get("canvas_order") or []
        if not isinstance(raw_order, list):
            return jsonify({"error": "canvas_order must be a list"}), 400
        order = []
        for item in raw_order:
            try:
                order.append(int(item))
            except (TypeError, ValueError):
                return jsonify({"error": "canvas_order must be integers"}), 400
        set_canvas_ids(workspace, order)
    pruned = live_visit_ids(workspace)
    db.session.commit()
    return jsonify({"file_ids": pruned, "canvas_order": canvas_ids_of(workspace)})
