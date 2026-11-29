from datetime import datetime, timedelta

from flask import current_app, jsonify, request
from sqlalchemy.exc import OperationalError, ProgrammingError
from sqlalchemy.orm.exc import StaleDataError
from werkzeug.exceptions import HTTPException

from infrastructure.persistence.models import db


def parse_datetime(value):
    if value is None:
        return None
    if isinstance(value, datetime):
        return value
    if isinstance(value, str):
        return datetime.fromisoformat(value.replace("Z", "+00:00"))
    raise ValueError("Invalid datetime value")


def get_or_404(model, item_id):
    item = db.session.get(model, item_id)
    if item is None:
        from flask import abort

        abort(404, description=f"{model.__name__} not found")
    return item


def include_archived():
    return request.args.get("include_archived", "").lower() in {
        "1",
        "true",
        "yes",
    }


def active_query(model):
    query = model.query
    if not include_archived() and hasattr(model, "archived_at"):
        query = query.filter(model.archived_at.is_(None))
    return query


def apply_updates(instance, data, allowed_fields, datetime_fields=None):
    datetime_fields = datetime_fields or set()
    for field in allowed_fields:
        if field not in data:
            continue
        value = data[field]
        if field in datetime_fields:
            value = parse_datetime(value)
        setattr(instance, field, value)


def register_error_handlers(app):
    @app.errorhandler(StaleDataError)
    def handle_stale_write(error):
        db.session.rollback()
        body = {"error": "revision conflict"}
        file_id = (request.view_args or {}).get("file_id")
        if file_id is not None:
            from infrastructure.persistence.models import File
            file = db.session.get(File, file_id)
            if file is not None:
                body["file"] = file.to_dict()
        task_id = (request.view_args or {}).get("task_id")
        if task_id is not None:
            from infrastructure.persistence.models import Task
            task = db.session.get(Task, task_id)
            if task is not None:
                body["task"] = task.to_dict()
        return jsonify(body), 409

    @app.errorhandler(HTTPException)
    def handle_http_exception(error):
        response = jsonify({"error": error.description})
        response.status_code = error.code
        return response

    @app.errorhandler(ValueError)
    def handle_value_error(error):
        response = jsonify({"error": str(error)})
        response.status_code = 400
        return response

    @app.errorhandler(Exception)
    def handle_unexpected_error(error):
        db.session.rollback()
        current_app.logger.exception("Unhandled error: %s", error)
        response = jsonify({"error": "Internal server error"})
        response.status_code = 500
        return response
