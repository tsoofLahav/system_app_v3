# Embedded item management

This Flask unit owns creation, editing, copying and deletion of embedded items, and the rules for their payloads and connections.

![Embedded item management architecture](architecture.svg)

## Interfaces

- [Object routes](routes.py) keep the existing file-object, clone, link, tag, and graph endpoints. [Information routes](information_routes.py) serve and edit the backing info rows.
- [Create](create_embed.py), [copy](clone_embed.py), and [delete](delete_embed.py) are internal service entry points. The caller owns the transaction. Object mutations that insert or remove pointers use the file area's marker and revision operations.
- A task-list embed references task data. Deleting it delegates task-list cleanup to the task service. [Inner checkbox synchronization](inner_tasks.py) handles linked info and task titles through the existing task rules.
- [The object graph](object_graph.py) exposes connections to the agent, file routes, and task routes. Topic duplication and review share `clone_embed_for_document_copy`. Topic duplication preserves diagram position and copies tags and internal links. Review archive copies omit diagram position and leave tags and links with the original. Each caller rewrites its own document pointers. Clipboard paste shares backing task and information copying, including task title styles. It separately copies tags and recreates view memberships.

## Verification

Run `python -m pytest -q tests/objects` from the backend directory. [Clipboard tests](../../tests/objects/test_clone_embed.py) use normal blueprint registration and cover independent identities, typed data, tags, memberships, revision conflicts, and invalid requests.

## What an object is

An object is a **piece of information with special qualities** — something that behaves differently from plain text because it can be tracked, toggled, ordered, filtered, or linked.

Plain sentences live in the document body. Anything the system needs to *reason about* becomes an object.

Objects live in the `objects` table and appear inside a file through an `embed` block that points at `objects.id`. The [files area](../documents/AREA.md) owns **placement and in-file presentation**; this unit owns **embedded content, type-specific payloads, links and item deletion**. [Tasks](../tasks/AREA.md) own task rows, lists and view memberships.

| Type | Backing storage | Special quality |
|------|-----------------|-----------------|
| `task_list` | `task_lists` + `tasks` | Ordering, active/done/inactive/pending, views |
| `info` | `information_pieces` | Linkable into the object graph (links map) |
| `image` | `objects.payload` | Uploaded asset reference + caption. Agent `upload_image` accepts a finished picture and stores `/images/…`; the insert bar still creates an empty slot for the user to pick a file |
| `table` | `objects.payload` | Grid (`payload.rows`); optional **chart** quality (`payload.chart`) — pointer `[TABLE id]` or `[GRAPH id]` when chart is on |

Migration `007_table_object.sql` moves legacy `type=graph` rows into `table` + `chart`.

Every object has a stable id, file id, type, optional typed FKs / payload, and timestamps. The document owns position; the object owns data.

## Shared rules with the file

| Rule | Meaning |
|------|---------|
| Embed is a pointer | Marker line e.g. `[INFO id="N"]` / `[TASK_LIST id="N"]` / `[TABLE id="N"]` — no payload in the file |
| Top-level only | Never nested inside list or table fences in editor text |
| Create inserts the block | `POST /files/:id/objects` (and agent `create_object`) create the row **and** insert the embed at `block_index` via [`create_embed.py`](create_embed.py) |
| Delete cascades | `delete_object_embed_cascade` removes the object and strips the embed from `document_json` |

## Information and the object graph

An `info` object holds a piece of knowledge (`title`, `body`, `metadata`). The file UI edits them as one text field (first line → `title`); storage and agent text stay title + body. Graph node titles are the stored title — empty stays empty (the map paints a fallback; Connect info hides unnamed infos). Do not coerce empty titles to `"Info"`.

**Inner tasks** are checkbox lines in `information_pieces.body` (`☐` / `☑`; legacy `- [ ]` / `- [x]` / `- ☐` still parse), not `tasks` rows. They have no views, list order, or membership. Preferred storage is the glyph without a list dash. If a task has a description link to that info: all inner done → outer done; all inner active → outer active; mixed → leave the outer; outer done → every inner done; outer active → every inner active. Inactive / pending outers are left alone. Sync lives in [`inner_tasks.py`](inner_tasks.py) and runs from info PATCH, agent `_sync_info`, and task status writes.

The `links` table is the workspace **object graph**, keyed by **`objects.id`** for object endpoints (migration `006` also adds `links.kind`, `links.anchor`, `tags.icon`).

| Column | Meaning |
|--------|---------|
| `source_type`, `source_id` | Host: an object (`info` / `task_list` / `table` / …) or a **task** (`source_type='task'`, `source_id=tasks.id`). Related: one info. |
| `target_type`, `target_id` | Related: the other info. Description: the connected info. |
| `kind` | `related` (default) or `description` |
| `anchor` | Description span on the **host**: `{ segment_id, start, end }` (`file_id` optional) |

| Kind | Shape | How it is created |
|------|-------|-------------------|
| **Related** | **info ↔ info** only | Object chrome or map node → Add connection |
| **Description** | **Marked text → an info** | Field menu → Connect info… On a **task title**, stored on the task (`source_type=task`, `anchor.segment_id` = `task:{id}`) so the underline stays with that task. On other objects, stored on the host object. Many spans per host are allowed. Self-links are rejected. |

