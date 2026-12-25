"""Run the additive guide migration once across hosted API and MCP workers."""
import os
from pathlib import Path
from .models import db


def ensure_guide_schema(app):
    if not (os.getenv("RENDER_SERVICE_ID") or os.getenv("RENDER") == "true"):
        return
    with app.app_context(), db.engine.begin() as conn:
        conn.exec_driver_sql("SELECT pg_advisory_xact_lock(34122601)")
        if conn.exec_driver_sql("SELECT to_regclass('system_guide_reviews')").scalar():
            return
        conn.exec_driver_sql("SET LOCAL lock_timeout = '10s'")
        path = Path(__file__).resolve().parents[2] / "migrations/034_system_guide.sql"
        conn.exec_driver_sql(path.read_text(encoding="utf-8"))
