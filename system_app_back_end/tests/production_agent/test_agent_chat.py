import json
from unittest.mock import patch

import pytest
from flask import current_app

from features.ai_actions.routes.agent import agent_bp
from features.ai_actions.services import runner
from infrastructure.persistence.models import Workspace, SystemGuideReview, db
from tests.production_agent.test_create_file_review import database


@pytest.mark.parametrize("mode", ["consult", "review", "direct_apply"])
def test_chat_turn(database, mode):
    current_app.register_blueprint(agent_bp)
    client = current_app.test_client()
    history = [{"role": "user", "content": "What should we do?"},
               {"role": "assistant", "content": "Show Source on Home."}]
    data = dict(workspace_id=1, prompt="Continue", history=history)
    if mode != "consult":
        data["apply_mode"] = mode
    with (
        patch.object(runner, "system_prompt_for_workspace", return_value="test"),
        patch.object(runner, "_model_for_workspace", return_value="test"),
        patch.object(runner, "create_conversation", return_value="test"),
        patch.object(runner, "delete_conversation"),
        patch.object(runner, "create_response", return_value={}) as respond,
        patch.object(runner, "function_calls_from_response", side_effect=[
            [{"name": "open_file", "arguments": {"file_id": 1}, "call_id": "one"},
             {"name": "bring_file", "arguments": {"file_id": 1}, "call_id": "two"}], []
        ]),
        patch.object(runner, "output_text_from_response", return_value="Answer"),
    ):
        response = client.post("/agent/chat", json=data)
    assert response.status_code == 200, response.json
    assert response.json["summary"] == "Answer"
    assert json.loads(respond.call_args_list[0].kwargs["input"])["history"] == history
    for call in respond.call_args_list:
        names = {t["name"] for t in call.kwargs["tools"]}
        assert "open_file" in names
        if mode == "consult":
            assert not names.intersection({"reference", "get_agent_instructions"})
        assert ("bring_file" in names) == (mode != "consult")
    if mode == "consult":
        assert "read-only" in response.json["tool_trace"][1]["result"]["error"]
    assert bool(db.session.get(Workspace, 1).home_visit_file_ids) == (mode == "direct_apply")
    assert SystemGuideReview.query.count() == int(mode == "review")


def test_invalid_chat_never_runs(database):
    current_app.register_blueprint(agent_bp)
    client = current_app.test_client()
    for extra in [{"apply_mode": ""}, {"history": [{"role": "system", "content": "go"}]},
                  {"history": [{"role": "user", "content": "x" * 60001}]}]:
        assert client.post("/agent/chat", json=dict(prompt="go", workspace_id=1, **extra)).status_code == 400
