"""Definitions shared by Responses and the MCP adapter."""
from infrastructure.persistence.models import db
from .service import Boards

ID = {"type": "integer", "minimum": 1}
STRING = {"type": "string"}
ORDER = {"type": "array", "items": ID}
FIELDS = {
    "title": STRING,
    "body": STRING,
    "topic_id": {"type": ["integer", "null"]},
    "custom_color": {"type": ["string", "null"], "description": "#RRGGBB or null"},
}
BOARD = {"board_id": ID}
WINDOW = {"window_id": ID}
EDIT = {**WINDOW, "base_revision": ID}


def tool(name, description, required, optional=None):
    return dict(
        type="function",
        name=name,
        description=description,
        strict=False,
        parameters=dict(
            type="object",
            properties={**required, **(optional or {})},
            required=list(required),
            additionalProperties=False,
        ),
    )


READ = [
    tool(
        "list_information_boards",
        "List information views, distinct from task views.",
        {},
    ),
    tool(
        "open_information_board", "Read a board with all its windows in order.", BOARD
    ),
    tool(
        "get_information_window",
        "Read a window including its content_revision.",
        WINDOW,
    ),
    tool(
        "find_information_windows",
        "Filter windows by topic, board or text.",
        {},
        {**BOARD, "topic_id": ID, "query": STRING},
    ),
]
WRITES = [
    tool(
        "create_information_board",
        "Create a named board. Include initial windows together for review.",
        {"name": STRING},
        {
            "windows": {
                "type": "array",
                "items": {
                    "type": "object",
                    "properties": FIELDS,
                    "additionalProperties": False,
                },
            }
        },
    ),
    tool("update_information_board", "Rename a board.", {**BOARD, "name": STRING}),
    tool(
        "delete_information_board",
        "Propose deletion; requires user approval. Supply current window count.",
        {**BOARD, "window_count": {"type": "integer", "minimum": 0}},
    ),
    tool(
        "reorder_information_boards",
        "Supply every board ID in the desired order.",
        {"ids": ORDER},
    ),
    tool(
        "create_information_window",
        "Add an independent information window. No nested objects.",
        BOARD,
        FIELDS,
    ),
    tool(
        "update_information_window",
        "Use content_revision as base_revision. Omit unchanged fields. Null topic_id detaches.",
        EDIT,
        FIELDS,
    ),
    tool(
        "delete_information_window",
        "Propose deletion with current revision. Requires user approval.",
        EDIT,
    ),
    tool(
        "reorder_information_windows",
        "Supply every window ID of this board in order.",
        {**BOARD, "ids": ORDER},
    ),
]
READ_NAMES = {t["name"] for t in READ}
WRITE_NAMES = {t["name"] for t in WRITES}
SCHEMAS = {t["name"]: t["parameters"] for t in READ + WRITES}


def invoke(name, args, workspace_id, mode, topic_ids=None):
    svc = Boards(workspace_id)
    schema = SCHEMAS[name]
    if set(args) - schema["properties"].keys() or set(schema["required"]) - args.keys():
        return {"error": "Invalid board arguments"}
    try:
        with db.session.begin_nested():
            if topic_ids is not None:
                svc.limit_topics(topic_ids)
                if name in WRITE_NAMES:
                    if name not in (
                        "update_information_window",
                        "create_information_window",
                        "delete_information_window",
                    ):
                        raise ValueError("Board structure outside automation scope")
                    if "topic_id" in args or name == "create_information_window":
                        if args.get("topic_id") not in topic_ids:
                            raise ValueError("Topic outside automation scope")
            if name in READ_NAMES:
                return svc.read(name, args)
            if name.startswith("delete_") and mode == "direct_apply":
                mode = "review"
            return {"tool": name, **svc.command(name, args, mode)}
    except (KeyError, ValueError, TypeError) as error:
        return {"error": str(error)}
