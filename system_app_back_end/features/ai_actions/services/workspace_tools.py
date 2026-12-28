"""Workspace management shared by the Responses runner and MCP."""

import json
from sqlalchemy.exc import IntegrityError, NoResultFound, MultipleResultsFound
from sqlalchemy.orm.exc import StaleDataError
from werkzeug.exceptions import HTTPException
from infrastructure.persistence.models import (
    db,
    Topic,
    TopicType,
    Tag,
    File,
    Task,
    ObjectEmbed,
    View,
    ViewTaskMembership,
    Link,
    AiAction,
    Automation,
    AutomationRun,
    SystemGuideReview,
    TaskList,
    InformationPiece,
    AgentPendingReview,
)
from features.catalog import topic_operations as catalog
from features.catalog.system_topics import is_system_topic
from features.home_workspace.home_visits import add_home_visit, is_home_topic, visit_ids_of
from infrastructure.persistence.versioned_writes import lock_workspace_for_write
from features.documents.services import file_ops
from features.embedded_items.object_graph import links_touching_object, TASK_LINK_TYPE
from .views_tool import assign_view

SPECS = {
    "bring_file": (
        "Show a live document on Home (שדר מסמך לעמוד הראשי). Keep its original "
        "topic and ID, without moving or copying it. Use find_file for the ID.",
        "file_id",
    ),
    "update_topic": (
        "Change a live topic's appearance, type, tags or layout.",
        "topic_id name icon color file_layout topic_type_id tag_ids",
    ),
    "duplicate_topic": (
        "Copy a live topic and its documents. Optional new name.",
        "topic_id name",
    ),
    "manage_topic_types": (
        "list, create or update types. Use guide proposals for purpose.",
        "action topic_type_id name name_he order_index",
    ),
    "manage_templates": (
        "list, create, rename, reorder or delete template files for a type. Edit content by file_id with normal file tools.",
        "action topic_type_id file_id name ordered_ids base_revision",
    ),
    "reorder": (
        "action topics or files. Specify topic_id for files.",
        "action topic_id ordered_ids",
    ),
    "get_object": ("Read an embed, its payload, links and file revision.", "object_id"),
    "update_object": (
        "Merge object payload (style, image, table or chart), info title/body/metadata or task list title. Supply file base_revision.",
        "object_id base_revision payload title body metadata",
    ),
    "duplicate_object": (
        "Copy object into destination file_id at optional zero-based block_index. Supply destination base_revision.",
        "object_id file_id block_index base_revision",
    ),
    "move_object": (
        "Move an embed to block_index within its file.",
        "object_id block_index base_revision",
    ),
    "manage_tasks": (
        "list by filters, create in object_id, update by task_id and base_revision, skip with automation_id, or reorder in object_id. Set view_id and section_name for assignment.",
        "action task_id object_id task_list_id topic_id view_id section_name status title title_spans due_date base_revision automation_id ordered_ids",
    ),
    "manage_ai_actions": (
        "list, get, create, update, reorder. settings contains action fields. All changes require approval.",
        "action action_id settings ordered_ids reason",
    ),
    "manage_automations": (
        "list, get, runs, create, update or run. settings contains automation fields. Writes and manual runs require approval.",
        "action automation_id settings user_input reason view_id",
    ),
    "manage_archive": (
        "list archived topics or restore a topic or file, archive a topic. Use archive_file for files.",
        "action topic_id file_id",
    ),
}
EXTRA = {
    "views": (
        " Also get, create, update (layout_config), order_members with ordered_ids of tasks, or patch_members with changes [{task_id,base,patch}].",
        "name layout_config order_index ordered_ids changes",
    ),
    "connect": (
        " Also list links by source, update label or remove by link_id.",
        "link_id label",
    ),
    "create_topic": (
        " Optional appearance, tags and layout.",
        "icon color tag_ids file_layout order_index",
    ),
}
NAMES = set(SPECS)
WRITES = NAMES - {"get_object"}
CONFIG = {"manage_ai_actions": AiAction, "manage_automations": Automation}
READ = {"list", "get", "runs"}
ACTIONS = {
    "manage_ai_actions": {"list", "get", "create", "update", "reorder"},
    "manage_automations": {"list", "get", "create", "update", "run", "runs"},
    "manage_topic_types": {"list", "create", "update"},
    "manage_tasks": {"list", "create", "update", "skip", "reorder"},
    "manage_templates": {"list", "create", "rename", "delete", "reorder"},
    "manage_archive": {"list", "archive", "restore"},
    "reorder": {"topics", "files"},
}


