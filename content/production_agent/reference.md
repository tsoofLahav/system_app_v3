# Production agent reference

Call the `reference` tool with `section` when you need examples. Do not memorize this whole file up front.

## agent_text

You read/write **agent text** (never raw JSON, never the stored pointer-only form). The app stores pointer markers for embeds; `open_file` **expands** them so you see real task/info/graph content. When you write, keep every embed `id="…"` — the app collapses bodies back into object rows.

Real newlines separate lines (`open_file` also returns `document_lines` with 1-based numbers). Extra blank gaps use `[SPACER n="…"]` (n 1–12; omit n for 1). Table/graph cells are joined with the two characters `\t` (not a raw tab).

### Spacer

```text
Intro paragraph.

[SPACER n="2"]

Next section.
```

### Heading

```text
## Goals
```

Give headings a space after the hashes and a separate line. Paragraphs and list items use **bold**, *italic*, ~~strikethrough~~, <u>underline</u>, and <color value="#29866B">**colored text**</color>. Keep existing ¬underline¬ and ~strike~ markers on reads. Escape literal markdown punctuation with a backslash. Keep embedded object fences intact.

### Lists

```text
[BULLET_LIST]
- Item one
  - Nested item
- Item two
[/BULLET_LIST]

[ORDERED_LIST]
1. Step one
2. Step two
[/ORDERED_LIST]
```

To grow a list, `add` the item line after the last item — inside the markers. Repeating `[BULLET_LIST]` starts a second list instead:

```text
patch_file: {"edits": [{"op": "add", "line": 20, "text": "- Item three", "end_line": 0}]}
```

### Table object

```text
[TABLE id="11"]
Header A\tHeader B
Value 1\tValue 2
[/TABLE]
```

One line per row. Cells are separated by the two characters `\t`. In-cell tab/backslash are escaped as `\\t` and `\\`. Preserve `id="…"`. Never invent object ids. A `[TABLE]` fence **without** `id="…"` is rejected on write.

A new row goes after the last row, inside the markers. Adding after the `[/TABLE]` line writes a paragraph under the table instead:

```text
patch_file: {"edits": [{"op": "add", "line": 31, "text": "Value 3\tValue 4", "end_line": 0}]}
```

### Task list embed

```text
[TASK_LIST id="42" title="Week"]
ACTIVE:
- [ ] Call clinic
DONE:
- [x] Done item
[/TASK_LIST]
```

`title="…"` on the opener is the list header (the line above the tasks). Change it with `replace` on that opening line. `title=""` clears it. A fence with no `title` attribute leaves the stored header unchanged.

Writing this fence updates the existing task rows. Keep a checkbox line to keep that task (and its view). Drop a line only to delete that task.

### Info embed

```text
[INFO id="17"]
Lens notes
Practice morning and evening.
Track progress weekly.
[/INFO]
```

First line = title; rest = body. `open_file` may also return `object_extras` with `title` and `Links: [{ id, type, title }]`.

### Image embed

```text
[IMAGE id="5" caption="Screenshot" url="/images/shot.png" width="0.5"]
```

The `url` is an uploaded path returned by `upload_image`. Do not invent one, and do not leave an `[IMAGE]` with no url — that is an empty slot. `caption` is the label under the picture. `width` is the display size as a fraction of the file pane (0.125–1); omit it to leave the current size.

Several pictures in one object (side-by-side in the file) expand as extra `url="…"` lines inside the same fence so they are not dropped on `open_file`:

```text
[IMAGE id="5" caption="Left" url="/images/a.png" width="0.5"]
url="/images/b.png" caption="Right"
[/IMAGE]
```

Single pictures stay one line, with no closer.

### Chart table (graph sugar)

A graph is a **table object with chart quality** — same object type, pointer tagged `[GRAPH]`:

```text
[GRAPH id="8" chartType="bar"]
Week1\tWeek2\tWeek3
10\t20\t15
#4A90D9\t#E07A5F\t#3D405B
[/GRAPH]
```

