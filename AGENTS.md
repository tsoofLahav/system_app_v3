# AGENTS.md

System App is a **document-centric** productivity app: **Topic → File → continuous text with embedded objects**.

**Start here:** [`DEVELOPMENT.md`](DEVELOPMENT.md) — how we work, v3 status, deploy loop, unit map, and an index of every other doc. Situational rules live in [`NOTES.md`](NOTES.md).

## Code is organized by unit

Flutter and Flask define their units separately. Each unit has an `AREA.md` and an architecture diagram alongside its code.

- [Architecture map](docs/architecture/system-map.html) shows product units, infrastructure, application composition and the contracts between Flutter and Flask.
- [Flutter map](system_app_front_end/lib/README.md) and [Flask map](system_app_back_end/areas/README.md) link to the unit documentation.
- Read the relevant `AREA.md` before changing a unit, and update it in the same commit when its rules change.

## Domain

- **Workspace** — top container (single default from bootstrap)
- **Topic** — holds files; tagged with user-defined tags
- **File** — one continuous document stored as v4 marker text (`%%system_app_document v4`) in `files.document_json`
- **Object** — embedded task list, info piece, image, or graph
- **View** — user-created task list; membership only, never a copy
- **Automation** — a saved agent run on a schedule

## Two different agents

| Agent | Instructions |
|-------|--------------|
| **Coding agent** (Cursor) | [`DEVELOPMENT.md`](DEVELOPMENT.md) + `AREA.md` files. Before editing the file editor / embeds / `AppState` notify paths, read [**Editor keyboard safety**](NOTES.md#editor-keyboard-safety) in `NOTES.md` (avoids `KeyDownEvent … already pressed`). |
| **Production agent** (in-app AI) | `agent_configs.system_prompt` in the DB, sourced from [`content/production_agent/system_prompt.md`](content/production_agent/system_prompt.md) |

## Read-only

[`CONSTITUTION.md`](CONSTITUTION.md) defines product purpose and principles. Never edit it — ask the user if it seems outdated.
