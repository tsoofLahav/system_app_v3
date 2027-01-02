# Development guide

**The coding agent reads this before every change.** It holds only what applies to every task; situational rules live in [`NOTES.md`](NOTES.md).

Not for the production agent — that one reads its instructions from the database (`agent_configs.system_prompt`).

---

## Checkout and release checks

1. Start in `/Users/tsoof/dev/system_app`. Verify the path with `git rev-parse --show-toplevel` and the branch and local changes with `git status -sb`. Set the working directory explicitly for each command if the session opened elsewhere. Use a separate worktree only at the user's explicit request.
2. Fetch `origin/main` before editing. Fast-forward a clean, behind local `main` with `git merge --ff-only origin/main`. Preserve local work and inspect any divergence. Never reset or discard changes to force a match.
3. Include frontend changes in the shared history. Before releasing, verify that the intended changes are committed and that `git rev-parse HEAD origin/main` prints the same commit twice after fetching. If a separate worktree was requested, integrate its intended changes into the original checkout before releasing.
4. Build macOS and iOS from the same verified commit under `/Users/tsoof/dev/system_app/system_app_front_end`. Open `ios/Runner.xcworkspace` there in Xcode. Check for local source changes before each build. Record the commit and distinguish building, installing and launching. For a desktop update, verify the installed copy at `/Users/tsoof/Desktop/Mind System.app` against the build.

## How we work

A test cycle is slow (deploy, restart, click through the app), so a wrong guess is expensive. Gather only what is relevant, then move in small, decisive steps.

1. **Read before changing** — the relevant `AREA.md`, and the [`NOTES.md`](NOTES.md) section that matches what you are touching. Not the whole tree.
2. **Ask when it is ambiguous** — if the request has two reasonable readings, ask one or two sharp questions instead of guessing.
3. **One change at a time** — the smallest set of files that does the job. Avoid large unrelated change sets.
4. **Push to `main` after backend changes** so Render redeploys and the Flutter app can be tested against the live API. Frontend-only changes need no deploy.
5. **Update the area's `AREA.md` in the same commit** — both sides if the change spans front and back.
6. **Say what changed and why, briefly** — discuss the solution, but a few sentences, not an essay. Lead with the outcome, keep the reasoning that affects a decision, and drop the rest.

When the user says “remember this”, add it to [`NOTES.md`](NOTES.md) under the matching section, with a date.

