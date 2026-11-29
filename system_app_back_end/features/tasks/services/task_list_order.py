"""Task order within a task_list object (list_order_index on tasks)."""

from __future__ import annotations

from infrastructure.persistence.models import Task, TaskList, db


def _active_tasks_query():
    return Task.query.filter(Task.archived_at.is_(None))


def _task_list_or_error(task_list_id: int) -> TaskList:
    task_list = db.session.get(TaskList, task_list_id)
    if task_list is None:
        raise ValueError("task_list not found")
    return task_list


def next_list_order_index(task_list_id: int) -> int:
    max_order = (
        db.session.query(db.func.max(Task.list_order_index))
        .filter(Task.task_list_id == task_list_id)
        .scalar()
    )
    return (max_order if max_order is not None else -1) + 1


def tasks_for_list_query(task_list_id: int):
    return (
        _active_tasks_query()
        .filter(Task.task_list_id == task_list_id)
        .order_by(
            Task.list_order_index,
            Task.id,
        )
    )


def tasks_for_list(task_list_id: int) -> list[Task]:
    return tasks_for_list_query(task_list_id).all()


def apply_list_task_order(task_list_id: int, ordered_task_ids: list[int]) -> list[Task]:
    """Set list_order_index 0..n-1 for tasks in ordered_task_ids (independent of status)."""
    if not ordered_task_ids:
        return []
    if len(set(ordered_task_ids)) != len(ordered_task_ids):
        raise ValueError("duplicate task ids")

    tasks = (
        _active_tasks_query()
        .filter(Task.task_list_id == task_list_id, Task.id.in_(ordered_task_ids))
        .all()
    )
    if len(tasks) != len(ordered_task_ids):
        raise ValueError("task ids must belong to task list")

    by_id = {task.id: task for task in tasks}
    for index, task_id in enumerate(ordered_task_ids):
        by_id[task_id].list_order_index = index

    db.session.flush()
    return tasks_for_list(task_list_id)


def merged_task_ids_after_zone_insert(
    list_tasks: list[Task],
    task: Task,
    *,
    target_done: bool,
    insert_index_in_zone: int,
) -> list[int]:
    remaining = [t for t in list_tasks if t.id != task.id]
    zone = [t for t in remaining if (t.status == "done") == target_done]
    index = max(0, min(insert_index_in_zone, len(zone)))
    if index < len(zone):
        position = remaining.index(zone[index])
    elif zone:
        position = remaining.index(zone[-1]) + 1
    else:
        position = len(remaining)
    remaining.insert(position, task)
    return [t.id for t in remaining]


def reorder_tasks_in_list(task_list_id: int, ordered_task_ids: list[int]) -> list[Task]:
    _task_list_or_error(task_list_id)
    return apply_list_task_order(task_list_id, ordered_task_ids)


def move_task_to_list(
    task_id: int,
    target_task_list_id: int,
    *,
    insert_index_in_zone: int,
    target_done: bool,
) -> dict:
    _task_list_or_error(target_task_list_id)
    task = db.session.get(Task, int(task_id))
    if task is None:
        raise ValueError("task not found")

    source_task_list_id = task.task_list_id
    task.task_list_id = target_task_list_id
    status_before = task.status
    if target_done:
        task.status = "done"
    elif task.status == "done":
        from features.tasks.services.task_ops import unmarked_status_for

        task.status = unmarked_status_for(task)
    if task.status != status_before:
        from features.embedded_items.inner_tasks import sync_inner_tasks_from_outer

        sync_inner_tasks_from_outer(task)
    # Reorder within the non-done zone keeps pending / inactive / active.

    target_tasks = [
        t for t in tasks_for_list(target_task_list_id) if t.id != task.id
    ]
    merged_ids = merged_task_ids_after_zone_insert(
        target_tasks + [task],
        task,
        target_done=target_done,
        insert_index_in_zone=insert_index_in_zone,
    )
    target_result = apply_list_task_order(target_task_list_id, merged_ids)

    source_result: list[Task] = []
    if source_task_list_id is not None and source_task_list_id != target_task_list_id:
        source_result = apply_list_task_order(
            source_task_list_id,
            [t.id for t in tasks_for_list(source_task_list_id)],
        )

    return {
        "task": task,
        "target_tasks": target_result,
        "source_tasks": source_result,
        "source_task_list_id": source_task_list_id,
    }
