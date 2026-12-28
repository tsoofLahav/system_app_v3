from datetime import datetime

from flask_sqlalchemy import SQLAlchemy
from sqlalchemy.dialects.postgresql import JSONB

from application.run_config import DEFAULT_MANUAL_APPLY_MODE

db = SQLAlchemy()


def _iso(dt):
    return dt.isoformat() if dt else None


class Workspace(db.Model):
    __tablename__ = "workspaces"

    id = db.Column(db.Integer, primary_key=True)
    name = db.Column(db.Text, nullable=False)
    created_at = db.Column(db.DateTime, default=datetime.utcnow)
    home_visit_file_ids = db.Column(JSONB, nullable=False, default=list)
    home_canvas_file_ids = db.Column(JSONB, nullable=False, default=list)
    revision = db.Column(db.Integer, nullable=False, default=1)
    __mapper_args__ = {"version_id_col": revision}


    def to_dict(self):
        return {
            "id": self.id,
            "name": self.name,
            "created_at": _iso(self.created_at),
            "home_visit_file_ids": list(self.home_visit_file_ids or []),
            "home_canvas_file_ids": list(self.home_canvas_file_ids or []),
        }


class WriteReceipt(db.Model):
    __tablename__ = "write_receipts"

    workspace_id = db.Column(
        db.Integer, db.ForeignKey("workspaces.id", ondelete="CASCADE"), primary_key=True
    )
    resource = db.Column(db.Text, primary_key=True)
    operation_id = db.Column(db.String(32), primary_key=True)
    request_hash = db.Column(db.String(64), nullable=False)
    response = db.Column(JSONB, nullable=False)


class Topic(db.Model):
    __tablename__ = "topics"

    id = db.Column(db.Integer, primary_key=True)
    workspace_id = db.Column(db.Integer, db.ForeignKey("workspaces.id"), nullable=False)
    name = db.Column(db.Text, nullable=False)
    icon = db.Column(db.Text)
    color = db.Column(db.Text)
    order_index = db.Column(db.Integer, nullable=False, default=0)
    file_layout = db.Column(db.Text, nullable=False, default="auto")
    topic_type_id = db.Column(db.Integer, db.ForeignKey("topic_types.id"))
    is_template = db.Column(db.Boolean, nullable=False, default=False)
    is_system = db.Column(db.Boolean, nullable=False, default=False)
    archived_at = db.Column(db.DateTime)
    created_at = db.Column(db.DateTime, default=datetime.utcnow)

    def to_dict(self):
        return {
            "id": self.id,
            "workspace_id": self.workspace_id,
            "name": self.name,
            "icon": self.icon,
            "color": self.color,
            "order_index": self.order_index,
            "file_layout": self.file_layout or "auto",
            "topic_type_id": self.topic_type_id,
            "is_template": bool(self.is_template),
            "is_system": bool(self.is_system),
            "archived_at": _iso(self.archived_at),
            "created_at": _iso(self.created_at),
        }


class TopicType(db.Model):
    """A user-defined kind of topic: name, optional template, related actions."""

    __tablename__ = "topic_types"

    id = db.Column(db.Integer, primary_key=True)
    workspace_id = db.Column(db.Integer, db.ForeignKey("workspaces.id"), nullable=False)
    name = db.Column(db.Text, nullable=False)
    purpose = db.Column(db.Text, nullable=False, default="")
    purpose_revision = db.Column(db.Integer, nullable=False, default=1)
    name_he = db.Column(db.Text)
    order_index = db.Column(db.Integer, nullable=False, default=0)
    template_topic_id = db.Column(db.Integer, db.ForeignKey("topics.id"))

    def to_dict(self):
        return {
            "id": self.id,
            "workspace_id": self.workspace_id,
            "name": self.name,
            "name_he": self.name_he or "",
            "purpose": self.purpose or "",
            "purpose_revision": self.purpose_revision or 1,
            "order_index": self.order_index,
            "template_topic_id": self.template_topic_id,
        }


