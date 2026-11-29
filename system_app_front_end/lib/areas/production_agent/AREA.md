# Area: Production agent (frontend)

Backend twin: [`system_app_back_end/areas/production_agent/AREA.md`](../../../../system_app_back_end/areas/production_agent/AREA.md) — read it for what the agent receives and how it edits files.

This is the **user-facing side** of the AI: how a run is started, and how its result is reviewed.

## The AI bar

Lives in the bottom bar ([`ai_tool_bar.dart`](ai_tool_bar.dart)), in reading order — leading edge first, so right in Hebrew and left in English:

| Control | Behavior |
|---------|----------|
| **Agent button** | Opens the prompt dialog ([`agent_prompt_dialog.dart`](agent_prompt_dialog.dart)) for a one-off request, with **Review changes (diff)** vs **Apply directly** (opens on apply directly — a one-off ask is lighter with the undo toast than with a diff). An action is also born here. |
| **Pinned actions** | The agent is always seat 1 (⌘1). Up to twelve saved actions sit beside it; the first seven retain ⌘2…⌘8, and five additional seats have no default shortcut. A topic may add **two more** that only appear on that topic (⌘9 / ⌘0). Pressing one runs it on what is open. An action shows when its scope matches the open topic, **or** (on Home) when any visiting file’s source topic or that topic’s type matches (union). Globals always show. A scoped bar pin simply hides when out of scope. Fixed seat IDs 1–7 and 11–15 stay unique per workspace; extra seats 9–10 are unique per topic. |
| **⋯** | Opens the AI actions dialog ([`ai_actions_dialog.dart`](../../features/automations/ai_actions_dialog.dart)) — **every** saved action, regardless of scope, each with pin, edit, run and delete. Scope only decides which of those also sit on the bar. |

Each icon uses the same 34px tap slot as the other bottom-bar buttons, so the AI pill is not tighter than insert or chrome.

The agent comes first and never moves: it is the one control that is always there, so it must always be in the same place. Everything is disabled when there is no AI context (nothing selected) or a run is already in flight — `AppState.hasAiContext` and `aiRunning` gate them, and `aiRunning` drives the busy state so the user cannot double-fire.

While a run is in flight, the bottom bar keeps the spinner and **Cancel**. On desktop that sits beside the AI segment with **Running…**. On phone it sits **on the AI pill**: the action icons go pale and cannot be pressed, and a bolder spinner + Cancel sit over them so another action cannot be chosen until the run ends. Cancel does not abort the request: the spinner stays with **Canceling the action…** until the call returns, then the client drops the result — no review dialog, undo toast, or summary. Pending reviews are discarded; direct-apply file writes are rolled back when undo cards exist (`create_object` still has no undo).

### Keeping an ask

The prompt dialog opens small. Once its prompt reaches eight visible lines, the field scrolls internally and follows the typing caret; this is a display height, not a text limit. The prompt field is the same editor as object text ([`dialog_formatted_field.dart`](../../features/documents/rich_text/dialog_formatted_field.dart) → [`FormattedTextField`](../../features/documents/rich_text/formatted_text_field.dart)): click places the caret, drag and Shift+arrows mark, RTL motion matches info/task fields. **Save as action…** grows it into English and Hebrew names, **Needs user input**, an icon, **Shown on** (every topic / a type / a topic), a seat choice, and the footer becomes Cancel / Save and run / Save — naming and placing something is only interesting once the user has decided to keep it. Saving writes an `ai_actions` row ([`ai_action.dart`](ai_action.dart)); it is not an automation. Create defaults to the current topic when that topic still has an extra seat. Yes on user input stores `requires_user_input` so an automation that uses the action places complimentary input/review tasks.

A saved action runs through `runSavedAgentAction` and ends the same way a typed prompt does — review dialog, undo toast, or summary — unless the user cancelled, in which case that ending is skipped.

Saving scoped to the current topic takes one of that topic’s two extra bar spots (⌘9 / ⌘0, not a fixed ⌘2–⌘8 seat). A topic that already has two specific actions cannot take a third — the scope picker omits those topics, and the API rejects the write. Type-scoped and global actions still use the seven fixed seats.

## Scope and hints come from what is open

The frontend sends preferred context (not a hard tool allow-list — tools may browse the workspace):

