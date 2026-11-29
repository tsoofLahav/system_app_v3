# system_app Frontend Guide

Read [`../DEVELOPMENT.md`](../DEVELOPMENT.md) first for v3 status and the unit map, then [`../AGENTS.md`](../AGENTS.md) for monorepo orientation.

## Code map

Use the [Flutter code map](lib/README.md) to find the owning unit. Product behavior lives in `lib/features/`, reusable technical mechanisms in `lib/infrastructure/`, and application composition in `lib/app/`.

## Operating model

1. Read the relevant `AREA.md`.
2. Change the code.
3. Update that `AREA.md` in the same commit — and its backend twin if the behavior spans both.

Keep exactly one source of truth per behavior. Replace stale lines rather than appending.

## Other docs

| Topic | Doc |
|-------|-----|
| Rich text span invariants | [`lib/features/documents/rich_text/RICH_TEXT.md`](lib/features/documents/rich_text/RICH_TEXT.md) |
| Bilingual / RTL | [`lib/infrastructure/localization/BILINGUAL.md`](lib/infrastructure/localization/BILINGUAL.md) |
| Backend API | [`../system_app_back_end/docs/API.md`](../system_app_back_end/docs/API.md) |
| Product principles (read-only) | [`../CONSTITUTION.md`](../CONSTITUTION.md) |

## Local run

```bash
cd system_app_front_end
flutter pub get
flutter run -d macos
```
