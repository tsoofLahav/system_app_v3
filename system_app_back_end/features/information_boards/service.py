"""Board commands. HTTP, the agent and MCP own their outer transactions."""
import re
from sqlalchemy import or_, and_
from infrastructure.persistence.models import (
    InformationBoard as Board,
    InformationWindow as Window,
    InformationWindowTopic as Membership,
    InformationPiece as Info,
    Topic,
    Workspace,
    BoardReview,
    ObjectEmbed,
    File,
    EntityTag,
    Link,
    db,
)


class Conflict(ValueError):
    pass


def linked_to(ids):
    return or_(
        Window.topic_id.in_(ids),
        Window.id.in_(
            db.session.query(Membership.window_id).filter(Membership.topic_id.in_(ids))
        ),
    )


def linked_ids(row):
    links = (
        Membership.query.filter_by(window_id=row.id)
        .order_by(Membership.order_index)
        .all()
    )
    return [link.topic_id for link in links] or ([row.topic_id] if row.topic_id else [])


def replace_links(row, ids):
    row.topic_id = ids[0] if ids else None
    db.session.flush()
    Membership.query.filter_by(window_id=row.id).delete()
    db.session.add_all(
        Membership(window_id=row.id, topic_id=tid, order_index=index)
        for index, tid in enumerate(ids)
    )


def detach_topic(topic_id):
    for row in Window.query.filter(linked_to([topic_id])).with_for_update().all():
        replace_links(row, [tid for tid in linked_ids(row) if tid != topic_id])
        db.session.get(Info, row.information_id).content_revision += 1


def text(data, key, required=False):
    value = data.get(key, "")
    if not isinstance(value, str) or (required and not value.strip()):
        raise ValueError(f"Invalid {key}")
    return value.strip() if required else value


def ordered(query, model):
    return query.order_by(model.order_index, model.id).all()