def field(k):
    if k in ("tag_ids", "ordered_ids"):
        return dict(type="array", items=dict(type="integer"))
    if k in ("title_spans", "changes"):
        return dict(type="array", items=dict(type="object"))
    if k in ("layout_config", "payload", "metadata", "settings", "user_input"):
        return dict(type="object")
    if k.endswith("_id") or k in ("order_index", "block_index", "base_revision"):
        return dict(type=["integer", "null"])
    return dict(type=["string", "null"])


def schemas():
    for name, (desc, keys) in SPECS.items():
        fields = keys.split()
        yield dict(
            type="function",
            name=name,
            description=desc,
            strict=False,
            parameters=dict(
                type="object",
                properties={
                    k: (
                        dict(type="string", enum=sorted(ACTIONS[name]))
                        if k == "action"
                        else field(k)
                    )
                    for k in fields
                },
                required=fields[:1],
                additionalProperties=False,
            ),
        )


def extend(defs):
    for schema in defs:
        if schema["name"] in EXTRA:
            desc, keys = EXTRA[schema["name"]]
            schema["strict"] = False
            schema["description"] += desc
            p = schema["parameters"]
            p["properties"].update({k: field(k) for k in keys.split()})
            p["required"] = ["name"] if schema["name"] == "create_topic" else ["action"]
            if "action" in p["properties"]:
                p["properties"]["action"] = {"type": "string"}
    defs.extend(schemas())


def check(condition, message="invalid or unavailable target"):
    if not condition:
        raise ValueError(message)


def row(model, id):
    check(type(id) is int and id > 0)
    r = db.session.get(model, id, with_for_update=True, populate_existing=True)
    check(r is not None)
    return r


def owned(model, id, w):
    r = row(model, id)
    check(r.workspace_id == w)
    return r


def file_for(w, id, write=False):
    f = row(File, id)
    t = owned(Topic, f.topic_id, w)
    check(not is_system_topic(t) and not t.archived_at and not f.archived_at)
    if write:
        check(
            not AgentPendingReview.query.filter_by(file_id=f.id).first(),
            "resolve the file review first",
        )
    return f


def embed(w, id, write=False):
    e = row(ObjectEmbed, id)
    return e, file_for(w, e.file_id, write)


def response(result):
    res, code = result if isinstance(result, tuple) else (result, 200)
    data = res.get_json()
    if code >= 400:
        raise ValueError(data.get("error", "update rejected"))
    return data


def fields(d, keys):
    return {k: d[k] for k in keys.split() if k in d}


