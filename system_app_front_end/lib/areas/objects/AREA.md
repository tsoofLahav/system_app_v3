# Area: Objects (frontend)

Backend twin: [`system_app_back_end/areas/objects/AREA.md`](../../../../system_app_back_end/areas/objects/AREA.md) — storage, cascades, links, views.

## What this area owns

An object is a **piece of information with special qualities** — trackable, toggleable, orderable, filterable, or linkable — not plain prose.

This area owns **data, services, and type logic**. How an object is *presented inside a file* (caret, mark, frames, Move Mode, right-click) lives in [files](../files/AREA.md) under `editor/embeds/`.

| Type | Special quality (this area) | In-file presentation (files) |
|------|-----------------------------|------------------------------|
| `task_list` | Tasks as rows; order; done/active; **views** | List-like embed ([`../files/editor/embeds/inline_task_list.dart`](../files/editor/embeds/inline_task_list.dart)) |
| `info` | Knowledge piece; **links / object graph**; optional `payload.look` | One-text embed; first line = title ([`../files/editor/embeds/object_embed_widgets.dart`](../files/editor/embeds/object_embed_widgets.dart)); chrome **Design…** |
| `image` | Asset + caption payload; `width` 0–1 of the pane; optional `payload.look`; optional `images[]` row | Image embed (same file); right-click size + **Design…** + **Merge with next** |
| `table` | Grid (`payload.rows`); optional **chart** quality; optional `payload.look` | [`../files/editor/embeds/table_embed.dart`](../files/editor/embeds/table_embed.dart) (`RichTableEditor` + chart chrome); chrome **Design…** |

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

**Done/active is data, not chrome.** It lives on the task row (`tasks.status`: `active`, `done`, `inactive`, `pending`). The [`TaskMark`](tasks/task_mark.dart) widget is only the control that shows that field — used in the file embed and in views. **Inactive** (no view) is a grey filled box and is not pressable. **Pending** (has a view, waiting for a date) is a small clock instead of a box. A file-list task starts inactive until it gets a view; creating in a view frame starts active. Pending tasks keep membership but **do not appear on the view page** until the daily cron (or the chosen date, if it is today) switches them to active.

**Thin overlay:** file embeds may import `objects/data/*` and shared controls like `TaskMark` to read/write object fields. Objects must **not** own document-flow, menus, or embed chrome — and should avoid importing the file editor.

## Tasks and views

**Three task orders.** List order (`list_order_index`), view-by-section (`view_task_memberships.order_index`), and view-by-topic (`topic_order_index`) are independent — first in the list can be fifth in a section and third under a topic. Reorder in one mode must not rewrite the other. Each frame sorts by the active mode’s index; do not globally sort then split.

**Canonical order across statuses.** Each list/section/topic context has one order. Active and Done are filtered projections, never independently persisted lists. Checkbox clicks write status only, so checking and unchecking restores the task’s relative position. A drag updates the canonical order before the target visible sibling (or after its last sibling), keeping every other task in relative order. Empty target zones append. Creation inserts after its anchor in canonical order; deletion compacts without grouping by status.

**Active / Done zones.** Both the in-file list and the view pane split into Active then Done ([`tasks/task_zones.dart`](tasks/task_zones.dart)). Inactive and pending sit in the Active zone (not done). Status is canonical on the task row; never a per-view done flag. Checking done in a view updates the same row in the file, and vice versa. Inactive and pending cannot be toggled from the mark.

**Shared task surface.** [`tasks/task_list_surface.dart`](tasks/task_list_surface.dart) owns the local-row model (controllers / focus / ids / done + optimistic order). Rows keep a stable widget key when a new task gets its id so Enter does not remount the field. Segments are `task:<id>`. It mutates UI **before** the API. File and view both read [`AppState.tasksById`](../../../core/app_state.dart) so a title, done flag, delete, or description link is the same task everywhere. Persistence goes through [`tasks/task_list_bridge.dart`](tasks/task_list_bridge.dart):

| Host | Bridge |
|------|--------|
| In-file embed | [`tasks/file_task_list_bridge.dart`](tasks/file_task_list_bridge.dart) → list order / move APIs |
| View frame | [`views/view_frame_task_list_bridge.dart`](views/view_frame_task_list_bridge.dart) → membership rewrite + `createTaskInView` |

**Drag + Reorder Mode.** Payload in [`tasks/task_drag_data.dart`](tasks/task_drag_data.dart). Glass chips, no handles. Same surface for files and view frames. A chip’s title ellipsizes to the host width (file pane / view frame); do not size it from the window. Cross-frame drops in a view update membership section/topic then refresh. ⌘O: in-file list with caret → that list; else if a table cell (or table block) has the caret → that table’s row reorder (chart: columns); else if a view is open → that pane’s task reorder; else sidebar. While view task-reorder is on, drag a chip onto another frame (title, padding, or empty card) to move it — end of Active, or Done if the task is done. Dropping on a chip or gap in that frame still inserts at that slot.

