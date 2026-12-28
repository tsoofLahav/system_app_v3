# Tasks (Flutter)

Owns task list and view surfaces, task editing and save queues, ordering, status and placement. Document editors embed the task surface. Automations provide companion actions through their public entry points.

![Tasks in Flutter](architecture.svg)

## Tasks and views

New rows start active. Assignment changes placement only. TaskListSurface sends explicit activity and schedule edits through AppState and the save queue, even without a view. Inactive rows remain accessible in the full view. The [calendar](views/scheduled_tasks_dialog.dart) reads pending memberships before frame filtering. Right-click a task title or mark during an enabled open window to report a skip. Verify with scheduled_tasks_test.dart and the backend task sync and skip endpoint tests.

**Three task orders.** List order (`list_order_index`), view-by-section (`view_task_memberships.order_index`), and view-by-topic (`topic_order_index`) are independent — first in the list can be fifth in a section and third under a topic. Reorder in one mode must not rewrite the other. Each frame sorts by the active mode’s index; do not globally sort then split.

**Canonical order across statuses.** Each list/section/topic context has one order. Active and Done are filtered projections, never independently persisted lists. Checkbox clicks write status only, so checking and unchecking restores the task’s relative position. A drag updates the canonical order before the target visible sibling (or after its last sibling), keeping every other task in relative order. Empty target zones append. Creation inserts after its anchor in canonical order; deletion compacts without grouping by status.

**Active / Done zones.** Both the in-file list and the view pane split into Active then Done ([`tasks/task_zones.dart`](tasks/task_zones.dart)). Inactive and pending sit in the Active zone (not done). Status is canonical on the task row; never a per-view done flag. Checking done in a view updates the same row in the file, and vice versa. Inactive and pending cannot be toggled from the mark.

**Shared task surface.** [`tasks/task_list_surface.dart`](tasks/task_list_surface.dart) owns the local-row model (controllers / focus / ids / done + optimistic order). Rows keep a stable widget key when a new task gets its id so Enter does not remount the field. Segments are `task:<id>`. It mutates UI **before** the API. File and view both read [`AppState.tasksById`](../../app/app_state.dart) so a title, done flag, delete, or description link is the same task everywhere. Persistence goes through [`tasks/task_list_bridge.dart`](tasks/task_list_bridge.dart):

| Host | Bridge |
|------|--------|
| In-file embed | [`tasks/file_task_list_bridge.dart`](tasks/file_task_list_bridge.dart) → list order / move APIs |
| View frame | [`views/view_frame_task_list_bridge.dart`](views/view_frame_task_list_bridge.dart) → membership rewrite + `createTaskInView` |

**Drag + Reorder Mode.** Payload in [`tasks/task_drag_data.dart`](tasks/task_drag_data.dart). Glass chips, no handles. Same surface for files and view frames. A chip’s title ellipsizes to the host width (file pane / view frame); do not size it from the window. Cross-frame drops in a view update membership section/topic then refresh. ⌘O: in-file list with caret → that list; else if a table cell (or table block) has the caret → that table’s row reorder (chart: columns); else if a view is open → that pane’s task reorder; else sidebar. While view task-reorder is on, drag a chip onto another frame (title, padding, or empty card) to move it — end of Active, or Done if the task is done. Dropping on a chip or gap in that frame still inserts at that slot.

**Empty titles.** Created with `title: ""` — the field stays blank, no placeholder. Enter on empty exits / unfocuses; **Escape** leaves a file object; **Shift+Enter** / **⌘Enter** / Ctrl+Enter inserts a newline in the title; Backspace on empty removes the row. Typing or pasting into a row that is still being created must not be replaced by that empty create payload: keep the local text if a save is pending or the refresh is empty, and flush the title once the id arrives. Pasting several lines (or `;`-separated items) into a task title creates one task per line — first line stays in the focused row, the rest are inserted after it. A mark that already spans several tasks still replaces those titles as one paste. In a file, the last empty task + empty title + Backspace deletes the whole task-list object (`onDeleteObject`); do not DELETE the task first — cascade on the object already removes it. **View sections may be empty** — deleting the last task leaves the frame blank (no seed row). Add again with **Add task** on the section title menu, double-click the section title, or right-click / double-tap the empty body. A mark that covers a task **end to end** (including Shift+arrows across several tasks) deletes those tasks on Backspace/Delete/Cut, not just their titles — and on a view may clear the whole section. Inline styles on titles (bold / italic / …) persist as `tasks.title_spans`.

**Create in a view frame.** The new task gets only that frame’s placement (section / topic key). Uncategorized and No topic stay empty — do not inherit a sibling’s section, topic, or home list. `after_task_id` is insert order only.

**View cadence.** Each view is `routine` (repeating) or `one_time` (`layout_config.cadence`). Every section in that view follows it. Complimentary automation tasks may only sit in a **repeating** view. Creating a section also creates an off **section window** automation (see automations `AREA.md`). The section’s attention dot turns off as soon as no task in that section is still `active`. If the window ends with **active** work left, a blocking center modal offers **Was done**, **I will do it**, and **Skip and report** (see automations area). Done routine work resets when the window closes, after resolving any leftovers or extension. After a **one-time** window ends, those tasks leave the live section into Archive under Reports.