def list_tasks(w, d):
    q = (
        db.session.query(Task, ObjectEmbed, File, ViewTaskMembership)
        .join(ObjectEmbed, Task.task_list_id == ObjectEmbed.task_list_id)
        .join(File, File.id == ObjectEmbed.file_id)
        .join(Topic, Topic.id == File.topic_id)
        .outerjoin(ViewTaskMembership, Task.id == ViewTaskMembership.task_id)
        .filter(
            Topic.workspace_id == w,
            Topic.is_system.is_(False),
            Topic.archived_at.is_(None),
            File.archived_at.is_(None),
            Task.archived_at.is_(None),
        )
    )
    if not d.get("object_id"):
        q = q.filter(Topic.is_template.is_(False))
    for k, col in dict(
        task_id=Task.id,
        object_id=ObjectEmbed.id,
        topic_id=Topic.id,
        task_list_id=Task.task_list_id,
        status=Task.status,
        view_id=ViewTaskMembership.view_id,
        section_name=ViewTaskMembership.section_name,
    ).items():
        if k in d and d[k] is not None:
            q = q.filter(col == d[k])
    order = (
        ViewTaskMembership.order_index if d.get("view_id") else Task.list_order_index
    )
    return [
        dict(
            **t.to_dict(),
            task_id=t.id,
            object_id=e.id,
            file_id=f.id,
            topic_id=f.topic_id,
            view_id=m.view_id if m else None,
            section_name=m.section_name if m else None,
            view_order=m.order_index if m else None
        )
        for t, e, f, m in q.order_by(order, Task.id)
    ]


def task_op(w, a, d):
    from features.tasks.routes import tasks, task_lists

    if a == "list":
        return list_tasks(w, d)
    check(a in ("create", "update", "skip", "reorder"))
    if a in ("create", "reorder"):
        e, f = embed(w, d["object_id"], True)
        check(e.task_list_id)
        if a == "reorder":
            ids = d["ordered_ids"]
            check(
                set(ids) == {x["task_id"] for x in list_tasks(w, {"object_id": e.id})}
                and len(set(ids)) == len(ids)
            )
            return response(
                task_lists.apply_reorder_tasks(
                    e.task_list_id, {"ordered_task_ids": ids}
                )
            )
        id = response(task_lists.apply_create_task(e.task_list_id, fields(d, "title")))[
            "id"
        ]
    else:
        id = d["task_id"]
        t = row(Task, id)
        check(t.revision == d.get("base_revision"), "task revision conflict")
        e = ObjectEmbed.query.filter_by(task_list_id=t.task_list_id).one()
        embed(w, e.id, True)
        check(not t.archived_at)
        if a == "skip":
            owned(Automation, d["automation_id"], w)
            return response(tasks.apply_skip_task(id, d, workspace_id=w))
    if "view_id" in d:
        result = assign_view(
            workspace_id=w,
            write_mode="direct_apply",
            task_id=id,
            object_id=None,
            title=None,
            view_id=d["view_id"],
            section_name=d.get("section_name"),
        )
        check(not result.get("error"), result.get("error"))
    elif "section_name" in d:
        raise ValueError("view_id required")
    check(d.get("status", "active") in ("active", "inactive", "pending", "done"))
    db.session.flush()
    if a == "update" and "title" in d:
        from features.embedded_items.description_anchor_remap import (
            remap_description_links_for_text,
            task_title_segment_id,
        )

        remap_description_links_for_text(
            source_type="task",
            source_id=id,
            old_text=t.title,
            new_text=d["title"],
            segment_id=task_title_segment_id(id),
        )
    return response(
        tasks.apply_update_task(id, fields(d, "title title_spans status due_date"))
    )