class File(db.Model):
    __tablename__ = "files"

    id = db.Column(db.Integer, primary_key=True)
    topic_id = db.Column(db.Integer, db.ForeignKey("topics.id"), nullable=False)
    name = db.Column(db.Text, nullable=False)
    document_json = db.Column(db.Text, nullable=False, default="")
    # Bumps on every document_json write. PATCH with a stale base_revision → 409.
    content_revision = db.Column(db.Integer, nullable=False, default=1)
    # SQLAlchemy includes the observed revision in UPDATE/DELETE predicates.
    # This guards all ORM writers, including agent and automation transactions.
    __mapper_args__ = {"version_id_col": content_revision}
    order_index = db.Column(db.Integer, nullable=False, default=0)
    meta = db.Column(JSONB, nullable=False, default=dict)
    archived_at = db.Column(db.DateTime)
    created_at = db.Column(db.DateTime, default=datetime.utcnow)

    def to_dict(self, *, include_document: bool = True):
        data = {
            "id": self.id,
            "topic_id": self.topic_id,
            "name": self.name,
            "order_index": self.order_index,
            "content_revision": int(self.content_revision or 1),
            "meta": self.meta if self.meta is not None else {},
            "archived_at": _iso(self.archived_at),
            "created_at": _iso(self.created_at),
        }
        if include_document:
            # Serve editor text (v4). Legacy v3 JSON is migrated in the response
            # (spans dropped); next save persists the text form.
            from features.documents.services.document_marker_text import (
                ensure_editor_text,
                is_editor_text,
            )

            raw = self.document_json or ""
            data["document_json"] = (
                raw if is_editor_text(raw) else ensure_editor_text(raw)
            )
        return data


class TaskList(db.Model):
    __tablename__ = "task_lists"

    id = db.Column(db.Integer, primary_key=True)
    title = db.Column(db.Text, nullable=False, default="")
    created_at = db.Column(db.DateTime, default=datetime.utcnow)

    def to_dict(self):
        return {
            "id": self.id,
            "title": self.title or "",
            "created_at": _iso(self.created_at),
        }


class Task(db.Model):
    __tablename__ = "tasks"

    id = db.Column(db.Integer, primary_key=True)
    task_list_id = db.Column(db.Integer, db.ForeignKey("task_lists.id"))
    title = db.Column(db.Text, nullable=False)
    status = db.Column(db.Text, nullable=False, default="active")
    due_date = db.Column(db.DateTime)
    list_order_index = db.Column(db.Integer, nullable=False, default=0)
    archived_at = db.Column(db.DateTime)
    created_at = db.Column(db.DateTime, default=datetime.utcnow)
    source_automation_id = db.Column(db.Integer, db.ForeignKey("automations.id"))
    complimentary_role = db.Column(db.Text)
    complimentary_cycle = db.Column(JSONB, nullable=False, default=dict)
    creation_key = db.Column(db.Text, unique=True)
    revision = db.Column(db.Integer, nullable=False, default=1)
    __mapper_args__ = {"version_id_col": revision}

    title_spans = db.Column(JSONB, nullable=False, default=list)

    def to_dict(self):
        from features.embedded_items.object_graph import description_link_dicts_for_task

        return {
            "id": self.id,
            "revision": int(self.revision or 1),
            "task_list_id": self.task_list_id,
            "title": self.title,
            "status": self.status,
            "due_date": _iso(self.due_date),
            "list_order_index": self.list_order_index,
            "archived_at": _iso(self.archived_at),
            "created_at": _iso(self.created_at),
            "source_automation_id": self.source_automation_id,
            "complimentary_role": self.complimentary_role,
            "complimentary_cycle": (
                self.complimentary_cycle if self.complimentary_cycle is not None else {}
            ),
            "title_spans": self.title_spans if self.title_spans is not None else [],
            "description_links": description_link_dicts_for_task(self.id),
        }


class SkippedTask(db.Model):
    """Immutable occurrence history; snapshot IDs survive source deletion."""
    __tablename__ = "skipped_tasks"
    __table_args__ = (
        db.UniqueConstraint("automation_id", "window_opened_at", "task_id",
                            name="uq_skipped_task_occurrence"),
        db.Index("ix_skipped_tasks_workspace_task_time", "workspace_id", "task_id", "skipped_at"),
        db.Index("ix_skipped_tasks_workspace_topic_time", "workspace_id", "topic_id", "skipped_at"),
    )
    id = db.Column(db.Integer, primary_key=True)
    workspace_id = db.Column(db.Integer, nullable=False)
    task_id = db.Column(db.Integer, nullable=False)
    task_title = db.Column(db.Text, nullable=False)
    topic_id = db.Column(db.Integer)
    topic_name = db.Column(db.Text)
    task_list_id = db.Column(db.Integer)
    task_list_title = db.Column(db.Text)
    view_id = db.Column(db.Integer, nullable=False)
    view_name = db.Column(db.Text, nullable=False)
    section_key = db.Column(db.Text, nullable=False)
    section_name = db.Column(db.Text, nullable=False)
    automation_id = db.Column(db.Integer, nullable=False)
    window_opened_at = db.Column(db.DateTime, nullable=False)
    skipped_at = db.Column(db.DateTime, nullable=False, default=datetime.utcnow)

    def to_dict(self):
        return {column.name: (_iso(getattr(self, column.name))
                if isinstance(column.type, db.DateTime) else getattr(self, column.name))
                for column in self.__table__.columns}


