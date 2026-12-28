"""Expose visible lines only. Keep structural markers under server control."""
import copy
import re

from features.documents.services.document_agent_text import agent_text_to_editor_text
from features.documents.services.document_marker_text import _SPACER_RE
from .pending_reviews import build_hunks, merge_agent_text

_OPEN = re.compile(r'^\[(INFO|TABLE|TASK_LIST|GRAPH|IMAGE|BULLET_LIST|ORDERED_LIST)\b(?: id="(\d+)")?')
_SECTIONS = {"ACTIVE:", "INACTIVE:", "PENDING:", "DONE:", "SKIPPED:"}


def _groups(lines):
    """Yield start, inclusive end, type, object id and selectable line numbers."""
    i = 0
    while i < len(lines):
        match = _OPEN.match(lines[i])
        if not match:
            visible = lines[i].strip() and not _SPACER_RE.fullmatch(lines[i].strip())
            yield i, i, None, None, [i] if visible else []
            i += 1
            continue
        kind, key = match.groups()
        end = i
        if kind != "IMAGE" or (i + 1 < len(lines) and lines[i+1].startswith('url="')):
            try:
                end = lines.index(f"[/{kind}]", i+1)
            except ValueError:
                pass
        visible = [n for n in range(i+1, end) if lines[n].strip()
                   and not (kind == "TASK_LIST" and lines[n] in _SECTIONS)]
        if kind in ("GRAPH", "IMAGE") or not visible:
            visible = [i]
        yield i, end, kind, int(key) if key else None, visible
        i = end + 1


def draft_hunks(text):
    visible = {i for *_, indices in _groups(text.splitlines()) for i in indices}
    hunks = []
    for h in build_hunks("", text):
        if h["new_start"] - 1 in visible:
            hunks.append(h)
    return hunks


def selected_snapshot(row, decisions):
    snapshot = row.lifecycle["snapshot"]
    if not decisions:  # Earlier clients sent [] to accept the entire draft.
        return snapshot
    text = row.new_agent_text
    lines = text.splitlines()
    hunks = build_hunks("", text)
    choices = {d.get("hunk_id"): d for d in decisions
               if isinstance(d, dict) and isinstance(d.get("hunk_id"), str)}
    expected = {h["id"] for h in draft_hunks(text)}
    if len(choices) != len(decisions) or set(choices) != expected:
        raise ValueError("Every visible draft line needs exactly one decision")
    if any(d.get("choice") not in ("accept", "reject") or "replacement_text" in d
           for d in decisions):
        raise ValueError("Invalid draft decision")
    rejected = {i for i, h in enumerate(hunks)
                if choices.get(h["id"], {}).get("choice") == "reject"}
    if not rejected:
        return snapshot
    objects = {int(o["id"]): copy.deepcopy(o) for o in snapshot.get("objects", [])}
    for start, end, kind, key, visible in _groups(lines):
        if not visible or rejected.isdisjoint(visible):
            continue
        if all(i in rejected for i in visible):
            rejected.update(range(start, end+1))
            continue
        obj = objects.get(key)
        if obj is None:
            continue
        if kind == "INFO":
            info = obj["information"]
            info["title"] = "" if start+1 in rejected else lines[start+1]
            info["body"] = "\n".join(lines[i] for i in range(start+2, end) if i not in rejected)
        elif kind == "TABLE":
            rows = obj["payload"]["rows"]
            if len(rows) != end-start-1:
                raise ValueError("Draft table rows changed")
            obj["payload"]["rows"] = [r for i, r in enumerate(rows, start+1) if i not in rejected]
        elif kind == "TASK_LIST":
            tasks = (obj.get("task_list") or {}).get("tasks") or obj.get("tasks") or []
            order = ["active", "pending", "inactive", "skipped", "done"]
            ordered = sorted(tasks, key=lambda t: (order.index(t["status"]), t.get("list_order_index", 0), t["id"]))
            if len(ordered) != len(visible):
                raise ValueError("Draft task rows changed")
            keep = {t["id"] for i, t in zip(visible, ordered) if i not in rejected}
            obj["tasks"] = [t for t in tasks if t["id"] in keep]
            if obj.get("task_list"):
                obj["task_list"]["tasks"] = obj["tasks"]
    merged, error = merge_agent_text("", text, [
        {"hunk_id": h["id"], "choice": "reject" if i in rejected else "accept"}
        for i, h in enumerate(hunks)])
    if error:
        raise ValueError(error)
    body, updates, errors = agent_text_to_editor_text(merged, known_object_ids=set(objects))
    if errors:
        raise ValueError("; ".join(errors))
    return {"document_json": body, "objects": [v for k, v in objects.items() if k in updates]}
