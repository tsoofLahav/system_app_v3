# Keyboard shortcuts · Flutter

[Parent guide](../AREA.md)

![Key binding → Shortcut dispatcher → Application command](architecture.svg)

Resolve configured bindings against the command catalog. File cycling has its own selection logic.

Start with [shortcut_dispatcher.dart](shortcut_dispatcher.dart), [shortcut_catalog.dart](shortcut_catalog.dart), [shortcut_bindings_store.dart](shortcut_bindings_store.dart).

## Verification

Rebind a command and confirm the new key invokes it once.

## Agent chat

The AI consult shortcut invokes the same chat toggle as the speech bubble. Saved-action shortcuts keep their existing slots.

Home work trays stay open during editing. Plain Escape calls TopicPresentationController.leave on the current route and respects pending saves. Verify with home_work_tray_test.dart.

Shortcut capture waits for a non-modifier key. Ignore saved modifier-only overrides and use catalog defaults so pressing Command to paste cannot start file browsing.