def object_op(w, n, d):
    from features.embedded_items.routes import _resolve_embed, apply_update_object
    from features.embedded_items.clone_embed import clone_embed_in_file
    from features.documents.services.document_marker_text import move_embed_pointer

    e, f = embed(w, d["object_id"], n != "get_object")
    if n == "get_object":
        return dict(
            object=_resolve_embed(e),
            base_revision=f.content_revision,
            links=[
                l.to_dict() for l in links_touching_object(e.id) if l.workspace_id == w
            ],
        )
    if n == "duplicate_object":
        f = file_for(w, d["file_id"], True)
    check(f.content_revision == d.get("base_revision"), "file revision conflict")
    if n == "duplicate_object":
        e = clone_embed_in_file(e, f, block_index=d.get("block_index"))
    else:
        if n == "move_object":
            f.document_json = move_embed_pointer(
                f.document_json, e.id, gap_index=d["block_index"]
            )
        else:
            from features.documents.services.document_agent_text import (
                apply_object_updates,
            )

            if "payload" in d:
                merged = {**(e.payload or {}), **d["payload"]}
                if e.type in ("table", "image"):
                    errors = apply_object_updates(
                        f.id, {e.id: dict(type=e.type, payload=merged)}
                    )
                    check(not errors, str(errors))
                else:
                    check(e.type == "info")
                    response(apply_update_object(e.id, {"payload": merged}))
            if {"title", "body", "metadata"} & d.keys():
                if e.information_id:
                    info = row(InformationPiece, e.information_id)
                    if "metadata" in d:
                        info.metadata_ = {**(info.metadata_ or {}), **d["metadata"]}
                    errors = apply_object_updates(
                        f.id, {e.id: dict(type="info", **fields(d, "title body"))}
                    )
                    check(not errors, str(errors))
                else:
                    check(e.task_list_id and not {"body", "metadata"} & d.keys())
                    title = row(TaskList, e.task_list_id)
                    from features.embedded_items.description_anchor_remap import (
                        remap_description_links_for_text,
                    )

                    remap_description_links_for_text(
                        source_type=e.type,
                        source_id=e.id,
                        old_text=title.title or "",
                        new_text=d["title"],
                    )
                    title.title = d["title"]
        file_ops.bump_content_revision(f)
    db.session.flush()
    return dict(object=_resolve_embed(e), base_revision=f.content_revision)


def template(w, a, d):
    from features.catalog.type_templates import ensure_hidden_template
    from features.catalog.template_slots import stamp_template_slots

    typ = owned(TopicType, d["topic_type_id"], w)
    if typ.template_topic_id:
        t = owned(Topic, typ.template_topic_id, w)
        check(t.is_template, "open this template in the app first")
    elif a == "list":
        return {"files": []}
    else:
        check(a == "create")
        t = ensure_hidden_template(typ)
    if a == "create":
        f = file_ops.create_file(topic_id=t.id, name=d["name"], place_first=True)
        stamp_template_slots(t)
    elif a == "reorder":
        file_ops.reorder_live_files(t.id, d["ordered_ids"])
    elif a in ("rename", "delete"):
        f = file_for(w, d["file_id"], True)
        check(
            f.topic_id == t.id and f.content_revision == d["base_revision"],
            "template revision conflict",
        )
        if a == "delete":
            from areas.objects.services.delete_cascade import delete_file_cascade

            delete_file_cascade(f.id)
        else:
            check(d["name"].strip())
            f.name = d["name"].strip()
    elif a != "list":
        raise ValueError("unknown template operation")
    db.session.flush()
    return {
        "topic_id": t.id,
        "files": [
            dict(
                id=f.id,
                name=f.name,
                template_slot=(f.meta or {}).get("template_slot"),
                base_revision=f.content_revision,
            )
            for f in File.query.filter_by(topic_id=t.id, archived_at=None).order_by(
                File.order_index, File.id
            )
        ],
    }


