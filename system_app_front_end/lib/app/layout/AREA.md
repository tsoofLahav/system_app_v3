# File layout · Flutter

[Parent guide](../AREA.md)

![Topic file slots → Layout board → Visible file panes](architecture.svg)

Translate file slots into a presentation. Drop handling and layout selection belong here while document editing stays inside each pane.

Start with [file_layout_board.dart](file_layout_board.dart), [file_drop.dart](file_drop.dart), [topic_file_slots.dart](topic_file_slots.dart).

## Verification

Switch layouts and verify each pane still targets its file.

TopicPresentationController.hasWorkTray identifies task views, boards, linked windows and Tasks Now for keyboard dismissal.
