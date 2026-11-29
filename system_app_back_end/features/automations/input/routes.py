"""HTTP entry points for collecting automation input."""

from flask import Blueprint, jsonify, request

from features.automations.services.input_queue import (
    active_input_run,
    enqueue_input_run,
    find_input_submission,
)
from features.automations.services.section_windows import mark_input_received
from infrastructure.persistence.models import Automation, db
from infrastructure.http.helpers import get_or_404

from .answers import input_steps, input_steps_version, input_topics, store_user_input

automation_input_bp = Blueprint("automation_input", __name__)


@automation_input_bp.route("/automations/<int:automation_id>/submit-input", methods=["POST"])
def submit_automation_input(automation_id):
    automation = Automation.query.filter_by(id=automation_id).with_for_update().first_or_404()
    data = request.get_json(silent=True) or {}
    submission_id = data.get("submission_id")
    if submission_id is not None:
        if not isinstance(submission_id, str) or len(submission_id) != 32:
            return jsonify({"error": "invalid submission identifier"}), 400
        previous = find_input_submission(automation_id, submission_id)
        if previous is not None:
            return jsonify({"run": previous.to_dict()}), 202
    if active_input_run(automation_id) is not None:
        return jsonify({"error": "The automation is already processing input"}), 409
    try:
        stored = store_user_input(automation, data)
    except ValueError as error:
        return jsonify({"error": str(error)}), 400
    mark_input_received(automation)
    run = enqueue_input_run(automation, stored, submission_id)
    db.session.commit()
    return jsonify({"run": run.to_dict(), "user_input": stored}), 202


@automation_input_bp.route("/automations/<int:automation_id>/input-topics", methods=["GET"])
def automation_input_topics(automation_id):
    automation = get_or_404(Automation, automation_id)
    return jsonify(input_topics(automation))


@automation_input_bp.route("/automations/<int:automation_id>/input-fields", methods=["GET"])
def automation_input_fields(automation_id):
    automation = get_or_404(Automation, automation_id)
    return jsonify({
        "topics": input_topics(automation),
        "steps": input_steps(automation),
        "steps_version": input_steps_version(automation.steps or []),
    })