def topics(w, n, a, d):
    from features.catalog.topics_routes import apply_update_topic, apply_archive_topic
    from features.catalog.topic_type_routes import apply_update_topic_type

    if n == "manage_topic_types":
        if a == "list":
            return [r.to_dict() for r in catalog.workspace_types(w)]
        if a == "create":
            return catalog.create_topic_type(w, d).to_dict()
        check(a == "update")
        typ = owned(TopicType, d["topic_type_id"], w)
        return response(
            apply_update_topic_type(typ.id, fields(d, "name name_he order_index"))
        )
    if n == "manage_archive":
        if a == "list":
            return [
                t.to_dict()
                for t in Topic.query.filter_by(
                    workspace_id=w, is_system=False, is_template=False
                ).filter(Topic.archived_at.isnot(None))
            ]
        if a == "restore" and d.get("file_id"):
            f = row(File, d["file_id"])
            catalog.live_topic(w, f.topic_id)
            check(f.archived_at)
            file_ops.unarchive_file(f)
            return f.to_dict(include_document=False)
        t = owned(Topic, d["topic_id"], w)
        check(not (t.is_template or is_home_topic(t) or is_system_topic(t)))
        if a == "restore" and t.archived_at:
            return response(apply_update_topic(t.id, {"archived_at": None}))
        check(a == "archive" and not t.archived_at)
        return response(apply_archive_topic(t.id))
    if n == "reorder":
        ids = d["ordered_ids"]
        check(len(ids) == len(set(ids)))
        if a == "files":
            t = catalog.live_topic(w, d["topic_id"], lock=True)
            file_ops.reorder_live_files(t.id, ids)
        else:
            check(a == "topics")
            for i, id in enumerate(ids):
                catalog.live_topic(w, id, editable=True, lock=True).order_index = i
        return ids
    for id in d.get("tag_ids", []):
        owned(Tag, id, w)
    data = fields(d, "name icon color tag_ids topic_type_id file_layout order_index")
    if n == "create_topic":
        return {"topic": catalog.create_topic(w, data).to_dict()}
    t = catalog.live_topic(w, d["topic_id"], editable=True, lock=True)
    if n == "duplicate_topic":
        return catalog.create_topic(
            w,
            dict(
                clone_from_topic_id=t.id,
                name=d.get("name") or t.name + " copy",
                color=t.color,
                icon=t.icon,
                file_layout=t.file_layout,
            ),
        ).to_dict()
    check(n == "update_topic")
    return response(apply_update_topic(t.id, data))


def view_op(w, a, d):
    from features.tasks.routes.views import apply_create_view, apply_update_view

    data = fields(d, "name layout_config order_index")
    if a == "create":
        return response(apply_create_view(dict(data, workspace_id=w)))
    v = owned(View, d["view_id"], w)
    check(not v.archived_at)
    if a == "get":
        return dict(
            view=v.to_dict(),
            tasks=list_tasks(w, {"view_id": v.id}),
            windows=[
                x.to_dict()
                for x in Automation.query.filter_by(workspace_id=w, view_id=v.id)
            ],
        )
    if a == "update":
        return response(apply_update_view(v.id, data))
    if a == "patch_members":
        from features.tasks.routes.views import apply_patch_memberships

        return response(apply_patch_memberships(v.id, {"changes": d["changes"]}))
    check(a == "order_members")
    members = {
        m.task_id: m
        for m in ViewTaskMembership.query.filter_by(view_id=v.id).with_for_update()
        if m.task_id
    }
    ids = d["ordered_ids"]
    check(set(ids) == set(members) and len(ids) == len(members))
    for i, id in enumerate(ids):
        members[id].order_index = i
    return ids


def links(w, a, d):
    from features.embedded_items.object_graph import workspace_id_for_task

    if a == "list":
        if d.get("source_object_id"):
            e, _ = embed(w, d["source_object_id"])
            return [
                l.to_dict() for l in links_touching_object(e.id) if l.workspace_id == w
            ]
        t = row(Task, d["source_task_id"])
        check(workspace_id_for_task(t) == w)
        return t.to_dict()["description_links"]
    link = owned(Link, d["link_id"], w)
    if link.source_type == TASK_LINK_TYPE:
        t = row(Task, link.source_id)
        check(workspace_id_for_task(t) == w)
        embed(
            w, ObjectEmbed.query.filter_by(task_list_id=t.task_list_id).one().id, True
        )
    else:
        embed(w, link.source_id, True)
    if a == "remove":
        db.session.delete(link)
    else:
        check(a == "update")
        link.label = d["label"]
    return link.to_dict()


