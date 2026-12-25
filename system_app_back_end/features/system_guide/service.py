from collections import defaultdict
from werkzeug.exceptions import BadRequest, Conflict, NotFound
from infrastructure.persistence.models import (
    db,
    Workspace,
    TopicType,
    Topic,
    File,
    View,
    AiAction,
    Automation,
    InformationBoard,
    InformationPiece,
    InformationWindow,
    InformationWindowTopic,
    SystemGuideEntry as Entry,
    SystemGuideReview as Review,
)
from .purpose import set_purpose

DOCS = ("principles", "types", "structure", "actions", "views", "automations", "rules")
PURPOSES = {"type": TopicType, "action": AiAction, "automation": Automation}


# Never serialize arbitrary step arguments, prompts, credentials or document text.
def config(value):
    if not isinstance(value, dict):
        return {}
    fields = (
        "kind",
        "type",
        "topic_id",
        "topic_type_id",
        "file_id",
        "source_file_id",
        "target_file_id",
        "source_topic_id",
        "target_topic_id",
        "view_id",
        "action_id",
        "ai_action_id",
        "task_list_id",
        "section_key",
        "template_slot",
        "older_than_days",
        "file_name",
        "name",
        "requires_user_input",
        "apply_mode",
        "model",
        "event",
        "mode",
        "time",
        "frequency",
        "window_duration_minutes",
    )
    out = {k: value[k] for k in fields if isinstance(value.get(k), (int, str, bool))}
    for k in ("topic_ids", "file_ids", "days"):
        if isinstance(value.get(k), list):
            out[k] = [i for i in value[k] if isinstance(i, int)]
    for k in ("source", "target", "destination"):
        if isinstance(value.get(k), dict):
            out[k] = config(value[k])
    return out


