# Shell widgets · Flutter

[Parent guide](../AREA.md)

![Parent state → Shell controls → Rendered UI and callbacks](architecture.svg)

Supply context menus, layout tiles and loading feedback. The parent decides how selections change the workspace.

Start with [app_context_menu.dart](app_context_menu.dart), [layout_picker_tile.dart](layout_picker_tile.dart), [main_pane_loader.dart](main_pane_loader.dart).

## Verification

Select a layout tile and verify its callback fires once.