Description and related stay separate. Text inside an info does **not** create a map edge; chrome **Add connection…** (or `action=related`) does. Deleting one kind does **not** delete the other.

Task title description links travel with the task row (`description_links` on task payloads and view memberships). `GET /files/:id/description-links` also returns task-hosted links whose home list lives in that file, so in-file underlines keep working. Older `task_list` + `#t{index}` links still paint only if looked up by that slot — new Connect info uses `task:{id}`. `delete_task_cascade` drops those rows. Agent edits of a fence update that same host (`_sync_info` / `_sync_task_list` / table payload merge) and leave related + description links on its id. Description **anchors** (`start`/`end`) remap with the same prefix/suffix diff as user typing, so inserting text before a connected span moves the underline with those glyphs. Dropping the pointer (or a task checkbox line) is what cascade-deletes the object and its connections.

| Endpoint | Role |
|----------|------|
| `GET /objects/graph?workspace_id=` | Info nodes (title, body, topic_id/color, tag_ids, `diagram_x`/`diagram_y`) + related info↔info edges for the objects map (description edges skipped) |
| `PUT /objects/graph/positions` | Batch-write map coordinates `{ workspace_id, positions: [{ object_id, x, y }] }` |
| `GET/POST /objects/:id/links` | List / create connections. Related: `target_object_id` (info). Description: `target_object_id` (info) + `anchor` on **this** host |
| `PATCH /objects/:id/links/:link_id` | Description only: new `anchor` (start/end move with the host text) |
| `POST /tasks/:id/links` | Description only: `target_object_id` (info) + `anchor` on **this** task title. `PATCH/DELETE /tasks/:id/links/:link_id` |
| `GET /files/:id/description-links` | Description links whose **source object or task** lives in that file (peer = target info) |
| `PUT /objects/:id/tags` | Replace object tags |
| `PATCH /tags/:id` | Update tag name/color/icon |
| `PATCH /objects/:id` | `sort_key`, `anchor`, image/table/**info** `payload` (info uses this for `look`), and `diagram_x` / `diagram_y` |

Object GET / file object list payloads include `tags[]` and `connections[]` (undirected related + description rows with a `peer` summary). Deleting an object or file removes links where it is source **or** target.

## Image and table payloads

| Type | Typical payload |
|------|-----------------|
| `image` | `{ "url", "path", "width", "caption", "look"? }` — `width` is 0–1 of the file pane (full = `1`); the picture keeps its aspect ratio. `look`: `none` (default) / `frame` / `greyscale` / `frame_greyscale`. Adjacent pictures can merge into `{ "images": [{url, caption}, …] }` with the first pane also mirrored on `url` / `caption` so older readers still see one picture |
| `table` | `{ "rows": [[{ "text" }], …], "chart"?: { "enabled", "chartType", "colors" }, "look"? }` — `look`: `grid` (default) / `open` / `lined`. Normalize keeps `look`. |
| `info` | Title/body on `information_pieces`. Optional `objects.payload.look`: `card` (default) / `plain` / `ruled` |

Omitted `look` means the current (default) chrome. No migration. Task lists have no look.

Chart tables use the same `table` type; agent text still expands them as `[GRAPH id chartType=…]` with two TSV rows (+ optional colors). New charts start with empty cells. Normalize helpers: [`table_payload.py`](table_payload.py). Spec: production agent system prompt.

**Naming:** “object graph” = info **links map** (`GET /objects/graph`). “Chart table” / `[GRAPH]` pointer = visualization quality on a table object.

## Deletion

File marker text defines embed membership. File writes and agent writes call [`purge_unreferenced_embeds_for_file`](delete_embed.py) to delete removed pointers' backing items, links and tags. The file and workspace cascade coordinator invokes the same item deletion operation when it deletes a containing file.

## Clipboard object copies

Copy stores only the marker pointer. `POST /files/:file_id/objects/clone`
resolves `source_object_id` at paste time, creates independent object/backing
rows, and inserts the new pointer at `block_index` in one transaction. The
request requires the destination `base_revision`; cross-workspace sources are
rejected. No migration or change to deletion semantics.

Copies preserve title/body, rich spans and metadata, payload (including design,
image references, table/chart data), tags, and task status/order/dates. Tasks get
new IDs and fresh memberships in the same views, appended under the destination
topic. Automation ownership and object connections are not copied. Each paste
reads the latest source, so a deleted source cannot be pasted.

Connect-info choices exclude archived information pieces and info whose file or topic is archived. The graph API exposes `is_archived` for this picker filter; existing links remain intact.

Board-owned information uses the board service for writes and revision checks. The embedded information endpoints exclude it.

## Agent workspace tools

Workspace tools clone existing embeds through clone_embed_in_file and use the file revision for object writes.

Table payloads retain folded_columns as sorted, unique zero-based column indices. Folding preserves row data.

Agent uploads insert an image pointer with a stable /images/ URL. Existing images and manual empty slots stay unchanged.

[Information routes](information_routes.py) accept base_revision and reject stale writes. [Deletion](delete_embed.py) retains information referenced by a window.
