# System App project structure

System App organizes work as **Workspace → Topic → File**. A file stores continuous v4 marker text and references embedded records. Task views reference the same task records shown in documents. AI actions and scheduled automations work on the same workspace data.

## Code and content

- [Flutter](system_app_front_end/STRUCTURE.md) owns the macOS and iOS client. Product units, shared infrastructure and application composition each have a defined location.
- [Flask](system_app_back_end/STRUCTURE.md) owns the API, PostgreSQL persistence and scheduled execution. Its product units have their own boundaries.
- [Production agent content](content/README.md) holds the standing prompt and other versioned content synced to the backend.
- [Architecture map](docs/architecture/system-map.html) connects the two sides and traces workflows to code. The [Flutter diagram](docs/architecture/frontend-units.svg) and [Flask diagram](docs/architecture/backend-units.svg) show unit dependencies.

## Where to find details

- The per-side guides link to each unit's `AREA.md` and architecture diagram. Start there to find the owner of a behavior.
- [Development](DEVELOPMENT.md) covers verification and deployment. [Backlog](BACKLOG.md) tracks project work and confirmed issues.
- [README](README.md) introduces the product to GitHub readers.
