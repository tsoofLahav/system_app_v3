# Flask structure

`app.py` is the deployment entry point. Operational scripts, schema migrations and tests live in `scripts/`, `migrations/` and `tests/`. [Application composition](application/AREA.md) owns blueprint registration, workspace scoping and bootstrap.

[View the Flask unit diagram](../docs/architecture/backend-units.svg).

## Product units

- [Shared document name lookup](features/catalog/file_names.py)
- [System Guide](features/system_guide/AREA.md)
- [Information boards](features/information_boards/AREA.md)

- [Documents](features/documents/AREA.md), [embedded items](features/embedded_items/AREA.md), and [tasks](features/tasks/AREA.md)
- [Catalog](features/catalog/AREA.md) and [Home workspace](features/home_workspace/AREA.md)
- [Automations](features/automations/AREA.md), [AI actions](features/ai_actions/AREA.md), and [change review](features/change_review/AREA.md) including [draft selection](features/change_review/draft_review.py)

## Infrastructure

- [Persistence](infrastructure/persistence/AREA.md), [HTTP](infrastructure/http/AREA.md), and [media](infrastructure/media/AREA.md)
- [AI provider](infrastructure/ai_provider/AREA.md), [notifications](infrastructure/notifications/AREA.md), and the [MCP adapter (local and hosted)](infrastructure/mcp_adapter/AREA.md)

Call a unit's services for its business operations. The remaining [cross-area cascade coordinator](areas/objects/AREA.md) coordinates deletion across product units. The [architecture map](../docs/architecture/system-map.html) shows how Flask units connect to Flutter.