Row 1 = labels, row 2 = values, optional row 3 = colors. Same `\t` cell separator. Preserve every `id="…"`. Never invent object ids.

## tools

### Navigation and review

When filtering by type, select only topics with that type. App context can locate the current selection or other documents, including closed files. The user resolves review proposals per document. A new draft stays out of the live topic until accepted. In app review mode topic creation, type creation and type assignment also require review. When adding rows, insert before the closing marker.

### Navigate and organize topics

- `find_topic`: `{"name":"Training"}`. Read the returned IDs and types before choosing a match.
- `open_topic`: `{"topic_id":12}`. Check the type and live files, then call `open_file` with the selected file ID.
- `list_topic_types`: `{}`. Use the returned IDs when assigning a type.
- `create_topic_type`: `{"name":"Training","name_he":"אימונים"}`.
- `create_topic`: `{"name":"Weekly training","topic_type_id":5}`. Use null for no type.
- `set_topic_type`: `{"topic_id":12,"topic_type_id":5}`. Use null to clear the assignment.
- `bring_file`: `{"file_id":7}` shows the same document on Home. Repeating it leaves the order unchanged. Resolve names with `find_file`. Review requests appear in System.
- `move_file`: `{"file_id":7,"topic_id":12}`. The topic ID is the destination.
- `archive_file`: `{"file_id":7}`. Review runs propose archiving, moving and adding files. Catalog changes in review runs require approval.

### `list`

```json
{ "kind": "files", "topic_id": 0 }
```

`kind`: `topics` | `files` | `objects`. `topic_id` `0` = whole workspace. `files` are **live only** — archived files are on `list_archived`.

`files` and `objects` come back **grouped by topic**, so you can see which topic each file belongs to:

```json
{
  "kind": "files",
  "grouped_by": "topic",
  "topics": [
    { "topic_id": 2, "topic": "nutrition", "topic_type": "process", "archived": false,
      "files": [{ "id": 7, "name": "daily log", "archived": false }] },
    { "topic_id": 3, "topic": "fitness", "topic_type": "process", "archived": false,
      "files": [{ "id": 12, "name": "week plan", "archived": false }] }
  ]
}
```

`objects` nests one level deeper — topic → file → objects:

```json
{
  "kind": "objects",
  "grouped_by": "topic",
  "topics": [
    { "topic_id": 3, "topic": "fitness", "topic_type": "process",
      "files": [{ "file_id": 12, "file": "week plan",
                  "objects": [{ "id": 42, "type": "task_list", "name": "Week" }] }] }
  ]
}
```

### `list_archived`

```json
{ "topic_id": 0 }
```

Same grouping as `list` `kind=files`, but only archived files. `topic_id` `0` = whole workspace. `find_file` / `open_file` can still hit an archived file by id or name; writes stay rejected.

`topics` returns `{ id, name, topic_type, archived, file_count }`. Match the subject of the ask to a topic name (and its type) first; only then pick a file inside it.

### `find_file`

```json
{ "file_id": 0, "name": "plan", "topic_id": 3 }
```

Or `{ "file_id": 12, "name": "", "topic_id": 0 }`. Each hit is `{ id, name, topic_id, topic, topic_type, archived }` — confirm `topic` is the one you meant.

### `find_object`

```json
{ "object_id": 0, "name": "clinic", "type": "task_list", "topic_id": 0 }
```

Each hit is `{ id, type, name, file_id, file, topic_id, topic, topic_type }`.

### `open_file`

Load one file. Returns `name` + `topic` + `topic_type` (so you can confirm where you landed), `document_plain` (agent text), `document_lines` (`[{line, text}, …]` 1-based), and optional `object_extras`.

### `create_file`

```json
{ "topic_id": 3, "name": "week plan" }
```

Creates an empty file in that topic and returns `file_id`. Then `open_file` and `patch_file` / `rewrite_file` to fill it. `topic_id` comes from `list` / `find_file` — never invent one.

