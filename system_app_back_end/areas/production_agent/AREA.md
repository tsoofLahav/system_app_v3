# Area: Production agent (backend)

The runtime AI that reads and edits the user's files. Frontend counterpart: [`system_app_front_end/lib/areas/production_agent/AREA.md`](../../../system_app_front_end/lib/areas/production_agent/AREA.md).

**Not the coding agent.** Cursor/dev-agent guidance lives in [`DEVELOPMENT.md`](../../../DEVELOPMENT.md).

Settled product decisions (do not reopen unless the product changes): Responses API + one conversation per run; agent text with fences, never raw `document_json`; scope/hints are context not a tool allow-list; archive files readable, never writable; review vs apply is action config; pending reviews live in `agent_pending_reviews` and open as the lookalike UI. Details below.

## The agent has its own markdown file

The agent's standing instructions are a real document it is allowed to read:

| Layer | Location |
|-------|----------|
| **Git source** (edit here) | [`content/production_agent/system_prompt.md`](../../../content/production_agent/system_prompt.md) |
| **Runtime source** (what the agent actually reads) | `agent_configs.system_prompt` in PostgreSQL |
| **Sync (local)** | `python scripts/sync_agent_prompt.py --overwrite` |
| **Sync (Render)** | Each gunicorn **worker** after fork (`after_worker_fork` → `maybe_sync_prompts_on_boot`), never in the parent — forked workers would share one SSL socket. Uses the service **internal** `DATABASE_URL`. Opt out with `SYNC_AGENT_PROMPT_ON_DEPLOY=0`. |

Bootstrap seeds the DB row on first launch. The runner never reads the markdown file at request time — only the DB. Deploying the backend refreshes the prompt over the internal DB link (no laptop → external Postgres needed).

That file is **for the model**: short standing instructions in five parts — app structure, tools, agent text, writing, input. It describes **what exists and how the tools behave**, and leaves the implementation to the model; a capable model given an accurate map is more flexible than one walked through steps. Add a line only when it states a fact the model cannot discover (a schema rule, a system constraint), not to coach judgement or guard against one past mistake — except **writing**: a strong model otherwise overwrites the user's voice, and that judgement is not discoverable from the tools.

**Scope and hints are context, never a target.** They say where the user is standing (open topic, `focused_file_id`, `selected_text`); the prompt says what to do and where. “This file / topic” means the hints; “this” / the marked text / an image of the mark means `selected_text` when it is present — not a summary of the rest of `open_file`. The prompt carries this in two plain descriptions rather than rules: the hints bullet notes that "this line / file / topic" means the ones in the hints, and app structure says every file is readable and editable and that the browse tools are what find the topic a piece of writing belongs in. Told only the first, the agent hunts for a line it was handed; told only the second, it writes into whatever file is already open, which once put a nutrition note in the open file instead of the right topic's log. Bulky fence/tool **examples** live in [`content/production_agent/reference.md`](../../../content/production_agent/reference.md) and are loaded on demand via the `reference` tool (`agent_text` | `tools` | `all`). Maintainer notes stay in this `AREA.md`. Scenario-specific jobs belong in topic/automation prompts later — not in generic tool descriptions.

## Which model runs

`config.OPENAI_MODEL` (env `OPENAI_MODEL`, default `gpt-5.6`) is the deployment's model. `agent_configs.model` overrides it per workspace, and **empty means "use the deployment's"** — that emptiness matters: the column used to default to `gpt-4o-mini`, every row took it, the stored value outranks the environment, and so the app ran a mini model that nobody chose and no env var could change. Judgement calls the prompt cannot fix (which topic, which line of a fence) were the model's, not the instructions'. [`migrations/010_agent_model.sql`](../../migrations/010_agent_model.sql) clears the legacy rows.

`ensure_agent_config` clears a stored `gpt-4o-mini` / `gpt-4o` on read, so a deploy fixes itself without waiting for the SQL to be applied by hand. A model anyone actually chose survives.

Reasoning models take `reasoning.effort` (env `OPENAI_REASONING_EFFORT`, default `low` — the documented setting for tool use that still has to feel interactive) and reject `temperature`; older chat models are the reverse. `create_response` picks by model name, so an override to a `gpt-4o`-era model keeps working.

## What is passed to the agent