class InformationPiece(db.Model):
    __tablename__ = "information_pieces"
    content_revision = db.Column(db.Integer, nullable=False, default=1)
    __mapper_args__ = {"version_id_col": content_revision}

    id = db.Column(db.Integer, primary_key=True)
    title = db.Column(db.Text, nullable=False, default="")
    body = db.Column(db.Text, nullable=False, default="")
    metadata_ = db.Column("metadata", JSONB, nullable=False, default=dict)
    archived_at = db.Column(db.DateTime)
    created_at = db.Column(db.DateTime, default=datetime.utcnow)

    def to_dict(self):
        return {
            "id": self.id,
            "content_revision": self.content_revision,
            "title": self.title,
            "body": self.body or "",
            "metadata": self.metadata_ if self.metadata_ is not None else {},
            "archived_at": _iso(self.archived_at),
            "created_at": _iso(self.created_at),
        }


class ObjectEmbed(db.Model):
    __tablename__ = "objects"

    id = db.Column(db.Integer, primary_key=True)
    file_id = db.Column(db.Integer, db.ForeignKey("files.id"), nullable=False)
    type = db.Column(db.Text, nullable=False)
    task_list_id = db.Column(db.Integer, db.ForeignKey("task_lists.id"))
    information_id = db.Column(db.Integer, db.ForeignKey("information_pieces.id"))
    payload = db.Column(JSONB, nullable=False, default=dict)
    anchor = db.Column(JSONB, nullable=False, default=dict)
    sort_key = db.Column(db.Integer, nullable=False, default=0)
    diagram_x = db.Column(db.Float)
    diagram_y = db.Column(db.Float)
    created_at = db.Column(db.DateTime, default=datetime.utcnow)

    def to_dict(self, *, task_list=None, tasks=None, information=None):
        data = {
            "id": self.id,
            "file_id": self.file_id,
            "type": self.type,
            "task_list_id": self.task_list_id,
            "information_id": self.information_id,
            "payload": self.payload if self.payload is not None else {},
            "anchor": self.anchor if self.anchor is not None else {},
            "sort_key": self.sort_key,
            "diagram_x": self.diagram_x,
            "diagram_y": self.diagram_y,
            "created_at": _iso(self.created_at),
        }
        if task_list is not None:
            data["task_list"] = (
                task_list if isinstance(task_list, dict) else task_list.to_dict()
            )
        if tasks is not None:
            data["tasks"] = [
                t if isinstance(t, dict) else t.to_dict() for t in tasks
            ]
        if information is not None:
            data["information"] = (
                information
                if isinstance(information, dict)
                else information.to_dict()
            )
        return data


class Tag(db.Model):
    __tablename__ = "tags"

    id = db.Column(db.Integer, primary_key=True)
    workspace_id = db.Column(db.Integer, db.ForeignKey("workspaces.id"), nullable=False)
    name = db.Column(db.Text, nullable=False)
    color = db.Column(db.Text)
    icon = db.Column(db.Text)
    created_at = db.Column(db.DateTime, default=datetime.utcnow)

    def to_dict(self):
        return {
            "id": self.id,
            "workspace_id": self.workspace_id,
            "name": self.name,
            "color": self.color,
            "icon": self.icon,
            "created_at": _iso(self.created_at),
        }


class EntityTag(db.Model):
    __tablename__ = "entity_tags"

    id = db.Column(db.Integer, primary_key=True)
    tag_id = db.Column(db.Integer, db.ForeignKey("tags.id"), nullable=False)
    entity_type = db.Column(db.Text, nullable=False)
    entity_id = db.Column(db.Integer, nullable=False)
    created_at = db.Column(db.DateTime, default=datetime.utcnow)

    def to_dict(self):
        return {
            "id": self.id,
            "tag_id": self.tag_id,
            "entity_type": self.entity_type,
            "entity_id": self.entity_id,
            "created_at": _iso(self.created_at),
        }


