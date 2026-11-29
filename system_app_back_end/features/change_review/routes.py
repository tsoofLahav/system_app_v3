"""HTTP handlers for pending changes and topic review acknowledgement."""

from flask import Blueprint, jsonify, request

from infrastructure.persistence.models import File, Topic, db
from infrastructure.http.helpers import get_or_404

from .pending_reviews import (
    discard_pending,
    finish_pending,
    get_pending_for_file,
)


def register_review_routes(blueprint: Blueprint) -> None:
    # Keep the existing agent blueprint endpoint names.
    blueprint.add_url_rule("/files/<int:file_id>/pending-review", view_func=get_pending_review, methods=["GET"])
    blueprint.add_url_rule("/files/<int:file_id>/pending-review", view_func=delete_pending_review, methods=["DELETE"])
    blueprint.add_url_rule("/files/<int:file_id>/pending-review/finish", view_func=finish_pending_review, methods=["POST"])
    blueprint.add_url_rule("/topics/<int:topic_id>/pending-reviews", view_func=topic_pending_reviews, methods=["GET"])
    blueprint.add_url_rule("/topics/<int:topic_id>/review-complete", view_func=topic_review_complete, methods=["POST"])


def get_pending_review(file_id):
    get_or_404(File, file_id)
    pending = get_pending_for_file(file_id)
    return jsonify({"pending": pending})


def delete_pending_review(file_id):
    get_or_404(File, file_id)
    if not discard_pending(file_id):
        return jsonify({"error": "no pending review"}), 404
    db.session.commit()
    return jsonify({"ok": True})


def finish_pending_review(file_id):
    get_or_404(File, file_id)
    data = request.get_json(silent=True) or {}
    decisions = data.get("decisions")
    if not isinstance(decisions, list):
        return jsonify({"error": "decisions array required"}), 400
    result = finish_pending(
        file_id,
        decisions=decisions,
        archive_name=data.get("archive_name"),
    )
    if result.get("error"):
        db.session.rollback()
        return jsonify(result), 400
    db.session.commit()
    return jsonify(result)


def topic_pending_reviews(topic_id):
    from features.automations.services.review_tracking import topic_review_state
    return jsonify(topic_review_state(get_or_404(Topic, topic_id)))


def topic_review_complete(topic_id):
    from features.automations.services.review_tracking import acknowledge_topic
    topic = get_or_404(Topic, topic_id)
    data = request.get_json(silent=True) or {}
    acknowledge_topic(topic, data.get("run_ids") or [])
    db.session.commit()
    return jsonify({"ok": True})
