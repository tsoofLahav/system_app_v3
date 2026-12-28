from flask import Blueprint, jsonify, request
from sqlalchemy.orm.exc import StaleDataError
from application.bootstrap import default_workspace_id
from infrastructure.persistence.models import BoardReview, db
from .service import Boards, Conflict

board_bp = Blueprint("information_boards", __name__)


def service():
    wid = default_workspace_id()
    if not wid:
        raise ValueError("No workspace")
    return Boards(wid)


@board_bp.errorhandler(ValueError)
@board_bp.errorhandler(KeyError)
@board_bp.errorhandler(TypeError)
@board_bp.errorhandler(StaleDataError)
def failed(error):
    db.session.rollback()
    return (
        jsonify(error=str(error)),
        409 if isinstance(error, (Conflict, StaleDataError)) else 400,
    )


def change(name, **ids):
    args = request.get_json(silent=True) or {}
    if not isinstance(args, dict):
        raise ValueError("Expected JSON object")
    if name.startswith("delete_") and args.pop("confirmed", None) is not True:
        raise ValueError("Confirm deletion")
    result = service().command(name, {**args, **ids}, "direct_apply")
    db.session.commit()
    return jsonify(result["result"])


@board_bp.route("/information-boards", methods=["GET", "POST"])
def boards():
    if request.method == "GET":
        return jsonify(service().list_boards())
    return change("create_information_board")


@board_bp.route("/information-boards/<int:board_id>", methods=["PATCH", "DELETE"])
def board(board_id):
    return change(
        "delete_information_board"
        if request.method == "DELETE"
        else "update_information_board",
        board_id=board_id,
    )


@board_bp.put("/information-boards/order")
def order_boards():
    return change("reorder_information_boards")


@board_bp.route("/information-boards/<int:board_id>/windows", methods=["GET", "POST"])
def windows(board_id):
    if request.method == "GET":
        return jsonify(service().find(board_id))
    return change("create_information_window", board_id=board_id)


@board_bp.post("/information-boards/<int:board_id>/windows/from-embed")
def link_embed(board_id):
    data = request.get_json(silent=True)
    if not isinstance(data, dict) or type(data.get("embed_id")) is not int:
        raise ValueError("Expected an information object")
    result = service().link_embed(board_id, data["embed_id"], data.get("base_revision"))
    db.session.commit()
    return jsonify(result)


@board_bp.put("/information-boards/<int:board_id>/windows/order")
def order_windows(board_id):
    return change("reorder_information_windows", board_id=board_id)


@board_bp.route("/information-windows/<int:window_id>", methods=["PATCH", "DELETE"])
def window(window_id):
    return change(
        "delete_information_window"
        if request.method == "DELETE"
        else "update_information_window",
        window_id=window_id,
    )


@board_bp.get("/topics/<int:topic_id>/information-windows")
def topic_windows(topic_id):
    return jsonify(service().find(topic_id=topic_id))


@board_bp.get("/information-board-reviews")
def reviews():
    rows = BoardReview.query.filter_by(workspace_id=service().wid).order_by(
        BoardReview.id
    )
    return jsonify(
        [
            dict(
                id=r.id, operation=r.operation, previous=r.previous, proposed=r.proposed
            )
            for r in rows
        ]
    )


@board_bp.post("/information-board-reviews/<int:rid>")
def decide(rid):
    result = service().decide(rid, request.get_json()["decision"])
    db.session.commit()
    return jsonify(result)