class Link(db.Model):
    __tablename__ = "links"

    id = db.Column(db.Integer, primary_key=True)
    workspace_id = db.Column(db.Integer, db.ForeignKey("workspaces.id"), nullable=False)
    source_type = db.Column(db.Text, nullable=False)
    source_id = db.Column(db.Integer, nullable=False)
    target_type = db.Column(db.Text, nullable=False)
    target_id = db.Column(db.Integer, nullable=False)
    kind = db.Column(db.Text, nullable=False, default="related")
    anchor = db.Column(JSONB)
    label = db.Column(db.Text)
    created_at = db.Column(db.DateTime, default=datetime.utcnow)

    def to_dict(self):
        return {
            "id": self.id,
            "workspace_id": self.workspace_id,
            "source_type": self.source_type,
            "source_id": self.source_id,
            "target_type": self.target_type,
            "target_id": self.target_id,
            "kind": self.kind or "related",
            "anchor": self.anchor if self.anchor is not None else None,
            "label": self.label,
            "created_at": _iso(self.created_at),
        }


class View(db.Model):
    __tablename__ = "views"

    id = db.Column(db.Integer, primary_key=True)
    workspace_id = db.Column(db.Integer, db.ForeignKey("workspaces.id"), nullable=False)
    name = db.Column(db.Text, nullable=False)
    layout_config = db.Column(JSONB, nullable=False, default=dict)
    order_index = db.Column(db.Integer, nullable=False, default=0)
    archived_at = db.Column(db.DateTime)
    created_at = db.Column(db.DateTime, default=datetime.utcnow)

    def to_dict(self):
        return {
            "id": self.id,
            "workspace_id": self.workspace_id,
            "name": self.name,
            "layout_config": self.layout_config if self.layout_config is not None else {},
            "order_index": self.order_index,
            "archived_at": _iso(self.archived_at),
            "created_at": _iso(self.created_at),
        }


class ViewTaskMembership(db.Model):
    __tablename__ = "view_task_memberships"

    id = db.Column(db.Integer, primary_key=True)
    view_id = db.Column(db.Integer, db.ForeignKey("views.id"), nullable=False)
    task_id = db.Column(db.Integer, db.ForeignKey("tasks.id"))
    section_name = db.Column(db.Text)
    order_index = db.Column(db.Integer, nullable=False, default=0)
    topic_order_index = db.Column(db.Integer, nullable=False, default=0)
    section_flag = db.Column(db.Text)
    topic_key = db.Column(db.Text)
    created_at = db.Column(db.DateTime, default=datetime.utcnow)

    def to_dict(self):
        return {
            "id": self.id,
            "view_id": self.view_id,
            "task_id": self.task_id,
            "section_name": self.section_name,
            "order_index": self.order_index,
            "topic_order_index": self.topic_order_index,
            "section_flag": self.section_flag,
            "topic_key": self.topic_key,
            "created_at": _iso(self.created_at),
        }


