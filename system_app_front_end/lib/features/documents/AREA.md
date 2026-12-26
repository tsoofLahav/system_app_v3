# Area: File structure & functionality (frontend)

![Document architecture](architecture.svg)

Backend twin: [`system_app_back_end/features/documents/AREA.md`](../../../../system_app_back_end/features/documents/AREA.md) — read it for the storage format.

## Core rule

A file must feel like **one continuous piece of text**, the way a Word document does. Paragraphs, lists, and tables are part of the same flow, not separate widgets the user has to click into.

Everything the user writes is saved as **marker text (v4)** in `files.document_json` (header `%%system_app_document v4`). Spec: [`editor/DOCUMENT_TEXT.md`](editor/DOCUMENT_TEXT.md).

**Runtime editing surface** = Super Editor ([`editor/super_document_editor.dart`](editor/super_document_editor.dart)). Marker ↔ `MutableDocument` via [`model/marker_super_editor_bridge.dart`](model/marker_super_editor_bridge.dart). Object payloads stay in the objects area (file holds pointer lines only).

## Structure

| Folder | Role |
|--------|------|
| [`editor/super_document_editor.dart`](editor/super_document_editor.dart) | File editor host (`SuperEditor` + save/insert/Move Mode) |
| [`editor/super_editor_mark.dart`](editor/super_editor_mark.dart) | Super Editor twin of `DocumentMark`: marked span, else caret line |
| [`editor/file_editor_keyboard_actions.dart`](editor/file_editor_keyboard_actions.dart) | Super Editor IME keys minus Cmd+B / Cmd+I (catalog owns those) |
| [`editor/cmd_click_link_handler.dart`](editor/cmd_click_link_handler.dart) | Click / tap (or ⌘-click) opens a persisted web link |
| [`editor/edit_conflict.dart`](editor/edit_conflict.dart) | User vs inbound: take inbound unless dirty; any dirty embed makes the file body ask; leftover body overlaps → lookalike; same-object embed payloads still keep-yours / use-agent |
| [`editor/document_three_way.dart`](editor/document_three_way.dart) | Marker-part 3-way (base / local / server). Keeps blank / `[SPACER]` parts — never collapse `\n\n+` or trim parts away |
| [`editor/document_hunks.dart`](editor/document_hunks.dart) | Line hunks + accept/reject merge (lookalike, no archive) |
| [`editor/embed_move_bubble.dart`](editor/embed_move_bubble.dart) | Floating glass Move Mode controls (outside the file) |
| [`model/marker_super_editor_bridge.dart`](model/marker_super_editor_bridge.dart) | Marker text ↔ Super Editor document. `[SPACER n="N"]` → N empty paragraphs |
| [`model/object_embed_node.dart`](model/object_embed_node.dart) | Custom SE node for object pointers |
| [`model/document_text_codec.dart`](model/document_text_codec.dart) | Marker parse/serialize helpers |
| [`model/document_buffer.dart`](model/document_buffer.dart) | Marker-range helpers (tests / legacy ops) |
| [`model/agent_text_blocks.dart`](model/agent_text_blocks.dart) | Agent text → display blocks, each keyed to its line |
| [`editor/read_only_document_view.dart`](editor/read_only_document_view.dart) | Paints those blocks (headings, lists, embeds) with no editing |
| [`editor/file_preview.dart`](editor/file_preview.dart) | Shared read-only file: agent text in, visual document out. Used by the AI diff, archive, arrange overlay, and bring-file cards |
| [`editor/DOCUMENT_TEXT.md`](editor/DOCUMENT_TEXT.md) | Marker-text dialect (SoT vs agent expand) |
| [`editor/DOCUMENT_FLOW.md`](editor/DOCUMENT_FLOW.md) | Save / poll / remote-apply stages, stale-poll rule, re-enable spacer audit |
| [`editor/FLUENT_TEXT.md`](editor/FLUENT_TEXT.md) | Fluent-text principles for embeds |
| [`editor/embeds/`](editor/embeds/) | In-file presentation of objects (task list, info, image, graph, table) |
| [`editor/object_embed_component.dart`](editor/object_embed_component.dart) | SE `ComponentBuilder` wrapping embed UIs |
| [`rich_text/`](rich_text/) | Span formatting used inside embeds (tables, info, …). Insert-bar emoji palette: [`text_emoji_picker.dart`](rich_text/text_emoji_picker.dart) |
| [`rich_text/rtl/`](rich_text/rtl/RTL.md) | **RTL solution** — Hebrew/BiDi direction helpers |
| [`data/`](data/) | File, topic, and topic-type models + API services. `files.meta.template_slot` is the stable key automations use. Last-topic bodies live on device in [`launch_snapshot_store.dart`](../../app/launch_snapshot_store.dart) so Home can paint before the network |

A type's template is a hidden `is_template` topic (`template_topic_id`). Preferences → types list pencil (or **Edit template**) opens it and closes the dialog stack. The header reads **Template for {type}**. Save keeps autosaved edits and goes Home; Cancel restores the file snapshot taken on enter. New topics of that type copy its **files with content** (backend). **Duplicate** copies the topic in full (live files, object content, in-topic links, tags, icon, colour). Creating a type asks for an English name and a Hebrew name; the sidebar follows the app language. In Manage types, **Reorder** shows drag handles so sidebar sections can move. Template topics do not appear in the sidebar.

The built-in **Reports** topic (`is_system`) is also hidden from the live sidebar. The user cannot create or edit it. Leftover-task reports and closed one-time section archives are standing archived files there, opened from Archive.

### Document vs Super Editor (one sync rule)

**Persisted SoT** = v4 marker text. **Session SoT** = the editor's live document mirrored into `DocumentSync.draft`. `DocumentSync.baseline` stores the matched acknowledged server body/revision; incoming cache data never changes that baseline directly. See [`DOCUMENT_FLOW.md`](editor/DOCUMENT_FLOW.md). Embed identities are stable (`embed:<objectId>`); object payloads stay outside marker text.

**One marking.** Super Editor body actions (right-click, format, cut/copy, Make link, AI `selected_text`) use the same rule as embed fields: if anything is marked, use that span; if not, use the **line at the caret**. Paste is the exception — unmarked paste inserts at the caret. [`caretLineSelection`](editor/super_editor_mark.dart) expands a collapsed caret before those other actions. Object blocks stay whole-object (chrome menu), not a text line. Catalog **⌘B / ⌘I / ⌘U** toggle once — Super Editor’s own Cmd+B / Cmd+I are stripped so they cannot double-toggle.

**Web links.** Right-click **Make link** (no shortcut; ⌘K is bring-file) finds `http(s)://` or `www.` in the mark-or-caret-line and paints it like a description link. Paragraph / heading / list lines round-trip **bold / italic / underline / strikethrough** and links via Super Editor markdown in [`marker_super_editor_bridge.dart`](model/marker_super_editor_bridge.dart) (`**` / `*` / `¬` / `~` / `[text](url)`). Font size and colour still drop on save. Click / tap opens the URL (⌘-click still works). Object-field links store `link` on existing payload spans and open the same way.

### The name in the header

