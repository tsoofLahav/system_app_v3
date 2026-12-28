# Embedded items (Flutter)

Backend counterpart: [Flask Embedded Item Management](../../../../system_app_back_end/features/embedded_items/AREA.md).

![Embedded items in Flutter](architecture.svg)

## What this unit owns

An object is a **piece of information with special qualities** — trackable, toggleable, orderable, filterable, or linkable — not plain prose.

Embedded Items owns typed widgets, payloads, API services and object connections. [Documents](../documents/AREA.md) owns in-document placement, selection and pointer lifecycle. [Tasks](../tasks/AREA.md) owns task data and editing.

| Type | Special quality (this area) | In-file widget |
|------|-----------------------------|------------------------------|
| `task_list` | Tasks as rows; order; done/active; **views** | List-like embed ([`../documents/editor/embeds/inline_task_list.dart`](../documents/editor/embeds/inline_task_list.dart)) |
| `info` | Knowledge piece; **links / object graph**; optional `payload.look` | One-text embed; first line = title ([`widgets/object_embed_widgets.dart`](widgets/object_embed_widgets.dart)); chrome **Design…** |
| `image` | Asset + caption payload; `width` 0–1 of the pane; optional `payload.look`; optional `images[]` row | Image embed (same file); right-click size + **Design…** + **Merge with next** |
| `table` | Grid (`payload.rows`); optional **chart** quality; optional `payload.look` | [`widgets/table_embed.dart`](widgets/table_embed.dart) (`RichTableEditor` + chart chrome); chrome **Design…** |

Payload helpers: [`data/table_payload.dart`](data/table_payload.dart), [`data/image_payload.dart`](data/image_payload.dart). Insert “graph” creates a table with `chart.enabled`.

```
files (presentation) ──thin overlay──► objects (data + type logic)
         │                                    │
         │  calls services / shows            │  tasks.status (active / done /
         │  controls for object fields        │  inactive / pending)
         │                                    │  tasks ↔ views
         │                                    │  info ↔ links
         └────────────────────────────────────┘
```

**Done/active is data, not chrome.** It lives on the task row (`tasks.status`: `active`, `done`, `inactive`, `pending`). The [`TaskMark`](../tasks/tasks/task_mark.dart) widget is only the control that shows that field — used in the file embed and in views. **Inactive** (no view) is a grey filled box and is not pressable. **Pending** (has a view, waiting for a date) is a small clock instead of a box. A file-list task starts inactive until it gets a view; creating in a view frame starts active. Pending tasks keep membership but **do not appear on the view page** until the daily cron (or the chosen date, if it is today) switches them to active.

**Thin overlay:** file embeds may import `objects/data/*` and shared controls like `TaskMark` to read/write object fields. Objects must **not** own document-flow, menus, or embed chrome — and should avoid importing the file editor.

## Tasks and views

The [Tasks feature](../tasks/AREA.md) owns tasks and their view placements. The document editor retains the inline task-list adapter, which mounts that feature.

## Info and the object graph

An info object holds knowledge (`title`, `body`, …). In the file, title and body edit as **one text field** (first line → `title`, rest → `body`) with no placeholder explaining that; diagrams and the API still see separate fields. Graph edges are keyed by **`objects.id`**. Removing an info from a file (any path) must delete the object row — the map is every info in the workspace, so orphans stay visible until cascade-deleted (see backend objects `AREA.md` deletion).

**Inner tasks** are checkbox lines in that body (`☐` / `☑`; legacy `- [ ]` / `- [x]` / `- ☐` still load and canonicalize), not task rows. They paint as a **round** checklist mark (not the square cyan task mark). Typing `* ` at the start of a body line starts one; **Add checklist** on the info field menu (or ⌘T while the info has the caret — same key as insert task list) inserts an empty line, or converts a multi-line mark into checklist items; Enter on a filled line adds the next; Enter or Backspace on an empty one drops the prefix. Tap the mark to toggle. They do not appear in views and have no reorder. If the info is a description of a task, unanimous inner done/active mirrors the outer mark, and marking the outer done/active writes every inner line. Mixed inner marks leave the outer alone. The description hover bubble (and phone Info modal) shows those checkboxes as markable only — title and prose stay read-only; done titles use a normal strikethrough (same charcoal as body text). Helpers: [`data/inner_tasks.dart`](data/inner_tasks.dart), [`data/inner_task_mark.dart`](data/inner_task_mark.dart).

