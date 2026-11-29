# Area: File structure & functionality (backend)

Owns how a file's content is **modeled, stored, and converted**. Frontend counterpart: [`system_app_front_end/lib/areas/files/AREA.md`](../../../system_app_front_end/lib/areas/files/AREA.md).

## Core rule

A file is **one continuous document**. The user should feel a single flowing text — paragraphs, lists, tables, and embedded objects are all part of the same body, not separate widgets stacked together.

The document body is stored in `files.document_json`. Its embed pointers refer to data managed by the [Embedded Items unit](../../features/embedded_items/AREA.md), which also reconciles deleted pointers after file writes.

## Storage

| Column | Meaning |
|--------|---------|
| `document_json` | **Editor text (v4)** — marker string with header `%%system_app_document v4` (column name kept for now) |
| `content_revision` | Integer optimistic-concurrency token (migration [`025_file_content_revision.sql`](../../migrations/025_file_content_revision.sql)). Every `document_json` write bumps it. `PATCH /files/:id` with a body change must send `base_revision` matching the current value; mismatch → **409** + current `file` (no blind overwrite). |
| `name`, `topic_id`, `order_index` | Placement inside a topic |
| `meta` (JSONB) | Automation anchors, `template_slot`, `system_kind` (e.g. `missed_section_report` for Missed tasks, `one_time_section_archive` for One-time tasks), and misc flags |
| `archived_at` | Soft archive |

Legacy **v3 JSON** in this column is migrated to editor text on read (`File.to_dict`) and rewritten on the next save. **Spans are dropped** on migrate; the frontend then round-trips bold / italic / underline / strikethrough / links in v4 marker lines (size and colour still drop). Spec: frontend [`DOCUMENT_TEXT.md`](../../../system_app_front_end/lib/areas/files/editor/DOCUMENT_TEXT.md).

## Which files a topic shows

`files.order_index` is the shared file order for a topic — phone and computer use the same list. `topics.file_layout` is desktop presentation only (phone has no layouts). `auto` follows file count: 1 → `single`, 2 → `split`, 3+ → `hero`. A picked layout has a fixed number of slots — `single` 1, `split` 2, `hero` 3 (large pane on the start edge), `grid` all of them — and files fill those slots in `order_index` order. Leftover stored ids `hero_left`, `hero_right`, and `row` still load (`hero_*` as `hero`, `row` as `grid`).

A file past the last slot is **not on screen**. It is not archived and not marked; it is simply further down the order than the layout has room for, and the user reaches it by rearranging the topic.

This is why there is no flag on the file. Prominence is a property of the topic's arrangement, so the only thing the backend stores is the order and the layout. `files.is_essence` existed for this and was dropped in [`migrations/004_topic_file_layout.sql`](../../migrations/004_topic_file_layout.sql); ordering already carried the same information, since arranging always wrote the shown files first.

## Editor text (v4 — source of truth)

Stored body starts with `%%system_app_document v4`, then marker text:

```text
%%system_app_document v4
Hello
world

[INFO id="42"]

[BULLET_LIST]
- point 1
[/BULLET_LIST]
```

- Blocks separated by `\n\n`; soft break inside a paragraph = `\n`.
- Gaps: `[SPACER]` / `[SPACER n="N"]`. Consecutive empty paragraphs stay as separate `n="1"` markers on apply (do not merge into `n="2"`). Clients expand `n` to that many empties. A bare blank line in agent text (`A\n\n\nB`) must also become a spacer on apply — lookalike paints that gap, and Finish used to drop it.
- Objects are **pointer lines only** (`[INFO id="N"]`, `[TASK_LIST id="N"]`, `[IMAGE id="N"]`, `[GRAPH id="N"]`, `[TABLE id="N"]`). Content lives in object tables / `objects.payload`.
- Move object = cut/paste the pointer line ([`document_marker_text.py`](services/document_marker_text.py)).

### Lists and tables

Lists stay fenced in the file string (`[BULLET_LIST]…`, `[ORDERED_LIST]…`). **Tables are objects** (`type=table`, `payload.rows`). Pointer `[TABLE id]` for plain grids; `[GRAPH id]` when `payload.chart.enabled` (same object type). Legacy structure fences `[TABLE]…[/TABLE]` without an id migrate to a table object on open.

### How objects fit in

| Rule | Meaning |
|------|---------|
| Pointer only in SoT | Never store info body / tasks inside the file text |
| Top-level only | Pointers are top-level parts — never inside a list/table fence |
| Delete cascades | Removing a pointer goes through objects cascade |

Creating via `POST /files/:id/objects` inserts a typed pointer at `block_index`.

## Two projections of the same file

| Representation | Where | Used for |
|----------------|-------|----------|
| **Editor text** | `files.document_json` (v4 header) | Persistence, editor, cut/paste/move |
| **Agent text** | Derived on demand | AI reading/writing, search, diffs |

Agent text **expands** pointers with live object payloads (same fences as before). Apply **collapses** back to pointers + `object_updates` ([`document_agent_text.py`](services/document_agent_text.py)). Rejects unknown ids and silent drops of existing embeds.

