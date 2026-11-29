# Flutter agent instructions

Follow the [project agent instructions](../AGENTS.md). Use the [Flutter structure guide](STRUCTURE.md) to locate owning units and diagrams.

- Keep product rules with the owning feature and place reusable technical mechanisms in infrastructure. Application composition coordinates navigation and cross-feature state.
- Before changing the editor, inline embeds or AppState notification paths, read the [editor keyboard safety rules](../NOTES.md#editor-keyboard-safety).
- Verify the affected journeys with Flutter tests. Update the [Flask contract](../system_app_back_end/docs/API.md) when a change affects API behavior.
