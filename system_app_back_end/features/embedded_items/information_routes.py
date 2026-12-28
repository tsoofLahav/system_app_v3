from flask import abort
from infrastructure.persistence.models import InformationWindow, ObjectEmbed
from sqlalchemy.orm.exc import StaleDataError
from flask import Blueprint, jsonify, request

from infrastructure.persistence.models import InformationPiece, db
from infrastructure.http.helpers import apply_updates, get_or_404

information_bp = Blueprint("information", __name__)


def _window_only(info_id):
    return (InformationWindow.query.filter_by(information_id=info_id).first() is not None
            and ObjectEmbed.query.filter_by(information_id=info_id, type="info").first() is None)


@information_bp.errorhandler(StaleDataError)
def _stale(_error):
    db.session.rollback()
    return jsonify(error="Information changed. Reload before editing."), 409


@information_bp.route("/information/<int:info_id>", methods=["GET"])
def get_information(info_id):
    if _window_only(info_id):
        abort(404)
    return jsonify(get_or_404(InformationPiece, info_id).to_dict())


@information_bp.route("/information/<int:info_id>", methods=["PATCH"])
def update_information(info_id):
    if _window_only(info_id):
        abort(404)
    info = get_or_404(InformationPiece, info_id)
    data = request.get_json(silent=True) or {}
    if "base_revision" in data and data["base_revision"] != info.content_revision:
        return _stale(None)
    if "archived_at" in data and InformationWindow.query.filter_by(information_id=info_id).first():
        return jsonify(error="Remove the window before archiving shared information"), 409
    if "metadata" in data:
        info.metadata_ = data["metadata"]
    apply_updates(
        info,
        data,
        {"title", "body", "archived_at"},
        datetime_fields={"archived_at"},
    )
    if "body" in data:
        from features.embedded_items.inner_tasks import sync_outer_tasks_from_info

        sync_outer_tasks_from_info(info)
    db.session.commit()
    return jsonify(info.to_dict())