def validate_refs(w, data):
    if isinstance(data, list):
        for item in data:
            validate_refs(w, item)
    if not isinstance(data, dict):
        return
    for k, value in data.items():
        if value is None:
            continue
        if k.endswith("_ids"):
            check(isinstance(value, list))
            for id in value:
                validate_refs(w, {k[:-1]: id})
        elif k in (
            "topic_id",
            "topic_type_id",
            "view_id",
            "action_id",
            "ai_action_id",
            "automation_id",
            "tag_id",
        ):
            owned(
                dict(
                    topic_id=Topic,
                    topic_type_id=TopicType,
                    view_id=View,
                    action_id=AiAction,
                    ai_action_id=AiAction,
                    automation_id=Automation,
                    tag_id=Tag,
                )[k],
                value,
                w,
            )
        elif k == "file_id":
            file_for(w, value)
        elif k == "task_list_id":
            embed(w, ObjectEmbed.query.filter_by(task_list_id=value).one().id)
        elif k == "object_id":
            embed(w, value)
        elif k.endswith("_id"):
            raise ValueError("unsupported reference: " + k)
        else:
            validate_refs(w, value)


def config(w, n, a, d):
    from features.ai_actions.routes import ai_actions as ai
    from features.automations.routes import automations as auto

    model = CONFIG[n]
    is_ai = model == AiAction
    key = "action_id" if is_ai else "automation_id"
    if a == "list":
        q = model.query.filter_by(workspace_id=w)
        if not is_ai and d.get("view_id"):
            q = q.filter_by(view_id=d["view_id"])
        return [r.to_dict() for r in q.order_by(model.id)]
    if a == "reorder" and is_ai:
        for id in d["ordered_ids"]:
            owned(AiAction, id, w)
        return response(
            ai.apply_reorder_ai_action_bar(
                dict(workspace_id=w, ordered_ids=d["ordered_ids"])
            )
        )
    if a != "create":
        r = owned(model, d[key], w)
        if a == "get":
            return r.to_dict()
        if not is_ai and a == "runs":
            return [
                x.to_dict()
                for x in AutomationRun.query.filter_by(automation_id=r.id)
                .order_by(AutomationRun.id.desc())
                .limit(10)
            ]
        if not is_ai and a == "run":
            validate_refs(w, [r.scope, r.steps])
            return response(
                auto.apply_run_automation_now(r.id, fields(d, "user_input"))
            )
    settings = d["settings"]
    allowed = "name name_he purpose purpose_revision " + (
        "model prompt apply_mode icon requires_user_input user_input_prompt bar_slot topic_id topic_type_id"
        if is_ai
        else "kind trigger scope steps schedule timezone enabled view_id section_key window_duration_minutes"
    )
    check(
        isinstance(settings, dict)
        and settings
        and set(settings) <= set(allowed.split()),
        "unsupported settings",
    )
    validate_refs(w, settings)
    check(
        settings.get("apply_mode", "review")
        in ("review", "direct_apply", "notify_only")
    )
    if a == "create":
        return response(
            (ai.apply_create_ai_action if is_ai else auto.apply_create_automation)(
                dict(settings, workspace_id=w)
            )
        )
    check(a == "update")
    return response(
        (ai.apply_update_ai_action if is_ai else auto.apply_update_automation)(
            r.id, settings
        )
    )


LEGACY = {"create_topic_type", "set_topic_type", "rename", "create_topic"}


def legacy(n, d):
    return (
        n in LEGACY
        or (n == "views" and d.get("action") == "assign")
        or (n == "connect" and d.get("action") in ("related", "description"))
    )


def home_target(w, d):
    workspace = lock_workspace_for_write(w)
    check(workspace is not None)
    file = file_for(w, d["file_id"])
    topic = db.session.get(Topic, file.topic_id)
    check(not topic.is_template, "cannot show a template on Home")
    return workspace, file, is_home_topic(topic) or file.id in visit_ids_of(workspace)


