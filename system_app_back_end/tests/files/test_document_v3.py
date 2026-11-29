"""Tests for legacy v3 JSON parse/migrate helpers."""

import json

from features.documents.services.document_marker_text import is_editor_text
from features.documents.services.document_v3 import (
    empty_document_json,
    insert_embed_block,
    migrate_v1_nodes_to_v3,
    parse_document,
    remove_object_embeds,
    serialize_document,
)


def test_empty_document():
    doc = parse_document("")
    assert doc["version"] == 3
    assert doc["blocks"] == []


def test_paragraph_round_trip():
    body = serialize_document(
        {
            "version": 3,
            "blocks": [
                {
                    "id": "b1",
                    "type": "paragraph",
                    "text": "Hello",
                    "spans": [
                        {
                            "start": 0,
                            "end": 5,
                            "bold": True,
                            "strikethrough": True,
                        }
                    ],
                }
            ],
        }
    )
    doc = parse_document(body)
    assert doc["blocks"][0]["text"] == "Hello"
    assert doc["blocks"][0]["spans"][0]["bold"] is True
    assert doc["blocks"][0]["spans"][0]["strikethrough"] is True


def test_insert_embed_block():
    from features.documents.services.document_marker_text import (
        DOCUMENT_TEXT_HEADER,
        embed_ids_in_text,
        strip_header,
    )

    body = empty_document_json()
    updated = insert_embed_block(body, 42, block_index=0, object_type="info")
    assert updated.startswith(DOCUMENT_TEXT_HEADER)
    assert embed_ids_in_text(strip_header(updated)) == {42}
    assert '[INFO id="42"]' in strip_header(updated)


def test_remove_object_embeds():
    from features.documents.services.document_marker_text import (
        embed_ids_in_text,
        migrate_v3_json_to_editor_text,
        strip_header,
    )

    body = migrate_v3_json_to_editor_text(
        serialize_document(
            {
                "version": 3,
                "blocks": [
                    {"id": "b1", "type": "paragraph", "text": "x", "spans": []},
                    {"id": "b2", "type": "embed", "object_id": 5},
                    {"id": "b3", "type": "paragraph", "text": "y", "spans": []},
                ],
            }
        ),
        objects_by_id={5: {"type": "info"}},
    )
    updated = remove_object_embeds(body, 5)
    assert embed_ids_in_text(strip_header(updated)) == set()
    assert "x" in strip_header(updated)
    assert "y" in strip_header(updated)


def test_migrate_plain_text():
    body = "Hello\n\n{{info:3}}\n"
    doc = parse_document(body)
    assert any(
        b.get("type") == "embed" and b.get("object_id") == 3 for b in doc["blocks"]
    )


def test_migrate_v1_nodes():
    nodes = [
        {"id": "n1", "type": "paragraph", "text": "Title", "spans": []},
        {"id": "n2", "type": "object", "object_type": "task_list", "object_id": 9},
    ]
    doc = migrate_v1_nodes_to_v3(nodes)
    assert doc["blocks"][0]["text"] == "Title"
    assert doc["blocks"][1]["object_id"] == 9


def test_insert_embed_block_writes_editor_text():
    body = empty_document_json()
    updated = insert_embed_block(body, 9, block_index=0, object_type="info")
    assert is_editor_text(updated)
    assert '[INFO id="9"]' in updated


def test_list_block_normalization():
    body = serialize_document(
        {
            "version": 3,
            "blocks": [
                {
                    "id": "b1",
                    "type": "list",
                    "list_style": "numbered",
                    "items": [{"id": "li1", "text": "One", "indent": 0, "spans": []}],
                }
            ],
        }
    )
    doc = parse_document(body)
    assert doc["blocks"][0]["type"] == "ordered_list"


def test_span_color_round_trip():
    body = serialize_document(
        {
            "version": 3,
            "blocks": [
                {
                    "id": "b1",
                    "type": "paragraph",
                    "text": "Red",
                    "spans": [{"start": 0, "end": 3, "color": "#E53935"}],
                }
            ],
        }
    )
    doc = parse_document(body)
    assert doc["blocks"][0]["spans"][0]["color"] == "#E53935"


def test_migrate_v2_inline():
    body = json.dumps(
        {
            "version": 2,
            "text": "Title\uFFFC",
            "spans": [],
            "regions": [],
            "embeds": [
                {
                    "id": "e1",
                    "kind": "object",
                    "object_type": "task_list",
                    "object_id": 9,
                    "offset": 5,
                }
            ],
        }
    )
    doc = parse_document(body)
    assert doc["version"] == 3
    assert doc["blocks"][0]["text"] == "Title"
    assert doc["blocks"][1]["object_id"] == 9


def test_new_file_default_is_v4_editor_text():
    from features.documents.services.document_marker_text import DOCUMENT_TEXT_HEADER

    body = empty_document_json()
    assert body.startswith(DOCUMENT_TEXT_HEADER)