class AiAction(db.Model):
    """A prompt on a button. Not an automation — see `Automation` below.

    It still runs on whatever is open. Scope only decides whether the button
    is offered: both ids null = every topic; `topic_type_id` = that type;
    `topic_id` = that topic. Visiting files on Home also surface matching
    actions.
    """

    __tablename__ = "ai_actions"

    id = db.Column(db.Integer, primary_key=True)
    workspace_id = db.Column(db.Integer, db.ForeignKey("workspaces.id"), nullable=False)
    name = db.Column(db.Text, nullable=False)
    purpose = db.Column(db.Text, nullable=False, default="")
    purpose_revision = db.Column(db.Integer, nullable=False, default=1)
    name_he = db.Column(db.Text)
    prompt = db.Column(db.Text, nullable=False, default="")
    model = db.Column(db.Text, nullable=False, default="")
    apply_mode = db.Column(db.Text, nullable=False, default=DEFAULT_MANUAL_APPLY_MODE)
    icon = db.Column(db.Text, nullable=False, default="")
    # 1..7 = fixed AI-bar seat (unique among non-topic actions; keys ⌘2–⌘8).
    # 9..10 = extra seats unique per topic (⌘9 / ⌘0). NULL = actions menu.
    # extra seats unique per topic. NULL = actions menu.
    bar_slot = db.Column(db.Integer)
    topic_type_id = db.Column(db.Integer, db.ForeignKey("topic_types.id"))
    topic_id = db.Column(db.Integer, db.ForeignKey("topics.id"))
    requires_user_input = db.Column(db.Boolean, nullable=False, default=False)
    user_input_prompt = db.Column(db.Text)
    created_at = db.Column(db.DateTime, default=datetime.utcnow)
    updated_at = db.Column(
        db.DateTime, default=datetime.utcnow, onupdate=datetime.utcnow
    )

    def to_dict(self):
        return {
            "id": self.id,
            "workspace_id": self.workspace_id,
            "name": self.name,
            "name_he": self.name_he or "",
            "purpose": self.purpose or "",
            "purpose_revision": self.purpose_revision or 1,
            "prompt": self.prompt or "",
            "model": self.model or "",
            "apply_mode": self.apply_mode,
            "icon": self.icon or "",
            "bar_slot": self.bar_slot,
            "topic_type_id": self.topic_type_id,
            "topic_id": self.topic_id,
            "requires_user_input": bool(self.requires_user_input),
            "user_input_prompt": self.user_input_prompt or "",
            "created_at": _iso(self.created_at),
            "updated_at": _iso(self.updated_at),
        }


class Automation(db.Model):
    """A scope, a trigger, and an ordered series of steps.

    `steps` is the work: each entry is `{"kind": …}` plus its own parameters,
    and an `ai` step carries its own `apply_mode`, so one step can leave a diff
    to review while the next writes straight through.
    """

    __tablename__ = "automations"

    id = db.Column(db.Integer, primary_key=True)
    workspace_id = db.Column(db.Integer, db.ForeignKey("workspaces.id"), nullable=False)
    name = db.Column(db.Text, nullable=False)
    purpose = db.Column(db.Text, nullable=False, default="")
    purpose_revision = db.Column(db.Integer, nullable=False, default=1)
    name_he = db.Column(db.Text)
    trigger = db.Column(JSONB, nullable=False, default=dict)
    scope = db.Column(JSONB, nullable=False, default=dict)
    steps = db.Column(JSONB, nullable=False, default=list)
    schedule = db.Column(db.Text)
    timezone = db.Column(db.Text, nullable=False, default="Asia/Jerusalem")
    enabled = db.Column(db.Boolean, nullable=False, default=True)
    last_run_at = db.Column(db.DateTime)
    next_run_at = db.Column(db.DateTime)
    kind = db.Column(db.Text, nullable=False, default="standard")
    view_id = db.Column(db.Integer, db.ForeignKey("views.id"))
    section_key = db.Column(db.Text)
    window_duration_minutes = db.Column(db.Integer)
    window_opened_at = db.Column(db.DateTime)
    window_closes_at = db.Column(db.DateTime)
    pending_clear = db.Column(JSONB)
    pending_user_input = db.Column(JSONB)
    created_at = db.Column(db.DateTime, default=datetime.utcnow)
    updated_at = db.Column(
        db.DateTime, default=datetime.utcnow, onupdate=datetime.utcnow
    )

    def to_dict(self):
        return {
            "id": self.id,
            "workspace_id": self.workspace_id,
            "name": self.name,
            "name_he": self.name_he or "",
            "purpose": self.purpose or "",
            "purpose_revision": self.purpose_revision or 1,
            "trigger": self.trigger if self.trigger is not None else {},
            "scope": self.scope if self.scope is not None else {},
            "steps": self.steps if self.steps is not None else [],
            "schedule": self.schedule,
            "timezone": self.timezone,
            "enabled": self.enabled,
            "last_run_at": _iso(self.last_run_at),
            "next_run_at": _iso(self.next_run_at),
            "kind": self.kind or "standard",
            "view_id": self.view_id,
            "section_key": self.section_key,
            "window_duration_minutes": self.window_duration_minutes,
            "window_opened_at": _iso(self.window_opened_at),
            "window_closes_at": _iso(self.window_closes_at),
            "pending_clear": self.pending_clear,
            "pending_user_input": (
                self.pending_user_input if self.pending_user_input is not None else None
            ),
            "created_at": _iso(self.created_at),
            "updated_at": _iso(self.updated_at),
        }