The header of a pane ([`editor/document_pane.dart`](editor/document_pane.dart)) is a plain text field, so a rename ends the way the user ends it: **leaving the field saves** (focus loss, and the pane going away), not only Enter. Two rules keep it honest:

- Compare the typed text against the name **as shown**, not as stored. Built-in files are displayed translated (`Daily` reads `יומי`), so comparing against the stored name would rename a file to its own translation the first time focus passed through.
- A rename arriving from elsewhere (agent, reload) refreshes the field only while it is not focused — never on top of what is being typed.

A pane with `isBrought` is a file **visiting Home** from another topic (UX bring-file). It is the **same file** as on its source topic — one `files` row, one live record in `AppState.filesById`, shown in both places. Membership is `workspaces.home_visit_file_ids`. The mixed Home canvas order (visits among Home’s own files) is `workspaces.home_canvas_file_ids`, shared with the phone. `topics.file_layout` is desktop-only — phone shows every file in that order, with no slots. A visit occupies a layout slot like any other file and can be rearranged with them. Edits save to that file; the ⋯ menu can dismiss that visit without archiving or deleting it. `showFileMenu: false` hides that menu for throwaway hosts (the fill-file snippet dialog).

The user never sees marker/editor text. Every read-only surface uses the same preview: `GET /files/:id/agent-text` (or already-expanded agent text) → `parseAgentTextBlocks` → [`FilePreview`](editor/file_preview.dart) → [`ReadOnlyDocumentView`](editor/read_only_document_view.dart). That is the AI diff, archive spotlight, arrange overlay cards, and bring-file cards. None of them mount `SuperDocumentEditor`, and none of them paint `document_json`. The archive list itself never downloads `document_json`; cards use id, name, and `archived_at`.

