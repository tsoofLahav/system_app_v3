# Area: Automations (backend)

Frontend counterpart: [`system_app_front_end/lib/features/automations/AREA.md`](../../../system_app_front_end/lib/features/automations/AREA.md).

Saved AI actions are a **different thing** — they live at [`/ai-actions`](../ai_actions/AREA.md). They meet an automation only as one kind of step.

![Automation architecture](architecture.svg)

## Core rule

An automation is a **scope**, a **trigger**, and an ordered **series of steps**. It adds no new AI logic: an `ai` step hands a prompt to the same [production agent](../ai_actions/AREA.md) pipeline a typed prompt uses. The other steps are ordinary app operations, callable without a request.

## Configuration

Row in `automations` (migration [`011_ai_actions_split.sql`](../../migrations/011_ai_actions_split.sql) moved the old button-rows out):

| Field | Meaning |
|-------|---------|
| `name`, `name_he` | Shown in the automations dialog; UI language picks which |
| `scope` | `{"kind": "all"}` / `{"kind": "topic", "topic_id"}` / `{"kind": "topic_type", "topic_type_id"}`. One-release fallback still reads `"tag": "process"`. Legacy `{topic_ids, file_ids}` still resolves. Template topics (`is_template`) are never in scope. |
| `trigger` | `{"type": "schedule"}` today. Event types are stored but not dispatched. |
| `steps` | `[{ "kind": …, …params }]` — the work, in order |
| `schedule` | `daily HH:MM`, `weekly DAY HH:MM`, `weekly DAY,DAY HH:MM` (a few times a week), `monthly PLACEMENT DAY HH:MM`, `monthly PLACEMENT.DAY[,…] HH:MM` (a few times a month), or `monthly N PLACEMENT DAY HH:MM from YYYY-MM` (every N months, 2–12, counted from that month). Legacy `monthly N …` without `from`, and `quarterly N …`, still parse. |
| `timezone` | Always `Asia/Jerusalem` for this app. The DSL clock (`daily 08:00`) is Israel wall time; `next_run_at` is stored UTC. Legacy rows that still say `UTC` are rewritten to Jerusalem and re-armed on the next cron tick. |
| `enabled` | Disabled automations never fire automatically |
| `last_run_at`, `next_run_at` | Scheduling bookkeeping |
| `kind` | `standard` (default) or `section_window` |
| `view_id`, `section_key` | Section window target, or complimentary placement for a standard automation |
| `window_duration_minutes` | How long after start a section window stays open |
| `window_opened_at`, `window_closes_at`, `pending_clear` | Open window + leftover confirm payload |

A **section window** has no steps. The minute cron opens it at the start. Closing the occurrence recycles complimentary / routine tasks (unmark), including done and skipped tasks; opening the next window does not reset them. Leftover confirmation postpones recycling until the occurrence actually closes, including any extension. Only leftover **active** tasks write `pending_clear` and wait for three choices: **Was done** (`dismiss`) marks the listed, still-active tasks done; **I will do it** (`continue`) clears the pending dialog and sets only this occurrence's `window_closes_at` to null; **Skip and report** (`report`) records each still-active task in `skipped_tasks` and sets status `skipped`. An opened window with no close time remains open indefinitely, including across subsequent schedule ticks, and closes when it has no active tasks. The schedule and configured duration never change. Poll and cron both settle these extended windows. Close must use `window_should_close` for timed windows. `GET /automations` and `GET /automations/pending-clears` reconcile expired windows and stale pending tasks. Saving a new schedule deliberately resets the occurrence. Skip records retain IDs and name snapshots for task, topic, list, view, section, window start, and UTC skip time; a unique occurrence/task key prevents duplicate history. No new missed-task archive files are written; historical files are retained. After the window ends, a **one-time** section leaves the live view: completed tasks are permanently deleted through delete_task_cascade, including list-backed rows, memberships and description links. Pending tasks remain scheduled. Of the remaining rows, non-skipped titles prepend onto a standing archived `One-time tasks` file (`meta.system_kind = one_time_section_archive`) in Reports, memberships drop, and view-only rows soft-archive. That topic is not in the live sidebar and cannot be edited or deleted; it only appears under Archive. Standard automations locked to a section copy that schedule and **do not fire on their own clock** if the window is off. If they need user input they wait for `POST /automations/:id/submit-input`, which commits the input and a queued run before returning HTTP 202; if they only need review they run at section start. Complimentary tasks are created **only for the roles the steps need** — input when `requires_user_input`, review when `apply_mode` is review — never a spare review row on an input-only automation. `GET /automations` prunes leftover roles. List payload includes `has_pending_review` so the review hover is silent until a pending review exists.

The [input submodule](input/routes.py) owns input fields, answer validation and submission. The runner supplies each AI step with its matching note. Fields are tied to the step order. Submission validates under the automation lock, checks for a duplicate submission ID, and commits the task receipt and queued run together.