| Fence (agent) | Shape |
|-------|--------|
| `SPACER` | Extra blank gaps |
| `TASK_LIST` | `title="…"` on the opener is the list header (`task_lists.title`); ACTIVE/DONE checkbox lines (expanded) |
| `INFO` | First line title, remaining body (expanded) |
| `IMAGE` | `caption` + optional `url` + optional `width` 0–1 (expanded). Extra pictures in the same object are extra `url="…"` lines inside `[IMAGE]…[/IMAGE]` |
| `GRAPH` | Chart table sugar: chartType + 2 TSV rows (+ colors); object type is `table` |
| `TABLE` | Full grid TSV rows (expanded); object type `table` |

Format examples: [`content/production_agent/reference.md`](../../../content/production_agent/reference.md)

What the user sees **inside the file** is in those fences (list header, tasks, info title/body, table/graph cells, image caption/url/width). Tags, related links, and view membership live on the object graph / views — not in agent text.

## Modules

| Module | Role |
|--------|------|
| [`services/document_marker_text.py`](services/document_marker_text.py) | Editor text (v4): migrate, pointers, insert/move/remove; shared emit helpers |
| [`services/document_v3.py`](services/document_v3.py) | Legacy v3 JSON parse/migrate; insert pointer delegates to marker text |
| [`services/document_agent_text.py`](services/document_agent_text.py) | Editor text ↔ expanded agent text |
| [`services/document_promote.py`](services/document_promote.py) | Promote legacy inline embeds → object rows; writes v4 editor text |
| [`services/file_versions.py`](services/file_versions.py) | Snapshot before agent/automation writes |
| [`services/file_ops.py`](services/file_ops.py) | Create / archive / unarchive without a request — used by automations and by the HTTP routes |
| [`services/home_visits.py`](services/home_visits.py) | Files visiting Home (`workspaces.home_visit_file_ids`) plus the mixed Home canvas order (`workspaces.home_canvas_file_ids`, migration [`023_home_canvas_order.sql`](../../migrations/023_home_canvas_order.sql)). Automations and ⌘K share both. `topics.file_layout` stays desktop-only. |

Home is a built-in working topic, distinct from `is_system` Reports (which is hidden in Archive). Existing clients identify Home by the literal name `Home`. The server identifies its row by the bootstrapped Daily file's `meta.automation_anchor`, falling back to the first house-icon topic when that marker is missing, and restores the `Home` name, no colour, and no type during bootstrap and topic listing. Agent and topic routes reject changes to Home's identity or appearance; layout and order remain editable. This also repairs a Home row whose name was translated by an older agent run.
| [`services/file_snapshot.py`](services/file_snapshot.py) | Clone a snippet (marker text + objects) onto a file, append or replace |
| [`services/archive_files.py`](services/archive_files.py) | Paginated archive listing + heading search (no document bodies) |
| [`routes/files.py`](routes/files.py) | File CRUD, `GET /files/:id/agent-text`, `POST /files/:id/apply-snippet`, archive pages, `GET`/`PUT /home-visits` |
| [`routes/file_versions.py`](routes/file_versions.py) | History and `POST /files/:id/diff` |
| [`routes/topics.py`](routes/topics.py) | Topics — the container files live in. `GET /topics/:id/task-lists` lists task-list objects in **live** files of that topic (objects join files, `archived_at` null). |
| [`routes/topic_types.py`](routes/topic_types.py) | User-defined topic kinds (`/topic-types`) |
| [`services/template_slots.py`](services/template_slots.py) | Stamp `files.meta.template_slot` when a topic becomes a type template |
| [`services/type_templates.py`](services/type_templates.py) | Hidden per-type template topic (`is_template`); detach a live topic into that shell |
| [`services/system_topics.py`](services/system_topics.py) | Built-in **Reports** topic (`is_system`); Archive only, not user-editable |
| [`services/clone_topic_skeleton.py`](services/clone_topic_skeleton.py) | Copy file structure (names, layout, empty objects) onto a new topic — automations' `template_slot` clone |
| [`services/clone_topic_content.py`](services/clone_topic_content.py) | Duplicate a topic, or copy a type template's files with content using the [shared embed-copy service](../../features/embedded_items/clone_embed.py) |

## Topic types

`topics.is_system` (migration [`022_topic_is_system.sql`](../../migrations/022_topic_is_system.sql)) marks the built-in **Reports** topic. It is created on `GET /topics`, never listed as a working topic, and cannot be PATCHed or deleted. Leftover-task reports and closed one-time section archives are standing archived files in that topic.

A type is a row in `topic_types`, not a tag. Each type has an English `name` and a Hebrew `name_he`; the app shows the one that matches the UI language. `topics.topic_type_id` is optional (Home stays untyped). A type points at a hidden `is_template` topic (`template_topic_id`), edited from Preferences — not a working topic. Creating a topic of that type copies the template's **files with content**. Changing a topic's type later does not re-apply the template. **Duplicate** (`clone_from_topic_id`) copies that topic in full: live file bodies, object content (tasks, info, tables/graphs, images), in-topic links, tags, icon, and colour. Archived files, views, and automations are not copied. If a type still points at a live topic, listing types clones it into a new hidden template and leaves the original visible.