**Ordinary inner lists.** Info-field **Add list** inserts `• ` or converts selected body lines to bullets (including checklist lines). Enter continues/splits a bullet at the caret; Enter on an empty bullet exits; Backspace at the prefix removes the bullet without deleting its text. **Add checklist** can convert bullets back. The title is never a list item. Bullets are body text with no task state, view membership, or reorder controls; `- ` starts bullets; `* ` starts checklists. The SE list button and ⌘L insert inner bullets while the info has the caret; the task-list button and ⌘T insert inner checklists.

**Checklist responsiveness.** Pointer toggles paint immediately. Preview saves apply one checkbox's intended state to the current body, in order, preserving newer prose and metadata; a changed checklist structure requires reopening the preview. A view-only preview fetches its target object even when its file has never been opened. Failures restore the confirmed preview and report a translated save error. Linked outer/inner commands share an ordered save queue, and pending marks plus cache versions protect optimistic changes from stale file refreshes. Outer status/move endpoints already persist inner marks, so the client mirrors them locally without redundant info PATCHes. Open info drafts flush through `EditorSaveRegistry.flushObject` first. Editor typing remains debounced and silent; pointer-triggered notifications use the keyboard-idle gate. Inactive, pending, and skipped tasks are excluded from inner-to-outer sync.

Regressions: `test/objects/inner_lists_test.dart`, `info_checklist_sync_test.dart`, and `info_description_bubble_test.dart`; file keyboard coverage in `test/files/info_enter_and_typing_scroll_test.dart`.

| Kind | Meaning |
|------|---------|
| `related` | **info ↔ info** only (stored directed; UI treats undirected) |
| `description` | Marked text → an info (`anchor`: `{ segment_id, start, end }` on the **host**). **Task titles** store the link on the task (`source_type=task`, `anchor.segment_id` = `task:{id}`) so the paint stays on that task when rows are inserted above it. Other objects store it on the host object. |

Description and related stay separate. Text inside an info does **not** create a map edge (italic teal + bubble only). Chrome **Add connection…** is related. Deleting one kind does not delete the other.

Connect info on a task row works in the file **and** in a view (same `TaskListSurface`). The span is stored on that task id, not the list slot. List **title** Connect info still uses the host task-list object.

**Tags.** Freeform workspace tags (`tags.icon` + colour) assign to objects via `entity_type=object`. Topic types are not tags — leftover classification names (`project` / `process` / …) are excluded from the object-tag UI (map filter and assign-tag dialog).