class AutomationRun(db.Model):
    __tablename__ = "automation_runs"

    id = db.Column(db.Integer, primary_key=True)
    automation_id = db.Column(db.Integer, db.ForeignKey("automations.id"), nullable=False)
    status = db.Column(db.Text, nullable=False)
    trigger_source = db.Column(db.Text, nullable=False, default="schedule")
    event_context = db.Column(JSONB, nullable=False, default=dict)
    started_at = db.Column(db.DateTime, default=datetime.utcnow)
    finished_at = db.Column(db.DateTime)
    result = db.Column(JSONB, nullable=False, default=dict)
    error = db.Column(db.Text)

    def to_dict(self):
        return {
            "id": self.id,
            "automation_id": self.automation_id,
            "status": self.status,
            "trigger_source": self.trigger_source,
            "event_context": self.event_context if self.event_context is not None else {},
            "started_at": _iso(self.started_at),
            "finished_at": _iso(self.finished_at),
            "result": self.result if self.result is not None else {},
            "error": self.error,
        }


class FileVersion(db.Model):
    __tablename__ = "file_versions"

    id = db.Column(db.Integer, primary_key=True)
    file_id = db.Column(db.Integer, db.ForeignKey("files.id"), nullable=False)
    body = db.Column(db.Text, nullable=False)
    source = db.Column(db.Text, nullable=False)
    created_at = db.Column(db.DateTime, default=datetime.utcnow)

    def to_dict(self):
        return {
            "id": self.id,
            "file_id": self.file_id,
            "body": self.body,
            "source": self.source,
            "created_at": _iso(self.created_at),
        }


class AgentConfig(db.Model):
    __tablename__ = "agent_configs"

    id = db.Column(db.Integer, primary_key=True)
    workspace_id = db.Column(db.Integer, db.ForeignKey("workspaces.id"), nullable=False)
    name = db.Column(db.Text, nullable=False, default="default")
    # Empty means "whatever the deployment runs" (config.OPENAI_MODEL). A value
    # here is a deliberate per-workspace override and outranks the environment.
    model = db.Column(db.Text, nullable=False, default="")
    system_prompt = db.Column(db.Text, nullable=False, default="")
    tool_allowlist = db.Column(JSONB, nullable=False, default=list)
    created_at = db.Column(db.DateTime, default=datetime.utcnow)
    updated_at = db.Column(
        db.DateTime, default=datetime.utcnow, onupdate=datetime.utcnow
    )

    def to_dict(self):
        return {
            "id": self.id,
            "workspace_id": self.workspace_id,
            "name": self.name,
            "model": self.model,
            "system_prompt": self.system_prompt or "",
            "tool_allowlist": self.tool_allowlist if self.tool_allowlist is not None else [],
            "created_at": _iso(self.created_at),
            "updated_at": _iso(self.updated_at),
        }


class AgentPendingReview(db.Model):
    __tablename__ = "agent_pending_reviews"

    id = db.Column(db.Integer, primary_key=True)
    workspace_id = db.Column(db.Integer, db.ForeignKey("workspaces.id"), nullable=False)
    topic_id = db.Column(db.Integer, db.ForeignKey("topics.id"), nullable=False)
    file_id = db.Column(db.Integer, db.ForeignKey("files.id"), nullable=True, unique=True)
    run_key = db.Column(db.Text, nullable=False, default="")
    old_agent_text = db.Column(db.Text, nullable=False, default="")
    new_agent_text = db.Column(db.Text, nullable=False, default="")
    old_document_json = db.Column(db.Text, nullable=False, default="")
    new_document_json = db.Column(db.Text, nullable=False, default="")
    object_updates = db.Column(JSONB, nullable=False, default=dict)
    lifecycle = db.Column(JSONB, nullable=False, default=dict)
    tool = db.Column(db.Text, nullable=False, default="patch_file")
    created_at = db.Column(db.DateTime, default=datetime.utcnow)

    def to_dict(self):
        return {
            "id": self.id,
            "workspace_id": self.workspace_id,
            "topic_id": self.topic_id,
            "file_id": self.file_id,
            "run_key": self.run_key or "",
            "old_agent_text": self.old_agent_text or "",
            "new_agent_text": self.new_agent_text or "",
            "old_document_json": self.old_document_json or "",
            "new_document_json": self.new_document_json or "",
            "object_updates": self.object_updates if self.object_updates is not None else {},
            "lifecycle": self.lifecycle or {},
            "tool": self.tool or "patch_file",
            "created_at": _iso(self.created_at),
        }


