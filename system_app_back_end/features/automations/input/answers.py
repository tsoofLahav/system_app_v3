"""Find input fields and validate, store, and format automation answers."""

import hashlib
import json
from datetime import datetime

from features.automations.services.scope import resolve_scope
from infrastructure.persistence.models import AiAction, Automation, Topic, db


def _steps_requiring_input(automation: Automation):
    for position, step in enumerate(automation.steps or [], 1):
        if step.get("kind") != "ai":
            continue
        action_id = step.get("action_id")
        action = db.session.get(AiAction, int(action_id)) if action_id is not None else None
        if step.get("requires_user_input") or (action and action.requires_user_input):
            yield position, action


def input_steps(automation: Automation) -> list[dict]:
    return [
        {
            "position": position,
            "name": action.name if action else "",
            "name_he": action.name_he if action else "",
            "prompt": (action.user_input_prompt or "") if action else "",
        }
        for position, action in _steps_requiring_input(automation)
    ]


def input_steps_version(steps: list[dict]) -> str:
    serialized = json.dumps(steps, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(serialized.encode()).hexdigest()


def automation_requires_user_input(automation: Automation) -> bool:
    return next(_steps_requiring_input(automation), None) is not None


def input_topics(automation: Automation) -> list[dict]:
    resolved = resolve_scope(automation.scope, workspace_id=automation.workspace_id)
    ids = resolved.get("topic_ids") or []
    query = Topic.query.filter(
        Topic.workspace_id == automation.workspace_id,
        Topic.archived_at.is_(None),
        Topic.is_template.is_(False),
        Topic.is_system.is_(False),
    )
    if "topic_ids" in resolved:
        query = query.filter(Topic.id.in_([int(i) for i in ids]))
    return [
        {"id": t.id, "name": t.name, "color": t.color}
        for t in query.order_by(Topic.order_index, Topic.id).all()
    ]


# Keep in sync with `complimentaryInputMaxChars` in automation_input_dialog.dart.
COMPLIMENTARY_INPUT_MAX_CHARS = 12_000


def cleaned_user_input_text(value: object) -> str:
    text = str(value or "").strip()
    if len(text) > COMPLIMENTARY_INPUT_MAX_CHARS:
        raise ValueError(
            f"input for a topic is longer than {COMPLIMENTARY_INPUT_MAX_CHARS} characters"
        )
    return text


def _clean_input_note(payload: dict) -> dict:
    text = cleaned_user_input_text(payload.get("text"))
    by_topic = payload.get("by_topic") or {}
    return {
        "text": text,
        "by_topic": {
            str(key): cleaned_user_input_text(value)
            for key, value in by_topic.items()
        } if isinstance(by_topic, dict) else {},
    }


def store_user_input(automation: Automation, payload: dict) -> dict:
    if "by_step" in payload:
        version = input_steps_version(automation.steps or [])
        expected = {str(position) for position, _ in _steps_requiring_input(automation)}
        answers = payload["by_step"]
        if payload.get("steps_version") != version:
            raise ValueError("automation steps changed; reopen the input dialog")
        if (
            not isinstance(answers, dict)
            or set(answers) != expected
            or any(not isinstance(note, dict) for note in answers.values())
        ):
            raise ValueError("input must match the AI steps that request it")
        stored = {
            "steps_version": version,
            "by_step": {key: _clean_input_note(note) for key, note in answers.items()},
        }
    else:
        stored = _clean_input_note(payload)
    stored["submitted_at"] = datetime.utcnow().isoformat()
    automation.pending_user_input = stored
    db.session.flush()
    return stored


def _user_input_block(label: str, value: str) -> str:
    heading = " ".join(str(label).split()) or "topic"
    return f"--- user input · {heading} ---\n{value}\n---"


def format_user_input_for_prompt(payload: dict | None) -> str:
    """Each topic's note is a delimited block so newlines stay with that topic.

    A single `- label: value` line used to break as soon as the user wrote a
    paragraph: later lines looked like unassigned text, and the long note
    never landed with the others.
    """
    if not payload:
        return ""
    by_topic = payload.get("by_topic") or {}
    topic_blocks = []
    if isinstance(by_topic, dict):
        for key, value in by_topic.items():
            note = str(value or "").strip()
            if not note:
                continue
            topic = db.session.get(Topic, int(key)) if str(key).isdigit() else None
            label = topic.name if topic is not None else key
            topic_blocks.append(_user_input_block(label, note))
    text = str(payload.get("text") or "").strip()
    if text and not topic_blocks:
        return text
    blocks = []
    if text:
        blocks.append(_user_input_block("all topics", text))
    blocks.extend(topic_blocks)
    return "\n\n".join(blocks)
