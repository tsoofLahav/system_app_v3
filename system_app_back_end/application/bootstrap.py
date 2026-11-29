from infrastructure.persistence.models import File, Topic, Workspace, db
from features.documents.services.document_v3 import empty_document_json
from features.ai_actions.services.prompt import ensure_agent_config


def bootstrap_if_empty() -> dict:
    from application.workspace_scope import selected_workspace_id
    selected = selected_workspace_id()
    workspace = db.session.get(Workspace, selected) if selected else Workspace.query.order_by(Workspace.id).first()
    if workspace is not None:
        from features.home_workspace.home_visits import restore_home_topic
        restore_home_topic(workspace.id)
        ensure_agent_config(workspace.id)
        db.session.commit()
        return {"ready": True, "workspace_id": workspace.id, "created": False}

    workspace = Workspace(name="Default")
    db.session.add(workspace)
    db.session.flush()

    home = Topic(
        workspace_id=workspace.id,
        name="Home",
        icon="🏠",
        color=None,
        order_index=0,
    )
    db.session.add(home)
    db.session.flush()

    daily = File(
        topic_id=home.id,
        name="Daily",
        document_json=empty_document_json(),
        order_index=0,
        meta={"automation_anchor": "daily"},
    )
    db.session.add(daily)

    ensure_agent_config(workspace.id)

    db.session.commit()
    return {
        "ready": True,
        "workspace_id": workspace.id,
        "created": True,
        "home_topic_id": home.id,
        "daily_file_id": daily.id,
    }


def default_workspace_id() -> int | None:
    from application.workspace_scope import selected_workspace_id
    selected = selected_workspace_id()
    workspace = db.session.get(Workspace, selected) if selected else Workspace.query.order_by(Workspace.id).first()
    return workspace.id if workspace else None