class PushDevice(db.Model):
    """One installation follows exactly one presentation workspace at a time."""
    __tablename__ = "push_devices"
    id = db.Column(db.Integer, primary_key=True)
    installation_id = db.Column(db.String(36), unique=True, nullable=False)
    workspace_id = db.Column(db.Integer, db.ForeignKey("workspaces.id", ondelete="CASCADE"), nullable=False, index=True)
    token = db.Column(db.Text, nullable=False)
    environment = db.Column(db.String(10), nullable=False)
    language = db.Column(db.String(2), nullable=False, default="en")
    active = db.Column(db.Boolean, nullable=False, default=True)
    last_keys = db.Column(JSONB, nullable=False, default=list)
    last_badge = db.Column(db.Integer, nullable=False, default=-1)
    updated_at = db.Column(db.DateTime, nullable=False, default=datetime.utcnow)

    def to_dict(self):
        return {"active": self.active, "workspace_id": self.workspace_id}


class OrderedInformation:
    id = db.Column(db.Integer, primary_key=True)
    order_index = db.Column(db.Integer, nullable=False, default=0)
    created_at = db.Column(db.DateTime, default=datetime.utcnow)
    updated_at = db.Column(db.DateTime, default=datetime.utcnow, onupdate=datetime.utcnow)


class InformationBoard(OrderedInformation, db.Model):
    __tablename__ = "information_boards"
    workspace_id = db.Column(db.Integer, db.ForeignKey("workspaces.id"), nullable=False)
    name = db.Column(db.Text, nullable=False)


class InformationWindow(OrderedInformation, db.Model):
    __tablename__ = "information_windows"
    board_id = db.Column(db.Integer, db.ForeignKey("information_boards.id"), nullable=False)
    information_id = db.Column(db.Integer, db.ForeignKey("information_pieces.id"), unique=True, nullable=False)
    topic_id = db.Column(db.Integer, db.ForeignKey("topics.id", ondelete="SET NULL"))
    custom_color = db.Column(db.Text)


class BoardReview(db.Model):
    __tablename__ = "information_board_reviews"
    id = db.Column(db.Integer, primary_key=True)
    workspace_id = db.Column(db.Integer, db.ForeignKey("workspaces.id"), nullable=False)
    operation = db.Column(db.Text, nullable=False)
    arguments = db.Column(JSONB, nullable=False)
    previous = db.Column(JSONB, nullable=False)
    proposed = db.Column(JSONB, nullable=False)
    created_at = db.Column(db.DateTime, default=datetime.utcnow)


class InformationWindowTopic(db.Model):
    __tablename__ = "information_window_topics"
    window_id = db.Column(db.Integer, db.ForeignKey("information_windows.id", ondelete="CASCADE"), primary_key=True)
    topic_id = db.Column(db.Integer, db.ForeignKey("topics.id", ondelete="CASCADE"), primary_key=True)
    order_index = db.Column(db.Integer, nullable=False)


class SystemGuideEntry(db.Model):
    __tablename__ = "system_guide_entries"
    workspace_id = db.Column(db.Integer, db.ForeignKey("workspaces.id"), primary_key=True)
    entry_key = db.Column(db.Text, primary_key=True)
    information_id = db.Column(db.Integer, db.ForeignKey("information_pieces.id"), unique=True, nullable=False)


class SystemGuideReview(db.Model):
    __tablename__ = "system_guide_reviews"
    id = db.Column(db.Integer, primary_key=True)
    workspace_id = db.Column(db.Integer, db.ForeignKey("workspaces.id"), nullable=False)
    entry_key = db.Column(db.Text, nullable=False)
    base_revision = db.Column(db.Integer, nullable=False)
    previous = db.Column(db.Text, nullable=False)
    proposed = db.Column(db.Text, nullable=False)
    reason = db.Column(db.Text, nullable=False)
    created_at = db.Column(db.DateTime, default=datetime.utcnow)


class AgentImage(db.Model):
    """Shared media for API and MCP workers. Copies can reuse the same URL."""
    __tablename__ = "agent_images"
    filename = db.Column(db.Text, primary_key=True)
    workspace_id = db.Column(db.Integer, db.ForeignKey("workspaces.id", ondelete="CASCADE"), nullable=False)
    mime_type = db.Column(db.Text, nullable=False)
    data = db.Column(db.LargeBinary, nullable=False)