**UI here:**
- Create tag via sidebar **+**; assign tags on info **chrome** (block caret / object menu)
- Info **field**: formatting + **Connect info…** / **Remove connection** (description). Info **chrome**: Add tag + **Add connection…** (related, infos only). ⌘L in a task title or table cell opens Connect info (description only) — the picker includes **Without** to clear that span. A span belongs to at most one info: choosing another info replaces the previous on the marked (or caret-line) range only. Inside info, ⌘L inserts an inner list; Connect info stays on its text menu. Otherwise ⌘L inserts a document list. Chrome **Add connection…** stays related-only.
- Description: right-click marked text / caret line in an object field → Connect info… (empty-title infos are hidden, including ones the graph used to label `Info`). Offers: **Without**, then names similar to the marked text, then infos in the same topic, then the rest. Searching by name drops the similar-text offers and lists the topic first, then everywhere else. Dark-teal **italic** glyphs (no underline); strikethrough from a done task still combines. Hover bubble (stays open while the pointer is on the connected text or the bubble, and the bubble scrolls), double-click / double-tap opens the target info in its file. On phone, double-tap marks the word (same as the file body). The object-field mark bar matches the file body (same Cupertino Cut / Copy / Paste / **More**; **Info** when the mark overlaps a connected span) and opens that bubble as a modal (outside tap or ×) without dropping writing focus — not a double-tap on the connected glyphs. Right-click a connected span for **Remove connection**. Unconnecting or reconnecting a mark cuts only that range — the rest of a connected sentence stays. Typing before a connected span moves the paint with those glyphs (anchors remap onto the live text, including on the view page, and PATCH).
- **Objects map** ([`interactive_graph_view`](https://pub.dev/packages/interactive_graph_view)): info nodes + related edges; pan/zoom; drag to move — the same while cards are open. The package has no layout or persistence — we own `NodeWidget.position`. Coordinates live on the object (`diagram_x` / `diagram_y`); unsaved nodes get a connected layout (layers along links, then spring forces) so related objects sit near each other. **Arrange by links** (map chip, or Graph configuration) throws every saved spot away and writes that connected layout; a later drag is saved until Arrange is pressed again. The stored point is the **center of the circle that fits the card**. Double-click a chip opens a content-tight card on that same center (several may be open); every other closed node moves out along its ray by `R_open − R_closed`. The open card is a pane overlay that follows the chip — not a larger graph node. Close with × (that card) or **Close all**. Isolated objects stay off the map unless Graph configuration shows them. Tag filter above the bottom bar lists object tags only (not topic types); topic/tag color modes. Right-click a chip or open card: **Add connection…** (related, infos only) and **Go to source**. Linked spans on an open card: double-click / double-tap pans to the target chip at the current zoom, then opens it the same way as a chip double-click. Cards stay editable.

In-file editing of the unified info text is presentation (files). Info Enter / phone Return inserts a newline and keeps focus; Escape leaves. Cmd+Enter remains a plain newline. Checklist Enter keeps its existing continuation behavior.

## Image and table (data)

| Type | Data |
|------|------|
| `image` | Payload: url/path/caption; `width` is 0–1 of the file pane; optional `look` (`card` / `glass` / `outline` / `fill` / `plain`); optional `greyscale`; optional `images[]` when several pictures share one object (first pane is also on `url` / `caption`) |
| `table` | Payload: `rows` + optional `chart` (`enabled`, `chartType`, `colors[]`) + optional `look` (`grid` / `glass` / `outline` / `fill` / `lined` / `plain`) — see [`data/table_payload.dart`](data/table_payload.dart) |
| `info` | Title/body on `information_pieces`; optional `objects.payload.look` (`card` / `glass` / `outline` / `fill` / `ruled` / `plain`) so the card chrome can persist |

Each object remembers its own look (chrome right-click **Design…**). Omitted `look` is today’s default. Task lists have no look picker. Table normalize must keep `look`. Legacy ids (`none` / `frame` / `greyscale` / `open`) still load.

Graph/table cells and info title/body live on the object row, not in marker text. Concurrent user + agent edits are resolved in files ([`../documents/editor/edit_conflict.dart`](../documents/editor/edit_conflict.dart)): inbound wins unless that embed is dirty **and** inbound changed it, then the user chooses. A dirty object does not block inbound for a different object in the same file.

Agent text and API shapes: backend objects `AREA.md` + production agent prompt. “Object graph” (links map) is separate from chart tables.

## Structure

| Folder | Role |
|--------|------|
| [`data/`](data/) | Embedded item models and API services |
| [Tasks](../tasks/AREA.md) | Task surfaces, status and views |
| [`tags/`](tags/) | Assign and filter object tags |
| [`links/`](links/) | Connection picker + description hover bubble |
| [`diagram/`](diagram/) | Objects map pane (`interactive_graph_view`) |

Typed embed widgets live in [`widgets/`](widgets/). The [inline task-list adapter](../documents/editor/embeds/inline_task_list.dart) mounts the Tasks surface inside the document editor.

## Rules

- A task exists once. Views reference it — never copy task state into a view. Agent `[TASK_LIST]` writes update those same rows; they do not replace task identity. Title edits remap description underlines with the text.
- Toggling done anywhere updates the one canonical row everywhere. Inactive and pending marks do not toggle.
- Ordering is explicit and persisted.
- Creating an object must also place its embed block (API), or it is invisible in the file.
- Deleting an embed goes through the object service so the backing row is cleaned up.
- Related links are info ↔ info only. Description links are host object → info, or **task → info** for a title span. Creating a description never writes related.
- Do not put document caret/mark/menu rules here — that is files.
- Topic types are not tags. Object-tag UI excludes type names and leftover classification tags.

## Shipped vs next

**Shipped (data):** task CRUD/status/order (active / done / inactive / pending); view membership pane; empty titles; object create/delete with embed insert.

**Shipped (behaviour):** Active/Done zones; optimistic drag reorder in list embed and view pane; independent list vs section vs topic order; view grid (sections/topics), Choose view… (view + section) and Topic and list… dialogs, default section, hide empty Uncategorized/No topic, section edit, frame reorder, ⌘O and drag-onto-frame task reorder on the view page; object tags; related info↔info links; objects map (`interactive_graph_view`: persisted positions, connected-first layout, Arrange by links to forget saved spots, hide unconnected by default, several open cards with ΔR ray push, pan/zoom/drag while open, close with × or Close all, object-tag filter, color modes). Map right-click: Add connection / Go to source. Open-card description spans pan to the target chip at the current zoom, then open it.

**Shipped (presentation, in files):** list-like task embed; info title/body + tag chips (field: Connect info; chrome: add tag / related connection); table embed (+ chart quality); Move Mode; description italic teal + hover bubble (stays open on the bubble so it can scroll) + double-click / double-tap to open the info in its file. Task-title description links also show in views and keep strikethrough when the task is done. Typing before a connected span keeps the paint on those glyphs.

**Next (this area):** non-info map nodes; convert-selection → create Info.

## Sync boundary (2026-09-08)

Mounted info, task, table/chart, and caption editors register with EditorSaveRegistry. Navigation/AI waits for these saves and pending AppState object requests; writes are serialized per object/task key. Info/table acknowledgements retain dirty status if editing continued during the request. Object payload conflict policy remains separate from file-body DocumentSync; it is not covered by the File revision token.

### Rich field direction and inner-task boundary

Info, task, and table rich fields persist an optional whole-field `direction`
(`rtl`/`ltr`) in existing span metadata; empty fields retain a zero-length
metadata record. See [rich text](../documents/rich_text/RICH_TEXT.md) for inheritance
and [RTL](../documents/rich_text/rtl/RTL.md) for layout. This does not change task or
object identity. `promoteBareStarToCheckbox` ignores a caret at/before the body
start or beyond the body; Enter at the title/body boundary must not call
`lastIndexOf` with a negative index. Covered by `inner_tasks_test.dart`.

Complimentary review titles use the protected per-topic walkthrough. Server running status shares the input spinner; completed no-change runs can be opened for acknowledgement.

### Object sync rollout — 2026-09-23, phase 1

Tables/charts and information-card text now use `ObjectSaveQueue` in the files
editor module. One flush drains outstanding edits; simultaneous debounce and
navigation requests join it. Its pending snapshot is registered before the
optimistic cache write, so a cache notification containing our own in-flight
save cannot open a remote-edit dialog. Only successful writes advance the
baseline; newer typing remains dirty and is saved next. Deferred conflict
dialogs recheck their snapshots before opening. Dirty baseline registrations
refresh even when dirty stays true. Poll merging reads the current cache after
network waits instead of restoring the cache from the start of the request.

This is a frontend acknowledgement fix, not server-side revision protection.
The queue is editor-owned; durable session-owned drafts, database revisions,
stale-write rejection, and structured three-way merging remain next phases.
Task edits now use the session queue described above. List-title/image paths are not migrated yet. Table structural merges must wait
for stable row/cell identities; never infer identity from position alone.

Regressions: `test/files/object_save_queue_test.dart` (coalescing, typing during
PATCH, failure/retry), `test/files/table_autosave_echo_test.dart` (real table
keeps focus and newer text during its own delayed save), plus existing conflict
and table editing tests.

### Clipboard object copies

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

Complimentary task titles display an error indicator for failed input runs or unavailable run status. Within an open window, a failed input run can reopen the input dialog with the saved answers.

Table payloads retain folded_columns as sorted, unique zero-based column indices. Folding preserves row data.

Images merged into a group can be split again. Table and information designs follow the owning topic color. Wide charts scroll with their data and repeat the palette. Description bubbles stay within the overlay. The info picker loads connections without disturbing the current selection.

[Information fields](widgets/object_embed_widgets.dart) share the editor’s info:board command. The original embed stays in the file.
