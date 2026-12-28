# Application composition (Flutter)

Owns startup, AppState session coordination, shells, navigation, shortcuts and shared page composition. Feature modules own product behavior called from these entry points.

![Flutter application composition](architecture.svg)


**What happens, and where things live.** Not how they are painted — that is [UI](../infrastructure/ui/AREA.md).

Backend twin: none. This area is frontend-only.

## Core rule

The chrome stays still; the middle changes.

Moving between sections replaces **only the main pane**. The sidebar, bottom bar, and menus remain in place so the user never loses their bearings.

```
┌──────────┬───────────────────────────┐
│          │                           │
│ sidebar  │      main pane            │  ← only this swaps
│ (stays)  │  topic / view / archive   │
│          │                           │
├──────────┴───────────────────────────┤
│ bottom bar (stays)                   │
└──────────────────────────────────────┘
```

## Layout of files

A topic shows its files in a shape the user picks. **The shape decides which files are on screen** — there is no property on a file that makes it important. File **order** (`files.order_index`, and Home’s mixed canvas on `workspaces.home_canvas_file_ids`) is shared across phone and computer. **Layout** (`topics.file_layout`) is desktop-only.

A layout has a number of slots. Files fill them in order. Everything past the last slot is off screen.

| Layout | Slots | Shows |
|--------|-------|-------|
| Grid | all | Every file, wrapped |
| One file | 1 | The first file |
| Two files | 2 | The first two, side by side |
| Three files | 3 | One large file at the **start** (left in English, right in Hebrew) and two stacked beside it |

So with five files: a grid shows all five, three-files shows three, and one-file shows one. In every case the other files are **not on screen at all** — not collapsed, not below a divider. The only place they appear is the arrange overlay.

### Why prominence is not a flag

A file being "the important one" is a fact about the topic's arrangement, not about the file. Storing it twice — as a flag *and* as an order — means the two can disagree, and then the app has to pick a winner. So the topic stores `file_layout`, each file stores `order_index`, and everything else is derived by [`layout/topic_file_slots.dart`](layout/topic_file_slots.dart):

| Question | Answer |
|----------|--------|
| Which files are on screen? | `shownFiles(ordered, layoutId)` |
| Which are not? | `hiddenFiles(ordered, layoutId)` |
| What if the layout needs more files than exist? | `effectiveLayoutId` falls back for drawing and **leaves the stored layout alone**, so adding the files back restores it |
| What if the user never picked a layout? | Stored `auto`. 1 file → single, 2 files → split, 3+ → three-file hero. The layout picker writes a real id only when the pick is not that default |

### Rules that follow