```
selected topic  → scope.topic_ids
selected topic's files → scope.file_ids
active editor file → hints.focused_file_id   (tiny pointer; not the file body)
caret line / mark → hints.selected_text      (pointer, max `DocumentEditorRegistry.agentSelectedTextMaxChars` (4000); captured **before** the prompt dialog steals focus — marked span, or caret line when unmarked). If the mark is longer, only the start is sent and a snackbar says so.
local clock → hints.today / weekday / now    ([`agent_time_hints.dart`](agent_time_hints.dart))
```

When `selected_text` is present, “this” / the marked text (including an image of it) means that string, not a summary of `open_file`.

The clock hints are not optional: without them the model dates a line from memory. Send the **local** day — the backend can only fall back to UTC, which is the wrong date late in the evening.

Before the run, the active editor is flushed so `open_file` matches the open document.
After finish pending / direct apply, only the touched files reload (`reloadAgentTouchedFiles`) — the topic canvas is not wiped, so editors on other files keep typing.

## Apply mode

- **Consult** always sends `apply_mode`: `review` | `direct_apply` (dialog default = review).
- If somehow omitted, backend [`DEFAULT_MANUAL_APPLY_MODE`](../../../../system_app_back_end/shared/run_config.py) applies.
- Automations use a per-step `apply_mode`; create UI default is [`agent_run_defaults.dart`](agent_run_defaults.dart). A saved action may set `requires_user_input` so an automation that uses it places complimentary input/review tasks.

## Presenting a run result

[`agent_result_ui.dart`](agent_result_ui.dart) branches on the **result**, not a copied mode string — unless the user hit **Cancel**, in which case the result is dropped (pending discarded, direct-apply undone when possible) and none of the following UI appears:

- `has_pending_review` / review proposals → if any edited file is **already on screen**, open lookalike dialogs in a queue (Finish/Discard on one → next pending on-screen file); otherwise snackbar “Open the file to review changes”
- `applied` with `undo` cards → compact undo toast queue ([`compact_undo_toast.dart`](compact_undo_toast.dart)): file + topic + change summary, **Undo** / **X** / ~8s auto-close; next file when one closes
- else → snackbar summary (or error); **~10s** with an **X** to dismiss early ([`showAgentMessageSnackBar`](agent_result_ui.dart)); reload only applied file ids when `applied`

Pending opens once when entering a topic (`TopicView` → `topic_review_queue.dart`). The server returns all pending live files in the topic, including files outside the visible layout. File remounts and edits do not trigger reviews. After all files finish or are discarded, topic acknowledgement updates the same automation run used by the complimentary walkthrough, which skips handled topics.

### The review dialog

Two file panes on `AppGlassStyle.dialog` glass, each a `NoteCard` in the topic's tint: **Current** on the left, **Suggested** on the right, both showing the whole file.

- Panes render the shared read-only file ([`file_preview.dart`](../../features/documents/editor/file_preview.dart)) — headings, lists, tables, tasks, graphs — never marker text. Agent text is parsed by [`agent_text_blocks.dart`](../../features/documents/model/agent_text_blocks.dart).
- A hunk is mapped to the lines it touches ([`review_marks.dart`](review_marks.dart)). One table row, task or list item is one agent-text line, so a change inside an embed tints that row alone. Consecutive adds are one hunk per line.
- States: pending (faint op tint), active (stronger tint plus a left rule), accepted (teal with a check), rejected (grey, dimmed, with a cross **and strikethrough on Suggested only** — Current stays unmarked because that is the line that remains). Word marks stay for changed text lines.
- **Edit** on an added/changed text line opens a text field seeded with the suggestion. Accept updates the Suggested preview and accepts that hunk; Finish submits its `replacement_text` through the existing approval endpoint. Cancel preserves the previous decision; Reject keeps the original even after editing. Headings, list/task text and info content preserve their leading markers. Editing is one logical line (which can wrap); removals, object fences and table/chart structure remain Accept/Reject. The edit dialog has its own route, so review navigation shortcuts do not intercept typing.
- A stationary decision bar below the panes carries `n / m` and Accept | Reject. Deciding advances it to the next undecided change and scrolls both panes there. Enter accepts, Backspace rejects, Up/Down walk the changes.
- On phone the same dialog is full-width with a Current / Suggested toggle and Accept | Reject docked at the bottom (the same fixed controls). It is still not dismissible until Finish or Discard.
- On the last decision the decision bar disappears and Finish lights up, so attention moves to the one thing left to do. Clicking any change brings the controls back to flip that choice.
- Finish (disabled until all decided) → `POST /files/:id/pending-review/finish` (deep-copy the **old file** into the topic Archive — same list as user-archived files — then merge-apply the live file); Discard → `DELETE /files/:id/pending-review`. Removed or rewritten tasks are not Archive entries.