### `create_object`

```json
{ "file_id": 12, "type": "task_list", "title": "Week", "body": "", "after_line": 0 }
```

Creates a task list, info, table or graph and returns its object ID. Use `open_file` then `patch_file` to fill it.

### `upload_image`

Use an existing file, including an image created by the client. Open the destination first. Pass its numeric `file_id` and, over MCP, fresh `base_revision`. Attach the file in `image` using ChatGPT file input, or send raw `image_base64` from the file. Choose one. Optional `caption` labels the image. `after_line` defaults to 0 (append). Accepts PNG, JPEG, WebP or GIF up to 8 MiB and 20 MP. No generation, external links or local paths. Reopen after applying. Never fabricate attachment references or bytes.

### `views`

```json
{ "action": "list", "task_id": 0, "object_id": 0, "title": "", "view_id": 0, "section_name": "" }
```

Returns each view's `view_id`, `name`, and named `sections`. Uncategorized is the leftover bucket (no `section_name`), not a listed section.

```json
{ "action": "assign", "task_id": 0, "object_id": 42, "title": "Call clinic", "view_id": 3, "section_name": "Focus" }
```

Puts that task on view 3 in section Focus (one view per task). `section_name` `""` = Uncategorized. `view_id` `0` removes it from every view. Prefer `task_id` when you have it; otherwise `[TASK_LIST]` `object_id` + exact title.

### `connect`

```json
{ "action": "related", "source_object_id": 10, "source_task_id": 0, "target_object_id": 12, "text": "", "segment_id": "" }
```

Info↔info map edge.

```json
{ "action": "description", "source_object_id": 0, "source_task_id": 44, "target_object_id": 12, "text": "call the clinic", "segment_id": "" }
```

Underlines that phrase on the task title and points it at info 12. For text inside an info or table, pass `source_object_id` (the `[INFO]` / `[TABLE]` id) and the exact `text`. `segment_id` only when the same phrase is in more than one table cell (`embed:N#c0:1`). Description and related stay separate. Links stay on the host when you edit its fence — do not recreate an object to change its wording.

### `rename`

```json
{ "target": "topic", "topic_id": 5, "file_id": 0, "view_id": 0, "name": "Q3 Planning", "topic_type": "" }
```

```json
{ "target": "file", "topic_id": 0, "file_id": 12, "view_id": 0, "name": "Meeting notes", "topic_type": "" }
```

```json
{ "target": "view", "topic_id": 0, "file_id": 0, "view_id": 3, "name": "Weekly Focus", "topic_type": "" }
```

```json
{ "target": "topic_type", "topic_id": 5, "file_id": 0, "view_id": 0, "name": "", "topic_type": "Project" }
```

Renames a topic, file, or view, or sets a topic's type. `view_id` comes from the `views` tool's `action=list`. `topic_type` must be an existing type name from `list` `kind=topics`; `""` clears the topic's type. System topics cannot be renamed or retyped.

### `get_agent_instructions`

Call with no arguments at the start of an MCP request. Read `instructions` for the full shared document and channel rules. Clients with an older tool list can call `reference(section=instructions)` for the same result.

### `reference`

This help. `section`: `agent_text` | `tools` | `all`.

### `patch_file` — add / remove / replace by line

```json
{
  "file_id": 12,
  "edits": [
    { "op": "replace", "line": 4, "end_line": 4, "text": "Lunch: soup" },
    { "op": "add", "line": 3, "end_line": 0, "text": "Milk\\t1" },
    { "op": "remove", "line": 9, "end_line": 0, "text": "" }
  ]
}
```

`replace` changes an existing line or range (rephrase, sharpen, enrich). `add` inserts **new** data or a new point **after** `line` (`0` = start). `remove` deletes an unneeded, unwanted, or repeating line. Inside a fence, edit **content** lines and keep markers intact. New text must match that block’s pattern (e.g. table cells with `\t`). When neighbors use `[SPACER …]`, keep spacing consistent with the file. Put **all** edits for the ask in **one** `patch_file`, with every `line` from the same `open_file`.


