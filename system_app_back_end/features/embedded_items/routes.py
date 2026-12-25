from flask import Blueprint, jsonify, request

from infrastructure.persistence.models import (
    EntityTag,
    File,
    InformationPiece,
    Link,
    ObjectEmbed,
    TaskList,
    Topic,
    db,
)
from infrastructure.http.helpers import get_or_404
from application.bootstrap import default_workspace_id
from features.embedded_items.create_embed import (
    OBJECT_TYPES,
    create_embed_in_file,
    normalize_create_type,
)
from features.embedded_items.delete_embed import delete_object_embed_cascade
from features.tasks.services.task_list_order import tasks_for_list
from features.embedded_items.object_graph import (
    LINK_KINDS,
    OBJECT_LINK_TYPES,
    apply_diagram_positions,
    build_workspace_graph,
    connection_dicts_for_object,
    description_links_hosted_in_file,
    find_related_link,
    info_peer_dict,
    normalize_description_anchor,
    patch_description_anchor,
    related_requires_info,
    tags_for_object,
)

objects_bp = Blueprint("objects", __name__)

_OBJECT_TYPES = OBJECT_TYPES


def _workspace_for_object(embed: ObjectEmbed) -> int | None:
    file = db.session.get(File, embed.file_id)
    if file is None:
        return None
    topic = db.session.get(Topic, file.topic_id)
    return topic.workspace_id if topic else None


def _resolve_embed(obj: ObjectEmbed) -> dict:
    task_list = (
        db.session.get(TaskList, obj.task_list_id) if obj.task_list_id else None
    )
    tasks = tasks_for_list(obj.task_list_id) if obj.task_list_id else None
    info = (
        db.session.get(InformationPiece, obj.information_id)
        if obj.information_id
        else None
    )
    data = obj.to_dict(task_list=task_list, tasks=tasks, information=info)
    data["tags"] = tags_for_object(obj.id)
    data["connections"] = connection_dicts_for_object(obj)
    # Legacy alias for older clients.
    data["links"] = data["connections"]
    return data


@objects_bp.route("/objects/graph", methods=["GET"])
def workspace_graph():
    workspace_id = request.args.get("workspace_id", type=int) or default_workspace_id()
    if not workspace_id:
        return jsonify({"error": "workspace_id is required"}), 400
    return jsonify(build_workspace_graph(workspace_id))


@objects_bp.route("/objects/graph/positions", methods=["PUT"])
def save_graph_positions():
    data = request.get_json(silent=True) or {}
    workspace_id = data.get("workspace_id") or default_workspace_id()
    if not workspace_id:
        return jsonify({"error": "workspace_id is required"}), 400
    updated = apply_diagram_positions(int(workspace_id), data.get("positions") or [])
    db.session.commit()
    return jsonify({"updated": updated})


@objects_bp.route("/files/<int:file_id>/objects", methods=["GET"])
def list_objects(file_id):
    get_or_404(File, file_id)
    embeds = (
        ObjectEmbed.query.filter_by(file_id=file_id)
        .order_by(ObjectEmbed.sort_key, ObjectEmbed.id)
        .all()
    )
    return jsonify([_resolve_embed(e) for e in embeds])


@objects_bp.route("/files/<int:file_id>/description-links", methods=["GET"])
def list_file_description_links(file_id):
    get_or_404(File, file_id)
    out = []
    for link in description_links_hosted_in_file(file_id):
        data = link.to_dict()
        target = db.session.get(ObjectEmbed, link.target_id)
        data["peer"] = info_peer_dict(target, link.target_id)
        out.append(data)
    return jsonify(out)


@objects_bp.route("/files/<int:file_id>/objects", methods=["POST"])
def create_object(file_id):
    file = get_or_404(File, file_id)
    data = request.get_json(silent=True) or {}
    type_ = data.get("type")
    api_type, _is_chart = normalize_create_type(type_ or "")
    if api_type not in _OBJECT_TYPES and (type_ or "") != "graph":
        return jsonify({"error": f"type must be one of {sorted(_OBJECT_TYPES)}"}), 400

    block_index = data.get("block_index")
    if block_index is None and data.get("index") is not None:
        block_index = data.get("index")
    if block_index is None and data.get("offset") is not None:
        block_index = data.get("offset")

    try:
        embed = create_embed_in_file(
            file,
            type_=type_ or "",
            title=data.get("title") or "",
            body=data.get("body") or "",
            payload=data.get("payload"),
            block_index=block_index,
            sort_key=data.get("sort_key"),
        )
    except ValueError as err:
        return jsonify({"error": str(err)}), 400

    db.session.commit()
    return jsonify(_resolve_embed(embed)), 201


