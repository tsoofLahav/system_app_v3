"""Create independent embedded items for clipboard and document copies."""

from copy import deepcopy

from features.embedded_items.create_embed import create_embed_in_file
from infrastructure.persistence.models import (
    EntityTag,
    InformationPiece,
    ObjectEmbed,
    Task,
    TaskList,
    ViewTaskMembership,
    db,
)


def _copy_info_metadata(source, dest_info_id):
    if source is not None:
        info = db.session.get(InformationPiece, dest_info_id)
        info.metadata_ = deepcopy(source.metadata_)


def _copy_task_rows(source_list_id, dest_list_id, *, membership_topic_id=None):
    tasks = Task.query.filter_by(task_list_id=source_list_id)
    if membership_topic_id is not None:
        tasks = tasks.order_by(Task.list_order_index, Task.id)
    for task in tasks.all():
        copied = Task(
            task_list_id=dest_list_id,
            title=task.title,
            title_spans=deepcopy(task.title_spans),
            status=task.status,
            due_date=task.due_date,
            list_order_index=task.list_order_index,
            archived_at=task.archived_at,
        )
        db.session.add(copied)
        if membership_topic_id is not None:
            db.session.flush()
            _copy_view_memberships(task.id, copied.id, membership_topic_id)


def _copy_view_memberships(source_task_id, dest_task_id, topic_id):
    for membership in ViewTaskMembership.query.filter_by(task_id=source_task_id).all():
        peers = ViewTaskMembership.query.filter_by(view_id=membership.view_id).all()
        db.session.add(ViewTaskMembership(
            task_id=dest_task_id,
            view_id=membership.view_id,
            section_name=membership.section_name,
            section_flag=membership.section_flag,
            topic_key=f"topic_{topic_id}",
            order_index=max((m.order_index for m in peers), default=-1) + 1,
            topic_order_index=max((m.topic_order_index for m in peers), default=-1) + 1,
        ))


def clone_embed_in_file(source, file, *, block_index=None):
    """Paste an item with tags and fresh view memberships in the destination topic."""
    info = db.session.get(InformationPiece, source.information_id) if source.information_id else None
    task_list = db.session.get(TaskList, source.task_list_id) if source.task_list_id else None
    clone = create_embed_in_file(
        file,
        type_=source.type,
        title=info.title if info else task_list.title if task_list else "",
        body=info.body if info else "",
        payload=deepcopy(source.payload),
        block_index=block_index,
    )
    # Keep the original payload, including optional fields, after pointer creation.
    clone.payload = deepcopy(source.payload)
    _copy_info_metadata(info, clone.information_id)
    if task_list:
        _copy_task_rows(task_list.id, clone.task_list_id, membership_topic_id=file.topic_id)
    for tag in EntityTag.query.filter_by(entity_type="object", entity_id=source.id).all():
        db.session.add(EntityTag(entity_type="object", entity_id=clone.id, tag_id=tag.tag_id))
    db.session.flush()
    return clone


def clone_embed_for_document_copy(
    src: ObjectEmbed, dest_file_id: int, *, preserve_diagram_position: bool
) -> ObjectEmbed:
    """Copy backing rows. The caller owns pointer, tag and connection policy."""
    task_list_id = None
    information_id = None
    if src.type == "task_list" and src.task_list_id:
        source = db.session.get(TaskList, src.task_list_id)
        target = TaskList(title=(source.title if source else "") or "")
        db.session.add(target)
        db.session.flush()
        task_list_id = target.id
        _copy_task_rows(src.task_list_id, task_list_id)
    elif src.type == "info" and src.information_id:
        source = db.session.get(InformationPiece, src.information_id)
        target = InformationPiece(
            title=(source.title if source else "") or "",
            body=(source.body if source else "") or "",
            metadata_={},
        )
        db.session.add(target)
        db.session.flush()
        information_id = target.id
        _copy_info_metadata(source, information_id)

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