**Complimentary tasks.** Rows with `source_automation_id` + `complimentary_role` (`input` / `review`). The pipeline marks them when input is submitted or review finishes; the checkbox still toggles like any other task (marking without doing the work gives up that round). Only the roles the automation needs are created. Press the title while the section window is open (underline + dark teal) to open [Automation Input](../automations/AREA.md) or review. After submit the dialog closes at once and a small spinner sits next to the title until the run finishes. Review hover is empty until a pending review exists. They recycle (unmark) when the section window closes, after resolving any leftovers or extension.

**Views.** A user-made list a task can appear in without being copied. **A task belongs to at most one view** — choosing a view replaces any previous one (`setTaskView`). Create from the sidebar **+**; rename via right-click → Edit on a view (name and repeating / one-time); delete via right-click → Delete (memberships go, tasks stay). Reorder views in sidebar reorder mode (⌘O, or Preferences). Repeating views sit above a subtle divider; one-time views sit below. Assign from a task’s right-click **Choose view…** (file or view page, or ⌘J): pick a view, then a section. That write does **not** change topic or home list. A task already in a topic keeps that topic in topics mode — do not store an empty `topic_key` (that would land under No topic). One section per view may be **default** (`layout_config.sections[].default`); new assignments use it unless the user picks another. If several tasks are marked, they all get the chosen view and section, each keeping its own topic and list. UI: [`views/assign_task_view_dialog.dart`](views/assign_task_view_dialog.dart). **Topic and list…** ([`views/place_task_dialog.dart`](views/place_task_dialog.dart)) is a separate menu — searchable topic and that topic’s live lists (`GET /topics/:id/task-lists`); it does **not** rewrite view or section, and still uses the leave-home-list confirm when list or topic would drop a home list.

**View isolation.** Layout and membership save responses update visible state only when the originating view ID still matches. Section rename/delete capture the original memberships before awaiting layout saves. View task bridges keep their original view ID and stop create/reorder actions after navigation; cross-frame drops recheck their view after awaits. Normal task reordering and moves between sections use the existing API unchanged. Regression: `test/objects/view_switch_save_test.dart`.

**View page.** [`views/task_view_pane.dart`](views/task_view_pane.dart) is placement chrome only: grid of section/topic frames ([`views/view_list_frame.dart`](views/view_list_frame.dart) → [`views/view_frame_task_list.dart`](views/view_frame_task_list.dart)). Each frame hosts `TaskListSurface`. **Pending tasks are hidden** here until they become active. Empty leftover buckets (Uncategorized / No topic) stay hidden until they have tasks; named empty sections the user created stay (and may have zero tasks). Floating chrome toggles sections↔topics, adds sections, and starts frame reorder (exit by tapping empty canvas, not frames). On phone that chrome is a glass pill like the other bottom-bar tools, and the page (not the frames) gets extra top inset so the title and first cards sit below the floating header, plus about half a screen of bottom scroll room (`AppBottomBarMetrics.phoneViewEndBreath`) so lower frames can scroll above the keyboard while editing. Each display mode keeps its own order in `layout_config`: `section_order` / `topic_order`. The bottom-bar smiley (⌘E) opens the same emoji palette as a file, into the focused task title. Section title right-click: **Add task**, then edit section / automation / delete when the frame is a named section. Double-click the title (or the empty body) also adds a task. Task right-click is text actions, **Reorder tasks**, Connect info, **Choose view…**, **Pending…** (date the task should become active), **Topic and list…**, Delete. Title right-click is edit section (including the default-section switch), **open that section’s automation**, or delete section; deleting a section moves its tasks to Uncategorized. Delete warns only when the task has a home list.

**Task list header.** In-file lists show a title line (`task_lists.title`) via the surface when the file bridge enables it; view frames use the frame title instead.

```
task ──┬── shown inline in its file (home list)
       └── shown in at most one view
```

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

Sidebar navigation only reports save failures or conflicts. Tests cover rapid edits, stale polls, lost responses,
linked marks, order serialization, navigation failure/retry, and checkbox order.
Deploy backend migration 028 before using the new client.


Run `flutter test test/objects test/automations` from the frontend project.

Task view frames use the shared 260 px WindowFrame. Keep the heading fixed while the body scrolls. Leave document task lists unconstrained.

ViewChromeMenu shares WindowBar and its icon buttons with information boards.

TopicPicker provides the same name search, emoji and label rows across task placement, moving files, AI scopes, automations and information windows. Only window linking keeps the picker open for multiple selections before Save.

## Home work tray

TaskStrip shares frame grouping with TaskViewPane. An explicit view ID routes creation, skip and ordering without changing the selected view. Tasks now uses enabled open sections with active unarchived work. Sort by closing time, then view and section. Keep focused editors through expiry. Reorder tasks within the visible slots of a single frame. Window ordering stays on the full page.

Sidebar navigation waits silently for saves. Only errors and conflicts offer recovery. The sidebar keeps views flagged by viewHasAttention visible when collapsed.
