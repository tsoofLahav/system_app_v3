# Change review (Flutter)

Owns review UI, visual comparison, decisions and navigation through pending changes. Both AI and automations use the same review surfaces.

![Change review architecture](architecture.svg)

## Review dialog

Two file panes on `AppGlassStyle.dialog` glass, each a `NoteCard` in the topic's tint: **Current** on the left, **Suggested** on the right, both showing the whole file.

- Panes render the shared read-only file ([`file_preview.dart`](../documents/editor/file_preview.dart)) — headings, lists, tables, tasks, graphs — never marker text. Agent text is parsed by [`agent_text_blocks.dart`](../documents/model/agent_text_blocks.dart).
- A hunk is mapped to the lines it touches ([`review_marks.dart`](../change_review/review_marks.dart)). One table row, task or list item is one agent-text line, so a change inside an embed tints that row alone. Consecutive adds are one hunk per line.
- States: pending (faint op tint), active (stronger tint plus a left rule), accepted (teal with a check), rejected (grey, dimmed, with a cross **and strikethrough on Suggested only** — Current stays unmarked because that is the line that remains). Word marks stay for changed text lines.
- **Edit** on an added/changed text line opens a text field seeded with the suggestion. Accept updates the Suggested preview and accepts that hunk; Finish submits its `replacement_text` through the existing approval endpoint. Cancel preserves the previous decision; Reject keeps the original even after editing. Headings, list/task text and info content preserve their leading markers. Editing is one logical line (which can wrap); removals, object fences and table/chart structure remain Accept/Reject. The edit dialog has its own route, so review navigation shortcuts do not intercept typing.
- A stationary decision bar below the panes carries `n / m` and Accept | Reject. Deciding advances it to the next undecided change and scrolls both panes there. Enter accepts, Backspace rejects, Up/Down walk the changes.
- On phone the same dialog is full-width with a Current / Suggested toggle and Accept | Reject docked at the bottom (the same fixed controls). It is still not dismissible until Finish or Discard.
- On the last decision the decision bar disappears and Finish lights up, so attention moves to the one thing left to do. Clicking any change brings the controls back to flip that choice.
- Finish (disabled until all decided) → `POST /files/:id/pending-review/finish` (deep-copy the **old file** into the topic Archive — same list as user-archived files — then merge-apply the live file); Discard → `DELETE /files/:id/pending-review`. Removed or rewritten tasks are not Archive entries.

Document lifecycle entries appear in the same manual, topic, and automation queues. Added drafts resolve by review ID and show a whole-document preview. Archived and moved entries can combine the operation with per-hunk text decisions.

Board proposals are reviewed through features/information_boards/board_reviews.dart. Accept or reject the whole command independently of file hunks.
