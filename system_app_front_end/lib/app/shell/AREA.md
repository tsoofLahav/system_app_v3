# Application shell · Flutter

[Parent guide](../AREA.md)

![App state → Device-specific shell → Navigation and panes](architecture.svg)

Compose desktop and phone chrome around the selected content. Keep phone edge and top-bar behavior in the phone shell.

Start with [app_shell.dart](app_shell.dart), [desktop_app_shell.dart](desktop_app_shell.dart), [phone_app_shell.dart](phone_app_shell.dart).

## Verification

Open the same file at phone and desktop widths.

## Agent chat

AppShell hosts a non-modal chat above the page. Hide the AI segment while open. Keep the draft and messages when closed.

Reserve the trailing chat width in the toolbar on wide layouts. On narrow screens the panel sits above the bar. Only the AI segment is hidden.
