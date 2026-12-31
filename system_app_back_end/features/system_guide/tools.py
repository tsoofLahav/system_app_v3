from werkzeug.exceptions import HTTPException
from infrastructure.persistence.models import db
from features.information_boards.tools import tool, STRING, ID
from .service import Guide, Review, DOCS

READ = [
    tool(
        "get_system_guide",
        "Read seven live workspace guide documents, with approved guidance only.",
        {},
    ),
    tool(
        "read_system_guide_document",
        "Read one system guide document.",
        {"document_key": {"type": "string", "enum": list(DOCS)}},
    ),
    tool(
        "get_system_guidance",
        "Read principles and applicable guidance for a topic, type, file, action, automation, view or board.",
        {
            "kind": {
                "type": "string",
                "enum": [
                    "topic",
                    "type",
                    "file",
                    "action",
                    "automation",
                    "view",
                    "board",
                ],
            },
            "id": ID,
        },
    ),
]
WRITE = [
    tool(
        "propose_system_guidance_update",
        "Edit a manual field including purpose using the active apply mode. Request review when the user asks for approval before saving.",
        dict(
            entry_key=STRING,
            base_revision={"type": "integer", "minimum": 0},
            text=STRING,
            reason=STRING,
        ),
        optional={"request_review": {"type": "boolean", "description": "Require prior approval even in direct mode."}},
    )
]
READ_NAMES = {x["name"] for x in READ}
WRITE_NAMES = {x["name"] for x in WRITE}


def invoke(name, args, wid, mode, restricted):
    if restricted and (
        name in WRITE_NAMES
        or name != "read_system_guide_document"
        or args.get("document_key") != "principles"
    ):
        return {"error": "Scoped runs may read workspace principles only"}
    try:
        guide = Guide(wid)
        if name == "get_system_guide":
            return {"documents": guide.docs}
        if name == "read_system_guide_document":
            k = args["document_key"]
            return {"key": k, "items": guide.docs[k]}
        if name == "get_system_guidance":
            kind, rid = args["kind"], args["id"]
            refs = {f"{kind}:{rid}"}
            if kind == "file" and rid in guide.file_topics:
                t = guide.live[guide.file_topics[rid]]
                refs.update([f"topic:{t.id}", f"type:{t.topic_type_id}"])
            elif kind == "topic":
                t = guide.live[rid]
                refs.add(f"type:{t.topic_type_id}")
            elif not any(
                i["kind"] == kind and i["id"] == rid
                for items in guide.docs.values()
                for i in items
            ):
                raise KeyError()
            for items in guide.docs.values():
                for item in items:
                    if (
                        item["kind"] == kind
                        and item["id"] == rid
                        and kind in ("file", "action", "automation")
                    ):
                        refs.update(item["refs"])
            return {
                "documents": {
                    k: [
                        i
                        for i in items
                        if k in ("rules", "principles")
                        or f"{i['kind']}:{i['id']}" in refs
                        or refs.intersection(i["refs"])
                        or (i["kind"] == "action" and not i["refs"])
                    ]
                    for k, items in guide.docs.items()
                }
            }
        key = args["entry_key"]
        row, e = guide.entry(key, args["base_revision"])
        if (
            not isinstance(args["text"], str)
            or not isinstance(args["reason"], str)
            or not args["reason"].strip()
        ):
            raise ValueError()
        proposal = dict(
            entry_key=key,
            base_revision=e["revision"],
            previous=e["text"],
            proposed=args["text"],
            reason=args["reason"],
        )
        if mode == "notify_only":
            return dict(proposal, status="preview")
        if mode == "direct_apply" and args.get("request_review", False) is False:
            saved = guide.write(key, dict(base_revision=e["revision"], text=args["text"]))
            return dict(proposal, tool=name, status="applied", applied=True, result=saved)
        review = Review(workspace_id=wid, **proposal)
        db.session.add(review)
        db.session.flush()
        return dict(
            proposal, tool=name, status="pending_review", guide_review_id=review.id
        )
    except (KeyError, TypeError, ValueError, HTTPException) as exc:
        return {
            "error": (
                exc.description
                if isinstance(exc, HTTPException)
                else "Invalid guide target or arguments"
            )
        }
