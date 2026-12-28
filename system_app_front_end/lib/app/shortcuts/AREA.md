# Keyboard shortcuts · Flutter

[Parent guide](../AREA.md)

![Key binding → Shortcut dispatcher → Application command](architecture.svg)

Resolve configured bindings against the command catalog. File cycling has its own selection logic.

Start with [shortcut_dispatcher.dart](shortcut_dispatcher.dart), [shortcut_catalog.dart](shortcut_catalog.dart), [shortcut_bindings_store.dart](shortcut_bindings_store.dart).

## Verification

Rebind a command and confirm the new key invokes it once.
