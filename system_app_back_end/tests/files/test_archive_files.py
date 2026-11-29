"""Archive listing: pages of names, heading search, no document bodies."""

import inspect
from unittest.mock import patch

from infrastructure.persistence.models import File

from features.documents.routes import files as files_routes
from features.catalog.archive_files import (
    archived_file_matches_query,
    heading_texts_from_body,
)
from features.documents.services import file_ops


def test_headings_come_from_hash_lines_not_pointers():
    body = (
        "%%system_app_document v4\n"
        "# Weekly\n"
        "\n"
        "Hello\n"
        "\n"
        "## Notes\n"
        "\n"
        '[INFO id="3"]\n'
    )
    assert heading_texts_from_body(body) == ["Weekly", "Notes"]


def test_heading_extractor_skips_empty_hashes():
    assert heading_texts_from_body("#   \nplain") == []


def test_archive_search_matches_name_or_heading_not_body():
    body = "%%system_app_document v4\n# Weekly review\n\nsecret body text\n"
    assert archived_file_matches_query(
        name="Q3 notes", document_json=body, q="q3"
    )
    assert archived_file_matches_query(
        name="Q3 notes", document_json=body, q="weekly"
    )
    assert not archived_file_matches_query(
        name="Q3 notes", document_json=body, q="secret"
    )


def test_archive_list_route_is_paged():
    source = inspect.getsource(files_routes.list_archived_files_by_topic)
    assert "limit" in source
    assert "offset" in source
    assert "q" in source


def test_unarchive_puts_the_file_first():
    restored = File(id=3, topic_id=1, name="Restored", order_index=99, archived_at=object())
    siblings = [File(id=1, topic_id=1, name="First", order_index=0),
                File(id=2, topic_id=1, name="Second", order_index=1)]
    with patch.object(file_ops, "File") as files:
        query = files.query.filter_by.return_value.filter.return_value.filter.return_value
        query.order_by.return_value.all.return_value = siblings
        assert file_ops.unarchive_file(restored) is restored
    assert restored.archived_at is None
    assert [f.order_index for f in [restored, *siblings]] == [0, 1, 2]