**Empty titles.** Created with `title: ""` — the field stays blank, no placeholder. Enter on empty exits / unfocuses; **Escape** leaves a file object; **Shift+Enter** / **⌘Enter** / Ctrl+Enter inserts a newline in the title; Backspace on empty removes the row. Typing or pasting into a row that is still being created must not be replaced by that empty create payload: keep the local text if a save is pending or the refresh is empty, and flush the title once the id arrives. Pasting several lines (or `;`-separated items) into a task title creates one task per line — first line stays in the focused row, the rest are inserted after it. A mark that already spans several tasks still replaces those titles as one paste. In a file, the last empty task + empty title + Backspace deletes the whole task-list object (`onDeleteObject`); do not DELETE the task first — cascade on the object already removes it. **View sections may be empty** — deleting the last task leaves the frame blank (no seed row). Add again with **Add task** on the section title menu, double-click the section title, or right-click / double-tap the empty body. A mark that covers a task **end to end** (including Shift+arrows across several tasks) deletes those tasks on Backspace/Delete/Cut, not just their titles — and on a view may clear the whole section. Inline styles on titles (bold / italic / …) persist as `tasks.title_spans`.

**Create in a view frame.** The new task gets only that frame’s placement (section / topic key). Uncategorized and No topic stay empty — do not inherit a sibling’s section, topic, or home list. `after_task_id` is insert order only.

**View cadence.** Each view is `routine` (repeating) or `one_time` (`layout_config.cadence`). Every section in that view follows it. Complimentary automation tasks may only sit in a **repeating** view. Creating a section also creates an off **section window** automation (see automations `AREA.md`). The section’s attention dot turns off as soon as no task in that section is still `active`. If the window ends with **active** work left, a blocking center modal offers **Was done**, **I will do it**, and **Skip and report** (see automations area). Done routine work resets when the window closes, after resolving any leftovers or extension. After a **one-time** window ends, those tasks leave the live section into Archive under Reports.

**Complimentary tasks.** Rows with `source_automation_id` + `complimentary_role` (`input` / `review`). The pipeline marks them when input is submitted or review finishes; the checkbox still toggles like any other task (marking without doing the work gives up that round). Only the roles the automation needs are created. Press the title while the section window is open (underline + dark teal) to open [Automation Input](../../../../docs/architecture/units/automation_input/AREA.md) or review. After submit the dialog closes at once and a small spinner sits next to the title until the run finishes. Review hover is empty until a pending review exists. They recycle (unmark) when the section window closes, after resolving any leftovers or extension.

**Views.** A user-made list a task can appear in without being copied. **A task belongs to at most one view** — choosing a view replaces any previous one (`setTaskView`). Create from the sidebar **+**; rename via right-click → Edit on a view (name and repeating / one-time); delete via right-click → Delete (memberships go, tasks stay). Reorder views in sidebar reorder mode (⌘O, or Preferences). Repeating views sit above a subtle divider; one-time views sit below. Assign from a task’s right-click **Choose view…** (file or view page, or ⌘J): pick a view, then a section. That write does **not** change topic or home list. A task already in a topic keeps that topic in topics mode — do not store an empty `topic_key` (that would land under No topic). One section per view may be **default** (`layout_config.sections[].default`); new assignments use it unless the user picks another. If several tasks are marked, they all get the chosen view and section, each keeping its own topic and list. UI: [`views/assign_task_view_dialog.dart`](views/assign_task_view_dialog.dart). **Topic and list…** ([`views/place_task_dialog.dart`](views/place_task_dialog.dart)) is a separate menu — searchable topic and that topic’s live lists (`GET /topics/:id/task-lists`); it does **not** rewrite view or section, and still uses the leave-home-list confirm when list or topic would drop a home list.

**View isolation.** Layout and membership save responses update visible state only when the originating view ID still matches. Section rename/delete capture the original memberships before awaiting layout saves. View task bridges keep their original view ID and stop create/reorder actions after navigation; cross-frame drops recheck their view after awaits. Normal task reordering and moves between sections use the existing API unchanged. Regression: `test/objects/view_switch_save_test.dart`.

