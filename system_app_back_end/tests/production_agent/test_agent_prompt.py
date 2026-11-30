"""Tests for production agent prompt loading."""

from unittest.mock import MagicMock, patch

from features.ai_actions.services.prompt import (
    DEFAULT_TOOL_ALLOWLIST,
    load_prompt_file,
    load_reference_section,
    operational_suffix,
    system_prompt_for_workspace,
)


def test_load_prompt_file_is_short_standing_instructions():
    text = load_prompt_file()
    assert "## App structure" in text
    assert "## Tools" in text
    assert "## Agent text" in text
    assert "## Input" in text
    assert "list" in text
    assert "list_archived" in text
    assert "find_file" in text
    assert "find_object" in text
    assert "create_object" in text
    assert "create_file" in text
    assert "views" in text
    assert "patch_file" in text
    assert "one `patch_file` call" in text
    assert "[SPACER" in text
    # A row added after the closing marker lands under the table, not in it.
    assert "before** its closing marker" in text
    assert "search_tasks" not in text
    assert "Scope is hard" not in text
    # Examples stay in reference.md — no code fences in the standing prompt.
    assert "```" not in text


def test_prompt_states_task_identity_connections_and_file_archive():
    text = load_prompt_file()
    assert "A **task** exists once" in text
    assert "**Connections** stay when you edit" in text
    assert "archived **files**" in text
    assert "Finishes a review" in text


def test_prompt_treats_scope_and_hints_as_context_only():
    """Where the user stands must never read as where the edit has to happen."""
    text = load_prompt_file()
    assert '"this line", "this file", "this topic"' in text
    assert "assigned workspace are available even when they are closed" in text
    assert "Use `open_topic` to check the type and live files" in text


def test_default_tool_allowlist():
    assert "list" in DEFAULT_TOOL_ALLOWLIST
    assert "list_archived" in DEFAULT_TOOL_ALLOWLIST
    assert "create_object" in DEFAULT_TOOL_ALLOWLIST
    assert "create_file" in DEFAULT_TOOL_ALLOWLIST
    assert "views" in DEFAULT_TOOL_ALLOWLIST
    assert "search" not in DEFAULT_TOOL_ALLOWLIST
    assert "search_tasks" not in DEFAULT_TOOL_ALLOWLIST


def test_reference_sections():
    agent_text = load_reference_section("agent_text")
    assert "[BULLET_LIST]" in agent_text
    assert "[TASK_LIST" in agent_text
    assert "## tools" not in agent_text

    assert "A new row goes after the last row" in agent_text
    assert "updates the existing task rows" in agent_text

    tools = load_reference_section("tools")
    assert "do not recreate an object" in tools
    assert "patch_file" in tools
    assert "find_file" in tools
    assert "list_archived" in tools
    assert "create_object" in tools
    assert "create_file" in tools
    assert "views" in tools
    assert "search_tasks" not in tools
    assert "[BULLET_LIST]" not in tools

    everything = load_reference_section("all")
    assert "[BULLET_LIST]" in everything
    assert "patch_file" in everything


def test_system_prompt_for_workspace_uses_db_and_suffix():
    config = MagicMock()
    config.system_prompt = "Stored production rules."
    with patch("features.ai_actions.services.prompt.ensure_agent_config", return_value=config):
        prompt = system_prompt_for_workspace(1)
    assert "Stored production rules." in prompt
    assert operational_suffix() in prompt
    assert "reference" in prompt
