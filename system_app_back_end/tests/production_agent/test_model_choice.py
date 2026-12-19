"""Which model runs, and how each kind of model is tuned.

The stored `agent_configs.model` used to default to a mini model nobody chose,
which quietly outranked the environment. Empty must mean "the deployment's
model" so a deploy can change it.
"""

from unittest.mock import MagicMock, patch

from infrastructure.ai_provider.openai_service import (
    create_response,
    is_reasoning_model,
)
from features.ai_actions.services.prompt import ensure_agent_config
from features.ai_actions.services.runner import _model_for_workspace
from config import OPENAI_MODEL


def _config(model: str) -> MagicMock:
    config = MagicMock()
    config.model = model
    return config


def test_blank_stored_model_falls_back_to_the_deployment():
    with patch(
        "features.ai_actions.services.runner.ensure_agent_config",
        return_value=_config(""),
    ):
        assert _model_for_workspace(1) == OPENAI_MODEL


def test_stored_model_is_a_deliberate_override():
    with patch(
        "features.ai_actions.services.runner.ensure_agent_config",
        return_value=_config("gpt-5.6-luna"),
    ):
        assert _model_for_workspace(1) == "gpt-5.6-luna"


def _ensure_with_stored_model(model: str) -> MagicMock:
    """Run `ensure_agent_config` against an existing row holding `model`."""
    config = _config(model)
    config.system_prompt = "Stored rules."
    query = MagicMock()
    query.filter_by.return_value.first.return_value = config
    with (
        patch("features.ai_actions.services.prompt.AgentConfig") as agent_config,
        patch("features.ai_actions.services.prompt.db"),
    ):
        agent_config.query = query
        ensure_agent_config(1)
    return config


def test_legacy_default_model_is_cleared_on_read():
    """No one chose gpt-4o-mini — it was a column default, so it is not an override."""
    assert _ensure_with_stored_model("gpt-4o-mini").model == ""


def test_a_real_override_survives():
    assert _ensure_with_stored_model("gpt-5.6-terra").model == "gpt-5.6-terra"


def test_is_reasoning_model():
    assert is_reasoning_model("gpt-5.6")
    assert is_reasoning_model("o3-mini")
    assert not is_reasoning_model("gpt-4o")
    assert not is_reasoning_model("")


def _sent_kwargs(model: str) -> dict:
    client = MagicMock()
    with patch(
        "infrastructure.ai_provider.openai_service._client",
        return_value=client,
    ):
        create_response(
            model=model,
            conversation_id="conv_1",
            instructions="be useful",
            tools=[],
            input="hello",
        )
    return client.responses.create.call_args.kwargs


def test_reasoning_model_gets_effort_and_no_temperature():
    kwargs = _sent_kwargs("gpt-5.6")
    assert kwargs["reasoning"] == {"effort": "low"}
    assert "temperature" not in kwargs


def test_chat_model_still_gets_temperature():
    kwargs = _sent_kwargs("gpt-4o")
    assert kwargs["temperature"] == 0.2
    assert "reasoning" not in kwargs


def test_chat_model_selection_and_default(monkeypatch):
    from flask import Flask
    from features.ai_actions.routes import agent
    from features.ai_actions.services import model_choices

    app = Flask(__name__)
    app.register_blueprint(agent.agent_bp)
    client = app.test_client()
    monkeypatch.setattr(model_choices, "_cached", (0, ()))
    ids = MagicMock(return_value=["gpt-5-mini", "gpt-5-mini-2026-01-01", "gpt-image-2"])
    monkeypatch.setattr(model_choices, "available_model_ids", ids)
    run = MagicMock(return_value={"status": "ok"})
    monkeypatch.setattr(agent, "run_agent", run)
    body = {"prompt": "hello", "workspace_id": 1}
    assert client.post("/agent/run", json=body).status_code == 200
    assert run.call_args.kwargs["model_override"] == ""
    ids.assert_not_called()
    assert client.get("/agent/models").json == ["gpt-5-mini"]
    assert client.post("/agent/run", json=dict(body, model="gpt-5-mini")).status_code == 200
    assert run.call_args.kwargs["model_override"] == "gpt-5-mini"
    assert client.post("/agent/run", json=dict(body, model="other")).status_code == 400
    ids.assert_called_once()


def test_action_model_round_trip_and_automation(monkeypatch):
    from flask import Flask
    from features.ai_actions.routes import ai_actions
    from features.automations.services.actions.ai import _prompt_and_mode
    from infrastructure.persistence.models import AiAction, db

    app = Flask(__name__)
    app.config["SQLALCHEMY_DATABASE_URI"] = "sqlite://"
    db.init_app(app)
    app.register_blueprint(ai_actions.ai_actions_bp)
    monkeypatch.setattr(ai_actions, "valid_model", lambda v: v in ("", "gpt-5-mini"))
    with app.app_context():
        AiAction.__table__.create(db.engine)
        action = AiAction(workspace_id=1, name="Test", name_he="בדיקה", prompt="hi")
        db.session.add(action)
        db.session.commit()
        path = f"/ai-actions/{action.id}"
        client = app.test_client()
        for model in ("gpt-5-mini", ""):
            assert client.patch(path, json={"model": model}).json["model"] == model
            assert _prompt_and_mode({"action_id": action.id})[2] == model
            with patch.object(ai_actions, "run_agent", return_value={}) as run:
                assert client.post(path + "/run", json={}).status_code == 200
                assert run.call_args.kwargs["model_override"] == model
