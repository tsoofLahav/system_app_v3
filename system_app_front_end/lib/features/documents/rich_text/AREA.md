# Rich text editing · Flutter

[Parent guide](../AREA.md)

![Selection and input → Span controller → Formatted field](architecture.svg)

Coordinate formatting ranges, lists and table editing. Direction-sensitive pointer and caret behavior belongs in rtl/.

Start with [formatted_text_field.dart](formatted_text_field.dart), [span_text_editing_controller.dart](span_text_editing_controller.dart), [rich_table_editor.dart](rich_table_editor.dart).

## Verification

Format a selection and confirm adjacent spans keep their style.