class Guide:
    def __init__(self, wid):
        self.wid = wid
        if not wid or not db.session.get(Workspace, wid):
            raise NotFound()
        self.docs = {k: [] for k in DOCS}
        self.entries = {}
        self.notes = {
            e.entry_key: i
            for e, i in db.session.query(Entry, InformationPiece)
            .join(InformationPiece, InformationPiece.id == Entry.information_id)
            .filter(Entry.workspace_id == wid, InformationPiece.archived_at.is_(None))
        }
        self.build()

    def add(self, doc, kind, row, fields, facts, refs=()):
        rid = row.id if row else 0
        item = dict(
            kind=kind,
            id=rid,
            name=row.name if row else "",
            name_he=getattr(row, "name_he", None) or "",
            facts=facts,
            fields=[],
            refs=list(refs),
        )
        self.docs[doc].append(item)
        for field in fields:
            key = f"{doc}:{kind}:{rid}:{field}"
            info = self.notes.get(key)
            if field == "purpose" and kind in PURPOSES:
                text, rev, meta = row.purpose, row.purpose_revision, {}
            else:
                text, rev, meta = (
                    (info.body, info.content_revision, info.metadata_)
                    if info
                    else ("", 0, {})
                )
            entry = dict(key=key, field=field, text=text, revision=rev, metadata=meta)
            item["fields"].append(entry)
            self.entries[key] = (row, entry)

    def build(self):
        def rows(model):
            return (
                model.query.filter_by(workspace_id=self.wid)
                .order_by(getattr(model, "order_index", model.id), model.id)
                .all()
            )

        types = rows(TopicType)
        topics = [t for t in rows(Topic) if not t.archived_at and not t.is_system]
        live = {
            t.id: t for t in topics if not t.is_template and t.name.lower() != "home"
        }
        templates = {t.id for t in topics if t.is_template}
        files = defaultdict(list)
        for f in (
            File.query.filter(
                File.topic_id.in_([t.id for t in topics]), File.archived_at.is_(None)
            )
            .with_entities(File.id, File.name, File.topic_id, File.meta)
            .order_by(File.order_index, File.id)
        ):
            files[f.topic_id].append(f)
        views = [v for v in rows(View) if not v.archived_at]
        boards = rows(InformationBoard)
        actions = rows(AiAction)
        autos = rows(Automation)
        self.add(
            "principles",
            "workspace",
            None,
            ["mission", "goals", "principles"],
            dict(
                topics=len(live),
                types=len(types),
                views=len(views),
                boards=len(boards),
                actions=len(actions),
                automations=len(autos),
            ),
        )
        for t in types:
            members = [x for x in live.values() if x.topic_type_id == t.id]
            base = (
                files[t.template_topic_id] if t.template_topic_id in templates else []
            )
            refs = [f"topic:{x.id}" for x in members]
            self.add(
                "types",
                "type",
                t,
                ["purpose", "definition", "boundaries", "criteria"],
                dict(topics=[x.name for x in members], template_files=len(base)),
                refs,
            )

            def slot(f):
                value = (f.meta or {}).get("template_slot")
                return value.strip() if isinstance(value, str) else None

            differences = []
            exceptions = []
            for x in members:
                matches = defaultdict(list)
                for f in files[x.id]:
                    matches[slot(f)].append(f)
                extra = [
                    f
                    for f in files[x.id]
                    if not slot(f)
                    or len(matches[slot(f)]) != 1
                    or sum(slot(b) == slot(f) for b in base) != 1
                ]
                missing = [
                    b.name for b in base if not slot(b) or len(matches[slot(b)]) != 1
                ]
                exceptions.extend((x, f) for f in extra)
                if missing or extra:
                    differences.append(
                        dict(
                            topic=x.name,
                            missing=missing,
                            unmatched=[f.name for f in extra],
                        )
                    )
            self.add(
                "structure",
                "type",
                t,
                [],
                dict(template_files=len(base), differences=differences),
                refs,
            )
            for f in base:
                self.add(
                    "structure",
                    "file",
                    f,
                    ["purpose", "content"],
                    dict(type=t.name, type_he=t.name_he or t.name),
                    [f"type:{t.id}", *refs],
                )
            for x, f in exceptions:
                self.add(
                    "structure",
                    "file",
                    f,
                    ["purpose", "content"],
                    dict(topic=x.name),
                    [f"topic:{x.id}", f"type:{t.id}"],
                )
        for x in live.values():
            if x.topic_type_id is None:
                for f in files[x.id]:
                    self.add(
                        "structure",
                        "file",
                        f,
                        ["purpose", "content"],
                        dict(topic=x.name),
                        [f"topic:{x.id}"],
                    )
                self.add(
                    "structure",
                    "topic",
                    x,
                    [],
                    dict(unmatched=[f.name for f in files[x.id]]),
                )
        for a in actions:
            refs = [
                f"{k}:{i}"
                for k, i in [("topic", a.topic_id), ("type", a.topic_type_id)]
                if i
            ]
            self.add(
                "actions",
                "action",
                a,
                ["purpose", "usage"],
                dict(
                    model=a.model or "default",
                    apply_mode=a.apply_mode,
                    topic_id=a.topic_id,
                    topic_type_id=a.topic_type_id,
                    requires_user_input=a.requires_user_input,
                ),
                refs,
            )
        for v in views:
            layout = v.layout_config or {}
            self.add(
                "views",
                "view",
                v,
                ["purpose", "usage"],
                dict(
                    display_mode=layout.get("display_mode", "by_section"),
                    sections=[
                        s.get("name")
                        for s in layout.get("sections") or []
                        if isinstance(s, dict)
                    ],
                ),
            )
        windows = defaultdict(list)
        links = defaultdict(list)
        ids = [b.id for b in boards]
        for link in (
            InformationWindowTopic.query.join(
                InformationWindow,
                InformationWindow.id == InformationWindowTopic.window_id,
            )
            .filter(InformationWindow.board_id.in_(ids))
            .order_by(InformationWindowTopic.order_index)
        ):
            if link.topic_id in live:
                links[link.window_id].append(link.topic_id)
        for w, title in (
            db.session.query(InformationWindow, InformationPiece.title)
            .join(
                InformationPiece,
                InformationPiece.id == InformationWindow.information_id,
            )
            .filter(InformationWindow.board_id.in_(ids))
            .order_by(InformationWindow.order_index)
        ):
            windows[w.board_id].append(
                (title, links[w.id] or ([w.topic_id] if w.topic_id in live else []))
            )
        for b in boards:
            self.add(
                "views",
                "board",
                b,
                ["purpose", "usage"],
                dict(
                    windows=[
                        dict(title=n, topics=[live[i].name for i in ts])
                        for n, ts in windows[b.id]
                    ]
                ),
                [f"topic:{i}" for _, ts in windows[b.id] for i in ts],
            )
        for a in autos:
            scope = config(a.scope)
            steps = [config(x) for x in a.steps or []]
            refs = [f"view:{a.view_id}"] if a.view_id else []
            for step in [scope, *steps]:
                refs.extend(f"topic:{i}" for i in step.get("topic_ids", []))
                for k, prefix in [
                    ("action_id", "action"),
                    ("ai_action_id", "action"),
                    ("topic_id", "topic"),
                    ("topic_type_id", "type"),
                    ("view_id", "view"),
                    ("file_id", "file"),
                ]:
                    if step.get(k):
                        refs.append(f"{prefix}:{step[k]}")
            self.add(
                "automations",
                "automation",
                a,
                ["purpose", "logic"],
                dict(
                    enabled=a.enabled,
                    kind=a.kind,
                    schedule=a.schedule,
                    timezone=a.timezone,
                    trigger=config(a.trigger),
                    scope=scope,
                    steps=steps,
                    view_id=a.view_id,
                    section_key=a.section_key,
                    window_duration_minutes=a.window_duration_minutes,
                ),
                refs,
            )
        self.add(
            "rules",
            "workspace",
            None,
            ["update", "refine", "move", "archive"],
            dict(
                actions=[a.name for a in actions], automations=[a.name for a in autos]
            ),
        )
        self.live = live
        self.file_topics = {
            f.id: tid for tid, items in files.items() for f in items if tid in live
        }

    def entry(self, key, rev):
        if key not in self.entries:
            raise NotFound("Unknown guidance entry")
        row, e = self.entries[key]
        if type(rev) != int or rev != e["revision"]:
            raise Conflict("Guidance changed")
        return row, e

    def write(self, key, data):
        row, e = self.entry(key, data.get("base_revision"))
        value = data.get("text")
        if not isinstance(value, str):
            raise BadRequest("Expected text")
        kind = key.split(":")[1]
        if e["field"] == "purpose" and kind in PURPOSES:
            set_purpose(row, dict(purpose=value, purpose_revision=e["revision"]))
            return dict(e, text=row.purpose, revision=row.purpose_revision)
        info = self.notes.get(key)
        if not info:
            info = InformationPiece()
            db.session.add(info)
            db.session.flush()
            db.session.add(
                Entry(workspace_id=self.wid, entry_key=key, information_id=info.id)
            )
        meta = data.get("metadata", {})
        if not isinstance(meta, dict) or set(meta) - {"spans"}:
            raise BadRequest("Invalid metadata")
        info.body = value
        info.metadata_ = meta
        db.session.flush()
        return dict(e, text=value, revision=info.content_revision, metadata=meta)