For Git status, merge and deployment checks, skip the [retired snapshots](NOTES.md#retired-git-snapshots) at their recorded revisions. Check any newer work separately.

---

## Current state

`main` contains the current System App code and the separate Flutter and Flask unit layouts. The repository name uses v3 for the application rewrite. Current file bodies use **v4 marker text**.

Use the [project structure guide](STRUCTURE.md) to find code and documentation. Record confirmed issues in the [backlog](BACKLOG.md).

**v1 reference:** behavior removed in the rewrite still exists on `origin/legacy/v1` ([GitHub](https://github.com/tsoofLahav/system_app_v3/tree/legacy/v1)). Use it when porting or recovering something lost:

```bash
git fetch origin && git checkout legacy/v1   # look
git checkout main                            # back to current work
```

---

## Architecture

Product units live in `features/` on each side. Technical mechanisms live in `infrastructure/`. Flutter composes them in `lib/app/`; Flask composes them in `application/`, with `app.py` as the deployment entry point. The HTTP contracts connect the two sides. A unit owns decisions and rules that are developed and tested together.

Start with the [architecture map](docs/architecture/system-map.html) for workflows and API contracts. The [Flutter diagram](docs/architecture/frontend-units.svg) and [Flask diagram](docs/architecture/backend-units.svg) show the dependencies within each side. The [Flutter index](system_app_front_end/STRUCTURE.md) and [Flask index](system_app_back_end/STRUCTURE.md) link to each unit's `AREA.md` and diagram.

### Where the production agent's own prompt lives

| Layer | Location |
|-------|----------|
| Git source (edit here) | [`content/production_agent/system_prompt.md`](content/production_agent/system_prompt.md) |
| Runtime | `agent_configs.system_prompt` in PostgreSQL |
| Sync (local) | `python system_app_back_end/scripts/sync_agent_prompt.py --overwrite` |
| Sync (Render) | Automatic on web boot (`RENDER=true`) via internal DB URL |

---

## All documentation

### Root

| Doc | Purpose |
|-----|---------|
| [`NOTES.md`](NOTES.md) | Situational rules: editor keyboard safety, text model, objects, layout, agent, history |
| [`CARET_AND_WRITING_FOCUS.md`](CARET_AND_WRITING_FOCUS.md) | Gathered caret, focus, and IME rules (body vs object, remount safety) |
| [`AGENTS.md`](AGENTS.md) | Monorepo entry and task routing |
| [`BACKLOG.md`](BACKLOG.md) | Known unresolved issues, grouped by area |
| [`LEGACY.md`](LEGACY.md) | How to browse and compare the pre-rewrite `legacy/v1` branch |
| [`README.md`](README.md) | Product introduction for GitHub readers |
| [`STRUCTURE.md`](STRUCTURE.md) | Internal project orientation |

### Per project

| Doc | Purpose |
|-----|---------|
| [`system_app_back_end/AGENTS.md`](system_app_back_end/AGENTS.md) | Flask layout, deploy loop, backend workflow |
| [`system_app_back_end/docs/API.md`](system_app_back_end/docs/API.md) | REST endpoint reference |
| [`system_app_back_end/STRUCTURE.md`](system_app_back_end/STRUCTURE.md) | Flask unit index and rules |
| [`system_app_front_end/AGENTS.md`](system_app_front_end/AGENTS.md) | Frontend workflow and guardrails |
| [`system_app_front_end/README.md`](system_app_front_end/README.md) | Flutter client setup and run |
| [`system_app_front_end/STRUCTURE.md`](system_app_front_end/STRUCTURE.md) | Flutter component structure and unit index |

### Deep dives (frontend)

| Doc | Purpose |
|-----|---------|
| [`DOCUMENT_TEXT.md`](system_app_front_end/lib/features/documents/editor/DOCUMENT_TEXT.md) | v4 marker text as the file source of truth |
| [`FLUENT_TEXT.md`](system_app_front_end/lib/features/documents/editor/FLUENT_TEXT.md) | One continuous text with embedded objects — caret, move, delete |
| [`RICH_TEXT.md`](system_app_front_end/lib/features/documents/rich_text/RICH_TEXT.md) | Inline formatting (bold, italic, underline, size) |
| [`RTL.md`](system_app_front_end/lib/features/documents/rich_text/rtl/RTL.md) | Caret and direction policy for Hebrew text |
| [`BILINGUAL.md`](system_app_front_end/lib/infrastructure/localization/BILINGUAL.md) | Building UI that works in both English and Hebrew |
| [`system_app_front_end/lib/infrastructure/localization/README.md`](system_app_front_end/lib/infrastructure/localization/README.md) | Where user-facing strings live |

### Content and tooling

| Doc | Purpose |
|-----|---------|
| [`content/README.md`](content/README.md) | DB-bound content — edited in git, synced into PostgreSQL |
| [`content/production_agent/system_prompt.md`](content/production_agent/system_prompt.md) | The production agent's standing instructions |
| [`content/production_agent/reference.md`](content/production_agent/reference.md) | Tool descriptions and examples for the production agent |
| [`docs/canvases/README.md`](docs/canvases/README.md) | Versioned snapshots of the Cursor canvases |

## One user caret — every implementation

All features must treat the document body and object fields as **one writing surface with one user caret/selection**. Moving into an object, out of it, between its fields, or to another file transfers ownership and clears the previous caret/mark as an action target. AI hints, formatting, clipboard and shortcuts must use that same current location; a stale body caret, object pointer or previous menu selection must never win. Opening chrome or a dialog may freeze the current target for that action, but does not create a second writing caret. Follow [caret ownership](CARET_AND_WRITING_FOCUS.md) and [keyboard safety](NOTES.md#editor-keyboard-safety).