class Boards:
    def __init__(self, workspace_id):
        self.wid = workspace_id
        self.boards = Board.query.filter_by(workspace_id=workspace_id)
        self.windows = Window.query.join(Board).filter(
            Board.workspace_id == workspace_id
        )

    def limit_topics(self, ids):
        self.windows = self.windows.filter(linked_to(ids))
        self.boards = self.boards.filter(
            Board.id.in_(db.session.query(Window.board_id).filter(linked_to(ids)))
        )

    def board(self, bid):
        board = self.boards.filter(Board.id == bid).first()
        if not board:
            raise ValueError("Board not found")
        return board

    def window(self, wid):
        row = self.windows.filter(Window.id == wid).first()
        if not row:
            raise ValueError("Window not found")
        return row

    def topic(self, tid):
        topic = Topic.query.filter_by(
            id=tid,
            workspace_id=self.wid,
            archived_at=None,
            is_system=False,
            is_template=False,
        ).first()
        if not topic:
            raise ValueError("Topic unavailable")
        return topic

    def _link_source(self, embed_id):
        if type(embed_id) is not int or embed_id <= 0:
            raise ValueError("Invalid object_id")
        source = (db.session.query(ObjectEmbed, Topic).select_from(ObjectEmbed)
                 .join(File, File.id == ObjectEmbed.file_id)
                 .join(Topic, Topic.id == File.topic_id)
                 .filter(ObjectEmbed.id == embed_id, ObjectEmbed.type == "info",
                         Topic.workspace_id == self.wid, Topic.archived_at.is_(None),
                         File.archived_at.is_(None)).with_for_update().first())
        if not source or not source[0].information_id:
            raise ValueError("Information object unavailable")
        embed, topic = source
        info = db.session.get(Info, embed.information_id)
        if not info or info.archived_at is not None:
            raise ValueError("Information unavailable")
        return embed, topic, info

    def link_embed(self, board_id, embed_id, revision):
        Workspace.query.filter_by(id=self.wid).with_for_update().one()
        board = self.board(board_id)
        _, topic, info = self._link_source(embed_id)
        existing = self.windows.filter(Window.information_id == info.id).first()
        if existing:
            if existing.board_id != board.id:
                raise Conflict("Information already linked to another board")
            return self.describe(existing)
        if revision is not None and revision != info.content_revision:
            raise Conflict("Information changed. Reload before linking.")
        rows = ordered(self.windows.filter(Window.board_id == board.id), Window)
        row = Window(board_id=board.id, information_id=info.id,
                     order_index=rows[-1].order_index + 1 if rows else 0)
        db.session.add(row)
        from features.home_workspace.home_visits import home_topic_for_workspace

        home = home_topic_for_workspace(self.wid)
        if not topic.is_system and not topic.is_template and (not home or topic.id != home.id):
            replace_links(row, [topic.id])
        db.session.flush()
        return self.describe(row)

    def describe(self, row):
        info = db.session.get(Info, row.information_id)
        return dict(
            id=row.id,
            board_id=row.board_id,
            information_id=info.id,
            title=info.title,
            body=info.body,
            metadata=info.metadata_ or {},
            topic_id=row.topic_id,
            topic_ids=linked_ids(row),
            custom_color=row.custom_color,
            order_index=row.order_index,
            content_revision=info.content_revision,
        )

    def list_boards(self):
        return [
            dict(
                id=b.id,
                name=b.name,
                order_index=b.order_index,
                window_count=self.windows.filter(Window.board_id == b.id).count(),
            )
            for b in ordered(self.boards, Board)
        ]

    def find(self, board_id=None, topic_id=None, query=""):
        rows = self.windows
        if board_id is not None:
            self.board(board_id)
            rows = rows.filter(Window.board_id == board_id)
        if topic_id is not None:
            self.topic(topic_id)
            rows = rows.filter(linked_to([topic_id]))
        if query:
            rows = rows.join(Info, Window.information_id == Info.id).filter(
                or_(
                    Info.title.icontains(query, autoescape=True),
                    Info.body.icontains(query, autoescape=True),
                )
            )
        rows = rows.order_by(
            Board.order_index, Board.id, Window.order_index, Window.id
        ).all()
        return [self.describe(row) for row in rows]

    def read(self, op, a):
        if op == "list_information_boards":
            return {"boards": self.list_boards()}
        if op == "get_information_window":
            return self.describe(self.window(a["window_id"]))
        if op == "open_information_board":
            b = self.board(a["board_id"])
            return dict(id=b.id, name=b.name, windows=self.find(b.id))
        return {
            "windows": self.find(a.get("board_id"), a.get("topic_id"), text(a, "query"))
        }

    def before(self, op, a):
        if op == "link_information_object_to_board":
            board = self.board(a["board_id"])
            embed, topic, info = self._link_source(a["object_id"])
            return dict(board_id=board.id, name=board.name, file_id=embed.file_id,
                        source_topic_id=topic.id, information_id=info.id,
                        content_revision=info.content_revision)
        if op == "create_information_board":
            return {}
        if op == "create_information_window":
            return {"board_id": a["board_id"], "name": self.board(a["board_id"]).name}
        if op == "reorder_information_boards":
            return {"boards": self.list_boards()}
        if "window_id" in a:
            return self.describe(self.window(a["window_id"]))
        return self.read("open_information_board", a)

    def write(self, op, a):
        if op == "link_information_object_to_board":
            return self.link_embed(a["board_id"], a["object_id"], None)
        if op.startswith("reorder_"):
            if op == "reorder_information_boards":
                rows = ordered(self.boards, Board)
            else:
                b = self.board(a["board_id"])
                rows = ordered(self.windows.filter(Window.board_id == b.id), Window)
            ids = a["ids"]
            if (
                not isinstance(ids, list)
                or any(type(i) != int for i in ids)
                or sorted(ids) != sorted(r.id for r in rows)
            ):
                raise Conflict("Order must include each current item exactly once")
            for row in rows:
                row.order_index = ids.index(row.id)
            db.session.flush()
            return {"ids": ids}
        if op == "create_information_board":
            if not isinstance(a.get("windows", []), list):
                raise ValueError("Invalid windows")
            rows = ordered(self.boards, Board)
            b = Board(
                workspace_id=self.wid,
                name=text(a, "name", True),
                order_index=rows[-1].order_index + 1 if rows else 0,
            )
            db.session.add(b)
            db.session.flush()
            for item in a.get("windows", []):
                if not isinstance(item, dict):
                    raise ValueError("Invalid window")
                self.write("create_information_window", {**item, "board_id": b.id})
            return self.read("open_information_board", {"board_id": b.id})
        if op == "update_information_board":
            b = self.board(a["board_id"])
            b.name = text(a, "name", True)
            return dict(id=b.id, name=b.name)
        if op == "delete_information_board":
            b = self.board(a["board_id"])
            windows = self.windows.filter(Window.board_id == b.id).all()
            if a["window_count"] != len(windows):
                raise Conflict("Window count changed")
            for row in windows:
                self.remove(row)
            db.session.delete(b)
            return {"deleted_board_id": b.id}
        if op == "create_information_window":
            b = self.board(a["board_id"])
            rows = ordered(Window.query.filter_by(board_id=b.id), Window)
            info = Info(title="", body="", metadata_={})
            db.session.add(info)
            db.session.flush()
            row = Window(
                board_id=b.id,
                information_id=info.id,
                order_index=rows[-1].order_index + 1 if rows else 0,
            )
            db.session.add(row)
        else:
            row = self.window(a["window_id"])
            info = db.session.get(Info, row.information_id)
            if info.content_revision != a["base_revision"]:
                raise Conflict("Window changed. Reload before editing.")
            if op == "delete_information_window":
                self.remove(row)
                return {"deleted_window_id": row.id}
            if op != "update_information_window":
                raise ValueError("Unknown operation")
            info.content_revision += 1
        if "topic_ids" in a or "topic_id" in a:
            if "topic_ids" in a and "topic_id" in a:
                raise ValueError("Provide topic_ids or topic_id, not both")
            ids = a.get(
                "topic_ids", [] if a.get("topic_id") is None else [a.get("topic_id")]
            )
            if not isinstance(ids, list) or any(
                type(t) is not int or t <= 0 for t in ids
            ):
                raise ValueError("Expected a list of topic IDs")
            if len(set(ids)) != len(ids):
                raise ValueError("Duplicate topic")
            if "topic_ids" not in a and row.id and len(linked_ids(row)) > 1:
                raise Conflict("This window has multiple links. Use topic_ids.")
            from features.home_workspace.home_visits import home_topic_for_workspace

            if ids:
                home = home_topic_for_workspace(self.wid)
                if home and home.id in ids:
                    raise ValueError("Home cannot be linked to information windows")
            replace_links(row, [self.topic(t).id for t in ids])
        if "custom_color" in a:
            color = a["custom_color"]
            if color is not None and not re.fullmatch("#[0-9A-Fa-f]{6}", color):
                raise ValueError("Expected #RRGGBB")
            row.custom_color = color
        previous = (info.title, info.body)
        metadata = dict(info.metadata_ or {})
        for key in ("title", "body"):
            if key in a:
                value = text(a, key)
                if value != getattr(info, key):
                    metadata.pop("spans" if key == "body" else "title_spans", None)
                setattr(info, key, value)
        if "metadata" in a:
            if not isinstance(a["metadata"], dict):
                raise ValueError("Invalid formatting")
            metadata = a["metadata"]
            for field in ("title_spans", "spans"):
                spans = metadata.get(field, [])
                if not isinstance(spans, list) or not all(
                    isinstance(s, dict) for s in spans
                ):
                    raise ValueError("Invalid text spans")
        info.metadata_ = metadata
        if previous != (info.title, info.body):
            from features.embedded_items.description_anchor_remap import (
                compose_info_text, remap_description_links_for_text)
            from features.embedded_items.inner_tasks import sync_outer_tasks_from_info
            for embed in ObjectEmbed.query.filter_by(information_id=info.id, type="info"):
                remap_description_links_for_text(
                    source_type="info", source_id=embed.id,
                    old_text=compose_info_text(*previous),
                    new_text=compose_info_text(info.title, info.body))
                if previous[1] != info.body:
                    sync_outer_tasks_from_info(info)
        db.session.flush()
        return self.describe(row)

    def remove(self, row):
        iid = row.information_id
        shared = ObjectEmbed.query.filter_by(information_id=iid).first()
        if not shared and (
            EntityTag.query.filter_by(entity_type="info", entity_id=iid).first()
            or Link.query.filter(
                or_(
                    and_(Link.source_type == "info", Link.source_id == iid),
                    and_(Link.target_type == "info", Link.target_id == iid),
                )
            ).first()
        ):
            raise Conflict("Information is still referenced")
        info = db.session.get(Info, iid)
        Membership.query.filter_by(window_id=row.id).delete()
        db.session.delete(row)
        db.session.flush()
        if not shared:
            db.session.delete(info)

    def command(self, op, args, mode):
        # Serialize structural changes and approval checks per workspace.
        Workspace.query.filter_by(id=self.wid).with_for_update().one()
        if mode == "direct_apply":
            return dict(applied=True, result=self.write(op, args))
        previous = self.before(op, args)
        with db.session.begin_nested() as preview:
            proposed = self.write(op, args)
            preview.rollback()
        if mode == "notify_only":
            return dict(applied=False, preview=proposed)
        review = BoardReview(
            workspace_id=self.wid,
            operation=op,
            arguments=args,
            previous=previous,
            proposed=proposed,
        )
        db.session.add(review)
        db.session.flush()
        return dict(
            applied=False,
            status="pending_review",
            board_review_id=review.id,
            operation=op,
        )

    def decide(self, rid, decision):
        Workspace.query.filter_by(id=self.wid).with_for_update().one()
        review = BoardReview.query.filter_by(workspace_id=self.wid, id=rid).first()
        if not review or decision not in ("accept", "reject"):
            raise ValueError("Invalid review or decision")
        if decision == "accept":
            previous = self.before(review.operation, review.arguments)

            # A pending single-topic proposal can predate migration 033.
            def upgrade(snapshot):
                if "topic_id" in snapshot and "topic_ids" not in snapshot:
                    snapshot["topic_ids"] = (
                        [snapshot["topic_id"]] if snapshot["topic_id"] else []
                    )
                for child in snapshot.get("windows", []):
                    upgrade(child)

            upgrade(review.previous)
            if review.previous != previous:
                raise Conflict("Information changed since the proposal")
            self.write(review.operation, review.arguments)
        db.session.delete(review)
        return {"decision": decision}
