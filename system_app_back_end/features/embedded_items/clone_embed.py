"""Create independent embedded items for clipboard and document copies."""
from copy import deepcopy

from infrastructure.persistence.models import EntityTag, InformationPiece, ObjectEmbed, Task, TaskList, ViewTaskMembership, db
from features.embedded_items.create_embed import create_embed_in_file


def clone_embed_in_file(source, file, *, block_index=None):
    """Copy content and presentation into fresh rows. Caller commits atomically.

    View assignments follow copied tasks, with fresh memberships and destination
    topic. Automation ownership and object connections are not duplicated.
    """
    info = db.session.get(InformationPiece, source.information_id) if source.information_id else None
    task_list = db.session.get(TaskList, source.task_list_id) if source.task_list_id else None
    clone = create_embed_in_file(
        file, type_=source.type,
        title=info.title if info else task_list.title if task_list else "",
        body=info.body if info else "",
        payload=deepcopy(source.payload), block_index=block_index,
    )
    clone.payload = deepcopy(source.payload)
    if info:
        db.session.get(InformationPiece, clone.information_id).metadata_ = deepcopy(info.metadata_)
    if task_list:
        for task in Task.query.filter_by(task_list_id=task_list.id).order_by(Task.list_order_index, Task.id).all():
            copied = Task(
                task_list_id=clone.task_list_id, title=task.title,
                title_spans=deepcopy(task.title_spans), status=task.status,
                due_date=task.due_date, list_order_index=task.list_order_index,
                archived_at=task.archived_at,
            )
            db.session.add(copied)
            db.session.flush()
            for membership in ViewTaskMembership.query.filter_by(task_id=task.id).all():
                peers = ViewTaskMembership.query.filter_by(view_id=membership.view_id).all()
                db.session.add(ViewTaskMembership(
                    task_id=copied.id, view_id=membership.view_id,
                    section_name=membership.section_name, section_flag=membership.section_flag,
                    topic_key=f"topic_{file.topic_id}",
                    order_index=max((m.order_index for m in peers), default=-1) + 1,
                    topic_order_index=max((m.topic_order_index for m in peers), default=-1) + 1,
                ))
    for tag in EntityTag.query.filter_by(entity_type="object", entity_id=source.id).all():
        db.session.add(EntityTag(entity_type="object", entity_id=clone.id, tag_id=tag.tag_id))
    db.session.flush()
    return clone


def clone_embed_for_document_copy(
    src: ObjectEmbed, dest_file_id: int, *, preserve_diagram_position: bool
) -> ObjectEmbed:
    """Copy backing rows for a document copy. The caller rewrites its pointers."""
    task_list_id = None
    information_id = None
    if src.type == "task_list" and src.task_list_id:
        src_list = db.session.get(TaskList, src.task_list_id)
        title = src_list.title if src_list else ""
        new_list = TaskList(title=title or "")
        db.session.add(new_list)
        db.session.flush()
        task_list_id = new_list.id
        tasks = Task.query.filter_by(task_list_id=src.task_list_id).all()
        for t in tasks:
            db.session.add(
                Task(
                    task_list_id=new_list.id,
                    title=t.title,
                    status=t.status,
                    due_date=t.due_date,
                    list_order_index=t.list_order_index,
                    archived_at=t.archived_at,
                )
            )
    elif src.type == "info" and src.information_id:
        src_info = db.session.get(InformationPiece, src.information_id)
        info = InformationPiece(
            title=(src_info.title if src_info else "") or "",
            body=(src_info.body if src_info else "") or "",
            metadata_=deepcopy(src_info.metadata_) if src_info else {},
        )
        db.session.add(info)
        db.session.flush()
        information_id = info.id

    clone = ObjectEmbed(
        file_id=dest_file_id,
        type=src.type,
        task_list_id=task_list_id,
        information_id=information_id,
        payload=deepcopy(src.payload) if src.payload is not None else {},
        anchor={},
        sort_key=src.sort_key,
        diagram_x=src.diagram_x if preserve_diagram_position else None,
        diagram_y=src.diagram_y if preserve_diagram_position else None,
    )
    db.session.add(clone)
    db.session.flush()
    clone.anchor = {"kind": "embed", "object_id": clone.id}
    return clone
