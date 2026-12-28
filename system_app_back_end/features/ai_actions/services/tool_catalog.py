"""Shared production agent tool schemas and execution."""

from typing import Any

from infrastructure.persistence.models import File, Topic, db
from features.system_guide import tools as guide_tools
from features.information_boards import tools as board_tools
from features.ai_actions.services.catalog_tools import CATALOG_TOOL_DEFS, CATALOG_TOOL_NAMES, run_catalog_tool
from features.ai_actions.services.open_file_tool import build_open_file_payload
from features.ai_actions.services.browse_tools import (
    file_allowed,
    find_file,
    find_object,
    list_archived_files,
    list_entities,
)
from features.ai_actions.services.archive_file_tool import archive_file_tool
from features.ai_actions.services.create_file_tool import create_file
from features.ai_actions.services.create_object_tool import create_object
from features.ai_actions.services.views_tool import views_tool
from features.ai_actions.services.connect_tool import connect_tool
from features.ai_actions.services.rename_tool import rename_tool
from features.ai_actions.services.write_tools import (
    WRITE_TOOL_NAMES,
    apply_document_text,
    patch_file,
    resolve_write_mode,
)

def _open_file(file_id: int, scope: dict) -> dict:
    file = db.session.get(File, file_id)
    if file is None:
        return {"error": "file not found"}
    if not file_allowed(file, scope):
        return {"error": "file out of scope"}
    # Archived files are readable; update_file rejects writes.
    return build_open_file_payload(file)