def dispatch(w, n, a, d):
    if n == "bring_file":
        workspace, file, visible = home_target(w, d)
        added = not visible and add_home_visit(workspace, file)
        return dict(file_id=file.id, topic_id=file.topic_id, added=added)
    if legacy(n, d) and n != "create_topic":
        from .tool_catalog import execute_tool

        result = execute_tool(n, d, workspace_id=w, apply_mode="direct_apply")
        check(not result.get("error"), result.get("error"))
        return result
    if n in CONFIG:
        return config(w, n, a, d)
    if n == "manage_templates":
        return template(w, a, d)
    if n == "manage_tasks":
        return task_op(w, a, d)
    if n in ("get_object", "update_object", "duplicate_object", "move_object"):
        return object_op(w, n, d)
    if n == "views":
        return view_op(w, a, d)
    if n == "connect":
        return links(w, a, d)
    return topics(w, n, a, d)


def snapshot(w, n, a, d):
    if n == "bring_file":
        _, file, visible = home_target(w, d)
        return dict(file_id=file.id, name=file.name, topic_id=file.topic_id, on_home=visible)
    if n in CONFIG:
        if a == "create":
            return {}
        if a == "reorder":
            return config(w, n, "list", {})
        r = config(w, n, "get", d)
        if a == "run":
            check(n == "manage_automations")
            r["actions"] = [
                owned(AiAction, s["action_id"], w).to_dict()
                for s in r.get("steps", [])
                if s.get("action_id")
            ]
        return r
    if n == "reorder":
        if a == "files":
            t = catalog.live_topic(w, d["topic_id"], lock=True)
            return [
                r.id
                for r in File.query.filter_by(topic_id=t.id, archived_at=None).order_by(
                    File.order_index, File.id
                )
            ]
        return [
            catalog.live_topic(w, id, editable=True, lock=True).to_dict()
            for id in d["ordered_ids"]
        ]
    if n == "manage_templates":
        return template(w, "list", d)
    if n == "rename" and d.get("file_id"):
        return file_for(w, d["file_id"], True).to_dict(include_document=False)
    if n == "connect" and a in ("description", "related"):
        target = object_op(w, "get_object", dict(object_id=d["target_object_id"]))
        if d.get("source_task_id"):
            source = list_tasks(w, dict(task_id=d["source_task_id"]))
            check(source)
        else:
            source = object_op(w, "get_object", dict(object_id=d["source_object_id"]))
        return dict(source=source, target=target)
    if n == "manage_tasks":
        if d.get("object_id"):
            embed(w, d["object_id"], True)
        result = list_tasks(w, fields(d, "task_id object_id"))
        check(not d.get("task_id") or result)
        return result
    if n == "views" and a in ("patch_members", "order_members"):
        return view_op(w, "get", d)
    if n == "views" and d.get("view_id"):
        return owned(View, d["view_id"], w).to_dict()
    if n == "connect" and d.get("link_id"):
        return owned(Link, d["link_id"], w).to_dict()
    if d.get("object_id"):
        return object_op(w, "get_object", d)
    if d.get("topic_id"):
        return owned(Topic, d["topic_id"], w).to_dict()
    if d.get("topic_type_id"):
        return owned(TopicType, d["topic_type_id"], w).to_dict()
    return {}


def encode(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, indent=2)


def approve(review):
    n = review.entry_key.split(":")[1]
    d = json.loads(review.proposed)
    a = d.get("action")
    w = review.workspace_id
    check(
        encode(snapshot(w, n, a, d)) == review.previous, "target changed since proposal"
    )
    db.session.delete(review)
    db.session.flush()
    return dispatch(w, n, a, d)


def handles(n, d):
    return (
        n in NAMES
        or n == "views"
        and d.get("action")
        in ("create", "get", "update", "order_members", "patch_members")
        or n == "connect"
        and d.get("action") in ("list", "update", "remove")
        or n == "create_topic"
        and bool({"icon", "color", "tag_ids", "file_layout", "order_index"} & d.keys())
    )