@objects_bp.route("/files/<int:file_id>/objects/clone", methods=["POST"])
def clone_object(file_id):
    from features.documents.services.file_ops import check_base_revision
    from features.embedded_items.clone_embed import clone_embed_in_file

    file = get_or_404(File, file_id)
    data = request.get_json(silent=True) or {}
    source_id = data.get("source_object_id")
    block_index = data.get("block_index")
    if type(source_id) is not int or source_id <= 0:
        return jsonify({"error": "source_object_id must be a positive integer"}), 400
    if block_index is not None and (type(block_index) is not int or block_index < 0):
        return jsonify({"error": "block_index must be a non-negative integer"}), 400
    source = get_or_404(ObjectEmbed, source_id)
    topic = get_or_404(Topic, file.topic_id)
    if _workspace_for_object(source) != topic.workspace_id:
        return jsonify({"error": "Objects can only be copied within a workspace"}), 400
    ok, error = check_base_revision(file, data)
    if not ok:
        return jsonify({"error": error, "file": file.to_dict()}), 409 if error == "revision conflict" else 400
    clone = clone_embed_in_file(source, file, block_index=block_index)
    db.session.commit()
    return jsonify(_resolve_embed(clone)), 201


@objects_bp.route("/objects/<int:object_id>", methods=["GET"])
def get_object(object_id):
    embed = get_or_404(ObjectEmbed, object_id)
    return jsonify(_resolve_embed(embed))


@objects_bp.route("/objects/<int:object_id>", methods=["PATCH"])
def update_object(object_id):
    result = apply_update_object(object_id, request.get_json(silent=True) or {})
    if isinstance(result, tuple) and result[1] >= 400:
        db.session.rollback()
    else:
        db.session.commit()
    return result


def apply_update_object(object_id, data):
    embed = get_or_404(ObjectEmbed, object_id)
    if "sort_key" in data:
        embed.sort_key = data["sort_key"]
    if "anchor" in data:
        embed.anchor = data["anchor"]
    if "diagram_x" in data:
        embed.diagram_x = None if data["diagram_x"] is None else float(data["diagram_x"])
    if "diagram_y" in data:
        embed.diagram_y = None if data["diagram_y"] is None else float(data["diagram_y"])
    if "payload" in data and embed.type in {"image", "table", "info"}:
        payload = data["payload"] or {}
        if embed.type == "table":
            from features.embedded_items.table_payload import normalize_table_payload

            embed.payload = normalize_table_payload(payload)
        else:
            embed.payload = payload
    db.session.flush()
    return jsonify(_resolve_embed(embed))


@objects_bp.route("/objects/<int:object_id>", methods=["DELETE"])
def delete_object(object_id):
    embed = get_or_404(ObjectEmbed, object_id)
    delete_object_embed_cascade(embed, remove_from_document=True)
    db.session.commit()
    return "", 204


@objects_bp.route("/objects/<int:object_id>/links", methods=["GET"])
def list_object_links(object_id):
    embed = get_or_404(ObjectEmbed, object_id)
    return jsonify(connection_dicts_for_object(embed))


