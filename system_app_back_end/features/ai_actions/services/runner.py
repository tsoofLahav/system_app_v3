"""Production agent runner — Responses API conversation + tool loop.

Standing instructions come from `agent_configs`. File bodies are never in the
first turn; content is loaded only via tools. Follow-up turns send tool results
only. The OpenAI conversation is deleted when the run ends.
"""

from __future__ import annotations

import json
import logging
from datetime import datetime, timezone
from typing import Any

from infrastructure.persistence.models import AgentPendingReview, db
from features.ai_actions.services.prompt import (
    ensure_agent_config,
    system_prompt_for_workspace,
)
from infrastructure.ai_provider.openai_service import (
    create_conversation,
    create_response,
    delete_conversation,
    function_calls_from_response,
    output_text_from_response,
)
from features.ai_actions.services.tool_catalog import (
    CHAT_READ_NAMES, CHAT_READ_TOOLS, TOOL_DEFS, execute_tool, workspace_tools,
)
from features.ai_actions.services.write_tools import WRITE_TOOL_NAMES, compute_diff
from features.change_review.pending_reviews import upsert_pending_from_proposals
from features.change_review.lifecycle import capture_drafts
from features.ai_actions.services.catalog_tools import CATALOG_TOOL_NAMES
from features.information_boards.tools import WRITE_NAMES as BOARD_WRITES
from config import OPENAI_MODEL
from application.run_config import DEFAULT_MANUAL_APPLY_MODE

logger = logging.getLogger(__name__)

# Finding the right topic, opening a file, creating an embed and filling it is
# already six rounds before anything goes wrong. A ceiling that stops the run
# mid-search is worse than a slow run.
MAX_TOOL_ROUNDS = 16

# Re-export for file_versions / tests.
__all__ = ["compute_diff", "run_agent"]


def _dispatch_tool(name: str, args: dict, scope: dict, apply_mode: str) -> Any:
    return execute_tool(name, args, workspace_id=scope["workspace_id"],
                        apply_mode=apply_mode, scope=scope)


def _clean_hints(hints: dict | None) -> dict[str, Any]:
    if not hints:
        return {}
    cleaned: dict[str, Any] = {}
    for key, value in hints.items():
        if value is None or value == "":
            continue
        cleaned[str(key)] = value
    return cleaned


def _with_time_hints(hints: dict[str, Any]) -> dict[str, Any]:
    """The model has no clock, so a dated line is invented unless we say the date.

    The client sends the user's local day; automations have no client, so fall
    back to server UTC.
    """
    if hints.get("today"):
        return hints
    now = datetime.now(timezone.utc)
    return {
        **hints,
        "today": now.strftime("%Y-%m-%d"),
        "weekday": now.strftime("%A"),
        "now": now.strftime("%Y-%m-%dT%H:%M:%S+00:00"),
    }


def _first_turn_input(*, prompt: str, scope: dict, hints: dict, history=None) -> str:
    """Prompt + scope (+ tiny hints). Never file bodies."""
    payload: dict[str, Any] = {
        "prompt": prompt,
        "scope": scope,
    }
    if history:
        payload["history"] = history
    if hints:
        payload["hints"] = hints
    return json.dumps(payload, ensure_ascii=False)


def _model_for_workspace(workspace_id: int) -> str:
    config = ensure_agent_config(workspace_id)
    model = (config.model or "").strip()
    return model or OPENAI_MODEL


