# Flutter code map

`main.dart` is the launcher. [Application composition](app/AREA.md) owns the shell, navigation, AppState and session coordination.

[View the Flutter unit diagram](../../docs/architecture/frontend-units.svg).

## Product units

- [Documents](features/documents/AREA.md), [embedded items](features/embedded_items/AREA.md), and [tasks](features/tasks/AREA.md)
- [Topics](features/topics/AREA.md), [Home workspace](features/home_workspace/AREA.md), and [archive](features/archive/AREA.md)
- [Automations](features/automations/AREA.md), [AI actions](features/ai_actions/AREA.md), and [change review](features/change_review/AREA.md)

## Infrastructure

- [UI](infrastructure/ui/AREA.md), [HTTP](infrastructure/http/AREA.md), and [localization](infrastructure/localization/AREA.md)
- [Device support](infrastructure/platform/AREA.md), [media](infrastructure/media/AREA.md), and [notifications](infrastructure/notifications/AREA.md)

Keep product decisions in their owning unit. Composition opens features and coordinates shared state. The [architecture map](../../docs/architecture/system-map.html) shows how the Flutter units connect to Flask.
