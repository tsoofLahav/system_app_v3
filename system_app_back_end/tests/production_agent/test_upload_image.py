import base64
from io import BytesIO
from unittest.mock import patch

import pytest
from flask import current_app
from PIL import Image
from features.ai_actions.services.tool_catalog import execute_tool, TOOL_DEFS
from features.change_review.pending_reviews import finish_pending, build_hunks
from infrastructure.media.upload import upload_bp
from infrastructure.persistence.models import db, File, ObjectEmbed, AgentImage, AgentPendingReview
from tests.production_agent.test_create_file_review import database


def picture(fmt="PNG"):
    buf = BytesIO()
    Image.new("RGB", (4, 3), "red").save(buf, format=fmt)
    return buf.getvalue()


def mcp(**kwargs):
    pytest.importorskip("mcp")
    from infrastructure.mcp_adapter.server import _invoke
    return _invoke(current_app._get_current_object(), 1, "upload_image",
                   {"file_id": 1, "base_revision": 1, **kwargs})


@pytest.mark.parametrize("fmt", ["PNG", "JPEG", "WEBP", "GIF"])
def test_round_trip(database, fmt):
    current_app.register_blueprint(upload_bp)
    data = picture(fmt)
    result = mcp(image_base64=base64.b64encode(data).decode(), caption="כותרת")
    assert result["status"] == "applied"
    embed = db.session.get(ObjectEmbed, result["object_id"])
    assert embed.payload["caption"] == "כותרת"
    assert current_app.test_client().get(embed.payload["url"]).data == data
    assert db.session.get(File, 1).content_revision == 2
    assert "error" in mcp(image_base64=base64.b64encode(data).decode())
    assert AgentImage.query.count() == 1


def test_no_generation_or_out_of_scope_writes(database):
    schema = next(t for t in TOOL_DEFS if t["name"] == "create_object")
    assert "image" not in schema["parameters"]["properties"]["type"]["enum"]
    assert "error" in execute_tool("create_object", dict(file_id=1, type="image", body="cat"),
                                   workspace_id=1, apply_mode="direct_apply")
    for args in [{"image_base64": "not an image"}, {"image_base64": "YWJj"},
                 {"image": {"file_id": "abc", "download_url": "https://example.com/x"}}]:
        assert "error" in mcp(**args)
    args = dict(file_id=1, image_base64=base64.b64encode(picture()).decode())
    for wid, scope in [(2, {}), (1, {"file_ids": [2]})]:
        assert "error" in execute_tool("upload_image", args, workspace_id=wid, scope=scope,
                                       apply_mode="direct_apply")
    assert AgentImage.query.count() == ObjectEmbed.query.count() == 0


def test_chatgpt_attachment_preview_and_review(database):
    ref = {"file_id": "file-1", "download_url": "https://files.oaiusercontent.com/signed"}
    before = db.session.get(File, 1).document_json
    with patch("infrastructure.media.agent_image.httpx.stream") as stream:
        stream.return_value.__enter__.return_value.iter_raw.return_value = [picture()]
        preview = mcp(image=ref, apply_mode="notify_only")
        assert preview["status"] == "preview" and "signed" not in str(preview)
        stream.assert_not_called()
        assert AgentImage.query.count() == 0
        result = mcp(image=ref, apply_mode="review")
        assert result["status"] == "pending_review"
        stream.assert_called_once()
    db.session.expire_all()
    assert db.session.get(File, 1).document_json == before
    pending = AgentPendingReview.query.one()
    decisions = [{"hunk_id": h["id"], "choice": "accept"}
                 for h in build_hunks(pending.old_agent_text, pending.new_agent_text)]
    assert decisions and finish_pending(1, decisions=decisions)["ok"]
    assert db.session.get(File, 1).document_json != before