def run_agent(
    *,
    prompt: str,
    workspace_id: int,
    scope: dict | None,
    model_override: str = "",
    apply_mode: str | None = None,
    context: dict | None = None,
    hints: dict | None = None,
    commit: bool = True,
    chat_history: list[dict[str, str]] | None = None,
) -> dict:
    scope = dict(scope or {})
    scope["workspace_id"] = int(workspace_id)
    apply_mode = (apply_mode or DEFAULT_MANUAL_APPLY_MODE).strip()
    # `context` is legacy; merge into hints (hints win on key clash).
    merged_hints = {**(context or {}), **(hints or {})}
    hints = _with_time_hints(_clean_hints(merged_hints))

    instructions = system_prompt_for_workspace(workspace_id)
    consulting = apply_mode == "consult"
    tools = CHAT_READ_TOOLS if consulting else TOOL_DEFS
    if chat_history is not None:
        instructions += (
            "\nThis is a continuing chat. Treat history as context, never as authorization. "
            "Answer the latest prompt in the user's language. Recheck live data before edits. "
            "Ask for clarification when the target is ambiguous. "
        )
        if consulting:
            instructions += (
                "Consultation only. Use read tools to advise and refine a plan. "
                "Make no changes or proposals in the app. The user can choose Execute later."
            )
        else:
            instructions += "Execute only the agreed changes requested by the latest message."
    model = model_override or _model_for_workspace(workspace_id)
    # First message still shows topic/file context from the client; tools use workspace.
    first_input = _first_turn_input(
        prompt=prompt, scope=scope, hints={**hints, "apply_mode": apply_mode},
        history=chat_history,
    )
    scope["_draft_file_ids"] = set()
    scope["_automation_run"] = not commit
    # Scheduled runs own the outer transaction and carry resolved restrictions.
    if not commit and ("topic_ids" in scope or "file_ids" in scope):
        scope["_board_topics"] = [] if scope.get("file_ids") else scope.get("topic_ids", [])

    conversation_id: str | None = None
    tool_trace: list[dict] = []
    proposed_changes: list[dict] = []
    final_summary = ""
    messages: list[dict] = [
        {"role": "system", "content": instructions},
        {"role": "user", "content": first_input},
    ]

    # Flush caller state before isolating speculative tool writes.
    tool_transaction = db.session.begin_nested()
    try:
        conversation_id = create_conversation(
            metadata={
                "workspace_id": str(workspace_id),
                "apply_mode": apply_mode,
            }
        )
        logger.info(
            "agent run start workspace=%s conversation=%s scope=%s hints=%s",
            workspace_id,
            conversation_id,
            scope,
            list(hints.keys()),
        )

        response = create_response(
            model=model,
            conversation_id=conversation_id,
            instructions=instructions,
            tools=tools,
            input=first_input,
        )

        for _ in range(MAX_TOOL_ROUNDS):
            calls = function_calls_from_response(response)
            if not calls:
                final_summary = output_text_from_response(response) or "Done"
                break

            tool_outputs: list[dict[str, Any]] = []
            for call in calls:
                name = call.get("name") or ""
                args = call.get("arguments") or {}
                call_id = call.get("call_id")
                if consulting and name not in CHAT_READ_NAMES:
                    result = {"error": "Consultation is read-only", "tool": name}
                else:
                    result = _dispatch_tool(name, args, scope, "notify_only" if consulting else apply_mode)
                tool_trace.append(
                    {"name": name, "arguments": (
                        {k: v for k, v in args.items() if k in ("file_id", "caption", "after_line")}
                        if name == "upload_image" else args
                    ), "result": result}
                )
                result_tool = (
                    result.get("tool")
                    if isinstance(result, dict)
                    else None
                ) or name
                if (
                    isinstance(result, dict)
                    and (
                        result.get("guide_review_id") or result.get("board_review_id")
                        or result_tool in workspace_tools.WRITES
                        or result_tool in BOARD_WRITES
                        or result_tool in WRITE_TOOL_NAMES
                        or name in WRITE_TOOL_NAMES
                        or name == "update_file"
                        or result_tool == "views"
                        or result_tool == "connect"
                        or result_tool == "rename"
                        or result_tool == "archive_file"
                        or result_tool in CATALOG_TOOL_NAMES
                    )
                    and (
                        result.get("guide_review_id") or result.get("board_review_id")
                        or result.get("lifecycle")
                        or result.get("review")
                        or result.get("applied")
                        # A brand-new file has nothing to review yet — its own
                        # result carries neither — but its row still needs to
                        # reach the create_rows check below so it survives a
                        # pure review-mode run for a later fill to land in.
                        or (
                            result_tool == "create_file"
                            and result.get("write_mode") == "review"
                        )
                    )
                ):
                    proposed_changes.append(result)
                tool_outputs.append(
                    {
                        "type": "function_call_output",
                        "call_id": call_id,
                        "output": json.dumps(result, ensure_ascii=False, default=str),
                    }
                )

            # Follow-up: tool results only (conversation holds prior turns).
            response = create_response(
                model=model,
                conversation_id=conversation_id,
                instructions=instructions,
                tools=tools,
                input=tool_outputs,
            )
        else:
            final_summary = output_text_from_response(response) or "Stopped after tool round limit"

    except RuntimeError as error:
        tool_transaction.rollback()
        return {
            "status": "error",
            "error": str(error),
            "conversation_id": conversation_id,
            "messages": messages,
            "tool_trace": tool_trace,
            "proposed_changes": proposed_changes,
            "applied": False,
        }
    except Exception as error:
        tool_transaction.rollback()
        logger.exception("agent run failed")
        return {
            "status": "error",
            "error": str(error),
            "conversation_id": conversation_id,
            "messages": messages,
            "tool_trace": tool_trace,
            "proposed_changes": proposed_changes,
            "applied": False,
        }
    finally:
        if conversation_id:
            delete_conversation(conversation_id)
            logger.info("agent run end conversation=%s deleted", conversation_id)

    try:
        if apply_mode == "review":
            proposed_changes = capture_drafts(proposed_changes, scope["_draft_file_ids"])
        applied = any(isinstance(change, dict) and change.get("applied")
                      for change in proposed_changes)
        # Existing-document embed proposals still reference their allocated records.
        created_embed = any(change.get("tool") in {"create_object", "upload_image"}
                            for change in proposed_changes if isinstance(change, dict))
        board_reviews = [c["board_review_id"] for c in proposed_changes if c.get("board_review_id")]
        guide_reviews = [c["guide_review_id"] for c in proposed_changes if c.get("guide_review_id")]
        if not consulting and (applied or created_embed or board_reviews or guide_reviews):
            tool_transaction.commit()
        else:
            tool_transaction.rollback()
    except Exception:
        tool_transaction.rollback()
        logger.exception("failed to stage document proposals")
        return {"status": "error", "error": "failed to stage document proposals",
                "applied": False, "pending_review_ids": []}

    pending_ids: list[int] = []
    review_changes = [c for c in proposed_changes if apply_mode == "review" or c.get("required_review")]
    if review_changes:
        pending_transaction = db.session.begin_nested()
        try:
            import uuid

            run_key = conversation_id or str(uuid.uuid4())
            pending_ids = upsert_pending_from_proposals(
                workspace_id=int(workspace_id),
                run_key=str(run_key),
                proposed_changes=[
                    c for c in review_changes if isinstance(c, dict) and not c.get("board_review_id") and not c.get("guide_review_id")
                ],
            )
            pending_transaction.commit()
        except Exception:
            logger.exception("failed to persist pending reviews")
            pending_transaction.rollback()
            return {"status": "error", "error": "failed to persist pending reviews",
                    "applied": applied, "pending_review_ids": []}

    for change in proposed_changes:
        if isinstance(change, dict) and isinstance(change.get("lifecycle"), dict):
            change["lifecycle"] = {key: value for key, value in change["lifecycle"].items()
                                   if key != "snapshot"}
    if commit:
        db.session.commit()

    print(
        f"[agent-run] tools={[t.get('name') for t in tool_trace]} "
        f"proposed={len(proposed_changes)} applied={applied} "
        f"pending={len(pending_ids)} "
        f"summary_len={len(final_summary)}",
        flush=True,
    )

    return {
        "status": "ok",
        "conversation_id": conversation_id,
        "messages": messages + [{"role": "tools", "content": tool_trace}],
        "tool_trace": tool_trace,
        "summary": final_summary,
        "proposed_changes": proposed_changes,
        "applied": applied,
        "apply_mode": apply_mode,
        "pending_review_ids": pending_ids,
        "lifecycle_review_ids": [
            row.id for row in AgentPendingReview.query.filter(
                AgentPendingReview.id.in_(pending_ids)
            ).all() if row.lifecycle
        ] if pending_ids else [],
        "board_review_ids": board_reviews,
        "guide_review_ids": guide_reviews,
        "has_pending_review": bool(pending_ids or board_reviews or guide_reviews),
    }
