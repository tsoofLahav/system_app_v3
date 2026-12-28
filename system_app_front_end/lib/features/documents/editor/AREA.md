# Document editing · Flutter

[Parent guide](../AREA.md)

![Document pane → Editor and controller → Edited document draft](architecture.svg)

Coordinate selection, caret sessions and insertion around the document model. Delegate inline task rendering to embeds/.

Start with [document_pane.dart](document_pane.dart), [document_editor.dart](document_editor.dart), [document_editor_controller.dart](document_editor_controller.dart).

## Verification

Insert text around an embed and verify the caret and saved order.