`files.meta.template_slot` is a stable key (`doc`, `plan`, …) stamped from the file name when the topic is set as the template, so automations can still find “the doc file” after a rename. Copies inherit the same key. Hebrew or empty names fall back to `file-{id}`.

## Sending documents to the app

`File.to_dict()` includes `document_json` unless a caller opts out, and the file lists the app reads from **must not** opt out. The topic screen renders every file of a topic inline from one `GET /topics/:id/files` response; there is no second request per file.

Leaving the document out of that response is a data-loss bug, not a display one: each editor opens empty, and the first keystroke saves that emptiness over the stored document. `tests/files/test_file_routes_document.py` guards it.

`include_document=False` is for callers that only want names — currently the agent's file listing, so a tool call does not pour every document into the prompt, and the archive page list (`GET /topics/:id/archive/files`), which loads bodies only for the selected preview via `GET /files/:id/agent-text`. That same agent-text endpoint is what the frontend paints as the read-only file (archive, arrange, bring-file, AI review). Marker `document_json` is storage, not a display format.

## Rules

- Persist editor text (v4 header). Migrate legacy v3 JSON on read; do not write new v3 JSON.
- Never store expanded object bodies in the file — pointers only.
- Never drop an embed pointer during a programmatic edit; fail loudly instead.
- Save a file version before any agent or automation write.
- Any endpoint the editor loads a file from must include `document_json`.
- Document writes bump `content_revision`. User `PATCH` of `document_json` requires matching `base_revision` or returns 409 with the current file.

## Known gaps

Agent text round-trip is not yet lossless. Open issues, worst first:

| Gap | Effect |
|-----|--------|
| `run_agent` commits without checking tool errors after `applied` | A failed later tool can still leave earlier writes committed |
| `_escape_cell` escapes `\` and in-cell tab; rows join with visible `\t` | A newline in a table cell becomes an extra row on read |
| Unmatched fence markers in plain text advance one char without emitting it | Text like `Hello [TABLE] world` loses characters |
| Malformed list/task lines are skipped with `continue` | Items vanish with no error |
| Size / colour not in v4 editor text yet | Bold / italic / underline / strikethrough / links round-trip; size and colour still drop until compact tags ship |

Agent write path: `commit_agent_file_apply` promotes legacy embeds, versions the file, writes v4 `document_json`, applies `object_updates`, then purges unreferenced embeds. Review proposals include `object_updates`; Accept uses `POST /files/:id/apply-agent-text` (not a bare document PATCH). Id-less `[TABLE]` fences are rejected on write.

`_sync_task_list` updates live `tasks` rows in place: exact title match first, then leftover lines pair in order. Extra incoming lines insert new rows; extra existing rows go through `delete_task_cascade` (view memberships and that task's description links). Apply never soft-archives a task — Archive is archived **files**, including the deep-copy Finish makes of the previous file. Changing a task title, info text, table cell, or image caption remaps description `anchor` offsets the same way user typing does.

### Markers are rejected, not degraded

`validate_agent_text_markers` runs before every write. A fence that is opened and never closed, a closer with no opener, or a list carrying an attribute all fail with a line-numbered error the agent can act on.

This is not cosmetic. `parse_agent_text` needs an open **and** a close: without the pair it falls through, and the run becomes a paragraph that keeps the marker as characters (minus the `[`, which the scanner ate). That text then reaches the file, and the user reads `BULLET_LIST]` in their own document. Rejecting costs the agent one retry; degrading costs the user their content.

## Sync boundary (2026-09-08)

File ORM writes now use `content_revision` as SQLAlchemy version_id_col, atomically rejecting stale UPDATE/DELETE statements. StaleDataError rolls back and returns HTTP 409 with the current file when available. Metadata writes can also advance this revision. Bulk SQL bypasses this guard. Regression: test_file_content_revision.py uses two isolated ORM sessions.

## Presentation profiles

Profiles reuse Workspace ownership; no user table or schema migration is needed. Existing data remains in the first workspace (displayed as Personal when named Default). New workspaces start with an empty Home/Daily journal. Requests carry X-Workspace-Id, launch snapshots use workspace-specific filenames, and Home visits already use workspace-specific keys. Unknown profiles fail rather than falling back to personal data. Switching flushes pending editor/object writes, saves the snapshot, then remounts a fresh AppState after keyboard idle.

Agent text task lists preserve skipped tasks in a `SKIPPED:` section, separate from `ACTIVE:` and `DONE:`, so unrelated AI edits do not silently reactivate skipped work.

### Copying an object into a file

The object chrome menu offers **Copy object**; Copy with the document caret on
an object also writes only its marker pointer. Paste a single object pointer in
the document body to create a fresh independent object at the caret, including
its content and formatting. Existing paragraph/list paste is unchanged.
The editor flushes pending source edits, uses the atomic object-clone endpoint,
and reloads/focuses the new object after keyboard idle. Failed paste shows an
error without inserting a dangling pointer. See objects `AREA.md` for copied
fields and relationships.
