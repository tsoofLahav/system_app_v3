# Embedded data · Flutter

[Parent guide](../AREA.md)

![Object response → Payload models → Embed state](architecture.svg)

Decode object metadata and type-specific payloads separately. The document retains a reference to the item.

Start with [object_service.dart](object_service.dart), [object_embed.dart](object_embed.dart), [table_payload.dart](table_payload.dart).

## Verification

Reload a table and compare folded columns and widths.
