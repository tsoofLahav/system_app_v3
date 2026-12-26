"""Run additive workspace migrations once across hosted API and MCP workers."""
import os
from pathlib import Path
from .models import db


def ensure_guide_schema(app):
    if not (os.getenv("RENDER_SERVICE_ID") or os.getenv("RENDER") == "true"):
        return
    with app.app_context(), db.engine.begin() as conn:
        conn.exec_driver_sql("SELECT pg_advisory_xact_lock(34122601)")
        conn.exec_driver_sql("SET LOCAL lock_timeout = '10s'")
        directory = Path(__file__).resolve().parents[2] / "migrations"
        for table, script in (("system_guide_reviews", "034_system_guide.sql"),
                              ("agent_images", "035_agent_images.sql")):
            if not conn.exec_driver_sql(f"SELECT to_regclass('{table}')").scalar():
                conn.exec_driver_sql((directory / script).read_text(encoding="utf-8"))