| Piece | Contents |
|-------|----------|
| **instructions** | `agent_configs.system_prompt` + operational suffix (attached on each Responses turn) |
| **First user input** | `prompt` + client `scope` (open topic/files as context) + optional tiny `hints` — **no file bodies** |
| **Tools** | `list`, `list_archived`, `find_file`, `find_object`, `open_file`, `create_file`, `create_object`, `archive_file`, `views`, `connect`, `rename`, `reference`, `patch_file`, `rewrite_file` |
| **Follow-up input** | Tool results only (`function_call_output` items) |

Tools authorize by **workspace membership** (run `workspace_id`), not the FE allow-list. Client `scope` / `hints` are preferred context (`focused_file_id`, open topic). Archived files stay read-only on writes.

`hints` are optional pointers on the first turn only (`focused_file_id`, `selected_text`). Never dump file content there. `selected_text` is a pointer clipped to 4000 characters on the client (`DocumentEditorRegistry.agentSelectedTextMaxChars`); when that happens the UI says only the start was sent. Complimentary automation notes are a different path — they are appended onto the prompt, not stuffed into `hints`.

**Clock:** the model has none, so it writes a date from memory unless the run states one. Every run carries `today` / `weekday` / `now` — the client sends the user's local day, and `_with_time_hints` in the runner fills server UTC when nothing arrived (automations have no client). Client values always win.

## Run loop (Responses API)

```
create OpenAI conversation
  → responses.create(instructions, tools, prompt+scope+hints)
  → while function_call items:
        run tools (workspace membership; reject archived writes)
        responses.create(tool results only)
  → plain-text summary
delete conversation
```

Short-term memory is the OpenAI conversation for that run only. It is dropped when the run ends. Pending reviews live in `agent_pending_reviews`.

`MAX_TOOL_ROUNDS` is 16. Finding a topic, opening a file, creating an embed and filling it costs six rounds before anything goes wrong, and a run that stops mid-search is worse than a slow one — it lands the work in the wrong place and looks random from one run to the next.

## Tools

| Tool | Behavior |
|------|----------|
| `list` | Topics, or **live** files / objects **grouped by topic** (optional `topic_id`) |
| `list_archived` | Archived files grouped by topic (optional `topic_id`). `find_file` / `open_file` can still hit an archived file by id or name; writes stay read-only |
| `find_file` | By `file_id`, or name (+ optional topic); hits include the topic name and type |
| `find_object` | By `object_id`, or type/name (+ optional topic); hits include file + topic name and type |
| `open_file` | Returns `name` + `topic` + `topic_type`, `document_plain` (agent text), `document_lines` (1-based), + `object_extras`. Archived readable. |
| `create_file` | Create an empty file in a topic (`name` + `topic_id`); returns `file_id`. Places it first in the topic. Then `open_file` + `patch_file` / `rewrite_file` to fill |
| `create_object` | Create embed + pointer (`task_list` \| `info` \| `table` \| `graph` \| `image`); returns `object_id`. **Image:** `body` is the generation prompt; the tool writes PNG bytes to the upload folder and stores `payload.url` — an empty image object is a missing prompt, not a later patch |
| `views` | `action=list` — views with named sections. `action=assign` — put a task on one view (or `view_id` 0 to remove). `section_name` `""` = Uncategorized. Task by `task_id` or `[TASK_LIST]` `object_id` + title. Membership write; typical outcome **apply**. Service: [`services/views_tool.py`](services/views_tool.py) |
| `connect` | `action=related` — info↔info map edge (`source_object_id` + `target_object_id`). `action=description` — underline `text` on a host and point it at an info. Host is `source_task_id` (task title) or `source_object_id` (info / table / task-list title). `segment_id` when the same text appears in more than one table cell. Description does not create related. Typical outcome **apply**. Service: [`services/connect_tool.py`](services/connect_tool.py) |
| `rename` | Rename a topic, file, or view, or set a topic's type. Directly applied rename results count as writes so the run commits the tool savepoint. Home and system topics cannot be renamed or retyped. Service: [`services/rename_tool.py`](services/rename_tool.py) |
| `archive_file` | Move a live file to archive. A lifecycle action, not a content edit — always applies immediately regardless of the run's `apply_mode` (`notify_only` is the one exception: no side effects). Archiving a file with an open pending review discards that review — it can never finish against a now-read-only file. Service: [`services/archive_file_tool.py`](services/archive_file_tool.py) |
| `reference` | On-demand examples from `content/production_agent/reference.md` (`agent_text` / `tools` / `all`) |
| `patch_file` | **Partial edits** with `op` add / remove / replace on `document_lines`; typical outcome **review** |
| `rewrite_file` | Full new agent text for a true whole-file rewrite; typical outcome **apply** when run allows |