def invoke(n, d, w, mode, scope):
    try:
        automated = "_board_topics" in scope or scope.get("_automation_run")
        if n == "bring_file":
            check(type(d.get("file_id")) is int and d["file_id"] > 0, "file_id required")
            check(d["file_id"] not in scope.get("_draft_file_ids", ()), "approve the file first")
        else:
            check(not automated, "management unavailable during automation")
        a = d.get("action")
        check(a is None or isinstance(a, str))
        if n in ACTIONS:
            check(a in ACTIONS[n], "unknown action")
        if "name" in d and n != "rename":
            check(isinstance(d["name"], str) and d["name"].strip(), "name required")
        for key in ("payload", "metadata", "layout_config", "settings", "user_input"):
            if key in d:
                check(isinstance(d[key], dict), "expected an object for " + key)
        if "title" in d:
            check(isinstance(d["title"], str), "title must be text")
        if "body" in d:
            check(isinstance(d["body"], str), "body must be text")
        if n in ("create_topic", "update_topic"):
            for tag in d.get("tag_ids", []):
                owned(Tag, tag, w)
            if d.get("topic_type_id"):
                owned(TopicType, d["topic_type_id"], w)
        if n == "manage_tasks" and d.get("view_id"):
            owned(View, d["view_id"], w)
        if n == "duplicate_object":
            file_for(w, d["file_id"], True)
        if n == "manage_templates" and a in ("rename", "delete"):
            typ = owned(TopicType, d["topic_type_id"], w)
            file = file_for(w, d["file_id"], True)
            check(
                file.topic_id == typ.template_topic_id
                and file.content_revision == d.get("base_revision"),
                "template revision conflict",
            )
        read = (
            n == "get_object"
            or (
                n in CONFIG
                or n
                in (
                    "manage_tasks",
                    "manage_templates",
                    "manage_archive",
                    "manage_topic_types",
                    "views",
                    "connect",
                )
            )
            and a in READ
            and not legacy(n, d)
        )
        if n in CONFIG:
            if a in ("update", "create"):
                check(isinstance(d.get("settings"), dict), "settings required")
                validate_refs(w, d["settings"])
            if a == "run":
                validate_refs(w, d.get("user_input"))
        if n in SPECS:
            check(set(d) <= set(SPECS[n][1].split()), "unknown argument")
        with db.session.begin_nested():
            if n == "bring_file":
                _, file, visible = home_target(w, d)
                if automated:
                    for key, value in (("file_ids", file.id), ("topic_ids", file.topic_id)):
                        check(key not in scope or value in scope[key], "file out of automation scope")
                if visible:
                    return dict(tool=n, status="already_on_home", applied=False,
                                result=dict(file_id=file.id, topic_id=file.topic_id, added=False))
            if not read and (
                mode != "direct_apply" or n in CONFIG or a in ("remove", "delete")
            ):
                before = encode(snapshot(w, n, a, d))
                if mode == "notify_only":
                    return dict(tool=n, status="preview", applied=False, proposed=d)
                review = SystemGuideReview(
                    workspace_id=w,
                    entry_key="operation:" + n,
                    base_revision=0,
                    previous=before,
                    proposed=encode(d),
                    reason=d.get("reason") or n,
                )
                db.session.add(review)
                db.session.flush()
                return dict(
                    tool=n,
                    status="pending_review",
                    applied=False,
                    guide_review_id=review.id,
                    review_id=review.id,
                )
            result = dispatch(w, n, a, d)
            db.session.flush()
            if n == "create_topic":
                return dict(tool=n, status="applied", applied=True, **result)
            return dict(
                tool=n,
                result=result,
                status="read" if read else "applied",
                applied=not read,
            )
    except (
        ValueError,
        KeyError,
        TypeError,
        AttributeError,
        IntegrityError,
        NoResultFound,
        MultipleResultsFound,
        StaleDataError,
        HTTPException,
    ) as exc:
        return dict(
            tool=n,
            error=(
                str(exc)
                if isinstance(exc, (ValueError, KeyError))
                else "invalid request or conflicting change"
            ),
        )