**View page.** [`views/task_view_pane.dart`](views/task_view_pane.dart) is placement chrome only: grid of section/topic frames ([`views/view_list_frame.dart`](views/view_list_frame.dart) → [`views/view_frame_task_list.dart`](views/view_frame_task_list.dart)). Each frame hosts `TaskListSurface`. **Pending tasks are hidden** here until they become active. Empty leftover buckets (Uncategorized / No topic) stay hidden until they have tasks; named empty sections the user created stay (and may have zero tasks). Floating chrome toggles sections↔topics, adds sections, and starts frame reorder (exit by tapping empty canvas, not frames). On phone that chrome is a glass pill like the other bottom-bar tools, and the page (not the frames) gets extra top inset so the title and first cards sit below the floating header, plus about half a screen of bottom scroll room (`AppBottomBarMetrics.phoneViewEndBreath`) so lower frames can scroll above the keyboard while editing. Each display mode keeps its own order in `layout_config`: `section_order` / `topic_order`. The bottom-bar smiley (⌘E) opens the same emoji palette as a file, into the focused task title. Section title right-click: **Add task**, then edit section / automation / delete when the frame is a named section. Double-click the title (or the empty body) also adds a task. Task right-click is text actions, **Reorder tasks**, Connect info, **Choose view…**, **Pending…** (date the task should become active), **Topic and list…**, Delete. Title right-click is edit section (including the default-section switch), **open that section’s automation**, or delete section; deleting a section moves its tasks to Uncategorized. Delete warns only when the task has a home list.

**Task list header.** In-file lists show a title line (`task_lists.title`) via the surface when the file bridge enables it; view frames use the frame title instead.

```
task ──┬── shown inline in its file (home list)
       └── shown in at most one view
```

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

Graph/table cells and info title/body live on the object row, not in marker text. Concurrent user + agent edits are resolved in files ([`../files/editor/edit_conflict.dart`](../files/editor/edit_conflict.dart)): inbound wins unless that embed is dirty **and** inbound changed it, then the user chooses. A dirty object does not block inbound for a different object in the same file.

Agent text and API shapes: backend objects `AREA.md` + production agent prompt. “Object graph” (links map) is separate from chart tables.

## Structure

| Folder | Role |
|--------|------|
| [`data/`](data/) | Models and API services (objects, tasks, views, …) |
| [`tasks/`](tasks/) | Shared task UI: row, mark, drag payload, Active/Done zone helper |
| [`views/`](views/) | Task view pane and display config |
| [`tags/`](tags/) | Create / assign object tags |
| [`links/`](links/) | Connection picker + description hover bubble |
| [`diagram/`](diagram/) | Objects map pane (`interactive_graph_view`) |

In-file embed widgets: [`../files/editor/embeds/`](../files/editor/embeds/).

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
metadata record. See [rich text](../files/rich_text/RICH_TEXT.md) for inheritance
and [RTL](../files/rich_text/rtl/RTL.md) for layout. This does not change task or
object identity. `promoteBareStarToCheckbox` ignores a caret at/before the body
start or beyond the body; Enter at the title/body boundary must not call
`lastIndexOf` with a negative index. Covered by `inner_tasks_test.dart`.

Complimentary review titles use the protected per-topic walkthrough. Server running status shares the input spinner; completed no-change runs can be opened for acknowledgement.

### Skipped task occurrences
`skipped` is distinct from `done` and does not count as active work. Skipped tasks stay visible with a minus-circle mark and return to active when the routine section window closes. A task context menu in an open section offers **Skip and report** for that single task. The write atomically creates `skipped_tasks` history and settles the task, preserving title and ID snapshots even after source deletion. Skipped status never marks linked inner checkboxes completed. See migration `026_skipped_tasks.sql`; timestamps are UTC.

### Task sync — 2026-10-28

`tasks/task_save_queue.dart` owns session-local task drafts in AppState. Title,
formatting, status and due-date patches coalesce per task; only fields actually
sent are acknowledged. New typing/clicks remain pending. Task revisions and
view-refresh generation checks reject older inbound state. Publishing a title
acknowledgement must not replace a concurrently changed completion status.
Linked outer/inner marks still use the shared checklist write ordering.

Reorders queue per list/view, retain failures for retry, and use server
compare-and-swap checks. View reorders PATCH changed membership fields rather
than replacing the whole view; section/topic orders remain independent.
Checkboxes remain status-only; cross-zone drags explicitly save status and order.

Task/view and linked-object writes have a 30-second request timeout; editor
flush has a 45-second navigation bound. A timeout is not cancellation: the task
queue reads the server before retrying, acknowledges an already-saved result,
and only rebases non-overlapping changes automatically. Same-field conflicts
offer Keep my changes / Use saved version. Drafts remain in memory on failure;
they are not yet a durable offline store. Task creation uses a stable row key
so retry cannot duplicate a committed create.

Sidebar navigation reports saving and offers recovery rather than silently
abandoning a switch. Tests cover rapid edits, stale polls, lost responses,
linked marks, order serialization, navigation failure/retry, and checkbox order.
Deploy backend migration 028 before using the new client.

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
