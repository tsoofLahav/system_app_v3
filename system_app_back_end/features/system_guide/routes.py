from flask import Blueprint, jsonify, request
from werkzeug.exceptions import HTTPException, NotFound, BadRequest
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm.exc import StaleDataError
from application.bootstrap import default_workspace_id
from infrastructure.persistence.models import db
from .service import Guide, Review

guide_bp = Blueprint("system_guide", __name__, url_prefix="/system-guide")


@guide_bp.errorhandler(HTTPException)
@guide_bp.errorhandler(IntegrityError)
@guide_bp.errorhandler(StaleDataError)
def failed(exc):
    db.session.rollback()
    return jsonify(error=getattr(exc, "description", "Guidance changed")), (
        getattr(exc, "code", 409) if isinstance(exc, HTTPException) else 409
    )


@guide_bp.get("")
def guide():
    return jsonify(documents=Guide(default_workspace_id()).docs)


@guide_bp.get("/<key>")
def document(key):
    docs = Guide(default_workspace_id()).docs
    if key not in docs:
        raise NotFound()
    return jsonify(key=key, items=docs[key])


@guide_bp.patch("/entries/<key>")
def edit(key):
    data = request.get_json()
    if not isinstance(data, dict):
        raise BadRequest()
    value = Guide(default_workspace_id()).write(key, data)
    db.session.commit()
    return jsonify(value)


@guide_bp.get("/reviews")
def reviews():
    rows = Review.query.filter_by(workspace_id=default_workspace_id()).order_by(
        Review.id
    )
    return jsonify(
        [
            {
                k: getattr(r, k)
                for k in (
                    "id",
                    "entry_key",
                    "base_revision",
                    "previous",
                    "proposed",
                    "reason",
                )
            }
            for r in rows
        ]
    )


@guide_bp.post("/reviews/<int:rid>")
def decide(rid):
    wid = default_workspace_id()
    review = (
        Review.query.filter_by(workspace_id=wid, id=rid)
        .with_for_update()
        .first_or_404()
    )
    data = request.get_json()
    if not isinstance(data, dict):
        raise BadRequest()
    decision = data.get("decision")
    if decision == "accept" and review.entry_key.startswith("operation:"):
        from features.ai_actions.services.workspace_tools import approve
        try:
            result = approve(review)
            db.session.commit()
            return jsonify(decision=decision, result=result)
        except (ValueError, KeyError, TypeError) as exc:
            db.session.rollback()
            return jsonify(error=str(exc)), 409
    if decision == "accept":
        Guide(wid).write(
            review.entry_key,
            dict(base_revision=review.base_revision, text=review.proposed),
        )
    elif decision != "reject":
        raise BadRequest()
    db.session.delete(review)
    db.session.commit()
    return jsonify(decision=decision)


@guide_bp.get("/production")
def production():
    from features.ai_actions.services.prompt import fixed_prompt_for_workspace, chat_prompt
    from .response_preferences import preferences
    wid = default_workspace_id()
    return jsonify(fixed=fixed_prompt_for_workspace(wid), **preferences(wid),
                   chat=dict(fixed=chat_prompt(), **preferences(wid, "chat")))


@guide_bp.patch("/production")
def edit_preferences():
    from .response_preferences import save_preferences
    result = save_preferences(default_workspace_id(), request.get_json())
    db.session.commit()
    return jsonify(result)