On phone the framed pane fills the screen with a slim peek so the card outline stays visible (swipe). Top and bottom tool bars float on a grey ombre (topic-tinted off Home). Top chrome is split into small icon pills (menu / bring / add) plus topic · file on one line on the solid ombre. Screen structure is locked in UX [`AREA.md` § Phone screen structure](../../app/AREA.md#phone-screen-structure).

### One scroll owner

Each file pane scrolls its document in a local `CustomScrollView` with `SuperEditor` as a **sliver** (`shrinkWrap: true`). A `SliverFillRemaining` fills leftover pane height so a tap below the last line still places the caret at the end of the file. On phone, this scroll view uses `ScrollViewKeyboardDismissBehavior.onDrag`, and the stylesheet adds presentation-only insets: top so the first line clears the ombre, bottom enough to clear the tool pills (home-indicator + bar + ombre + spacing). The topic canvas also scrolls; SE always emits a sliver when any ancestor `Scrollable` exists, so it must never sit under `Column` / `Expanded` / box parents.

### Visual rules (Super Editor stylesheet)

| Rule | Value |
|------|--------|
| Content width | Full pane (`maxWidth: infinity`) — never the SE default 640px column |
| Horizontal inset | 0 inside the editor (note card already pads) |
| Gap between blocks | `AppSpacing.blockGap` (3) — Enter = new paragraph with that top gap |
| Selection | Opaque teal wash on note surface + span `backgroundColor` via [`selection_background_phase.dart`](editor/selection_background_phase.dart) (SE's beneath-layer highlight alone misses RTL/Hebrew) |
| Text align | `TextAlign.start` (follows paragraph direction — see [`rich_text/rtl/RTL.md`](rich_text/rtl/RTL.md)) |
| Right-click | `DocumentContextMenu` (bold/italic/underline/strikethrough/cut/copy/paste; list style switch on list items) |

## Node types

| Marker / object | Super Editor | Widget |
|-----------------|--------------|--------|
| Paragraph / heading | `ParagraphNode` (+ heading metadata) | SE text components |
| Bullet / ordered list fence | N× `ListItemNode` | SE list components |
| Object pointer | `ObjectEmbedNode` ([`BlockNode`](model/object_embed_node.dart)) | [`editor/embeds/`](editor/embeds/) via [`object_embed_component.dart`](editor/object_embed_component.dart) |
| Table object (`[TABLE id]`) | `ObjectEmbedNode` type `table` | `RichTableEditor` via [`../embedded_items/widgets/table_embed.dart`](../embedded_items/widgets/table_embed.dart) |

Legacy `[TABLE]…[/TABLE]` fences are migrated to table objects on open.

### Embeds vs document caret (SE rules)

**Line-chain model** — see [`FLUENT_TEXT.md`](editor/FLUENT_TEXT.md) § Embed line navigation:

- Every editable unit inside an embed is a line (info text, tasks, table/graph cells).
- ↑/↓ never leaves a collapsed caret on the embed block; images are skipped.
- [`DocumentCaretSession`](editor/document_caret_session.dart) owns document↔embed; gateways expose `lineCount` / `focusLine`.
- Shift-select can include the **whole** embed with surrounding text (atomic for document mark).

## Keeping the text fluent

Embeds-in-flow principles (blank lines as text, edge landing, object remount): **[`editor/FLUENT_TEXT.md`](editor/FLUENT_TEXT.md)**.

| Context | Key | Behavior |
|---------|-----|----------|
| Paragraph | Enter | New line **in the same paragraph** — never splits the block |
| Paragraph | Backspace at start of empty block | Remove the stub / merge into the previous paragraph (works next to embeds too) |
| List | Enter on a filled item | New list item, cursor moves to it |
| List | Enter on an empty item | Drop that item, keep the list, continue as a paragraph below |
| List | Backspace on an empty item | Remove the item, or exit the list if it was the last |
| List | Right-click | Switch the list between points and numbers |
| Table / chart | (keys) | See **[Tables & charts](#tables--charts)** below |

The empty-line-exits rule is what makes lists and tables feel like part of the text: the user presses Enter twice and simply keeps writing, exactly as they would in a word processor.

Adjacent paragraphs are coalesced on load so a document that was split into many blocks reads as one body.

A newly inserted list or table gets the caret in its first bullet or its top-left cell, so inserting one is the same gesture as starting a new paragraph — insert and type.

The insert bar offers **one** list button, not two. Points vs numbers is a property of a list that already exists, switched from its right-click menu, so the user chooses "a list" and then how it looks. Insert list / ⌘L / **Make list** on marked text (or the caret line) turns each newline-separated part into a point. Paste of lines that already have `-` / `1.` prefixes inserts list items, not plain paragraphs.

It offers no paragraph button either: the file is free text, so a plain line is always one keystroke away. The bar is only for what typing cannot make — emoji, a list, and the objects.

**Emoji** sits on that same insert bar ([`rich_text/text_emoji_picker.dart`](rich_text/text_emoji_picker.dart)). Choosing one inserts at the caret — body or an open object field — and leaves the palette open so several can go in a row. On a **view**, the smiley is on the bottom bar (no other insert tools); it inserts into the focused task title the same way. Search must not steal that caret (the field is frozen). Clicking another object field, moving the caret inside an object, or clicking the body retargets inserts to the new caret. Desktop: a movable glass overlay (no scrim) — drag it aside and keep typing; close with Done, Escape, the smiley again, or ⌘E. Phone: a keyboard-height panel above the tool pills (not a floating dialog); Done or the smiley puts the writing keyboard back. Search and categories are the same picker as topic icons; the grid stays LTR in Hebrew. Taps on the palette and the insert bar do not dismiss editor focus (`KeepEditorFocus`; insert buttons do not take focus). Do not use a blocking dialog here — that would stop typing.

Insertion goes where the caret is, blank lines included: press Enter a few times and the object lands in the gap, not back up under the last paragraph. That holds because the save keeps those empty lines ([`editor/FLUENT_TEXT.md`](editor/FLUENT_TEXT.md) § A blank line is text).

### A row, a bullet, and an embed are each one line of text

This is the rule the rest of the cursor behavior follows from. **A bullet, a table row, and an embed (or each of its editable parts) count as one line of the document**, no different from a line of a paragraph. Anywhere a decision has to be made about the caret or a marking, resolve it by asking what would happen if the part were a plain line — details in [`editor/FLUENT_TEXT.md`](editor/FLUENT_TEXT.md):

| Situation | Because a part is a line |
|-----------|--------------------------|
| Arrow up out of a bullet / into an object | Lands on the **last** line of whatever is above, not its first |
| Arrow down out of a bullet / out of an object | Lands on the **first** line of whatever is below |
| Delete an object | Caret at the **end** of the text that was above it |
| Vertical movement | Keeps the caret's horizontal position, measured in pixels off the caret rect, so it holds through wrapping and mixed scripts |
| Marking a whole bullet, row, or object and deleting | That part goes, the way deleting a marked line removes the line |
| Marking every bullet (file-body list) | The list goes with them |
| Marking whole tasks / table rows inside an object and deleting | Those tasks / rows are removed (not left empty). If every part is marked, **one empty part stays** — delete the object from chrome or empty Backspace on the last unit |

Anything that would make a part behave unlike a line — a caret that stalls at a boundary, a delete that leaves an empty bullet or blank gap behind — is a bug in this area, not a detail of the widget.

### Deleting a part, not just its text

A marking that covers a part **end to end** removes the part; a marking that covers only some of its text just deletes the text. File-body lists and whole objects go through [`editor/document_structure_prune.dart`](editor/document_structure_prune.dart) and disappear like lines. **Inside** a task list or table, the object's [`DocumentTextFlow.onPruneStructures`](editor/document_text_flow.dart) drops fully marked tasks / rows (chart: columns) — that callback must be wired or a cross-task mark only clears the titles. Inner prune may remove parts, but **not the whole object**: if every task / row / chart column is marked, one empty part stays. Chrome or empty Backspace on the last unit still deletes the object.

| Marked / cleared | Result |
|------------------|--------|
| A whole bullet (mark or select-all + delete) | The bullet is removed |
| Every bullet / last bullet deleted | The list block is removed |
| Every cell of a row | The row is removed. Caret: first cell that was part of the deletion if that row remains; else the last cell of the last remaining row **before** the deleted block |
| Every cell of a table (inner mark-delete) | Rows go; if every row is marked, one empty row stays |
| Whole atomic embed, or info text cleared | The object is removed (and its backing row) |
| All tasks in a task list (inner mark-delete) | Tasks go; if every task is marked, one empty task stays |
| A whole paragraph, as part of a larger marking | The paragraph is removed |
| A whole paragraph, marked on its own | Text cleared, the paragraph stays |
| Part of a bullet, row, or cell | Text only, nothing is removed |

Empty **Enter** still exits below a list/table/object without destroying it (continue writing). Empty **Backspace** on the last unit removes the structure — empty list, empty table / row, or empty **object** (info / last task / last graph column) — then coalesces surrounding paragraphs (and resets text controllers so merged text is not lost). A file always keeps at least one paragraph.

### RTL / Hebrew

Fluent RTL (visual arrows, paragraph base direction, empty-padding taps, mixed Hebrew+English/numbers) lives in one place: **[`rich_text/rtl/RTL.md`](rich_text/rtl/RTL.md)** — embeds via `FormattedTextField`, file body via ambient-aware SE builders, visual ←/→, and BiDi tap/mark hit-testing. Do not add competing caret math outside that folder. Object-field double-click is the word only; another click is the sentence. Fields use `BoxWidthStyle.tight` (Flutter’s desktop default is `max`, which fills the line to the left in Hebrew) and `AppTypography.fieldStrut` so color-emoji fallbacks do not shift lines without emoji. A trailing `\n` from that tap is not part of the mark; Shift+arrows keep it so the mark can grow onto the next line. Emoji is a whole grapheme — Shift+arrows, Super Editor marks, and span paint snap to grapheme edges so a mark cannot split a surrogate pair (`string is not well-formed UTF-16`).

### Object inner text

Object fields are Flutter `TextField`s ([`FormattedTextField`](rich_text/formatted_text_field.dart)). Super Editor is a package — writing-inside-objects rules live in [`CARET_AND_WRITING_FOCUS.md`](../../../../CARET_AND_WRITING_FOCUS.md) § Writing in objects. Short form: native caret; click placement via [`embedCaretForTap`](rich_text/rtl/embed_caret_hit.dart); drag / Shift+click via [`bidiAwareOffsetForEditable`](rich_text/rtl/empty_space_caret.dart) so a number in Hebrew does not steal the mark; do not rewrite selection on inbound refresh or while typing; `maxLines: null`; do not remount or reseed a focused field; expand-to-line only for an unmarked **action**, never while marking.

**One owner.** Click or right-click a paragraph → body owns writing and the object mark is forgotten. Click or right-click an inner field → that field owns writing and the Super Editor caret is cleared. Super Editor `hasFocus` is true for descendant fields; only **primary** focus means the body owns writing. Never paint both washes. A second right-click while a menu is open retargets the mark and menu to the new line. Putting the caret in another file or object must drop the previous right-click line mark (the menu freeze belongs to the field that opened it, not whoever owns writing now).

Each **multi-field** object (task list, table) owns one [`DocumentTextFlow`](editor/document_text_flow.dart) so Shift+arrows and Shift+click mark across **tasks or cells inside that object**. Info is one field and has no flow. Marks do not cross objects or into the Super Editor body. Choose view / ⌘J applies to every marked task in the list (view then section; each task keeps its topic and list).

## One cursor across the whole file

The file body is Super Editor. [`editor/document_text_flow.dart`](editor/document_text_flow.dart) is **not** wrapped around the file. It is mounted around **one object** (a task list or a table) so that object's inner fields can share a caret and a mark. Paragraphs in the file body are Super Editor nodes, not flow segments.

Each task, and each table cell, is a separate `TextField`. The object's flow puts those **segments** in visual order and owns the caret and selection *across them, inside that object only*.

| Concept | Meaning |
|---------|---------|
| Segment | One editable run: a paragraph, one bullet, or one cell |
| `DocumentTextPosition` | Caret as `(segmentId, offset)` rather than an offset in one field |
| `DocumentTextSelection` | Anchor and focus, each free to sit in a different segment |

Segment ids come from buffer parts (view = `blocks[]`), never from widget build order:

| Part | Id |
|------|-----|
| Paragraph / heading | `blockId` |
| List item | `blockId#i<index>` |
| Table cell | `blockId#c<row>:<col>` |
| Task title (in a task-list object) | `task:<id>` — follows the task, not its slot |
| Embed (whole object) | `blockId#embed` |

Embed-internal fields register with that object's `DocumentTextFlow`. The file body itself is owned by Super Editor. There is no flow that joins two objects, or an object and the body.

### What it gives the user

| Action | Behavior |
|--------|----------|
| Left/Right at a part's edge | Caret crosses into the neighbouring part |
| Up/Down on the first/last line | Caret moves into the part above/below |
| Up/Down inside a table | Moves **by column**; arrows stay inside the table |
| Shift+↑/↓ / Shift+←/→ in a table | Grows a **rectangle** of whole cells (not reading-order) |
| Shift+arrows in a task list | Selection grows across tasks in that list |
| Shift+click, drag | Marks across tasks or cells in the same object |
| Click in empty space below / between parts | Structure: caret at the **logical end** of the last part above. Empty files fill the viewport so that area is tappable. In-field: glyph taps stay with Flutter; padding beside the line slot → logical end ([RTL solution](rich_text/rtl/RTL.md)). |
| Cmd+A | Inside an object: every field in that object. File body: Super Editor select-all |
| Copy / cut | Joins the marked parts with newlines |
| Backspace / typing | Replaces the whole marked range |

Grid movement is column/row-aware because reading order is row-wise: the cell after `r0c0` is `r0c1`, but the cell *below* it is `r1c0`. `setVerticalLinks` / `setHorizontalLinks` carry that override. A Shift+arrow mark in a table is the **rectangle** of whole cells between the two corners.

A selection inside a single part is left to that text field's own painting. Only a selection that spans parts is drawn by the editor, over every part it touches, while the focused field keeps the caret.

### And one cursor across open files

A topic shows several files at once, so several Super Editors are mounted at once, and each one is a text input of its own. Two rules keep that from reading as two cursors:

| Rule | Why |
|------|-----|
| Every editor gets `inputRole: 'file-<id>'` | The IME connection is global and shared. Without a role the second file registers as the same input, the two panes fight over the connection, and in debug super_editor throws *duplicate input IDs*. |
| Only the file that is claimed **and** has **primary** focus draws a caret (`documentOverlayBuilders`) | `hasFocus` is also true when a descendant object field is focused, which painted a second caret. Switching files releases the previous pane’s mark. **Tap-outside** unfocuses **and clears the mark**. Text shortcuts Super Editor does not handle itself (underline, size) go through `applyTextAction` on that claimed controller. |

Hiding it means swapping Super Editor's cursor layers (desktop caret + the iOS / Android handle layers) for an empty layer of the same count. Two things that look simpler do not work: **removing** a layer leaves it painting, because `ContentLayers` matches overlays by index and never deactivates one past the end of a shorter list; **styling** the caret away fails too, because the blink controller writes its own alpha over the colour, so a transparent caret comes back opaque black.

Claim still follows the click (inserts and AI keep a target file). The caret itself follows primary focus, so tap-outside, a dialog, or another field hides it. After arrange, task/table reorder, or Move Mode, `restoreActiveWritingFocus` puts the keyboard back on the next frame.

## There is only one marking

**Rule:** every action — right-click menu, clipboard, formatting, and later AI — acts on **the mark**, and the mark is resolved by exactly one rule:

1. **If anything is marked, that is the target** — even when the marking runs across several paragraphs, bullets, or cells.
2. **If nothing is marked, the target is the line at the caret.**

**Paste** is the exception: with no marking it inserts at the caret (same as Super Editor body paste). A real marking still replaces. Copy, cut, format, and AI keep the caret-line fallback.

There is no second kind of marking. A single field's `TextEditingController.selection` is an implementation detail of how that field paints; it must never be what an action reads to decide what to affect. Two selections would drift apart, and an action would hit text the user did not mark.

[`editor/document_mark.dart`](editor/document_mark.dart) owns this.

| Type | Role |
|------|------|
| `DocumentMark` | The resolved target: an ordered list of parts with a range in each |
| `MarkedSpan` | One part's share — its controller, range, and model-update callback |
| `DocumentMark.resolve` | Applies the rule above against a `DocumentTextFlow` |
| `DocumentMark.resolveForController` | Same rule for a lone field with no flow (e.g. a task title) |

Everything an action needs is on the mark, so no action re-derives ranges:

| Method | Used by |
|--------|---------|
| `text` | Copy, cut, and the text handed to AI |
| `delete()` | Cut, backspace, typing over a marking |
| `replaceWith()` | Paste **over a marking** |
| `applyFormat()` | Bold, italic, underline, strikethrough, size, color |

### Freezing

Opening the right-click menu can move focus and collapse a selection, so the mark is captured on secondary pointer-down (`capturePendingMark`) and **frozen** for the life of the menu (`openMenuSession`). While a menu is open, `resolveMark()` returns the frozen mark, so the target cannot shift under the user between opening the menu and choosing an item. A **new** right-click (another line, body or field) is not nested: `beginNewPointerAim` drops that freeze so the new pointer can mark its line and open its menu — even while the previous overlay is still completing. The agent prompt and saved AI actions capture the same way **before** the dialog or run steals focus (`DocumentEditorRegistry.captureMarkedTextForAgent`), so `hints.selected_text` is the mark the user had, not an empty selection.

The frozen mark is also what gets highlighted, on **every part it covers**, so the user can see the exact extent an action will apply to before choosing it. While that overlay is up, the field's native selection paint is hidden — there is never a second wash (user selection + line-at-caret) at the same time.

Right-clicking *outside* an existing marking places the caret at the pointer first, then expands to that line — **file body and object fields** use this same rule — so the action targets the line pointed at rather than a marking elsewhere. Right-clicking inside a marking keeps that marking. Claiming another file, another object field, or the Super Editor body collapses the previous object mark so it cannot leak into agent hints.

### Deliberate limits

- Deleting across parts removes the parts it emptied **in full** and clears the rest. The first and last part are not merged into one.
- Enter over a multi-part selection deletes it and stops; the split happens on a second press, at a caret that is unambiguously in one part.

## Rich text

Inline bold, italic, underline, strikethrough, size, and color are **spans** — ranges over a node's `text`. Span invariants live in [`rich_text/RICH_TEXT.md`](rich_text/RICH_TEXT.md).

`SpanTextEditingController` keeps text and spans in sync; formatting actions operate on the current selection through `block_text_actions.dart`.

## How objects fit in (presentation)

An embedded object is a top-level block with an `object_id`. **This area** owns where it sits, how it joins the caret/mark, menus, frames, and Move Mode. **[Objects](../embedded_items/AREA.md)** owns the backing data and special qualities (task **views**, info **links**, payloads).

Embed widgets live here and call into objects through a **thin overlay** (models/services + controls for object fields, e.g. the task mark). Task status (`active` / `done` / `inactive` / `pending`) is **`tasks.status` in objects**, not a files-only UI detail. Embeds must not grow into the home of views logic or the link graph.

| Embed | Widget | Flow role |
|-------|--------|-----------|
| Task list | [`editor/embeds/inline_task_list.dart`](editor/embeds/inline_task_list.dart) | Thin host: document segments + Move Mode; rows via objects [`TaskListSurface`](../tasks/tasks/task_list_surface.dart) |
| Info | [`../embedded_items/widgets/object_embed_widgets.dart`](../embedded_items/widgets/object_embed_widgets.dart) | One text field (first line = title); body lines `☐` / `☑` are inner tasks (round checklist mark, not the square task mark; Enter continues the list; **Add checklist** / ⌘T inserts one or converts a multi-line mark); **Add list** inserts ordinary `•` bullets or converts marked body lines; Enter continues/splits bullets and exits empty ones; tag chips; **field** right-click → formatting + **Connect info…** / **Remove connection** / **Add checklist**; **chrome** (block caret) → **Design…** / Add tag / Add connection (related) |
| Image | same | Atomic unit; caption field; chrome **Design…** + size |
| Table (+ chart) | [`../embedded_items/widgets/table_embed.dart`](../embedded_items/widgets/table_embed.dart) | `RichTableEditor` + optional chart; behaviour in **[Tables & charts](#tables--charts)** |
| Host | [`embed_block_host.dart`](editor/embed_block_host.dart) | Move Mode; optional atomic `#embed` segment |
| Drag chrome | [`drag_mode_frame.dart`](editor/drag_mode_frame.dart) | Shared gentle glass frame for Move / Reorder modes |

### Placement rules

| Rule | Meaning |
|------|---------|
| Between blocks only | Never inside a list item or table cell |
| Create at the caret | Inserts go to the **last-claimed** file. Mid-paragraph / mid-heading **splits** at the caret (`before \| new \| after`); caret at the start inserts before that block; at the end, after it. List / table / embed carets insert after the containing block. |
| Marker buffer is source of truth | Position is top-level parts in buffer text (view = `blocks[]`); the object row holds data, not placement |
| Right-click on embed text | Same text menu as paragraphs (`DocumentMark`) plus **Connect info…** on object fields (info / task / table) and **Make link**. The picker searches by name, starts with **Without** (clear that span), and hides infos with no title (including empty ones the graph used to send as `Info`). A connected span also gets **Remove connection**. One span, one info — choosing another info replaces the previous on the marked range only (caret with no mark = that line). Connected spans paint in `AppColors.descriptionLink` (dark teal italic glyphs, no underline; strikethrough from a done task still combines). URL `link` spans keep the same teal plus a 1px underline. The hover bubble stays open while the pointer is on the connected text or the bubble (the bubble scrolls); it closes when the pointer is on neither. Typing before a connected span moves the paint with those glyphs (view titles remap the same way). Description-link colour is paint-only; URL `link` is stored on the field span. Double-click / double-tap a description span opens the target info in its file; a single click only places the caret. Click / tap still opens a web URL. Text colour opens the shared spectrum picker ([`../../infrastructure/ui/color_dialog.dart`](../../infrastructure/ui/color_dialog.dart)), not a fixed palette. Tables/charts: see **[Tables & charts](#tables--charts)**. Task lists add **Add to view…** and **Reorder tasks**. Info **chrome** (not a field) is **Design…** / Add tag / Add connection / **Move object**. Image and table/graph chrome also have **Design…** (look samples; graphs add chart type and colour-set samples). Super Editor body paragraphs do not offer Connect info. |
| Move Mode | Object chrome menu **Move object**, or **⌘⇧O** when the caret / last-interacted embed is an object → glass frame on the object + floating glass bubble ([`embed_move_bubble.dart`](editor/embed_move_bubble.dart), no scrim; drag to reposition). Double-click selects a word in inner fields, like body text. Arrows (↑/← previous, ↓/→ next; hold to repeat) and the bubble arrows nudge the object and **stay in Move Mode**; Done, Enter, Esc, or tap outside the bubble ends it and restores writing focus on that object. After move/delete, adjacent paragraphs **coalesce** (blank/`\n`-only stubs dropped, including next to embeds). |
| Empty object + Backspace | Same fluent rule as an empty list bullet / table row: last empty unit + Backspace **removes the object** (cascade-delete). |
| Object block + Shift+Enter | Opens the object (first inner field). **Escape** inside leaves to the line after the object. **Enter** inside info inserts a newline; in tasks / cells it advances. **Shift+Enter** / **⌘Enter** inside insert a newline. On phone, those keys are not on the keyboard — the first bottom-bar pill is arrows plus enter/leave. **Enter** on the block inserts a paragraph below. Arrows do not auto-enter/leave objects. Phone long-press / secondary tap opens the object chrome menu (Move Mode lives there). |
| Task Reorder Mode | Owned by `TaskListSurface` (objects): right-click → Reorder tasks → glass per task; **tap outside the list** ends it |

### Segment id

| Part | Id |
|------|-----|
| Atomic embed (image, or host when `registerAsUnit`) | `blockId#embed` via `embedSegmentId` |
| Task / info / graph parts | Per-part ids from `document_text_flow.dart` helpers |

Deleting an embed (empty Backspace, or selecting the block / cutting it out of the file) removes the pointer **and** cascade-deletes the object row. File `PATCH` also purges any `objects` rows for that file whose pointers are gone from `document_json`, so the objects map cannot keep showing orphans.

### Object enter / exit

Objects are atomic SE blocks. ↑/↓ move onto the block; **Shift+Enter** (or click) opens it; **Escape** (any inner field) places the caret after the object; **Enter** (and typing) on the block insert a line **above** the object when the caret is on its leading edge, **below** when it is on the trailing edge. **Shift+Enter** / **⌘Enter** inside insert a newline. On phone the first bottom-bar pill is **arrows + enter/leave** (no Escape / Shift+Enter key). Arrows inside an object stay inside; on the block they move to the next/previous block. Inside an object, phone Return and empty delete are the same structure keys as desktop Enter / empty Backspace (`FormattedTextField` maps the IME — iOS will not send those as `KeyEvent`s). Insert, delete, and add-part must keep the writing session (no Super Editor remount on payload refresh). Insert bar and **Insert object** shortcuts create an object then put the caret in its first field without a shell-wide notify (so Hebrew/Latin IME keeps working).

**Phone mark toolbar.** File body and object fields share one iOS bar: **Cut / Copy / Paste**, optional **Info**, **More** ([`phoneMarkToolbarButtons`](editor/phone_mark_toolbar.dart) — the same `CupertinoTextSelectionToolbarButton`s). The bar is shown whenever a mark exists (not only after some gestures). Super Editor’s bar is a [Follower] child — do not self-position it with `AdaptiveTextSelectionToolbar` or it lands off-screen; paint the Cupertino pill only. Object fields keep `AdaptiveTextSelectionToolbar` for anchors. **More** opens that text’s right-click menu as a modal without dropping writing focus. **Info** (object fields only, when the mark overlaps a connected info) opens the description bubble as a modal (outside tap or ×) — phone double-tap marks the word and does **not** open the target info. Marking: tap places a caret; long-press or double-tap starts a word mark (object fields included, even if the finger wiggles); **handles** enlarge it. Double-tap on an empty spot / collapsed caret still opens the same bar (Paste and the rest) without inventing a mark. Body drag does not mark — vertical drag scrolls the file, horizontal drag swipes the topic `PageView`. iOS handles keep Super Editor upstream/downstream identity and snap to the tight wash so Hebrew stems sit on the glyphs ([`rich_text/rtl/ios_visual_handles.dart`](rich_text/rtl/ios_visual_handles.dart)). Object-field word marks use the same BiDi geometry as the caret ([`phoneObjectWordMarkFromBoxes`](rich_text/rtl/empty_space_caret.dart)) — not Flutter’s `getWordBoundary`, which jumps to the English/number run.

**Phone caret in/out of objects.** The enter/leave pill is one way in or out. A tap on body text must also leave the object and place the Super Editor caret there ([`bidiCaretTapHandler`](rich_text/rtl/super_editor_bidi_caret.dart) `onBodyTextTap`). Do not let the embed session swallow that caret.

### In-file behaviour by type (presentation only)

| Type | In the document |
|------|-----------------|
| Task list | Active then Done; Enter adds in the same zone; **Escape** leaves the object; **Shift+Enter** / **⌘Enter** / Ctrl+Enter inserts a newline in the title; **insert lands on the list header** (then tasks); right-click → **Choose view…** / **Reorder tasks** (also on block caret); empty title stays blank |
| Info | One field; first line = title (diagrams/API `title`, not announced in the UI); **Escape** leaves to SE; **Enter** inserts a newline (on an inner-task line it continues the checklist); **Shift+Enter** / **⌘Enter** / Ctrl+Enter adds lines; field right-click → text + Connect info / Remove connection + Add checklist / Add list; chrome → **Design…** / Add tag / Add connection (⌘L in the field inserts inner bullets; ⌘T inserts an inner checklist) |
| Table / chart | See **[Tables & charts](#tables--charts)** |
| Image | Display + caption; chrome **Design…** (card / glass / lines / fill / plain, plus greyscale); **Merge with next** when the following Super Editor node is also an image (folds it into `payload.images` and cascade-deletes the second object — Super Editor cannot put two image blocks on one line). Right-click **Make smaller / larger** (steps of 10% of the pane) or **Tiny / Quarter / Half / Full size** (size is the row as a whole). Width is `payload.width` 0–1 of the file pane; aspect ratio stays (`BoxFit.contain`) |

### Tables & charts

One object type `table` (`payload.rows` + optional `payload.chart`). UI: [`table_embed.dart`](../embedded_items/widgets/table_embed.dart) + [`RichTableEditor`](rich_text/rich_table_editor.dart); reorder chrome in [`table_reorder_surface.dart`](rich_text/table_reorder_surface.dart). `[GRAPH id]` is sugar for chart-on. Insert starts with empty cells — no placeholder labels.

| | Plain table | Chart table |
|--|-------------|-------------|
| Shape | N×M grid | Fixed 2 rows (labels / values); max **8** columns |
| Enter | Cell below; add row on last filled row. **Shift+Enter** / **⌘Enter** / Ctrl+Enter inserts a newline in the cell | Next column; add column on last. **Shift+Enter** / **⌘Enter** / Ctrl+Enter inserts a newline in the cell |
| Empty Enter | Drop that row; keep table; continue below | (column exit path) |
| Empty Backspace | Empty cell → previous cell (reading order, land at end). First cell of an **empty row** removes that row; last empty row removes the table | Empty cell → previous cell; empty column still removes the column; last removes object |
| Mark whole row / column + delete | Every cell of a row marked end to end → row is removed. Every row marked → keep one empty row (object stays). Empty Backspace on the last empty row / chrome still removes the table | Every cell of a column → column is removed. Every column marked → keep one empty column. Last empty column + empty Backspace / chrome still removes the object |
| Phone | Same Enter / empty Backspace, via the IME map in `FormattedTextField` (no hardware keys). Moving between cells/tasks keeps the keyboard up (no unfocus gap). Arrow pad order: left, down, up, right — pad icons never mirror. The typing session never remounts a cell on IME language switch or clearing one cell | Same |
| Arrows | One owner: [`table_grid_nav.dart`](rich_text/table_grid_nav.dart). Physical ←/→ (pad and hardware) move to the cell that is visually left/right. Hebrew **UI** paints col 0 on the right, so physical left is a higher column. In-cell caret is first-strong (`rtl/`), not grid RTL. Landing is the **visual** edge entered from: visual-right of an RTL cell is logical start. From below → end; from above → start. Phone edges stay inside the table | Same grid rules |
| Tab | Next cell | Same |
| Shift+Enter | Newline in the cell | Same |
| Add row / column | **Immediately after the right-clicked cell** (storage index + 1; in RTL that is visually left of the cell). Anchor is the click, not a drifting “end” | Add **column** only (same anchor rule) |
| Reorder | Separate **Reorder rows…** / **Reorder columns…**; grab the glass row/column (no handles). The drag ghost stays table-width (not the pane). ⌘O while a cell or the table block has the caret toggles row reorder (chart: column reorder) | **Reorder columns…** only; series colors move with the column. ⌘O toggles column reorder |
| Exit reorder | Tap outside / Escape / Done | Same |
| Right-click | Text + Connect info + add/reorder + **Design…**; block caret is add/reorder + **Design…** | Chart chrome **or** cell → **Design…** (look samples, chart type, colour-set samples); columns reorder; cells still get Connect info. Taps persist payload and `setState` only while the embed is mounted — a save can remount the table under the still-open dialog |

Type logic beyond presentation (views, links, cascades) → [objects](../embedded_items/AREA.md).

## Editor text vs agent text

| Layer | What it is | Who uses it |
|-------|------------|-------------|
| **Editor text (SoT)** | v4 marker body + header; pointer-only embeds | DB, Super Editor bridge, move/cut/paste |
| **Agent text** | Same structure with objects expanded to fences | Production agent tools, diffs |

The app edits and persists **editor text**. Agent text is produced on demand. The user sees it only as a visual document through [`FilePreview`](editor/file_preview.dart) — never as raw fences or `%%system_app_document` headers. Spec: [`editor/DOCUMENT_TEXT.md`](editor/DOCUMENT_TEXT.md).

Agent text is parsed twice: [`document_agent_text.py`](../../../../system_app_back_end/features/documents/services/document_agent_text.py) writes, [`model/agent_text_blocks.dart`](model/agent_text_blocks.dart) only displays. The Python side leads — when the fence format changes, change it there first and follow here, or the review dialog shows markers again.

The display side is deliberately forgiving where the write side is strict: item lines with no fence around them are drawn as a list, and a leftover marker is drawn as a quiet rule. Marker language must never reach the reader, even when the text is malformed.

## Saving

The single coordinator is [`DocumentSync`](editor/document_sync.dart), kept per file in AppState across widget lifetimes. It owns the exact baseline body/revision, draft, edit generation, and one in-flight operation. The editor owns rendering/focus only. Full protocol, object boundaries, and verification: [`DOCUMENT_FLOW.md`](editor/DOCUMENT_FLOW.md).

450ms typing debounce and the 5s open-app tick request the same fetch → reconcile → revision-guarded write operation. Dirty edits made during reads, review, PATCH, or keyboard-idle waits are retained and reconciled; a 409 always fetches and merges again. Only a changed displayed snapshot remounts this editor, behind the keyboard-idle gate. No canvas-wide reload.

Navigation and AI flush all mounted text editors and await object writes. `EditorSaveRegistry` provides the object boundary; AppState serializes requests per object/task. Object JSON retains its own conflict policy, separate from file-body three-way merge. Save errors retain local state and abort awaited preparation.

Last-topic snapshots remain a first-paint cache, not a replacement for the sync baseline. In-session undo remains Super Editor history; remote replacement resets that editor history.

## Keyboard / focus safety (recurring bug class)

Symptom: `KeyDownEvent … physical key is already pressed` or `KeyUpEvent … physical key is not pressed` (often loops on one letter). Cause: remounting Super Editor, disposing embed `FocusNode`s / `TextField`s, or moving focus **while a key is still down**.

**Coding-agent checklist (canonical):** [`NOTES.md` § Editor keyboard safety](../../../../NOTES.md#editor-keyboard-safety).

**The gate:** [`runWhenKeyboardIdle`](editor/editor_key_handoff.dart). Every remount / unfocus / `requestFocus` / dispose / notify of a focused editor goes through it. Do not invent a second helper or check `physicalKeysPressed` ad hoc. `runAfterKeystroke` is an alias. `runNextFrame` is layout/IME only after keys are idle. Cycle-files chrome is the exception.

In this area specifically:

| Do | Don't |
|----|--------|
| Keep the open editor mounted; apply remote body/embed updates into it | Rebuild `MaterialApp` or the topic canvas on every `AppState` notify; wrap `DocumentEditor` in `ListenableBuilder(listenable: appState)` |
| `updateFile` / `updateObjectPayload` / task+info title saves with `notify: false` | `notifyListeners` from a keystroke / `onChanged` path |
| Debounce embed PATCHes; patch cache **before** `await` | PATCH + `notifyListeners` / full embed reload on every `onChanged` |
| Super Editor `setState` only when embed **id/type/order** changes; defer with `runWhenKeyboardIdle`. Phone IME has no keys-down — payload refresh must not remount | Treat every new embeds-list identity as a reason to remount; remount a `TextField` after the first letter |
| Drop engine-seeded keys while [`MainPaneLoader`](../../app/widgets/main_pane_loader.dart) is showing; `settleHardwareKeyboardForLaunch` before `appReady` | Call `HardwareKeyboard.clearState` (wipes shortcut handlers) |
| Shift+Enter, empty-structure Backspace, restore writing focus → `runWhenKeyboardIdle` | Sync `unfocus` / delete structure / `requestFocus` on the KeyDown frame |
| Install `FormattedTextField` `onKeyEvent` **once** (stored tear-off) | Re-wrap `FocusNode.onKeyEvent` on every rebuild — tear-offs are not `==`, so Arrow Up stack-overflows |
| Tap outside the focused editor (canvas / empty padding) unfocuses, closes the keyboard, and **clears the mark**. Bottom menus and the open object do not. | Leave Super Editor focused when the tap is not on another field; keep the mark painted after tap-outside |
| Remount `SuperEditor` (`ValueKey` epoch) when replacing `Editor` after silent reload | Swap `Editor` in place and keep a stale `DocumentImeInputClient` (Escape IME crash) |

Smoke after edits: type fast in paragraph + info + task + table/chart cell; Shift+Enter into object, type, Escape out, keep typing.

## Rules

- Never store agent-expanded text in `document_json`; SoT is marker/pointer editor text.
- Never show marker/editor text to the user. Read-only surfaces go through [`FilePreview`](editor/file_preview.dart).
- Never rebuild the whole editor on a keystroke; save silently and keep focus. Follow [Keyboard / focus safety](#keyboard--focus-safety-recurring-bug-class).
- An empty list item, table row, or trailing object unit (empty final task / graph column) plus Enter exits that structure **without destroying it**.
- An empty object (empty info, last empty task, last empty graph column) plus Backspace **removes the object** and coalesces surrounding text — no leftover blank paragraph.
- Embed node ids are stable (`embed:<objectId>`); do not remount embeds under regenerated `p0`/`p1` keys.
- Design-dialog callbacks persist payload and must not `setState` after the embed is disposed (palette / look / chart type).
- A bullet, a row, and an embed each count as one line of text; settle caret and marking questions by asking what a plain line would do ([`editor/FLUENT_TEXT.md`](editor/FLUENT_TEXT.md)).
- Structural operations may remove their own synthetic landing stubs; serialization must preserve authored blank paragraphs.
- RTL / Hebrew caret and direction policy: only via [`rich_text/rtl/`](rich_text/rtl/RTL.md).
- A list has one style. Points vs numbers is switched on the existing list, never offered as two kinds of list to insert.

## Not done yet

- Deleting across parts does not merge the first and last part into one.
- Cmd+arrow and Home/End in Hebrew — see known gap in [`rich_text/rtl/RTL.md`](rich_text/rtl/RTL.md).
- Undo/redo is still per document mutation, not one stack shared with cross-part edits.
- Convert selection → Info is an objects-area product flow (uses object APIs) with a small files entry point.

### Whitespace regression checkpoint (2026-09-08)

The bridge serializes and parses inline styles per physical line. Super Editor's general Markdown serializer emits hard-break syntax that its inline reader does not restore; using the pair on a whole multiline paragraph collapsed newlines. Paragraph edge spaces and authored leading empty paragraphs are retained. Two soft breaks emit an explicit SPACER so loading does not collapse a blank into only a block boundary. A lone empty initial paragraph remains the empty-document sentinel. Three-way merges process end insertions once and retain all-SPACER documents. Regression coverage: `test/files/sync_whitespace_regression_test.dart`.

### RTL rendered regressions (2026-09-08)

`test/files/rtl_rendered_geometry_test.dart` exercises the mounted object field
and Super Editor's real text layout with a Hebrew-capable font supplied through
`--dart-define=RTL_TEST_FONT=/path/to/font.ttf` (skipped without a font; none is
bundled). macOS Arial reproduced two failures: a tap 2px beside `שלום 123`
returned offset 5 instead of 8 in objects, and SE's physical-right line-end
helper returned 0 instead of 8. Shared horizontal glyph tolerance is now 0.5px;
vertical leading tolerance remains 4px. SE logical ends come from rendered
whole-grapheme boxes, with upstream affinity for soft-wrapped line endings.
Object tap sequences use an expiring timer and proximity, rather than wall-clock
comparisons. Tests include actual pointer taps and all three newline-separated
object lines. The reported native vertical/caret painting displacement remains
unconfirmed; do not add a pixel shift based on these tests.

Preferences offers **First letter** (default) or **App language**, persisted per
device as `writing_direction`. Both SE and object fields read `WritingDirection`.
Preference changes rebuild mounted fields after keyboard idle, without replacing
controllers or modifying text. Objects intentionally use one direction per field
for this release. The text menu offers RTL, LTR, and Use default direction. SE
applies this to touched paragraphs/list items (undoable); rich object fields apply
it to the whole field. SE saves `[DIR rtl]` / `[DIR ltr]` prefixes; objects keep
`direction` in their existing spans. See [storage grammar](editor/DOCUMENT_TEXT.md)
and [span rules](rich_text/RICH_TEXT.md). Plain image captions use the default
policy only. Regression coverage includes overrides, reload, undo, and previews
in `test/files/text_direction_override_test.dart`.

SE padding correction unwraps `ProxyTextComposable` (paragraphs and list items)
to the actual `TextComponentState`. Hit boxes and pointer coordinates both use
that leaf's coordinate space, including indented lists. Checking only the outer
component silently bypassed correction and placed the caret before trailing
numbers. The rendered regression now dispatches real SE taps and checks both
the logical offset and painted caret at number/English endings on multiple lines.

### Typing visibility and scrollbar clearance

Desktop SE local document edits and object `onChanged` / Return schedule a
post-layout check via `editor/typing_caret_reveal.dart`. Only a collapsed caret
below the viewport moves its scroll position, by the exact overflow. Selection,
focus, and inbound updates do not request this reveal; no centering or focus
handoff occurs. The existing object `showOnScreen` absorber stays. Desktop file
content reserves `AppSpacing.lg` on both sides for the automatic scrollbar's hit
area (including RTL); phone file spacing is unchanged. Info Return, including
phone IME Return, inserts a line and retains focus; Escape leaves. Cmd+Return
continues to insert a plain newline. Tests: `info_enter_and_typing_scroll_test.dart`.

### Click affinity and strikethrough edge spaces

SE glyph/gap clicks and selection use native handling, including affinity.
Only empty-padding single taps use the logical-end correction with upstream
affinity. The custom outer drag-selection rewrite has been removed.
The marker bridge accepts serializer-produced single/double tilde strike spans
with edge whitespace, retaining all characters and nested inline styles. Escaped
tildes and code remain literal. Regression tests: `rtl_rendered_geometry_test.dart`
and `marker_strikethrough_roundtrip_test.dart`.

**Deferred RTL parity:** SE and object fields still differ at number/English
endings in RTL lines. This is not optimal, but further alignment is explicitly
postponed by the user. Preserve object behavior and native SE glyph/selection
handling for now; see [RTL known difference](rich_text/rtl/RTL.md#known-difference--deferred-by-user-2026-09-08).

## Presentation profiles

Profiles reuse Workspace ownership; no user table or schema migration is needed. Existing data remains in the first workspace (displayed as Personal when named Default). New workspaces start with an empty Home/Daily journal. Requests carry X-Workspace-Id, launch snapshots use workspace-specific filenames, and Home visits already use workspace-specific keys. Unknown profiles fail rather than falling back to personal data. Switching flushes pending editor/object writes, saves the snapshot, then remounts a fresh AppState after keyboard idle.

Pending reviews open once on topic entry via TopicView and the topic-wide review API, including files outside the visible layout. DocumentPane mounting, cycling or editing no longer auto-opens a review. Explicit agent results and complimentary task walkthroughs retain their own guarded entry points.

### Object pointer selection (2026-09-13)

Object fields use rendered grapheme boxes (`rtl/editable_pointer_selection.dart`) for mouse range endpoints and phone word selection. Mouse corrections run after Flutter's gesture callback in the same event turn, before paint; no correction runs while typing. Linked fields have no parent double-tap recognizer: a completed desktop double-click may open the hit link, while ordinary drags keep native focus and selection. Link hover bubbles close on pointer-down.

On iOS, single taps snap to the nearest word boundary, double-taps select the word, and swipes remain scrolling. Native handles still resize ranges. `rtl/editable_selection_controls.dart` adjusts their anchors to logical boundary graphemes instead of the visual order of mixed RTL/number boxes. The native caret is retained. Tests: `test/files/object_selection_regression_test.dart` (real Hebrew font via `RTL_TEST_FONT`, macOS Arial fallback), plus phone toolbar and cross-field selection tests. Physical-device font/IME behavior still needs smoke checking.

## Remote replacement versus entry
End-of-file focus is an explicit navigation intent, never Super Editor's default focus-gain policy. Refreshing the existing topic does not seed a new pending focus. Remote body replacement keeps DocumentSync's guarded merge, maps the selection to the nearest unchanged paragraph (or clamps its old position), and uses a brief editor-only loading overlay. A passive remount does not request focus or reopen a dismissed keyboard. Payload-only changes still avoid remounts.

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
Task/list/image paths are not migrated yet. Table structural merges must wait
for stable row/cell identities; never infer identity from position alone.

Regressions: `test/files/object_save_queue_test.dart` (coalescing, typing during
PATCH, failure/retry), `test/files/table_autosave_echo_test.dart` (real table
keeps focus and newer text during its own delayed save), plus existing conflict
and table editing tests.

### Info checklist and bullet editing — 2026-10-03

Info bodies support ordinary `•` bullets alongside checklists and prose; typing `- ` starts bullets and `* ` starts checklists; both stay in the single text field. Bullet helpers live in objects `data/inner_lists.dart`. Field-menu conversion resolves the frozen document mark, leaving the title intact. The SE list/task-list buttons route to the focused info before document flush/insertion; ⌘L/⌘T call the same inner editing actions. Checkbox pointer taps flush immediately through the existing info save queue; typing still uses its 400 ms debounce. A clean focused info accepts checkbox-only inbound changes after keyboard idle with its selection preserved; other remote text waits for blur. `EditorSaveRegistry` can flush a specific info object before a linked task/preview changes its checkboxes, without flushing unrelated task surfaces. Hover previews keep prose read-only and apply only checkbox intents. See the objects area for cache and save ordering.

### Copying an object into a file

The object chrome menu offers **Copy object**; Copy with the document caret on
an object also writes only its marker pointer. Paste a single object pointer in
the document body to create a fresh independent object at the caret, including
its content and formatting. Existing paragraph/list paste is unchanged.
The editor flushes pending source edits, uses the atomic object-clone endpoint,
and reloads/focuses the new object after keyboard idle. Failed paste shows an
error without inserting a dangling pointer. See objects `AREA.md` for copied
fields and relationships.

Bounded `DialogFormattedField` editors enable internal scrolling in `FormattedTextField`, so long prompts follow the caret beyond `maxLines`. Document object fields retain pane-owned scrolling and the pinned internal offset.

## File order persistence

[FileService](data/file_service.dart) sends one complete versioned order per topic through the shared write queue. The server validates the current live file membership before applying positions. Home arrangements use the [Home workspace adapter](../home_workspace/AREA.md).

Archive loads topics with include_archived=true separately from the live list. Restoring a file makes its topic visible again.

## Agent workspace tools

Super Editor maps explicit RGB runs to ColorAttribution and preserves them across marker saves.

Editable tables share measured column widths across rows and scroll horizontally at minimum width. Folded columns keep their controllers and data, and keyboard navigation skips them. The cell context menu folds columns. Tap the narrow strip to expand. The table payload stores folded_columns. Chart grids retain equal widths.

Body and embedded fields share one active caret for AI, clipboard and formatting. Typed and pasted URLs stay plain until Make link is chosen. The file menu offers Move file to topic.