**Everything the agent browses is keyed by topic name, never by a bare `topic_id`.** A file name on its own ("log", "plan") does not say what it is about, so `list files` / `list objects` / `list_archived` return `topics: [{topic_id, topic, topic_type, files: […]}]` and every `find_*` hit repeats its topic name and type. Choosing a topic is the first decision the agent makes; leaving it to guess from file names put a nutrition note in the wrong topic.

Browse helpers: [`services/browse_tools.py`](services/browse_tools.py). Create file: [`services/create_file_tool.py`](services/create_file_tool.py) + [`areas/files/services/file_ops.py`](../../features/documents/services/file_ops.py). Create object: [`services/create_object_tool.py`](services/create_object_tool.py) + shared [`create_embed.py`](../../features/embedded_items/create_embed.py). Views: [`services/views_tool.py`](services/views_tool.py). Connect: [`services/connect_tool.py`](services/connect_tool.py). `open_file` payload: [`services/open_file_tool.py`](services/open_file_tool.py). Writes: [`services/write_tools.py`](services/write_tools.py).

**Apply vs review:** the run’s `apply_mode` wins (`review` / `direct_apply` / `notify_only`). Defaults live in **one place**: [`shared/run_config.py`](../../shared/run_config.py) (`DEFAULT_MANUAL_APPLY_MODE`, `DEFAULT_AUTOMATION_APPLY_MODE`). Routes/runner/models import those — do not hardcode fallback strings. Manual **Consult** sends `apply_mode` from the FE toggle (default apply directly). A saved AI action stores its own mode. An automation `ai` step stores its own mode, default review — nobody is watching at 2am. The model does not choose the dialog. `archive_file` is the one deliberate exception: it is a file-lifecycle action, not a content edit, so it ignores `apply_mode` and always applies (`notify_only` still holds it back — that mode means no side effects at all).

The agent never sees or writes raw JSON. It reads and writes **agent text**; the [files area](../../features/documents/AREA.md) converts in both directions.

Each write tool ends in the same apply path (`patch_file` / `rewrite_file`):

1. Build new agent text (`patch_file` line edits / `rewrite_file` full text)
2. Parse agent text → v4 editor text + object payload updates (`apply_agent_text_to_file`)
3. Reject if any embed `object_id` is unknown or was dropped; reject id-less `[TABLE]` on write
4. Reject archived files
5. On `direct_apply` (and Accept via API): `commit_agent_file_apply` — promote legacy embeds → file version → `document_json` → `object_updates` → purge unreferenced embeds

`create_object` allocates a real embed id and inserts the pointer (shared with `POST /files/:id/objects`); fill content afterward with `patch_file`. **Image is the exception:** `body` is sent to `generate_image`, bytes are stored via [`shared/routes/upload.py`](../../shared/routes/upload.py) (`store_image_bytes`), and `payload.url` is set on create. An empty image already in the file (the "Add image" slot) is filled instead of adding a second embed. Patching a made-up url onto `[IMAGE]` is not how a picture is created.

## Apply modes

| Mode | Effect |
|------|--------|
| `direct_apply` | Writes immediately via `commit_agent_file_apply`, commits; response includes per-file `undo` card (old snapshot + change previews) for the FE toast |
| `review` | Rolls back speculative writes to a savepoint; upserts `agent_pending_reviews`; response includes `has_pending_review` |
| `notify_only` | Returns the new document without diff or write |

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

Service: [`services/pending_reviews.py`](services/pending_reviews.py).

## Diff logic (review mode)

Diffs are computed on **agent text**, not JSON — a JSON diff is unreadable and noisy.

```
old document_json ─┐
                   ├─ document_to_agent_text (embeds expanded) ─→ unified / hunks
new document_json ─┘
```

Tool results still include `{ diff_hunks, old_document_text, new_document_text }` for debugging. The product path is pending DB + lookalike UI. `POST /files/:id/apply-agent-text` remains for direct apply / finish.

The same `compute_diff` backs `POST /files/:id/diff`.

## Modules