A single-topic scope is also the **target**: a step that has to put something somewhere (create a file) uses it. Broader scope leaves the step to carry its own `topic_id`, except `create_file` with `template_slot`, which skeleton-clones that slot into **each** topic in a type scope.

## Steps

| Kind | What it does |
|------|----------------|
| `ai` | Run a prompt, either inline or from a saved `action_id`. Each step has its own `apply_mode`. |
| `create_file` | Create a file. `{date}` `{weekday}` `{month}` `{year}` in the name move with the calendar. With `template_slot`, copy that empty shell from the type template into every topic in scope. |
| `unmark_tasks` | Send done tasks in scope (or one `task_list_id`) back to active. |
| `archive_files` | Soft-archive files in scope; optional `older_than_days`, `file_name`, or `template_slot`. A chosen file is a **name**, resolved at run with Connect-info resemblance (`name_match.py`). Nothing close enough → step error. |
| `fill_file` | Append saved snippet content onto matching live files. Target is `file_name` (closest live file in scope) or `template_slot` (that named file in every topic of a type). Payload is `document_json` plus cloned `objects`. A replaced file with a close-enough name still matches; no close name → step error. |
| `bring_file` | Project one live file from the scope onto Home (`file_name`). Same file, still owned by its topic. Membership is `workspaces.home_visit_file_ids`. Resolve like `fill_file`. |

Adding a kind is an entry in [`services/steps.py`](services/steps.py) `STEP_SPECS` and a function in [`services/actions/`](services/actions). Validation refuses a bad series when it is saved, not at 2am when it fires. Steps stop at the first error; earlier ones stand.

## Cron job on the server

Render runs a **Cron Job service** separate from the web service:

| Setting | Value |
|---------|-------|
| Schedule | `*/1 * * * *` (every minute) |
| Command | `cd system_app_back_end && python scripts/run_automations.py` |
| Database | Same `DATABASE_URL` as the web service |

```
every minute
  → activate pending tasks whose date has arrived (Asia/Jerusalem)
  → load enabled automations that have a schedule
  → plan_tick: arm (first sight), run (due), or skip
  → run_automation → walk steps → automation_runs row
  → write last_run_at, next_run_at, finished_at
```

A new `daily 08:00` saved at 10:00 is **armed**, not run — "daily at eight" means the next eight. Saved *during* the 08:00 minute, it runs that minute; otherwise a 08:00:04 first sight jumps to tomorrow and today never fires. `POST /automations/:id/run` does the same walk with `trigger_source=manual`, on the stored scope (this is a background job, not a button pressed while looking at something).

## Run history

`automation_runs` stores every execution: status, trigger source, per-step result, error, timestamps.

## Modules

| Module | Role |
|--------|------|
| [`routes/automations.py`](routes/automations.py) | CRUD + run, pending-clears, clear-leftovers, review-status |
| [`services/section_windows.py`](services/section_windows.py) | Auto-create/backfill windows, leftover clear, complimentary tasks |
| [`services/steps.py`](services/steps.py) | Step vocabulary and save-time validation |
| [`services/name_match.py`](services/name_match.py) | File-name resemblance (Dice bigrams, threshold 0.45) — Dart twin `info_pick_rank.dart` |
| [`services/scope.py`](services/scope.py) | Kind → `{workspace_id, topic_ids, file_ids}` |
| [`services/run_automation.py`](services/run_automation.py) | Walk the series, record the run |
| [`services/actions/`](services/actions) | `ai`, `create_file`, `unmark_tasks`, `archive_files`, `fill_file`, `bring_file` |
| [`services/automation_schedule.py`](services/automation_schedule.py) | `next_run_after()` / `plan_tick()` |
| [`../../scripts/run_automations.py`](../../scripts/run_automations.py) | Cron entry point |

File and task mutations used by the actions live next to their HTTP routes: [`../documents/services/file_ops.py`](../documents/services/file_ops.py), [`../tasks/services/task_ops.py`](../tasks/services/task_ops.py) (including daily pending → active).

## Rules

- Complimentary tasks have one membership, in the automation's configured view and section. Saving a placement moves the existing task without resetting its state; list-time reconciliation also removes stale memberships left in previous views.
- Disabled automations must not run automatically; manual run stays allowed.
- Schedules are stored as strings and resolved in **Asia/Jerusalem** — never treat the DSL clock as UTC. `{date}` / weekday on a run and pending-task activation use the same Israel day.
- `plan_tick` compares naive UTC. Postgres may return `next_run_at` timezone-aware; strip that before comparing, or the cron dies. The same strip (`as_utc_naive`) applies to `window_opened_at` / `window_closes_at` — listing automations calls `window_is_open`, so a mixed-aware compare 500s the whole list.
- Cron prints one line per automation every minute (`skip` / `arm` / `run`) to stdout, so Render logs show the decision. `logger.info` alone is silent there.
- The cron process must have `OPENAI_API_KEY` as an **environment variable** on that Cron Job (Secret Files are not `os.environ`). Each tick logs `openai_key=yes/no` and the `OPENAI*` env names, never the secret.
- Never send a cron line; the parser only reads the DSL above (`daily` / `weekly` / `monthly`, including several weekdays, several monthly slots, and `monthly N … from YYYY-MM` for every N months).
- Automations must respect `scope` the same way agent tools do (`file_allowed` after resolve).
- An `ai` step's `apply_mode` is its own. `review` produces proposals; it must not write files directly.