TOOL_DEFS: list[dict[str, Any]] = [
    *CATALOG_TOOL_DEFS,
    {
        "type": "function",
        "name": "get_agent_instructions",
        "description": "Read first for MCP. Returns full workspace instructions, tool rules and current reply preferences.",
        "strict": True,
        "parameters": {"type": "object", "properties": {}, "required": [], "additionalProperties": False},
    },
    *guide_tools.READ, *guide_tools.WRITE,
    *board_tools.READ, *board_tools.WRITES,
    {
        "type": "function",
        "name": "list",
        "description": (
            "Browse the live workspace. kind: topics | files | objects. "
            "files are live only (use list_archived for archived files). "
            "files/objects come back grouped under their topic "
            "(topics[].topic = topic name, topics[].topic_type = type name, "
            "topics[].files[]; objects also carry their file name). "
            "Read the topic names and types and pick the topic "
            "that matches the subject of the ask before choosing a file. "
            "topic_id: 0 = all topics; else only that topic."
        ),
        "strict": True,
        "parameters": {
            "type": "object",
            "properties": {
                "kind": {
                    "type": "string",
                    "description": "topics | files | objects",
                },
                "topic_id": {
                    "type": "integer",
                    "description": "0 = all topics; else filter",
                },
            },
            "required": ["kind", "topic_id"],
            "additionalProperties": False,
        },
    },
    {
        "type": "function",
        "name": "list_archived",
        "description": (
            "Browse archived files, grouped under their topic. "
            "Live files are on list kind=files. "
            "topic_id: 0 = all topics; else only that topic. "
            "open_file can still read an archived file by id; writes stay rejected."
        ),
        "strict": True,
        "parameters": {
            "type": "object",
            "properties": {
                "topic_id": {
                    "type": "integer",
                    "description": "0 = all topics; else filter",
                },
            },
            "required": ["topic_id"],
            "additionalProperties": False,
        },
    },
    {
        "type": "function",
        "name": "find_file",
        "description": (
            "Find a file by id, or by name substring (optional topic_id). "
            "Each hit carries its topic name — check it before writing. "
            "file_id: 0 when searching by name. topic_id: 0 = any topic. "
            "name: \"\" when using file_id."
        ),
        "strict": True,
        "parameters": {
            "type": "object",
            "properties": {
                "file_id": {"type": "integer", "description": "0 if using name"},
                "name": {"type": "string", "description": "Substring; \"\" if using file_id"},
                "topic_id": {"type": "integer", "description": "0 = any topic"},
            },
            "required": ["file_id", "name", "topic_id"],
            "additionalProperties": False,
        },
    },
    {
        "type": "function",
        "name": "find_object",
        "description": (
            "Find an object by id, or by type and/or name (optional topic_id). "
            "Each hit carries its file and topic name. "
            "Types: task_list | info | table | graph | image. "
            "object_id: 0 when filtering. Unused strings are \"\". topic_id: 0 = any."
        ),
        "strict": True,
        "parameters": {
            "type": "object",
            "properties": {
                "object_id": {"type": "integer", "description": "0 if filtering"},
                "name": {"type": "string"},
                "type": {
                    "type": "string",
                    "description": "task_list | info | table | graph | image | \"\"",
                },
                "topic_id": {"type": "integer", "description": "0 = any topic"},
            },
            "required": ["object_id", "name", "type", "topic_id"],
            "additionalProperties": False,
        },
    },
    {
        "type": "function",
        "name": "open_file",
        "description": (
            "Open one workspace file (including archived — read-only). "
            "Returns document_plain (agent text with fenced embeds) and "
            "object_extras when useful (info title + Links: id/type/title). "
            "Never invent file or object ids."
        ),
        "strict": True,
        "parameters": {
            "type": "object",
            "properties": {"file_id": {"type": "integer"}},
            "required": ["file_id"],
            "additionalProperties": False,
        },
    },
    {
        "type": "function",
        "name": "create_file",
        "description": (
            "Create a new empty file in a topic. "
            "Returns file_id — then open_file and patch_file / rewrite_file "
            "to fill it. name is required. topic_id must be a real topic id "
            "from list / find_file (never invent one). "
            "The new file is placed first in that topic."
        ),
        "strict": True,
        "parameters": {
            "type": "object",
            "properties": {
                "topic_id": {
                    "type": "integer",
                    "description": "Topic that will own the file",
                },
                "name": {
                    "type": "string",
                    "description": "File name; required, non-empty",
                },
            },
            "required": ["topic_id", "name"],
            "additionalProperties": False,
        },
    },
    {
        "type": "function",
        "name": "upload_image",
        "description": (
            "Insert an existing PNG, JPEG, WebP or GIF (max 8 MiB, 20 MP) into a document. "
            "Pass the actual file or raw image_base64. No prompts or external URLs. "
            "after_line 0 appends. Caption is optional."
        ),
        "strict": True,
        "parameters": {
            "type": "object",
            "properties": {
                "file_id": {"type": "integer"},
                "image_base64": {"type": "string", "description": "Raw base64 of the image bytes"},
                "caption": {"type": "string"},
                "after_line": {"type": "integer", "minimum": 0},
            },
            "required": ["file_id", "image_base64", "caption", "after_line"],
            "additionalProperties": False,
        },
    },
    {
        "type": "function",
        "name": "create_object",
        "description": (
            "Create a task_list, info, table or graph embed. Use upload_image for images. "
            "Returns object_id. Use open_file then patch_file to fill it. "
            "after_line 0 appends. Pass empty title/body if unused."
        ),
        "strict": True,
        "parameters": {
            "type": "object",
            "properties": {
                "file_id": {"type": "integer"},
                "type": {
                    "type": "string",
                    "enum": ["task_list", "info", "table", "graph"],
                },
                "title": {"type": "string"},
                "body": {"type": "string"},
                "after_line": {
                    "type": "integer",
                    "description": "0 = end of file; else after this agent-text line",
                },
            },
            "required": ["file_id", "type", "title", "body", "after_line"],
            "additionalProperties": False,
        },
    },
    {
        "type": "function",
        "name": "views",
        "description": (
            "List workspace views and their sections, or assign a task to a view. "
            "A task belongs to at most one view; assign replaces any previous one. "
            "action=list: no other fields needed (pass 0 / \"\"). "
            "action=assign: identify the task by task_id, or by object_id "
            "(the [TASK_LIST] id from open_file) plus title. "
            "view_id 0 removes the task from every view. "
            "section_name \"\" is Uncategorized (not a named section). "
            "Call list first when choosing a view or section yourself."
        ),
        "strict": True,
        "parameters": {
            "type": "object",
            "properties": {
                "action": {
                    "type": "string",
                    "description": "list | assign",
                },
                "task_id": {
                    "type": "integer",
                    "description": "Task id; 0 if using object_id + title",
                },
                "object_id": {
                    "type": "integer",
                    "description": "[TASK_LIST] object id; 0 if using task_id",
                },
                "title": {
                    "type": "string",
                    "description": "Task title when using object_id; else \"\"",
                },
                "view_id": {
                    "type": "integer",
                    "description": "View id; 0 = list unused, or remove from views",
                },
                "section_name": {
                    "type": "string",
                    "description": "Named section from list; \"\" = Uncategorized",
                },
            },
            "required": [
                "action",
                "task_id",
                "object_id",
                "title",
                "view_id",
                "section_name",
            ],
            "additionalProperties": False,
        },
    },
    {
        "type": "function",
        "name": "connect",
        "description": (
            "Connect an info object to text or to another info. "
            "action=related: info↔info map edge. source_object_id and "
            "target_object_id are both info objects. "
            "action=description: underline text on a host and point it at "
            "an info (target_object_id). Host is source_task_id (a task title) "
            "or source_object_id (info / table / task-list title). "
            "text is the exact span to find. segment_id is optional when the "
            "host has one field, required when the same text appears in more "
            "than one table cell. Unused fields are 0 / \"\". "
            "Description and related stay separate — do not add a map edge "
            "just because the span is inside an info."
        ),
        "strict": True,
        "parameters": {
            "type": "object",
            "properties": {
                "action": {
                    "type": "string",
                    "description": "related | description",
                },
                "source_object_id": {
                    "type": "integer",
                    "description": "Host or related source object; 0 if using source_task_id",
                },
                "source_task_id": {
                    "type": "integer",
                    "description": "Task id for a title span; 0 otherwise",
                },
                "target_object_id": {
                    "type": "integer",
                    "description": "Info object to connect to",
                },
                "text": {
                    "type": "string",
                    "description": "Exact span to underline; \"\" for related",
                },
                "segment_id": {
                    "type": "string",
                    "description": "Optional host segment (e.g. table cell); else \"\"",
                },
            },
            "required": [
                "action",
                "source_object_id",
                "source_task_id",
                "target_object_id",
                "text",
                "segment_id",
            ],
            "additionalProperties": False,
        },
    },
    {
        "type": "function",
        "name": "rename",
        "description": (
            "Rename a topic, file, or view, or set a topic's type. "
            "target: topic | file | view | topic_type. "
            "target=topic: topic_id + name. target=file: file_id + name. "
            "target=view: view_id + name (view_id from the views tool's "
            "action=list). target=topic_type: topic_id + topic_type (an "
            "existing type name from list kind=topics; \"\" clears the "
            "topic's type). Unused fields are 0 / \"\"."
        ),
        "strict": True,
        "parameters": {
            "type": "object",
            "properties": {
                "target": {
                    "type": "string",
                    "description": "topic | file | view | topic_type",
                },
                "topic_id": {
                    "type": "integer",
                    "description": "Required for topic/topic_type; 0 otherwise",
                },
                "file_id": {
                    "type": "integer",
                    "description": "Required for file; 0 otherwise",
                },
                "view_id": {
                    "type": "integer",
                    "description": "Required for view; 0 otherwise",
                },
                "name": {
                    "type": "string",
                    "description": "New name; \"\" when target=topic_type",
                },
                "topic_type": {
                    "type": "string",
                    "description": (
                        "Existing type name; \"\" clears it; only for "
                        "target=topic_type"
                    ),
                },
            },
            "required": [
                "target",
                "topic_id",
                "file_id",
                "view_id",
                "name",
                "topic_type",
            ],
            "additionalProperties": False,
        },
    },
    {
        "type": "function",
        "name": "archive_file",
        "description": (
            "Archive a live file. Review mode proposes the archive for approval. "
            "Notify-only mode previews it without saving."
        ),
        "strict": True,
        "parameters": {
            "type": "object",
            "properties": {
                "file_id": {"type": "integer"},
            },
            "required": ["file_id"],
            "additionalProperties": False,
        },
    },
    {
        "type": "function",
        "name": "reference",
        "description": (
            "Load format or tool-usage examples. Call when unsure how agent text "
            "or a write tool looks. section: agent_text | tools | instructions | all. Use preferences for current reply style only."
        ),
        "strict": True,
        "parameters": {
            "type": "object",
            "properties": {
                "section": {
                    "type": "string",
                    "description": "agent_text | tools | instructions | all | preferences",
                },
            },
            "required": ["section"],
            "additionalProperties": False,
        },
    },
    {
        "type": "function",
        "name": "patch_file",
        "description": (
            "Partial edits using open_file document_lines (1-based). Each edit "
            "has op: add | remove | replace. "
            "replace: change an existing line/range (rephrase, sharpen, enrich). "
            "add: insert new data or a new point after line (line=0 = start). "
            "remove: delete an unneeded, unwanted, or repeating line "
            "(end_line=0, text=\"\"). "
            "Inside a fence/list: edit content lines; preserve markers and id=\"…\". "
            "Table cells use \\t between columns."
        ),
        "strict": True,
        "parameters": {
            "type": "object",
            "properties": {
                "file_id": {"type": "integer"},
                "edits": {
                    "type": "array",
                    "items": {
                        "type": "object",
                        "properties": {
                            "op": {
                                "type": "string",
                                "description": "add | remove | replace",
                            },
                            "line": {
                                "type": "integer",
                                "description": (
                                    "add: after this line (0=start); "
                                    "remove/replace: first line"
                                ),
                            },
                            "end_line": {
                                "type": "integer",
                                "description": "replace: last line inclusive; else 0",
                            },
                            "text": {
                                "type": "string",
                                "description": "add/replace content; remove: \"\"",
                            },
                        },
                        "required": ["op", "line", "end_line", "text"],
                        "additionalProperties": False,
                    },
                },
            },
            "required": ["file_id", "edits"],
            "additionalProperties": False,
        },
    },
    {
        "type": "function",
        "name": "rewrite_file",
        "description": (
            "Replace an entire file with new agent text when the user asked for a "
            "true whole-file rewrite. Preserve embed object_ids that must survive. "
            "For any partial edit (add/change/delete lines) use patch_file."
        ),
        "strict": True,
        "parameters": {
            "type": "object",
            "properties": {
                "file_id": {"type": "integer"},
                "document_text": {"type": "string"},
            },
            "required": ["file_id", "document_text"],
            "additionalProperties": False,
        },
    },
]