@objects_bp.route("/objects/<int:object_id>/links", methods=["POST"])
def create_object_link(object_id):
    embed = get_or_404(ObjectEmbed, object_id)
    data = request.get_json(silent=True) or {}
    kind = data.get("kind") or "related"
    if kind not in LINK_KINDS:
        return jsonify({"error": f"kind must be one of {sorted(LINK_KINDS)}"}), 400

    workspace_id = _workspace_for_object(embed) or default_workspace_id()
    if not workspace_id:
        return jsonify({"error": "workspace_id required"}), 400

    if kind == "description":
        target_object_id = data.get("target_object_id") or data.get("target_id")
        if target_object_id is None:
            return jsonify({"error": "target_object_id required"}), 400
        target = get_or_404(ObjectEmbed, int(target_object_id))
        if target.type != "info":
            return jsonify({"error": "description links require an info target"}), 400
        if target.id == embed.id:
            return jsonify({"error": "cannot link an object to itself"}), 400
        try:
            anchor = normalize_description_anchor(data.get("anchor"))
        except ValueError as err:
            return jsonify({"error": str(err)}), 400
        if "file_id" not in anchor:
            anchor["file_id"] = embed.file_id
        link = Link(
            workspace_id=workspace_id,
            source_type=embed.type,
            source_id=embed.id,
            target_type="info",
            target_id=target.id,
            kind="description",
            anchor=anchor,
            label=data.get("label"),
        )
        db.session.add(link)
        db.session.commit()
        return jsonify(link.to_dict()), 201

    # related: info ↔ info only
    target_object_id = data.get("target_object_id") or data.get("target_id")
    if target_object_id is None:
        return jsonify({"error": "target_object_id required"}), 400
    target = get_or_404(ObjectEmbed, int(target_object_id))
    if target.id == embed.id:
        return jsonify({"error": "cannot link an object to itself"}), 400
    if not related_requires_info(embed.type, target.type):
        return jsonify({"error": "related links require info endpoints"}), 400

    existing = find_related_link(workspace_id, embed.id, target.id)
    if existing is not None:
        return jsonify(existing.to_dict())

    link = Link(
        workspace_id=workspace_id,
        source_type=embed.type,
        source_id=embed.id,
        target_type=target.type,
        target_id=target.id,
        kind="related",
        label=data.get("label"),
    )
    db.session.add(link)
    db.session.commit()
    return jsonify(link.to_dict()), 201


@objects_bp.route("/objects/<int:object_id>/links/<int:link_id>", methods=["PATCH"])
def patch_object_link(object_id, link_id):
    get_or_404(ObjectEmbed, object_id)
    link = Link.query.filter_by(id=link_id).first()
    if link is None:
        return jsonify({"error": "not found"}), 404
    touches = (
        (link.source_type in OBJECT_LINK_TYPES and link.source_id == object_id)
        or (
            (link.kind or "related") == "description"
            and link.source_type in OBJECT_LINK_TYPES
            and link.source_id == object_id
        )
    )
    if not touches:
        return jsonify({"error": "not found"}), 404
    data = request.get_json(silent=True) or {}
    try:
        patch_description_anchor(link, data.get("anchor"))
    except ValueError as err:
        return jsonify({"error": str(err)}), 400
    db.session.commit()
    return jsonify(link.to_dict())


@objects_bp.route("/objects/<int:object_id>/links/<int:link_id>", methods=["DELETE"])
def delete_object_link(object_id, link_id):
    get_or_404(ObjectEmbed, object_id)
    link = Link.query.filter_by(id=link_id).first()
    if link is None:
        return jsonify({"error": "not found"}), 404
    touches = (
        (link.source_type in OBJECT_LINK_TYPES and link.source_id == object_id)
        or (link.target_type in OBJECT_LINK_TYPES and link.target_id == object_id)
        or (
            (link.kind or "related") == "description"
            and link.source_type in OBJECT_LINK_TYPES
            and link.source_id == object_id
        )
    )
    if not touches:
        return jsonify({"error": "not found"}), 404
    db.session.delete(link)
    db.session.commit()
    return "", 204


@objects_bp.route("/objects/<int:object_id>/tags", methods=["GET"])
def list_object_tags(object_id):
    get_or_404(ObjectEmbed, object_id)
    return jsonify(tags_for_object(object_id))


@objects_bp.route("/objects/<int:object_id>/tags", methods=["PUT"])
def replace_object_tags(object_id):
    get_or_404(ObjectEmbed, object_id)
    data = request.get_json(silent=True) or {}
    tag_ids = data.get("tag_ids") or []
    EntityTag.query.filter_by(
        entity_type="object", entity_id=object_id
    ).delete(synchronize_session=False)
    for tag_id in tag_ids:
        db.session.add(
            EntityTag(
                tag_id=int(tag_id),
                entity_type="object",
                entity_id=object_id,
            )
        )
    db.session.commit()
    return jsonify(tags_for_object(object_id))
