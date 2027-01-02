# Notes (situational reference)

Not for every task — read the section that matches what you are touching. [`DEVELOPMENT.md`](DEVELOPMENT.md) is the always-read guide.

When the user says “remember this”, add the note here under the matching section, with a date.

---

## Original checkout

- **2027-01-02** — Work directly in `/Users/tsoof/dev/system_app` unless the user explicitly requests a separate worktree. Xcode built from a local main nine commits behind GitHub while two desktop UI changes remained in another checkout. Follow the [checkout and release checks](DEVELOPMENT.md#checkout-and-release-checks).

## Retired Git snapshots

2026-12-26 — The user retired these backups. Exclude them from routine reports of pending merges or deployments. Preserve them for explicit recovery requests.

- `backup/before-rollback-agent-v2` at `f18b5a9ab7ba29958ab2b60c8325267af62d270d`
- `backup/project-update-automation-2026-07-14` (local and origin) at `b48b1b1f0e1805e1602079269a600bd2d468690e`
- The stash and tag `backup/local-main-Mind-System-backup-7MaJPmJx` at `97f5a580a9a579ecf08f3c577d7420e7789283b1`. The recovered changes landed in `aab7241`. The previously reviewed edits in worktrees `7c0a`, `be6d` and `e76e` were covered by that recovery.

Match by commit, never by stash number or a blanket branch pattern. If a ref moves or a worktree changes, check the new differences. Keep unrelated backups and new edits in scope.

## Editor keyboard safety

**Read before changing** `SuperDocumentEditor`, embeds, `AppState` notify paths, `app.dart`, the shells, or any in-document `TextField`. MUST / MUST NOT for remount and IME live **here**. Who owns typing: [`CARET_AND_WRITING_FOCUS.md`](CARET_AND_WRITING_FOCUS.md). Product caret/embed rules: [`FLUENT_TEXT.md`](system_app_front_end/lib/features/documents/editor/FLUENT_TEXT.md). Edit the checklist in this section; do not copy it into those files.

Flutter desyncs when a `TextField` / `FocusNode` is disposed, remounted, or loses/gains focus **while a physical key is still down**. Symptom: looping console errors

`KeyDownEvent is dispatched, but the state shows that the physical key is already pressed`

or

`KeyUpEvent is dispatched, but the state shows that the physical key is not pressed`

**Structure (do this):** the typing surface stays mounted. Chrome may rebuild; the open document is not thrown away and created again for unrelated `notifyListeners`. Incoming file-body / embed updates apply **into** the open editor ([`SuperDocumentEditor`](system_app_front_end/lib/features/documents/editor/super_document_editor.dart) listens itself). Who listens where: UX [`AREA.md`](system_app_front_end/lib/app/AREA.md) § Who rebuilds.

Do not rebuild `MaterialApp` / the topic canvas on every `AppState` notify, and do not wrap `DocumentEditor` in `ListenableBuilder(listenable: appState)`. That was the old tree-wide rebuild; do not bring it back.

This class of bug also comes back after embed/save/focus changes inside a file (payload patches remounting Super Editor while typing).

**2026-08-23 — Phone IME:** iOS has no `physicalKeysPressed` while typing. A payload-only embed refresh (`_loadEmbedsQuietly` → Super Editor `setState`) or remounting a `TextField` (conditional parent around the field) drops focus after the first letter. Insert / delete / add-task / add-cell must keep the same `FocusNode`s and only rebuild Super Editor when embed **id/type** changes. Table cells: `wrapVisualCaretMotion` always keeps an `Actions` parent; `TableEmbed` must not `setState` on text-only emits. Grid ←/→ is [`table_grid_nav.dart`](system_app_front_end/lib/features/documents/rich_text/table_grid_nav.dart) (physical pad → visual cell). The object-pad icons never mirror.

### MUST NOT

1. Rebuild `MaterialApp`, `AppShell`, or the topic canvas on every `notifyListeners`, or wrap `DocumentEditor` / `SuperDocumentEditor` in `ListenableBuilder(listenable: appState)`.
2. Call `notifyListeners()` / `loadEmbedsForFile(notify: true)` / `_reloadEmbedsForOpenFiles` **from a keystroke path** (cell/title/body `onChanged`, every character).
3. `setState` the Super Editor (or replace `Editor` / remount embeds / change focus) while keys are down. Gate that work with `runWhenKeyboardIdle` — do not check `physicalKeysPressed` ad hoc.
4. Dispose or recreate cell/task/info `FocusNode`s / controllers in `didUpdateWidget` while those fields have focus or keys are down.
5. Overwrite live controller text from a stale embed cache while the user is typing in that embed (dirty). A **clean** embed must take a newer inbound payload (after keys are up) — do not ignore inbound just because a cell is focused, and do not flush old payload on dispose over that inbound.
6. **Notify listeners from a registry's `dispose`.** Flutter locks the tree while unmounting, so a listener rebuilding then throws *setState() called when widget tree was locked* — once per listener, which buries the console.

### MUST

1. **Silent saves:** document + object payload/title patches use `notify: false` (or patch cache in place with no notify).
2. **Debounce** embed field PATCHes (info / table / tasks already do ~400ms) — never hit the network on every character without a timer.
3. **Patch cache before await** on embed writes so a remount cannot re-seed empty content mid-flight.
4. On `AppState` embed-list changes, rebuild Super Editor only for **structural** changes (id / type / order). Payload-only list replacements must not `setState` the editor. If a structural rebuild is required and keys are down, use `runWhenKeyboardIdle` ([`editor_key_handoff.dart`](system_app_front_end/lib/features/documents/editor/editor_key_handoff.dart)).
5. **Any** remount, unfocus, `requestFocus`, dispose, or notify that can change the focused editor must go through `runWhenKeyboardIdle`. That includes Shift+Enter enter and Escape leave. Layout-only IME wiring after keys are already idle may still use `runNextFrame`. Cycle-files chrome is the exception (runs immediately — Cmd stays down with no IME).
6. Keep stable embed identities (`embed:<objectId>`, `GlobalKey` where State must survive parent rebuilds).
7. Registries bump through [`FrameSafeNotifier`](system_app_front_end/lib/app/frame_safe_notifier.dart), which notifies immediately when the tree is free and waits for the end of the frame when it is not. Waiting always is not an option: post-frame callbacks do not schedule a frame, so a bump made while idle would never arrive.
8. **Launch / hot restart:** Flutter seeds `HardwareKeyboard` from the engine (`syncKeyboardState`) and the next KeyDown for those keys loops the assertion. While [`MainPaneLoader`](system_app_front_end/lib/app/widgets/main_pane_loader.dart) is on screen, drop tracked keys (`releaseTrackedHardwareKeys`). [`settleHardwareKeyboardForLaunch`](system_app_front_end/lib/infrastructure/platform/hardware_keyboard_guard.dart) runs before `appReady`. [`installHardwareKeyboardGuard`](system_app_front_end/lib/infrastructure/platform/hardware_keyboard_guard.dart) in `main` catches a leftover assertion so it cannot loop. Never call `HardwareKeyboard.clearState` — it wipes key handlers.

### After you change editor code — smoke-check

- Type quickly in: paragraph, info body, task title, table cell, chart-table cell.
- Shift+Enter into an object, type, Escape out, type in the paragraph below.
- If the assertion appears: **full restart** the app (hot reload can leave keys stuck); then fix the remount/notify path — do not ignore it. After a restart the loading pane should have dropped engine-seeded keys; if it still loops while typing, that is a remount/notify bug, not a leftover seed.

Gathered in one place: [`CARET_AND_WRITING_FOCUS.md`](CARET_AND_WRITING_FOCUS.md). Detail and fluent-text rules: files [`AREA.md`](system_app_front_end/lib/features/documents/AREA.md) · [`FLUENT_TEXT.md`](system_app_front_end/lib/features/documents/editor/FLUENT_TEXT.md).

**2026-08-31 — One keyboard-idle gate:** `runWhenKeyboardIdle` in [`editor_key_handoff.dart`](system_app_front_end/lib/features/documents/editor/editor_key_handoff.dart) is the only helper for remount / unfocus / `requestFocus` / dispose / notify of a focused editor. If a path can cause the KeyDown/KeyUp assertion, it must go through that function. `runAfterKeystroke` is an alias. `runNextFrame` is layout/IME only, after keys are already idle. Cycle-files chrome is the exception.

**2026-09-08 — Document sync:** `DocumentSync` is the per-file owner of baseline body/revision, draft, generation, and in-flight work. Autosave, polling, navigation and agent refresh request the same fetch/reconcile/guarded-write path. Edits during awaits remain dirty. A 409 re-fetches and re-merges; never retry unchanged content with a substituted revision. Apply only a changed displayed snapshot, after keyboard idle and a fresh generation check. Object saves are awaited separately. Exact flow, limits, and regression checks: [`DOCUMENT_FLOW.md`](system_app_front_end/lib/features/documents/editor/DOCUMENT_FLOW.md).

**2026-09-06 — Agent apply blanks:** do not merge consecutive `[SPACER n="1"]` into `n="2"` on apply (identity rewrite). FE load must expand `[SPACER n="N"]` to N empty paragraphs — treating every SPACER as one blank crushed gaps after Finish even when the model kept the markers. Separate bug: model often writes a bare blank line (`A\n\n\nB`) instead of `[SPACER]`; lookalike still shows the gap, but `_text_to_blocks` used to strip the leftover `\n` and Finish densified the region.

**2026-08-26 — Launch keyboard seed:** After restart the engine still reports keys as down; Flutter copies that into `_pressedKeys`, then the first real KeyDown for `D` (or any leftover key) asserts and loops. The loading pane is the window where the user cannot type — that is when we drop the seed. The error guard is a backstop if a seed still leaks.

**2026-08-26 — Object fields:** Material `TextField`. Native caret. Click placement only (`embedCaretForTap`) — not drags, not Shift+click, not an existing mark (Hebrew padding must not expand to the whole line). Keep-focus on the open object and the bottom menu. Do not overlay-paint a caret or rewrite selection while typing. Do not reseed a focused info field (`setRichState` jumps the caret to the end). `onKeyEvent` once (Arrow Up stack-overflow). One `DocumentTextFlow` per **multi-field** object so Shift+arrows mark across tasks or cells in that object only; info is one field and has no flow. Do not `ensureVisible` object fields, and do not let `EditableText.showOnScreen` walk up to the file pane (the text hops). Description links open on double-click / double-tap, not a single click. Task rows must not change widget key when the new task’s id arrives — that remounts the field and drops focus after Enter. **Handoff:** click/right-click a paragraph forgets the object mark (`releaseLiveMark`); click/right-click an inner field focuses it and clears the Super Editor caret. Super Editor `hasFocus` is true for descendant fields — only **primary** focus means the body owns writing. Never freeze a leftover object mark into the body menu. A **new** right-click retargets the mark and menu even while the previous right-click menu is still open (`beginNewPointerAim`). Full list: [`CARET_AND_WRITING_FOCUS.md`](CARET_AND_WRITING_FOCUS.md) § Writing in objects.

---

## Files and text

- **Document flow (save / poll / remote):** [`DOCUMENT_FLOW.md`](system_app_front_end/lib/features/documents/editor/DOCUMENT_FLOW.md) — stages, stale-poll rule, how to re-enable spacer audits.
- **2026-08-09** — **Marker-text SoT (v4):** files store `%%system_app_document v4` pointer-marker text ([`DOCUMENT_TEXT.md`](system_app_front_end/lib/features/documents/editor/DOCUMENT_TEXT.md)); agent text expands/collapses objects. Legacy v3 JSON migrates on read (spans dropped except web links, stored as `[text](url)`).
- **2026-08-09** — **Super Editor file surface:** runtime editing = [`SuperDocumentEditor`](system_app_front_end/lib/features/documents/editor/super_document_editor.dart) + [`marker_super_editor_bridge`](system_app_front_end/lib/features/documents/model/marker_super_editor_bridge.dart). Pin `super_editor: 0.3.0-dev.50` (dev.51+ needs Flutter `TextInputStyle`).
- **2026-07-27** — A file must read as one continuous text. The file body is edited with **Super Editor**; embed-internal fields may still use local text fields. See files [`AREA.md`](system_app_front_end/lib/features/documents/AREA.md).
- **2026-07-27** — **There is only one marking.** Every action (right-click, clipboard, formatting, Make link, and AI) resolves its target through `DocumentMark` in embed fields and `caretLineSelection` in Super Editor body: the marking if there is one — across as many parts as it covers — otherwise the line at the caret. **Paste** does not use that caret-line fallback: unmarked paste inserts at the caret; a marking still replaces. Never read a single field's selection to decide what an action affects.
- **2026-07-27** — **A bullet in a list and a row in a table each count as one line of text.** Settle any caret or marking question by asking what a plain line would do: arrow up lands on the *last* line of what is above, marking a whole row and deleting removes the row, marking every file-body bullet removes the list. Inside a task list or table the object's flow must prune those rows (`onPruneStructures`) — otherwise delete only clears the text. Inner mark-delete must not destroy the object: if every task/row is marked, one empty part stays. Rules in the files [`AREA.md`](system_app_front_end/lib/features/documents/AREA.md).
- **2026-08-26** — **Inner mark-delete keeps the object.** Dropping fully marked tasks/rows from inside a task list or table must not call `onDeleteObject` / `onDeleteTable`. If every part is marked, keep one empty part. Delete the object from chrome or empty Backspace on the last unit. Clearing a disposed `DocumentTextFlow` from `releaseLiveMark` is what stuck the editor when the object unmounted.
- **2026-07-27** — A list has one style; points vs numbers is switched on the existing list from its right-click menu, never offered as two things to insert.
- **2026-08-09** — Fluent text with embeds: [`FLUENT_TEXT.md`](system_app_front_end/lib/features/documents/editor/FLUENT_TEXT.md) — a blank line the user typed is text and is saved, move/delete leave none behind, edge landing, stable embed remount.
- **2026-08-07** — **RTL solution** for the file editor is gathered under [`system_app_front_end/lib/features/documents/rich_text/rtl/RTL.md`](system_app_front_end/lib/features/documents/rich_text/rtl/RTL.md) (`RTL.md` + `rtl.dart`). Do not invent caret/direction policy outside that folder.
- **2026-08-30** — **Insert-bar emoji:** desktop is a movable overlay (no scrim) so typing continues; phone is a keyboard panel above the pills. Selecting an emoji inserts at the caret (body or open object) and stays open. ⌘E toggles the palette; language is ⌘⇧E. Do not use a blocking dialog. Search must not steal the insert target — freeze the embed caret (`beginEmojiPickerSession`) and advance that selection after each insert. Clicking another object field (or the body) retargets. Super Editor `hasFocus` is true for descendant fields; insert routing uses **primary** focus so an open object is not treated as the body.
- **2026-08-30** — **Marking through emoji:** never slice or extend a mark by one UTF-16 unit. Snap Super Editor and object-field selections to grapheme edges (`snapDocumentSelection`, `graphemeOffsetBefore` / `After`) or layout throws `string is not well-formed UTF-16`.

---

## Objects and embeds

- **2026-07-31** — **Files vs objects split:** in-file embed widgets live under [`system_app_front_end/lib/features/documents/editor/embeds/`](system_app_front_end/lib/features/documents/editor/embeds/) (presentation, flow, menus, Move Mode). Documents owns inline placement. Embedded Items owns item payloads and information links. Tasks owns task status, lists and view membership. See the [Documents](system_app_front_end/lib/features/documents/AREA.md), [Embedded Items](system_app_front_end/lib/features/embedded_items/AREA.md) and [Tasks](system_app_front_end/lib/features/tasks/AREA.md) unit guides.
- **2026-07-27** — **Objects in a file** are top-level embed blocks. The document owns position; the object owns data. Move Mode is the object chrome menu and **⌘⇧O** (double-click selects a word in inner fields). Enter on an empty final task / info line / graph column exits below without destroying the object.
- **2026-08-10** — **Atomic object blocks:** SE caret treats embeds as one block. **Shift+Enter**/click opens; **Escape** returns to the block; **Enter** / typing insert a line above when the caret is on the object’s leading edge, below when it is on the trailing edge. Shift+Enter and destructive deletes use `runWhenKeyboardIdle`. Info is one text field (first line = title). No arrow auto-enter/exit. Rules: [`FLUENT_TEXT.md`](system_app_front_end/lib/features/documents/editor/FLUENT_TEXT.md).
- **2026-08-11** — **Tables + charts:** one object type `table` (`payload.rows` + optional `payload.chart`). `[GRAPH id]` is sugar for chart-on tables. Shared UI: [`table_embed.dart`](system_app_front_end/lib/features/embedded_items/widgets/table_embed.dart) + [`RichTableEditor`](system_app_front_end/lib/features/documents/rich_text/rich_table_editor.dart).
- **2026-08-26** — Object **Design…** is its own dialog with samples, not a right-click submenu. Looks: glass, lines-only, fill-only, plus type extras. Graph type and colour sets live there too.

---

## Layout and visibility

- **2026-07-27** — **The layout decides which files are on screen.** A topic stores `file_layout`, a file stores `order_index`, and that is all: the layout's slots reach a certain way down the order and everything past them is off screen, reachable only by arranging. There is no flag on a file saying it matters — that would be a second source of truth for the same question. Rules in the UX [`AREA.md`](system_app_front_end/lib/app/AREA.md).
- **2026-08-23** — Default layout is `auto` (1 → single, 2 → split, 3+ → three-file hero) until the user picks something. Cycle-files (⌘[ ⌘]) rotates every live file in the topic, not only the on-screen band, and does not need a file focused. New file name starts empty.
- **2026-08-26** — Four layouts: grid, one file, two files (half/half), three files with the large pane on the start edge (left in LTR, right in RTL). Layout picker is a glass strip above the bottom bar with no scrim; arrange overlay reorders files only. Legacy `hero_left` / `hero_right` / `row` still load.
- **2026-07-27** — A new file is added **first** in its topic, so it is always visible.
- **2026-07-27** — The topic colour wash is painted **full-window** by `AppShellCanvas`, behind the glass sidebar and the bottom bar. Chrome always floats above the room.
- **2026-07-27** — **Files wear their topic's colour**, at a strength fixed per file id (`AppColors.fileTintStrength`) so a pane keeps its shade through reordering, restarts, and other devices. Never derive the shade from position or content. The full cross-app style spec is the UI [`AREA.md`](system_app_front_end/lib/infrastructure/ui/AREA.md) — colours, type, spacing, glass, controls, dialogs — and UI color and typography tokens belong in `lib/infrastructure/ui/`.

---

## Dialogs and UI language

- **2026-07-27** — Glass dialogs share one language: `AppAdaptiveDialogShell`, labels **above** fields (`AppDialogField`), multi-choice chips with the chosen one in bright teal (`AppDialogChoiceField`), and pickers that open a **secondary** dialog (`AppDialogPickerField`). Preferences is the reference. The file `⋯` opens the same `AppContextMenu` as a right-click.

---

## Agent and automations

- **2026-08-07** — Agent/automation **run defaults** (`apply_mode`, etc.) live in [`system_app_back_end/application/run_config.py`](system_app_back_end/application/run_config.py). Call sites import them; do not re-hardcode fallbacks in routes, runner, or FE services. Consult sends `apply_mode` from the FE toggle; if omitted, backend `DEFAULT_MANUAL_APPLY_MODE` wins. FE automation create keeps a twin in `agent_run_defaults.dart`.
- **2026-08-16** — Pending agent reviews: the lookalike review opens on file mount; Finish archives a deep-copied old file then applies the merged agent text.
- **2026-08-07** — Production-agent **writing/editing guidance** must be written as short, structured **instructions** (numbered steps, MUST / MUST NOT), not tip-style prose. The model already gets a lot of context; soft advice gets ignored. Scenario-specific jobs (e.g. “notes → update plan”) belong in topic/automation prompts, not in generic tool descriptions.
- **2026-07-31** — Agent interaction (Responses API + per-flow conversation; scope + hints; `patch_file` / `rewrite_file`; pending reviews; archive files read-only) is settled in the production-agent [`AREA.md`](system_app_front_end/lib/features/ai_actions/AREA.md) files. Remaining prompt polish is BACKLOG P3.

---

## History

One-time facts, kept for lookup — nothing to act on.

| Fact | Detail |
|------|--------|
| Migration `004` | Dropped `files.is_essence`; visibility comes from the layout. |
| Migration `006_object_graph.sql` | Object graph / tags / diagram — applied manually on the Render Postgres DB (`tags.icon`, `links.kind`, `links.anchor`). |
| Migration `014_object_diagram_position.sql` | `objects.diagram_x` / `diagram_y` — persisted objects-map layout. |
| Migration `007_table_object.sql` | Adds `table` to the type CHECK, migrates legacy `graph` rows. |
| Migration `008_agent_pending_reviews.sql` | Pending agent reviews table. |
| Checkpoint `f5034af` | Commit before the marker-text (v4) work. |
| `BlockDocumentEditor` removed | Multi-`TextField` editor replaced by Super Editor; legacy table fences migrate on open. |