from . import workspace_tools
workspace_tools.extend(TOOL_DEFS)

# Only tools whose entire schema is read-only. Mixed commands stay out of chat.
CHAT_READ_NAMES = board_tools.READ_NAMES | guide_tools.READ_NAMES | frozenset({
    "get_object", "list", "list_archived", "list_topic_types", "find_topic",
    "open_topic", "find_file", "open_file", "find_object", "reference",
    "get_agent_instructions",
})
CHAT_READ_TOOLS = [tool for tool in TOOL_DEFS if tool["name"] in CHAT_READ_NAMES]


def _optional_id(value: Any) -> int | None:
    try:
        n = int(value)
    except (TypeError, ValueError):
        return None
    return None if n == 0 else n


def execute_tool(name: str, args: dict, *, workspace_id: int,
                 apply_mode: str, scope: dict | None = None) -> dict:
    """Execute in the caller's transaction with server-supplied permissions."""
    if not isinstance(args, dict):
        return {"tool": name, "error": "arguments must be an object"}
    if apply_mode not in {"review", "direct_apply", "notify_only"}:
        return {"tool": name, "error": "invalid apply mode"}
    if type(workspace_id) is not int or workspace_id < 1:
        return {"tool": name, "error": "workspace_id missing from run"}
    scope = {**(scope or {}), "workspace_id": workspace_id}
    if workspace_tools.handles(name, args) or (apply_mode=="review" and workspace_tools.legacy(name,args)):
        return workspace_tools.invoke(name, args, workspace_id, apply_mode, scope)
    if name in guide_tools.READ_NAMES | guide_tools.WRITE_NAMES:
        return guide_tools.invoke(name, args, workspace_id, apply_mode, "_board_topics" in scope)
    if name in board_tools.SCHEMAS:
        return board_tools.invoke(name, args, workspace_id, apply_mode, scope.get("_board_topics"))
    if name in CATALOG_TOOL_NAMES:
        try:
            draft_move = (name == "move_file" and _optional_id(args.get("file_id"))
                          in scope.get("_draft_file_ids", ()))
            result = run_catalog_tool(name, args, workspace_id,
                                      "direct_apply" if draft_move else apply_mode, draft=draft_move)
            return {**result, "applied": False, "draft": True} if draft_move else result
        except (ValueError, TypeError) as error:
            return {"tool": name, "error": str(error)}
    if name == "list":
        if not workspace_id:
            return {"error": "workspace_id missing from run"}
        topic_id = _optional_id(args.get("topic_id"))
        return list_entities(
            workspace_id,
            kind=str(args.get("kind") or ""),
            topic_id=topic_id,
        )
    if name == "list_archived":
        if not workspace_id:
            return {"error": "workspace_id missing from run"}
        topic_id = _optional_id(args.get("topic_id"))
        return list_archived_files(workspace_id, topic_id=topic_id)
    if name == "find_file":
        if not workspace_id:
            return {"error": "workspace_id missing from run"}
        return find_file(
            workspace_id,
            file_id=_optional_id(args.get("file_id")),
            name=str(args.get("name") or "") or None,
            topic_id=_optional_id(args.get("topic_id")),
        )
    if name == "find_object":
        if not workspace_id:
            return {"error": "workspace_id missing from run"}
        return find_object(
            workspace_id,
            object_id=_optional_id(args.get("object_id")),
            name=str(args.get("name") or "") or None,
            type_=str(args.get("type") or "") or None,
            topic_id=_optional_id(args.get("topic_id")),
        )
    if name == "open_file":
        try:
            file_id = int(args["file_id"])
        except (KeyError, TypeError, ValueError):
            return {"error": "file_id required"}
        return _open_file(file_id, scope)
    if name == "get_agent_instructions" or (
        name == "reference" and args.get("section") == "instructions"
    ):
        from features.ai_actions.services.prompt import agent_instruction_document
        return agent_instruction_document(workspace_id)
    if name == "reference":
        if args.get("section") == "preferences":
            from features.system_guide.response_preferences import preferences
            return {"section": "preferences", "content": preferences(workspace_id)["text"]}

        from features.ai_actions.services.prompt import load_reference_section

        return {
            "section": str(args.get("section") or "all"),
            "catalog": [item["name"] for item in TOOL_DEFS],
            "content": load_reference_section(str(args.get("section") or "all")),
        }
    if name == "create_file":
        try:
            topic_id = int(args["topic_id"])
        except (KeyError, TypeError, ValueError):
            return {"error": "topic_id required", "tool": "create_file"}
        write_mode = resolve_write_mode("create_file", apply_mode)
        result = create_file(
            topic_id=topic_id,
            name=str(args.get("name") or ""),
            scope=scope,
            write_mode=write_mode,
        )
        if result.get("lifecycle") and result.get("file_id") is not None and "_draft_file_ids" in scope:
            scope["_draft_file_ids"].add(result["file_id"])
        return result
    if name in {"create_object", "upload_image"}:
        uploading = name == "upload_image"
        if not uploading and str(args.get("type", "")).strip() == "image":
            return {"error": "Use upload_image with an existing file", "tool": name}
        if uploading and bool(args.get("image")) == bool(args.get("image_base64")):
            return {"error": "Supply one image or image_base64", "tool": name}
        try:
            file_id = int(args["file_id"])
        except (KeyError, TypeError, ValueError):
            return {"error": "file_id required", "tool": name}
        if uploading:
            file = db.session.get(File, file_id)
            topic = db.session.get(Topic, file.topic_id) if file else None
            if (not topic or topic.workspace_id != workspace_id or topic.archived_at
                    or topic.is_system or file.archived_at
                    or (scope.get("file_ids") and file_id not in scope["file_ids"])
                    or (not scope.get("file_ids") and scope.get("topic_ids")
                        and topic.id not in scope["topic_ids"])):
                return {"tool": name, "error": "Live file outside scope or unavailable"}
        write_mode = resolve_write_mode(name, apply_mode)
        if write_mode == "notify_only":
            file = db.session.get(File, file_id)
            if file is None or file.archived_at is not None or not file_allowed(file, scope):
                return {"tool": name, "error": "live file not found"}
            return {"tool": name, "file_id": file_id, "applied": False, "write_mode": write_mode}
        if file_id in scope.get("_draft_file_ids", ()):
            write_mode = "direct_apply"
        after = _optional_id(args.get("after_line"))
        return create_object(
            file_id=file_id,
            type_="image" if uploading else str(args.get("type") or ""),
            upload=args if uploading else None,
            scope=scope,
            write_mode=write_mode,
            title=str(args.get("caption" if uploading else "title") or ""),
            body="" if uploading else str(args.get("body") or ""),
            after_line=after,
        )
    if name == "views":
        if not workspace_id:
            return {"error": "workspace_id missing from run", "tool": "views"}
        write_mode = resolve_write_mode("views", apply_mode)
        return views_tool(
            workspace_id=workspace_id,
            action=str(args.get("action") or ""),
            write_mode=write_mode,
            task_id=_optional_id(args.get("task_id")),
            object_id=_optional_id(args.get("object_id")),
            title=str(args.get("title") or ""),
            view_id=_optional_id(args.get("view_id")),
            section_name=str(args.get("section_name") or ""),
        )
    if name == "connect":
        if not workspace_id:
            return {"error": "workspace_id missing from run", "tool": "connect"}
        write_mode = resolve_write_mode("connect", apply_mode)
        return connect_tool(
            workspace_id=workspace_id,
            action=str(args.get("action") or ""),
            write_mode=write_mode,
            source_object_id=_optional_id(args.get("source_object_id")),
            source_task_id=_optional_id(args.get("source_task_id")),
            target_object_id=_optional_id(args.get("target_object_id")),
            text=str(args.get("text") or ""),
            segment_id=str(args.get("segment_id") or ""),
        )
    if name == "archive_file":
        try:
            file_id = int(args["file_id"])
        except (KeyError, TypeError, ValueError):
            return {"error": "file_id required", "tool": "archive_file"}
        if file_id in scope.get("_draft_file_ids", ()):
            from areas.objects.services.delete_cascade import delete_file_cascade
            delete_file_cascade(file_id)
            db.session.flush()
            return {"tool": name, "file_id": file_id, "draft_discarded": True}
        return archive_file_tool(file_id=file_id, scope=scope, write_mode=apply_mode)
    if name == "rename":
        if not workspace_id:
            return {"error": "workspace_id missing from run", "tool": "rename"}
        write_mode = resolve_write_mode("rename", apply_mode)
        return rename_tool(
            workspace_id=workspace_id,
            target=str(args.get("target") or ""),
            topic_id=_optional_id(args.get("topic_id")),
            file_id=_optional_id(args.get("file_id")),
            view_id=_optional_id(args.get("view_id")),
            name=str(args.get("name") or ""),
            topic_type=str(args.get("topic_type") or ""),
            write_mode=write_mode,
        )
    if name in WRITE_TOOL_NAMES or name == "update_file":
        # update_file kept as alias → patch_file for older prompts.
        tool_name = "patch_file" if name == "update_file" else name
        if tool_name == "create_object":
            return {"error": "use create_object handler", "tool": "create_object"}
        try:
            file_id = int(args["file_id"])
        except (KeyError, TypeError, ValueError):
            return {"error": "file_id required"}
        write_mode = resolve_write_mode(tool_name, apply_mode)
        if file_id in scope.get("_draft_file_ids", ()):
            write_mode = "direct_apply"
        if tool_name == "patch_file":
            edits = args.get("edits")
            if isinstance(edits, list):
                return patch_file(
                    file_id,
                    edits,
                    scope=scope,
                    write_mode=write_mode,
                )
            # Legacy update_file / old patch shape: full document_text.
            document_text = args.get("document_text")
            if document_text is None:
                document_text = args.get("body", "")
            if document_text is not None and str(document_text) != "":
                return apply_document_text(
                    file_id,
                    str(document_text),
                    scope=scope,
                    write_mode=write_mode,
                    tool_name="patch_file",
                )
            return {
                "error": "edits array required (op, line, end_line, text)",
                "tool": "patch_file",
            }
        document_text = args.get("document_text")
        if document_text is None:
            document_text = args.get("body", "")
        return apply_document_text(
            file_id,
            str(document_text or ""),
            scope=scope,
            write_mode=write_mode,
            tool_name=tool_name,
        )
    return {"error": f"unknown tool {name}"}
