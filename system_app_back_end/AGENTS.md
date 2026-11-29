# system_app — Backend Guide

Read [`../DEVELOPMENT.md`](../DEVELOPMENT.md) first for v3 status, the deploy loop, and the unit map.

**Deploy for testing:** after any backend change, commit and **push to `main`** so Render redeploys.

## Code map

Use the [Flask code map](areas/README.md) to find the owning unit. Read its `AREA.md` before changing it, and update its documentation in the same commit.

- `features/` contains product rules and endpoints.
- `infrastructure/` contains provider adapters and shared mechanisms.
- `application/` connects units at startup. `app.py`, `config.py`, and `gunicorn.conf.py` remain deployment entry points.
- `scripts/`, `migrations/`, and `tests/` retain their operational locations.

## Tech stack

| Layer | Choice |
|-------|--------|
| Framework | Flask 3 |
| ORM | Flask-SQLAlchemy / SQLAlchemy 2 |
| Database | PostgreSQL on Render |
| Production server | gunicorn (`Procfile` + `gunicorn.conf.py`, 2 workers) |
| Image storage | Local disk (`/var/data/uploads` on Render) |

No authentication — do not add it unless asked.

## Conventions

**Adding an endpoint**

1. Extend the model in `infrastructure/persistence/models.py` with a `to_dict()` when needed.
2. Add or extend a blueprint in the owning feature.
3. Register it in [`application/registration.py`](application/registration.py).
4. Use [`infrastructure/http/helpers.py`](infrastructure/http/helpers.py): `get_or_404`, `apply_updates`, `parse_datetime`.

**Serialization** — every model returns JSON-safe primitives via `to_dict()`. Never return SQLAlchemy objects.

**PATCH** — partial updates only. Omitted fields are unchanged; send `null` to clear.

**Errors** — registered in `infrastructure/http/helpers.py`: `HTTPException` keeps its status, `ValueError` → 400, anything else → 500 with rollback. Never expose stack traces.

**Naming** — the `File` model shadows nothing in Python but is easy to confuse; always `from infrastructure.persistence.models import File`.

## What to avoid

- Do not modify [`../CONSTITUTION.md`](../CONSTITUTION.md).
- Do not add authentication unless asked.
- Do not call `db.create_all()` — schema is applied via `migrations/`.
- Do not duplicate task state anywhere; views reference tasks.
- Do not store uploaded image bytes in PostgreSQL.
- Do not commit secrets; `DATABASE_URL` comes from the environment.

## Verification

```bash
python -m pytest            # from system_app_back_end/
curl http://localhost:5001/health
```

Endpoint reference: [`docs/API.md`](docs/API.md)