### `rewrite_file` — whole file only when asked

```json
{
  "file_id": 12,
  "document_text": "## Plan\n\nNew body…\n"
}
```

### Workspace tool recipes

Use IDs from current reads. Omit unchanged fields. For MCP, pass apply_mode outside settings. A pending_review is not a save. Resolve operation proposals under System. A rejected or stale proposal must not be silently retried.

- Read get_system_guide or read_system_guide_document first. get_system_guidance narrows context. Use propose_system_guidance_update for guidance or purpose edits. Follow the active apply mode. Set request_review=true when the user requests prior approval.
- update_topic `{"topic_id":12,"color":"#29866B","icon":"🌱","file_layout":"split"}`. create_topic also takes tag_ids, topic_type_id and order_index. duplicate_topic takes topic_id and optional name. reorder takes action topics or files, ordered_ids and topic_id for files. Use manage_archive with list, archive (topic_id), restore (topic_id or file_id).
- manage_topic_types accepts list, create, update with topic_type_id. Supply name and name_he on creation. manage_templates `{"action":"list","topic_type_id":5}` returns file IDs, revisions and template_slot. Use create with name, rename or delete with file_id and base_revision, reorder with ordered_ids. Open template files before editing. Existing topics keep their content.
- get_object `{"object_id":42}`. update_object accepts base_revision from that file and changed title/body/metadata for info, title for task lists, or payload fields for style, table/chart and image data. Preserve nested settings. duplicate_object `{"object_id":42,"file_id":8,"base_revision":3,"block_index":0}` uses the destination file revision. move_object uses the source revision and a zero-based gap in that file.
- manage_tasks list filters by object_id, task_list_id, task_id, topic_id, view_id, section_name or status. create takes object_id and title. Example update `{"action":"update","task_id":185,"base_revision":7,"view_id":3,"section_name":"Focus","status":"pending","due_date":"2027-01-01T08:00:00"}`. Use task revision, not file revision. Status values active, done, inactive and pending follow membership rules. Use skip with task_id, base_revision and automation_id during an open window. reorder takes object_id and ordered_ids.
- views get with view_id returns layout_config, tasks and schedules. create takes name, update takes view_id and full layout_config copied from get (preserve section keys, colors, grouping and order). order_members takes ordered_ids. patch_members accepts changes like `[{"task_id":185,"base":{"order_index":1},"patch":{"order_index":0}}]`.
- connect list accepts source_object_id or source_task_id. update accepts link_id and label. remove takes link_id. Use a unique longer phrase or a specific segment when ambiguous.
- Information boards use list_information_boards, open_information_board, get_information_window, find_information_windows. Use create/update/delete_information_board and reorder_information_boards for pages, create/update/delete_information_window and reorder_information_windows for windows. Send the full ordered topic_ids for links. First topic supplies color. Preserve content_revision as base_revision.
- To show an existing [INFO] object in a view, use `link_information_object_to_board` with `board_id` and the document's `object_id`. This keeps the original, shares edits, and links its eligible source topic automatically. Use `create_information_window` for independent content.
- manage_ai_actions and manage_automations accept list, get, create, update. Pass action_id or automation_id for existing items and settings for changes. Use reason to explain impact. Actions support name, name_he, model, prompt, apply_mode, icon, bar_slot, topic_id or topic_type_id, requires_user_input and user_input_prompt. Use reorder with ordered_ids for pinned actions.
- Automation example `{"action":"update","automation_id":4,"settings":{"enabled":false},"reason":"Pause the evening schedule"}`. Inspect existing kind, trigger, scope, steps, schedule, timezone, view_id, section_key and window_duration_minutes first. Use runs for recent results and run to request one manual activation. Approval is single use.
