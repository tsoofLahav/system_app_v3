"""Tests for production agent prompt loading."""

from unittest.mock import MagicMock, patch

from features.ai_actions.services.prompt import (
    DEFAULT_TOOL_ALLOWLIST,
    load_prompt_file,
    load_reference_section,
    operational_suffix,
    system_prompt_for_workspace,
)


def test_prompt_routes_navigation_by_type_topic_and_file_name():
    text = load_prompt_file()
    assert "select only topics with that type" in load_reference_section("tools")
    assert "list(kind=files, topic_id=…)" in text
    assert "find_file" in text
    assert "owning topic and type" in text
    assert "Open the chosen document with `open_file`" in text
    assert "including closed files" in load_reference_section("tools")


def test_prompt_explains_review_and_preserves_editing_rules():
    text = load_prompt_file()
    assert len(text.split()) < 400
    for rule in (
        "resolves review proposals per document",
        "draft stays out of the live topic until accepted",
        "type assignment also require review",
        "before the closing marker",
        "[SPACER",
    ):
        assert rule in load_reference_section("all")
    for rule in (
        "`notify_only`",
        "one `patch_file` call",
        "Preserve embed IDs and existing links",
        "A task exists once",
        "reference(section=tools)",
        "Archived files are read-only",
    ):
        assert rule in text
    assert "```" not in text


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
    with patch("features.ai_actions.services.prompt.ensure_agent_config", return_value=config), patch("features.system_guide.response_preferences.preferences", return_value={"text": ""}):
        prompt = system_prompt_for_workspace(1)
    assert "Stored production rules." in prompt
    assert operational_suffix() in prompt
    assert "reference" in prompt
