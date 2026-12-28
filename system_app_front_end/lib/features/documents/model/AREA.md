# Document model · Flutter

[Parent guide](../AREA.md)

![Marker text → Codec and buffer → Editor nodes](architecture.svg)

Translate marker text and embedded references into editable structure. Keep direction markers intact during serialization.

Start with [document_buffer.dart](document_buffer.dart), [document_text_codec.dart](document_text_codec.dart), [marker_super_editor_bridge.dart](marker_super_editor_bridge.dart).

## Verification

Round-trip mixed Hebrew and English text with an embed.

[The SE bridge](marker_super_editor_bridge.dart) preserves exact mixed size, color, emphasis and link ranges per physical line. Check marker_super_editor_bridge_test.dart.
