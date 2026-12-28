# Change review (Flask)

Owns persisted review proposals, text diffs and review decisions. The review routes register on the agent blueprint to preserve their HTTP contracts.

![Change review architecture](architecture.svg)

## Pending reviews

Table `agent_pending_reviews` (one open row per `file_id`; newest run replaces). After review savepoint rollback, runner upserts pending rows. Manual runs commit; automation callers own the final commit.

| Method | Path | Role |
|--------|------|------|
| GET | `/files/:id/pending-review` | `{ pending: null \| { …, hunks } }` |
| POST | `/files/:id/pending-review/finish` | Per-hunk decisions → archive deep-copy of old file → apply merged agent text → delete pending |
| DELETE | `/files/:id/pending-review` | Discard |

Accepted hunk decisions may include a string `replacement_text`; merge uses it instead of the suggested hunk, then follows the same parser, archive and apply path. Rejected hunks cannot carry replacements. Invalid and duplicate decisions fail without applying the review. No schema change; older clients still send accept/reject only.

Finish archives as `"{name} {created_at date}"` (the live file's creation date, `YYYY-MM-DD`) with deep-copied embeds, then `apply_agent_text` on the live file. That archived row is a **file** on the topic Archive page (`list_archived`) — not a removed task.

`create_object` under `review` participates in the same pending review as any other edit — from the user's side there is no such thing as "objects", only file content. The embed row is created for real (its content has to exist to be rendered into the diff) but the pointer insertion into `file.document_json` is held back and reverted immediately after the diff is computed, so the live file shows nothing until the reviewer accepts that hunk. The row must survive the tool savepoint regardless of whether anything else in the run was directly applied (`runner.py` commits the savepoint whenever any proposed change is a `create_object`, not only when something was `applied`) — otherwise the row created purely to render the diff would vanish along with it. Rejecting that hunk leaves the row as an inert, unreferenced orphan rather than losing anything; there is no cleanup pass for that yet (see Known gaps).

Standing prompt facts the model cannot discover: a `[TASK_LIST]` write updates the same task rows (views stay); only an omitted checkbox line deletes that task (membership + its description links); connections stay on the same object/task ids when a fence is edited; description underlines remap with host-text edits; Archive is files only.

Hunks come from agent-text `SequenceMatcher`, with **adjacent delete+insert coalesced into replace** so an edit never applies as “keep old + insert new”, then **split to one line each** so the reviewer decides per line. Merge walks the same normalized opcodes: add inserts, remove deletes, change replaces.

Service: [`../change_review/pending_reviews.py`](../change_review/pending_reviews.py).

## Diff logic (review mode)

Diffs are computed on **agent text**, not JSON — a JSON diff is unreadable and noisy.

```
old document_json ─┐
                   ├─ document_to_agent_text (embeds expanded) ─→ unified / hunks
new document_json ─┘
```

Tool results still include `{ diff_hunks, old_document_text, new_document_text }` for debugging. The product path is pending DB + lookalike UI. `POST /files/:id/apply-agent-text` remains for direct apply / finish.

The same `compute_diff` backs `POST /files/:id/diff`.

Document lifecycle proposals use a durable review ID. Added documents store a draft snapshot with a nullable file reference and restore remapped embedded records on acceptance. Moved and archived documents retain their original file and revision. [review_payload](pending_reviews.py) returns live archive previews without hunks. POST /document-reviews/:id/finish checks the revision and archives the original without merging edits. Moved files can still merge edits. [Draft review](draft_review.py) exposes content lines, keeps formatting delimiters internal and treats graphs and images as units. [finish_lifecycle](lifecycle.py) validates decisions, filters the draft snapshot, then remaps its embedded records within the same transaction. Empty decisions preserve full-draft acceptance for older clients. Verify with test_create_file_review.py and test_archive_file_tool.py.

Information board proposals are stored separately by the information_boards service and returned as board_review_ids. File review queues never receive these IDs.