- **A new file is added first**, so it is always on screen. Every layout has at least one slot, and a file you just created that you cannot see would be a bug you could not diagnose. The caret lands in that new file.
- **A hidden file is never lost.** Deleting and archiving are explicit actions with their own UI; being off screen is neither.
- **Choosing a smaller layout hides files, it does not reorder them.** Switching back shows the same files in the same places.
- **⌘P is a peek, not a history.** From any layout other than grid it writes grid and remembers the *stored* id (`auto` stays `auto`). Pressed again on grid it restores that id and forgets. Leaving the topic page (another topic, view, archive, diagram) or picking a tile in the layout picker clears the peek. There is no stack and nothing is persisted. [`layout/grid_layout_toggle.dart`](layout/grid_layout_toggle.dart).
- **Phone shows every file of the topic**, one at a time, in order. There are no layouts on phone — a file hidden on desktop is still in the swipe row. The first file is on screen; further files sit toward the **end** (right in English, left in Hebrew). Do not set `PageView.reverse` — Directionality already mirrors the axis. Position (`n / total`) is only in the reorder sheet. The **screen structure is locked** — see [Phone screen structure](#phone-screen-structure).

| Concern | Files |
|---------|-------|
| The layouts themselves | [`layout/file_layouts.dart`](layout/file_layouts.dart) — four pickable: grid, one, two, three. Legacy `hero_left` / `hero_right` / `row` still load. |
| Which files a layout reaches | [`layout/topic_file_slots.dart`](layout/topic_file_slots.dart) |
| Drawing them | [`layout/file_layout_board.dart`](layout/file_layout_board.dart) |
| Choosing a layout | [`layout/file_layout_picker.dart`](layout/file_layout_picker.dart) — glass strip above the bottom bar, no scrim |
| Grid peek shortcut | [`layout/grid_layout_toggle.dart`](layout/grid_layout_toggle.dart) — ⌘P; in-memory, this page only |
| Rearranging files | [`arrange/`](arrange/) — shared preview tray for desktop and phone |

### Browsing and arranging

TopicPresentationController permits one surface at a time. The header and shortcuts open TopicTray over the canvas. Home uses Bring (⌘K), other topics use linked windows. Arrange (⌘R) uses the shared FileTray on desktop and phone. FileLayoutPicker remains separate (⌘⌥R).

Browse (Command + backquote, the ~ key without Shift) uses the current slot dimensions and pages one file at a time. The hero primary remains mounted while the side column pages vertically. A click commits only a visit-local anchor. Escape restores the previous anchor. Navigation, a layout change or saved order clears it. Phone keeps its normal pager.

Arrange shows every file in one horizontal row. Drag, or select with arrows and move with Shift+arrows. Enter saves. Escape cancels. A switch away from a changed draft prompts before leaving. Save or a drop on a document writes the full permutation through the regular order writer or Home visit queue.

### Bring file (Home visit)

[Home workspace](../features/home_workspace/AREA.md) owns the bring-file picker, local snapshots, and visit reconciliation. The topic canvas and shell call its entry points.

### Phone screen structure

This layout is settled. Do not bring back solid header/footer stripes. The file is the screen; chrome floats on a short, fairly solid ombre.

```
┌─────────────────────────────┐
│ ~~~~ top ombre ~~~~         │  Grey by default. Non-Home topics
│ (menu) topic · file (+ / ↩) │  tint the ombre with topic colour.
│ ┌─────────────────────────┐ │  Slim peek so the card outline
│ │                         │ │  shows — swipe to the next file.
│ │     framed file         │ │  Text scrolls under the ombre
│ │                         │ │  and fades (unlimited).
│ └─────────────────────────┘ │
│ ( )  ( )  ( )  pills        │  Same floating row as before,
│ ~~~~ bottom ombre ~~~~      │  with a lift shadow, on the fade.
└─────────────────────────────┘
```

Shell: [`shell/phone_app_shell.dart`](shell/phone_app_shell.dart). File roll: [`../features/topics/topic/phone_topic_view.dart`](../features/topics/topic/phone_topic_view.dart). Top chrome: [`shell/phone_top_bar.dart`](shell/phone_top_bar.dart). Colours: [UI](../infrastructure/ui/AREA.md). The insert-bar emoji panel is an overlay above the pills (keyboard replacement), not a new shell band.

### The topic canvas composition

**Desktop** — matching v1:

1. **Topic header** floats at the top ([`../features/topics/topic/topic_header.dart`](../features/topics/topic/topic_header.dart)): the topic name (and emoji when it is not the main topic), and the `+` that adds a file. It does not scroll away.
2. **Files begin immediately under the header**, top-aligned. The canvas reserves the header's height and the bottom bar's; the files never sit vertically centred in leftover space.
3. The add-file control lives **only** on the header — not also on the bottom bar — so there is one place to look.

**Phone** — the file fills the screen (see [Phone screen structure](#phone-screen-structure)). Add / bring / menu are separate floating icon pills; topic and file names sit on one line (`topic · file`) on the solid part of the top ombre, not stacked into the file. The in-file title field is still how a file is renamed.

### Who rebuilds

Listeners sit as low as they need to. The open document is not remounted because startup or the sidebar refreshed.

| Change | What rebuilds |
|--------|----------------|
| Language (theme / direction) or document text size | [`app.dart`](app.dart) rebuilds `MaterialApp` only |
| Sidebar, mode, canvas wash, bottom bar | Shell `ListenableBuilder` — chrome only. [`TopicView`](../features/topics/topic/topic_view.dart) is a **stable child**, not rebuilt by that listen |
| Open topic, file list / names / order, layout | `TopicView` listens itself |
| Document body or embeds (this device or another) | [`SuperDocumentEditor`](../features/documents/editor/super_document_editor.dart) listens itself and applies into the open editor. If a key is down, the apply waits |
| Launch | Disk snapshot of the last topic + sidebar paints first (`appReady`). Network then refreshes; a dirty editor keeps its body |

Do not wrap `MaterialApp` or the topic canvas in `Consumer<AppState>` / a shell listen that rebuilds the files on every notify.

[`MainPaneLoader`](widgets/main_pane_loader.dart) (until `appReady`, and while a topic is stale) drops Flutter’s startup-seeded pressed keys so the editor does not open into a looping `KeyDownEvent … already pressed`. Details: [`NOTES.md` § Editor keyboard safety](../../../NOTES.md#editor-keyboard-safety). First install with no snapshot still waits on the API.

## Navigation save feedback

Sidebar topic/view/Home navigation joins pending task and order saves. A delayed
switch shows a saving message; failure retains the current page and drafts with
Retry, and concurrent-change conflicts offer a local/server choice. Task writes
are bounded and reconciled after timeout; navigation's editor flush is bounded
to 45 seconds without treating that timeout as cancellation. Implementation:
`../objects/tasks/task_save_feedback.dart` and the AppState save queues.

## Sections

| Section | Entry | Main pane |
|---------|-------|-----------|
| Topic | Sidebar topic | [`../features/topics/topic/topic_view.dart`](../features/topics/topic/topic_view.dart) — files laid out |
| Task view | Sidebar view | [`../features/tasks/views/task_view_pane.dart`](../features/tasks/views/task_view_pane.dart) — grid of list frames |
| Objects map | Sidebar **Objects map** (below topics) | [`../features/embedded_items/diagram/object_diagram_pane.dart`](../features/embedded_items/diagram/object_diagram_pane.dart) — `interactive_graph_view` canvas; pan/zoom/drag always; double-click chip to open (several at once); × or Close all; Arrange by links (clears saved spots); hide unconnected unless configured; tag filter, color modes |
| Archive | Sidebar archive | [Archive feature](../features/archive/AREA.md) — paginated grid, search, read-only preview |

### Archive

The [Archive feature](../features/archive/AREA.md) owns the shared archive screen, search, pagination and previews. The shells switch to it when the sidebar opens an archive topic.

### Task view page

Opening a view replaces the main pane with a **grid of file-like frames**. Each frame is one list (a section, or a topic when grouped that way). The page chrome is a small floating capsule above the bottom bar on desktop (same language as the bottom menus). On phone those same controls sit **in** the bottom bar, only while a view is open, as the same glass pills as the other phone tools. The view page itself (title + frames) keeps extra top inset under the floating header — unlike a topic file, several frames share the screen, so they cannot use the file’s own scroll padding:

| Control | Does |
|---------|------|
| Toggle (swap) | Alternates sections ↔ topics (`layout_config.display_mode`) |
| Add section | Always visible; dormant in topics mode |
| Reorder | Mode: drag frames to reorder sections or topics |

Right-click a **section** frame to edit name, important flag, default-section switch, and section color, or **open that section’s automation**. **Topic** frames wear the topic colour. Task behaviour inside a frame matches the in-file list: mark/unmark, Active/Done, and right-click **Reorder tasks** (glass chips; tap outside ends the mode). **Choose view…** picks a view then a section (does not rewrite topic or list). **Topic and list…** picks a topic and that topic’s lists (does not rewrite view or section). Empty Uncategorized / No topic frames stay hidden until they have a task. While task reorder is on, drag a chip onto another frame to move it (end of Active, or Done if done); drop on a chip or gap to insert at that slot. ⌘O on the view page toggles task reorder when no in-file list or table has the caret.

Phone uses its own shell — see [Phone screen structure](#phone-screen-structure). The two rolls are independent. A pending AI review opens as a full-width dialog with Current / Suggested toggle ([`lookalike_review_dialog.dart`](../features/change_review/lookalike_review_dialog.dart)); it is not dismissible until Finish or Discard.

Tapping outside the focused editor (canvas, empty padding — not another field) unfocuses it, hides the caret, **clears the mark**, and closes the keyboard, on phone and desktop ([`shell/dismiss_focus_on_outside_tap.dart`](shell/dismiss_focus_on_outside_tap.dart)). The **bottom menu** is excluded: insert and other bar tools must stay usable while typing. An open object is also excluded so a tap on its frame does not kill the field. On phone, tapping the **top ombre** also dismisses focus so the user can read, scroll, and swipe with no caret. Dragging the file vertically dismisses the keyboard too (`ScrollViewKeyboardDismissBehavior.onDrag`). On phone, the first pill is arrows plus enter/leave (Shift+Enter has no key). Those arrows never mirror in Hebrew. The pill is one way in or out of an object; tapping body text must still move the caret there. Marking text on phone (file body and object fields): tap places a caret; long-press or double-tap starts a word mark; **handles** enlarge it — a body drag scrolls the file or swipes to the next one. Double-tap on an empty spot still opens the Cut / Copy / Paste bar so the user can paste without marking first. The iOS bar (Cut / Copy / Paste, optional **Info**, **More**) is the same Cupertino pill on the file body and in object fields. **More** opens the same text menu as a right-click, as a modal, without dropping writing focus. **Info** (object fields, when the mark overlaps a connected info) opens that bubble as a modal — not a double-tap on the connected glyphs.

The [Topics feature](../features/topics/AREA.md) owns the topic views, appearance and template controls called by the shell and sidebar.

## What the sidebar allows

- Browse topics and open one in the main pane
- Open user-created task views
- Open the **Objects map** (info object graph) — listed after topics
- Reach the archive
- Create a topic, view, tag, or **topic type** from the centered sidebar **+** — a context-menu bubble lists the choices; each opens its own create dialog (tags are filtered on the objects map, not listed as a sidebar section). Creating a type does not open the type editor; a short hint points at Preferences.
- Topic types are user-defined. The sidebar has one section per type, plus Main (Home) and Others (untyped non-Home topics). Configure types from Preferences; **Reorder** in that list shows drag handles; a **pencil** next to trash opens that type's template and closes Preferences. Topics and views have no handles until **sidebar reorder mode** (⌘O when no task has the caret, or Preferences → Reorder). Views are grouped **repeating** then **one-time**, without a divider between the two groups. Right-click a view to rename or delete it (tasks stay in their files). A type's template is a hidden topic: headline **Template for {type}**, with a glass Save (keep edits, Home) / Cancel (restore the enter snapshot) bar.

The sidebar is navigation only. It never edits content.

## Menus exposed

| Menu | Where | Purpose |
|------|-------|---------|
| Topic / file context menu | Right-click in topic view, or the `⋯` on a file | Archive, delete — same bubble either way |
| Sidebar topic | Right-click a topic | Edit, duplicate, delete — `AppContextMenu`, not a native popup |
| Sidebar view | Right-click a view | Edit (rename) or delete |
| Text context menu | Right-click inside a document | Formatting, clipboard, **Connect info…** / **Remove connection** |
| Table cell menu | Right-click in a table cell | Add column, plus text actions |
| View section menu | Right-click a section frame on the view page | Edit name / flag / color |
| View task menu | Right-click a task in a view frame | Reorder tasks, **Choose view…**, **Topic and list…**, Connect info, Delete |
| View chrome | Floating capsule on the view page | Sections/topics, add section, reorder frames |
| AI actions | Bottom bar | Pinned actions, the actions menu, and the agent prompt. On phone a run keeps spinner + Cancel **on** the AI pill (icons go pale) so they are not missed beside it — see [production agent](../features/ai_actions/AREA.md) |
| Automations | Bottom bar | Manage rules — see [automations](../features/automations/AREA.md) |
| Preferences | Bottom bar | App settings, shortcut bindings, topic types, sidebar reorder |

Context menus are built on [`widgets/app_context_menu.dart`](widgets/app_context_menu.dart) so they behave and look consistent.

## Shortcuts

Shortcuts are user-rebindable. [`shortcuts/`](shortcuts/) owns the catalog of available actions, the stored bindings, and the dispatcher that routes a keystroke to an action. **Every row in Preferences is wired.** Non-text shortcuts are taken at the hardware keyboard (so they work without a caret, and so the editor cannot swallow them). Text shortcuts still need a caret. A press fires once: the hardware intercept and the Flutter [Shortcuts] map both see the key, so the dispatcher ignores a second delivery until KeyUp (size up/down may repeat).

| File | Role |
|------|------|
| [`shortcuts/shortcut_catalog.dart`](shortcuts/shortcut_catalog.dart) | Every bindable action (this is the Preferences list) |
| [`shortcuts/shortcut_bindings_store.dart`](shortcuts/shortcut_bindings_store.dart) | User overrides, persisted |
| [`shortcuts/app_shortcuts.dart`](shortcuts/app_shortcuts.dart) | Hardware intercept + keystroke map for the whole catalog |
| [`shortcuts/shortcut_dispatcher.dart`](shortcuts/shortcut_dispatcher.dart) | Keystroke → action |
| [`shortcuts/main_file_cycle.dart`](shortcuts/main_file_cycle.dart) | Rotate every live file in the topic (not only the on-screen band) |

**Insert object** (not “blocks”): catalog category `objects` inserts into the **active** file via `DocumentEditorRegistry` — info, task list, table, graph (chart table), image. After insert, the caret enters the new object (first inner field); images with no field keep the block caret. ⌘L inserts a bullet list in the document, or inner bullets when the caret is inside info. ⌘⇧L opens Connect info in info text, task titles, and table cells. Marked paragraph text (or the caret line) becomes points — one per newline. A paragraph has no button anywhere — it is what typing already does. The insert bar also has **emoji** (⌘E; language is ⌘⇧E): desktop opens a movable overlay you can park beside the text; phone opens a keyboard-style panel above the pills. Selecting an emoji inserts at the caret (body or an open object field) and stays open. On a **view**, ⌘E and the smiley on the bottom bar open the same palette into the focused task title. Insert and text shortcuts still fire when a file editor is inside a dialog (fill-file snippet).

Heavy-use defaults are **two keys** (⌘ + letter) so they stay in muscle memory. Letters still follow the English name (`D`etails, `T`ask, `G`raph). The OS already owns some of those letters for text (⌘A select-all, ⌘C/V/X clipboard, ⌘Z undo, ⌘B/I/U format) and a few window actions (⌘W close, ⌘M minimize, ⌘Q quit, ⌘H hide — Home already uses ⌘H). Flutter intercepts catalog keys while this window is focused, so ⌘N / ⌘T / ⌘F / ⌘G / ⌘D / ⌘L / ⌘R / ⌘O / ⌘P do **not** leak to Finder or Chrome; they are safe here because this is a desktop document window, not a browser. **Keep the extra modifier only where the 2-key letter is already a text or window key:** table ⌘⌥T (task took ⌘T), image ⌘⇧I (italic took ⌘I), language ⌘⇧E (emoji took ⌘E), add view ⌘⇧W (close window), layout toggle ⌘⇧M (minimize), file layout ⌘⌥R (arrange took ⌘R). Grid files is ⌘P. Preferences can rebind any of them.

| Catalog | Default | Does |
|---------|---------|------|
| Go home | ⌘H | Opens Home |
| Bring file | ⌘K | Search overlay of files from other topics; choosing one **visits** it on Home in the layout (same document, still owned by its topic). Repeat to visit more. Arrange and cycle include those visits. |
| Arrange | ⌘R | File arrange overlay (topic page) |
| File layout | ⌘⌥R | Layout picker (topic page, desktop). Phone has no layouts. |
| Toggle grid layout | ⌘P | Topic page, desktop: any other layout → grid; grid → the layout this shortcut left. Remembered only for this shortcut, only while you stay on this topic page — not in the database, and forgotten if you leave or pick a layout from ⌘⌥R. Phone has no layouts. |
| Cycle files | ⌘[ ⌘] | Rotate **every live file in the topic** in a circle (not only the layout’s slots; not archived). Applies immediately — do not wait for KeyUp / `runWhenKeyboardIdle` |
| Add file / topic | ⌘F / ⌘N | The same dialogs as the chrome |
| Add view | ⌘⇧W | Same as the sidebar + |
| Assign task view | ⌘J | Choose view… (view, then section) when a task has the caret, in a file or on the view page |
| Reorder mode | ⌘O | Task-list caret: toggle task reorder. Table cell or table block caret: toggle table-row reorder (chart: columns). Else if a view is open: toggle that view’s task reorder. Otherwise: sidebar topics and views (handles appear until you press it again). View frames: the Reorder control on the view chrome still starts *frame* reorder |
| Move object | ⌘⇧O | Toggle Move Mode for the caret / last-interacted embed. Also on every object chrome menu. Rebindable in Preferences. In Move Mode, arrows nudge the object; Enter / Esc end it (same as Done). |
| List / Connect info | ⌘L / ⌘⇧L | ⌘L inserts a bullet list at the caret (inner bullets inside info). ⌘⇧L opens Connect info for info text, task titles, and table cells (description only). Chrome **Add connection…** is still related-only. |
| Agent / slot keys | ⌘1…⌘9, ⌘0 | Agent prompt (⌘1), seven fixed saved-action seats (⌘2…⌘8), two extra spots for the open topic (⌘9 / ⌘0) |
| Text (bold, italic, underline, strikethrough, Make link, cut/copy/paste, size) | ⌘B/I/U/Y/X/C/V, ⌘⇧+/− | Mark, else the caret line — except **paste**, which inserts at the caret unless something is marked. Embed fields via `runBlockTextAction`; Super Editor via `DocumentEditorController.applyTextAction`. Super Editor’s own Cmd+B / Cmd+I / ⌘V are stripped so catalog toggles once and list paste keeps `-` / `1.` points. Copy/cut of lists include those prefixes. **Make link** is menu-only (⌘K is bring-file); **strikethrough** is ⌘Y. Click / tap opens a persisted URL. **Make list** (menu, or insert list / ⌘L on marked text) gives each newline a point. |
| Insert object | ⌘D info, ⌘T task, ⌘⌥T table, ⌘G graph, ⌘⇧I image, ⌘L list, ⌘E emoji | Active file via `DocumentEditorRegistry`. ⌘T inside an info field inserts an inner checklist line instead of a task-list object. ⌘L inside info inserts inner bullets; ⌘⇧L handles Connect info separately. The SE list/task-list buttons follow the same info routing. Emoji toggles the insert-bar palette (also on a view, into the focused task title) and inserts into the body or an open object field |
| Layout toggle | ⌘⇧M | View page: sections ↔ topics |
| Language | ⌘⇧E | English ↔ Hebrew (after the keystroke, so the editor is not remounted mid-KeyDown) |

**AI keys belong to the seat, not the action.** ⌘1 is the agent; ⌘2…⌘8 fire whatever saved action sits in fixed bar slots 1–7, and do nothing while a seat is empty. ⌘9 and ⌘0 fire the two extra spots for the open topic (topic-scoped actions). Moving an action to another fixed seat moves its key with it, so there is no shortcut to pick when creating one. Rebinding a seat works like any other action and now survives a restart — `ShortcutBindingsStore.restore()` runs during `AppState.initialize()`.

List dialogs (connect, choose view, place task, tags, move-file topic, topic type, and the nested pickers on create-topic / automations / AI actions) are walked with **↑/↓, Enter, Escape** via [`../infrastructure/ui/dialog_choice_list.dart`](../infrastructure/ui/dialog_choice_list.dart) (`showAppChoiceDialog`). Form dialogs keep autofocus + Enter to submit. Picker fields (type, colour, emoji) are in the tab order and open with Enter or Space. Confirmations accept Enter for the confirm answer. Colour pickers: Tab walks presets / spectrum / hex, arrows move inside the focused pane, Enter chooses. Preset swatches and the emoji grid/section bar are locked LTR — they are not language, so ←/→ never mirror in Hebrew. Emoji pickers: Tab switches the grid and the section bar (each draws a focus ring); arrows move inside the focused pane; Enter chooses. Topic-icon pick still pops on select. The insert-bar text palette stays open and does not steal writing focus on desktop.

## Rules

- Section changes swap the main pane only. Never rebuild or hide the sidebar and bottom bar on desktop.
- On desktop, preferences and automations sit at the **start** of the bottom bar (left in English, right in Hebrew). Document insert tools and AI stay in the remaining center, on the same baseline — not above the bar.
- On phone, those same parts sit in **one** horizontally scrolling row of bubbles. Swiping that strip is independent of swiping between files. When the caret is on or in an object, the **first** pill is arrows (left, down, up, right) plus enter/leave (Shift+Enter has no key). The pad is locked LTR: left stays left and right stays right in Hebrew — the icons only *draw* a physical direction and never mirror. Table cells still flip with the Hebrew UI (visual left is a higher column). Do not change the locked [phone screen structure](#phone-screen-structure). There is no drag-up sheet.
- Navigation never mutates content. Opening, browsing, and arranging are separate from editing.
- Every menu action is also reachable without the menu where it makes sense (shortcut or inline control).
- Overlay modes (arrange, bring file, previews) must be cancellable without saving.
- File previews on arrange, bring-file, archive, and the AI diff are the shared read-only file — never marker/editor text.
- Use `core/platform/app_form_factor.dart` to branch desktop vs phone; do not check screen width inline.
- Visual constants come from [UI](../infrastructure/ui/AREA.md) — this area decides *what appears*, not what it looks like.
- Which files are on screen is derived from the layout and the order. Never add a field to a file to answer it.

## Sync boundary (2026-09-08)

Topic, view, and archive-topic navigation await the editor save barrier before replacing their panes. Offline/conflicted saves must not be reported as successful navigation saves.

### Writing direction preference

Preferences → Writing direction chooses First letter (default) or App language.
The setting is local to the device, like app language. Both SE and object fields
use it; an object field has one base direction across all its lines. Changes wait
for keyboard idle and do not replace text controllers or insert characters.
The text menu offers Right to left, Left to right, and Use default direction.
Overrides persist with content: touched SE paragraphs/list items, or the entire
rich object field. A selection ending at the start of the next SE paragraph does
not change that paragraph. Plain image captions follow the default policy.

### File access and phone source headers

Desktop Home has a Bring file icon beside Add file, using the same picker as
the shortcut and phone. Phone headers include topic emoji (Home has none).
For a visiting file, Home appears above the source-topic · file-name row;
ordinary files keep one row. `PhoneVisibleFile` publishes the visible source
topic with its name so paging only updates chrome. Header coverage:
`test/ux/phone_header_origin_test.dart`.

Phone projected headers keep their two name rows tightly grouped at the top of
the header slot so the source/file row stays out of document content. A middle
dot separates topic and file for both ordinary and projected files.

### Compact journal hierarchy (2026-09-12)

Sidebar child topics and saved views use a 42px directional inset (mirrored in Hebrew) to distinguish them from regular-weight section headings; darker dividers separate groups. Full journal entries and existing inter-file gaps remain unchanged; styling must not turn the dashboard into truncated previews. Visual treatment is specified in the UI area.

## Presentation profile switcher

Preferences → Profiles lists workspaces and creates a blank named journal. Profiles are remembered locally, without passwords. Switching uses a fresh app state after saves and keyboard-idle handoff; caches, search results, and AI state are not shared. This is a trusted-device demo feature, not authentication.

Section expiry notices wait while a review dialog or its complete automation walkthrough is active, including the transitions between topics. The walkthrough uses the root navigator so a refreshed task row cannot dispose its navigation context.

Topic entry checks the entire topic review queue once per visit, rather than per file mount or edit. It shares the protected review-session guard with complimentary walkthroughs and acknowledges the topic only after all files have been handled.

Bring-file catalog entries exclude template and system topics, as well as archived topics/files and Home files. Template documents are configuration sources, not documents to bring into the user workspace.

## Cached launch and foreground synchronization
AppState exposes a separate `refreshing` listenable for phone sidebar loading, keeping cached content visible without remounting the canvas. Full navigation refresh happens at launch, on foreground resume, and once a minute inside the existing serialized five-second poll. Requests arriving during a poll queue one full refresh. Background/retired states do not start polls; stale topic/view responses cannot replace a newly navigated page. Metadata reads run together and publish after completion. The hardware-keyboard launch reset runs before cached content becomes interactive, never a second time after the user can type.

**⌘⇧L** opens Connect info for the focused info text, task title, or table cell. **⌘L** inserts a list (an inner bullet list when inside info). These are separate configurable shortcut actions.

Desktop bottom toolbars share a transparent horizontal scroll viewport. They keep their own pill surfaces and never overlap when the window narrows. Preferences stay at the start and tools center in the remaining space when they fit; mouse drag and trackpad scrolling reveal overflow.

File arrangement submits a complete topic order and refreshes after acknowledgment. On Home, AppState delegates the combined order and visit snapshot to the Home workspace adapter.

After the review route closes, AppState.refreshAfterLifecycleReview clears archived focus and presentation references, dismisses Home visits and refreshes the current topic and archive.

Right-click an ordinary sidebar topic to archive it and all live files after confirmation. Restore topic returns the container only, including empty topics.

AppState forwards the optional model for a single request or action and loads choices through AgentService.

The sidebar opens information boards separately from task views. AppState flushes edits before navigation and passes the board and focused window to the agent.

The sidebar footer create menu is the only sidebar entry for adding task views and information boards. PhoneBottomBar hosts BoardBar for the selected board.

PhoneTopBar uses the same pill as Add to toggle the topic window tray. The phone pager stays mounted below the overlay.

FileDropSlot reports the document under a dragged tray preview. Arrange saves a valid canvas drop immediately. Bring inserts at that position immediately. Browse allows cross-axis dismissal of Home visits even when all files fit. The hero primary stays editable.

## Home work tray

Home accepts sidebar task views and information boards through drag or the item menu. The sidebar menu can navigate Home first. The tray header keeps only the title, icon and close button. TopicPresentationController holds one temporary mode and source ID. Flush editors before leaving. Agent hints include source IDs. TaskViewStore keeps memberships per source, caps concurrent reads at four and shares task revisions and write queues with AppState.

## System guide

System opens a fixed guide below Archive. Desktop browse and layout controls use the bottom bar and guide state. Switching screens preserves the normal navigation save barrier.

The sidebar starts with Tasks and Boards collapsed. Views with active window attention remain visible once. Reorder mode exposes the complete saved order.

The file menu moves the existing document through the shared topic picker. Flush edits first and append to the destination. Keep Home visits attached to the original file ID. Shortcut handling consumes a paste once, including in prompt dialogs.

Agent instructions is a fixed destination below System. It shares guide navigation and uses a single document on phone and desktop.

## Agent chat

The shell keeps chat state separate from the editor. Each send flushes edits and collects current scope and hints. A profile switch replaces the chat host.