| File | Role |
|------|------|
| [`ai_tool_bar.dart`](ai_tool_bar.dart) | Pinned action buttons, ⋯ menu, agent button |
| [`ai_running_status.dart`](ai_running_status.dart) | Spinner + Running… / Cancel / Canceling the action… |
| [`agent_prompt_dialog.dart`](agent_prompt_dialog.dart) | Prompt + apply toggle + save-as-action, run orchestration |
| [`ai_action.dart`](ai_action.dart) / [`ai_action_service.dart`](ai_action_service.dart) | Saved-action model and `/ai-actions`. English `name` + Hebrew `name_he`. Scope: `topicId` xor `topicTypeId` xor neither (all) |
| [`ai_action_bar.dart`](ai_action_bar.dart) | Fixed seats 1–7 (⌘2–⌘8, agent is ⌘1) vs per-topic extras 9–10 (⌘9 / ⌘0); at most two topic-scoped actions per topic |
| [`ai_action_edit_dialog.dart`](ai_action_edit_dialog.dart) | Create/rewrite: both names, apply mode, **Needs user input**, All / type / topic picker (create defaults to the current topic, or All when that topic’s two extras are taken). Topic choices are live topics only — no templates. Topics that already have two specific actions are omitted. |
| [`agent_result_ui.dart`](agent_result_ui.dart) | Result → dialog or snackbar; runs a saved action; cancelled runs are discarded |
| [`agent_message_snackbar.dart`](agent_message_snackbar.dart) | Agent summary / error snackbar (~10s, **X**) |
| [`pending_review_ui.dart`](pending_review_ui.dart) | Shared open-pending helper (anti double-open) |
| [`pending_review_service.dart`](pending_review_service.dart) | GET/DELETE/finish pending |
| [`lookalike_review_dialog.dart`](lookalike_review_dialog.dart) | Two file panes on glass + the moving bubble |
| [`review_marks.dart`](review_marks.dart) | Hunk lines → change state, tint and mark |
| [`compact_undo_toast.dart`](compact_undo_toast.dart) | Direct-apply undo toast queue |
| [`agent_run_defaults.dart`](agent_run_defaults.dart) | FE twin of automation apply-mode default |
| [`text_diff_dialog.dart`](text_diff_dialog.dart) | Legacy monospace diff (unused for pending path) |
| [`change_review_dialog.dart`](change_review_dialog.dart) | Glass shell for review dialogs |
| [`agent_service.dart`](agent_service.dart) | `POST /agent/run` |

## Rules

- Never apply a review proposal without Finish (or Discard) on the lookalike dialog.
- Never present a cancelled run — wait for the return, discard pending / undo direct-apply, and skip the result UI.
- Never hardcode a silent consult `apply_mode` — the dialog chooses and sends it.
- Never show raw JSON or marker/editor text to the user — visual [`FilePreview`](../../features/documents/editor/file_preview.dart) only.
- Refresh touched files after Finish (`reloadAgentTouchedFiles`) so those editors and Archive update — do not `selectTopic` (that remounts every pane).
- Pass `hints.selected_text` from the active mark so “delete this line” can resolve correctly (marked span, or the caret line when unmarked).

## Not done yet

- Undo for `create_object` alone / long-lived DB undo
- Per-hunk review of `create_object` (stays direct_apply)
- Multi-file single combined lookalike dialog (each file still has its own dialog, queued)
- Delete unused `text_diff_dialog.dart` / `change_review_dialog.dart` (BACKLOG C4)

## Sync boundary (2026-09-08)

Before agent dispatch, flush all mounted document and object text editors and await queued object writes. Required document conflicts show the localized resolve-before-AI instruction. A failed flush prevents dispatch. Document result refreshes enter the per-file DocumentSync coordinator.

Automation walkthroughs pass explicit topic name, accent and file name, and disable automatic on-screen chaining. The dialog blocks back dismissal. Accept/Reject controls stay in a fixed footer on desktop and phone; each choice updates the shared decision map and enables Finish immediately on the last hunk. Topic-level no-change screens are explicit acknowledgements rather than empty file dialogs.
