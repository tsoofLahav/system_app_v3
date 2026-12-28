from features.ai_actions.services.model_choices import valid_model, agent_models
from flask import Blueprint, jsonify, request

from infrastructure.persistence.models import File, db
from infrastructure.http.helpers import get_or_404
from features.ai_actions.services.runner import run_agent
from features.ai_actions.services.write_tools import (
    _object_updates_from_json,
    commit_agent_file_apply,
)
from features.change_review.routes import register_review_routes
from application.run_config import DEFAULT_MANUAL_APPLY_MODE

agent_bp = Blueprint("agent", __name__)


@agent_bp.get("/agent/models")
def list_agent_models():
    return jsonify(agent_models())


@agent_bp.route("/agent/run", methods=["POST"])
def agent_run():
    return _run(request.get_json(silent=True) or {})


@agent_bp.post("/agent/chat")
def agent_chat():
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        return jsonify(error="chat object required"), 400
    mode = data.get("apply_mode", "consult")
    if mode not in ("consult", "review", "direct_apply"):
        return jsonify(error="invalid chat mode"), 400
    history = data.get("history", [])
    if not isinstance(history, list) or len(history) > 40:
        return jsonify(error="invalid chat history"), 400
    for turn in history:
        if (not isinstance(turn, dict) or set(turn) != {"role", "content"}
                or turn["role"] not in ("user", "assistant")
                or not isinstance(turn["content"], str)):
            return jsonify(error="invalid chat turn"), 400
    if (not isinstance(data.get("prompt"), str) or not data["prompt"].strip()
            or type(data.get("workspace_id")) is not int
            or not isinstance(data.get("scope", {}), dict)
            or not isinstance(data.get("hints", {}), dict)):
        return jsonify(error="invalid chat request"), 400
    if sum(len(turn["content"]) for turn in history) > 60000:
        return jsonify(error="chat history too long"), 400
    return _run({**data, "apply_mode": mode}, chat_history=history)


def _run(data, **options):
    prompt = data.get("prompt")
    workspace_id = data.get("workspace_id")
    if not prompt or not workspace_id:
        return jsonify({"error": "prompt and workspace_id are required"}), 400

    apply_mode = data.get("apply_mode") or DEFAULT_MANUAL_APPLY_MODE
    model = data.get("model", "")
    if not valid_model(model):
        return jsonify({"error": "Unsupported agent model"}), 400
    result = run_agent(
        **options,
        model_override=model,
        prompt=prompt,
        workspace_id=int(workspace_id),
        scope=data.get("scope") or {},
        apply_mode=apply_mode,
        context=data.get("context") or {},
        hints=data.get("hints") or {},
    )
    status_code = 200 if result.get("status") == "ok" else 500
    return jsonify(result), status_code


@agent_bp.route("/files/<int:file_id>/apply-agent-text", methods=["POST"])
def apply_agent_text_route(file_id):
    """Accept a reviewed proposal: document_json + object_updates atomically."""
    file = get_or_404(File, file_id)
    data = request.get_json(silent=True) or {}
    new_body = data.get("document_json")
    if new_body is None:
        return jsonify({"error": "document_json is required"}), 400
    object_updates = _object_updates_from_json(data.get("object_updates"))
    errors = commit_agent_file_apply(
        file,
        new_document_json=str(new_body),
        object_updates=object_updates,
        source="agent",
    )
    if errors:
        db.session.rollback()
        return jsonify({"error": "; ".join(errors)}), 400
    db.session.commit()
    return jsonify(file.to_dict())


register_review_routes(agent_bp)