| Module | Role |
|--------|------|
| [`services/runner.py`](services/runner.py) | Conversation lifecycle, tool dispatch, pending upsert after review rollback |
| [`services/pending_reviews.py`](services/pending_reviews.py) | Hunks, merge, archive copy via the [shared embed-copy service](../../features/embedded_items/clone_embed.py), finish/discard |
| [`services/write_tools.py`](services/write_tools.py) | `patch_file` / `rewrite_file`, `commit_agent_file_apply`, diff, mode resolution |
| [`services/open_file_tool.py`](services/open_file_tool.py) | `open_file` payload (agent text + extras) |
| [`services/create_file_tool.py`](services/create_file_tool.py) | Empty file in a topic, placed first |
| [`services/create_object_tool.py`](services/create_object_tool.py) | Embed + pointer; image generation |
| [`services/archive_file_tool.py`](services/archive_file_tool.py) | Move a file to archive; ignores the run's `apply_mode` (except `notify_only`) |
| [`services/views_tool.py`](services/views_tool.py) | List views/sections; assign a task to one view (or remove) |
| [`services/connect_tool.py`](services/connect_tool.py) | Related info↔info; description text→info |
| [`services/prompt.py`](services/prompt.py) | Load/seed/sync the system prompt from the DB |
| [`services/openai_service.py`](services/openai_service.py) | Responses conversation helpers + legacy chat/image helpers |
| [`routes/agent.py`](routes/agent.py) | `POST /agent/run`; apply-agent-text; pending-review routes |
| [`routes/ai_actions.py`](routes/ai_actions.py) | Saved AI actions: CRUD, bar order, run on live scope. English `name` + Hebrew `name_he` (both required). Optional `requires_user_input` / `user_input_prompt` so an automation that uses the action places complimentary input/review tasks. Scope: `topic_id` xor `topic_type_id` xor neither (all) — **bar** visibility only; the ⋯ menu lists every action. At most two actions may be scoped to one topic; those occupy extra seats 9–10 only on that topic. Template topics are never in that scope. Visiting files on Home are a frontend **bar** visibility union — the run still uses live `scope` / `hints` |
| [`services/action_bar.py`](services/action_bar.py) | Slot rules: twelve fixed seats, IDs 1–7 and 11–15 (workspace-unique among non-topic actions, keys ⌘2–⌘8 with the agent as ⌘1); extra 9–10 unique per topic (⌘9 / ⌘0). Existing shortcuts stay; the five new seats have no default shortcut. No schema migration is needed |

## Rules

- Scope is preferred context — tools authorize by workspace membership.
- Never put file bodies in the first turn; load only via tools.
- Follow-up turns send tool results only.
- Never persist agent text as the live file format.
- Never apply a partial update: if parsing produced errors, write nothing.
- `review` and `notify_only` roll back only the tool savepoint; review persists pending outside that savepoint. Automation callers own the surrounding transaction.
- Drop the OpenAI conversation when the run ends.
- Changing the agent's behavior means editing the markdown source and syncing — not hardcoding prompt text in `runner.py`.

## Known gaps (later)

- Undo for `create_object` alone / long-lived DB undo
- Rejecting a `create_object` hunk (or discarding its review) does not delete the now-orphaned embed row — it just stays unreferenced
- Two proposed changes to the **same file** in one run clobber each other in `upsert_pending_from_proposals` (last one wins) instead of merging cumulatively
- `agent_configs.tool_allowlist` is not yet honored
- `rename` under `review` (or `notify_only`) is a silent no-op: it returns before touching anything and carries no `review` payload, so a rename request made on a review-mode run neither applies nor becomes a reviewable proposal — it just vanishes with no error. Not yet reported as user-visible; noted here since `create_object` and `create_file` turned out to have the same "review-mode result carries neither `review` nor `applied`, so it never reaches `proposed_changes`" shape before being fixed.

## Sync boundary (2026-09-08)

File ORM writes participate in content_revision version checking. Concurrent stale writers fail the transaction rather than blindly overwriting another device. Bulk SQL file writes must not bypass the mapper guard.

## Transaction ownership (2026-09-12)

Tool writes run inside a savepoint: review/notify and tool errors roll back only those writes. Pending-review persistence uses a separate savepoint; storage failure returns an error rather than an empty successful review. `run_agent(commit=False)` lets automation callers commit the window, run record and reviews together. Manual callers retain the default final commit.

Topic review API: GET `/topics/:id/pending-reviews` lists pending files across the entire live topic and relevant active automation run IDs. POST `/topics/:id/review-complete` with `run_ids` acknowledges that topic only when no owned pending files remain. Ownership is tracked by review ID plus generation key; a later replacement on the same file is not deleted when an older task is dismissed.
