from features.embedded_items.table_payload import (
    chart_enabled,
    empty_chart_table_payload,
    normalize_table_payload,
    rows_to_labels_values,
)


def test_normalize_legacy_graph_shape():
    payload = normalize_table_payload(
        {
            "labels": ["A", "B"],
            "values": ["1", "2"],
            "chartType": "bar",
            "colors": ["#111", "#222"],
        }
    )
    assert chart_enabled(payload)
    assert payload["chart"]["chartType"] == "bar"
    assert payload["rows"][0][0]["text"] == "A"
    assert payload["rows"][1][1]["text"] == "2"
    labels, values = rows_to_labels_values(payload)
    assert labels == ["A", "B"]
    assert values == ["1", "2"]


def test_empty_chart_defaults():
    payload = empty_chart_table_payload()
    assert chart_enabled(payload)
    assert len(payload["rows"]) == 2
    assert payload["rows"][0][0]["text"] == ""
    assert payload["rows"][1][1]["text"] == ""


def test_plain_rows_not_chart():
    payload = normalize_table_payload(
        {"rows": [[{"text": "H1"}, {"text": "H2"}]]}
    )
    assert not chart_enabled(payload)


def test_normalize_keeps_cell_spans():
    payload = normalize_table_payload(
        {
            "rows": [
                [
                    {
                        "text": "Bold",
                        "spans": [{"start": 0, "end": 4, "bold": True}],
                    },
                    {"text": "plain"},
                ]
            ]
        }
    )
    assert payload["rows"][0][0]["spans"] == [
        {"start": 0, "end": 4, "bold": True}
    ]
    assert payload["rows"][0][1]["spans"] == []


def test_normalize_keeps_look():
    payload = normalize_table_payload(
        {
            "look": "lined",
            "rows": [[{"text": "H1"}, {"text": "H2"}]],
        }
    )
    assert payload["look"] == "lined"
    assert not chart_enabled(payload)

    legacy = normalize_table_payload(
        {"look": "open", "labels": ["A"], "values": ["1"]}
    )
    assert legacy["look"] == "open"
    assert chart_enabled(legacy)


def test_folded_columns_round_trip():
    data = {"rows": [[{"text": "a"}, {"text": "b"}]], "folded_columns": [1, -1, 1, 2, True, "0"]}
    saved = normalize_table_payload(data)
    assert saved["folded_columns"] == [1]
    assert normalize_table_payload(saved) == saved
    assert "folded_columns" not in normalize_table_payload(dict(saved, folded_columns=[]))