## Known gaps

Event triggers (`file.updated`, `task.unmarked`, another automation finished) are not dispatched. Phase two: an `automation_events` queue drained by the same minute cron.

## Sync boundary (2026-09-08)

File writes share the File mapper revision guard; an overlapping stale transaction must fail rather than overwrite another writer.

## Review lifecycle and section attention (2026-09-12)

AI steps in a topic-type scope execute once per live topic, recording each result and aggregating pending-review IDs in topic order. Failure stops the step and retains earlier review IDs; partial coverage is not success. A topic with no proposed changes legitimately has no pending review. Review status resolves `AgentPendingReview.id` (not `file_id`) within the workspace, then returns file IDs for the walkthrough. Only a completed run with no remaining reviews can complete the complimentary task.

The runner first commits its running record and window state so clients can observe progress; the caller owns the result transaction. Agent tool rollback is limited to a savepoint, preserving window opening, recycled tasks and the AutomationRun. Attention remains true while an open window has any active task, independently of whether its review task is done.

Review walkthrough (2026-09-13): publish the running AutomationRun and opened window before slow AI work, then let the caller commit results. List responses expose `running` and `review_ready`; review status includes topic names/colours and file groups, including topics without changes. Review completion requires explicit user acknowledgement, even when there are no proposals. Expired-window leftovers are refreshed against live task status so a review finished after expiry is not reported as missed.

Review ownership (2026-09-13): `review_tracking.py` stores exact `(pending id, run_key)` references in AutomationRun.result and topic acknowledgements in event_context. No schema migration. Acknowledged topics leave the companion queue; the task completes only when every run topic is handled and its pending reviews are gone. Explicit dismissal via task status or leftover Dismiss discards owned generations only, including late results from a running job. Unknown legacy ownership is never guessed for deletion. Topic entry still discovers all pending files, so those legacy reviews remain accessible.

### File targets within topic scopes
Fixed archive, fill, and bring-file actions resolve the saved reference name independently in every live topic. Exact names take priority; the existing similarity matcher handles close names. Missing matches are skipped and reported in the result. Legacy template slots supply a reference name only; templates are never action targets. Create-file template cloning is unchanged. Explicit empty topic/file scopes are no-ops, including AI steps, and never expand to the workspace.

Schema prerequisite: manually apply [`026_skipped_tasks.sql`](../../migrations/026_skipped_tasks.sql) before deployment. No migration is executed by the app. Individual skip uses `POST /tasks/:id/skip` with the active section-window `automation_id`; the server validates membership and window state and locks that occurrence. Skipped complimentary work discards owned review proposals; late completions cannot turn a skipped task into done.

## Remote iPhone attention
`push_devices` (manual migration 027) records each installation's current workspace, APNs token, language, and last accepted attention state. `POST /push-devices/register` is gated by APNs configuration. A separate minute cron runs `scripts/send_push_notifications.py`, computes live section attention, serializes sends with row locks, retries transient failures, and disables invalid tokens. It is independent of the slow AI runner. Setup and physical-device checks: [`PUSH_NOTIFICATIONS.md`](../../docs/PUSH_NOTIFICATIONS.md).

Submitted section input is drained by the existing Render automation cron after its scheduled tick. PostgreSQL holds a session advisory lock for the duration of an active run; reconciliation fails a running input job whose lock was lost, a queued job still unclaimed after 15 minutes, or a legacy HTTP input run still marked running after five minutes. These thresholds apply to unclaimed or legacy work. A failed run keeps its input and unlocks the current occurrence's input task. Clients may resend the same submission ID to retrieve its existing run.

Project to Home locks the workspace before changing visit membership. Its savepoint lets the runner record a failed step if the visit flush fails.

Review queues include lifecycle proposals by review ID. An added document can be queued before a live file ID exists.

Saved AI steps inherit the current action model for every topic. Inline prompts use the workspace default.

## System guide

The optional purpose field is separate from execution settings. Share its revision with System Guide. Update only when edited and send the observed purpose_revision.

## Agent workspace tools

Agent settings and manual runs require System approval. Recheck the current configuration and referenced actions before consuming the proposal and starting a run.
