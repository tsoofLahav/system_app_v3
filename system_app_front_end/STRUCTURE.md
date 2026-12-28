# Flutter structure

`lib/main.dart` is the launcher. Tests live in `test/`. Native builds are configured under `macos/` and `ios/`. [Application composition](lib/app/AREA.md) owns the shell, navigation, AppState and session coordination.

[View the Flutter unit diagram](../docs/architecture/frontend-units.svg).

## Product units

- [System Guide](lib/features/system_guide/AREA.md)
- [Information boards](lib/features/information_boards/AREA.md)

- [Documents](lib/features/documents/AREA.md), [embedded items](lib/features/embedded_items/AREA.md), and [tasks](lib/features/tasks/AREA.md)
- [Topics](lib/features/topics/AREA.md), [Home workspace](lib/features/home_workspace/AREA.md), and [archive](lib/features/archive/AREA.md)
- [Automations](lib/features/automations/AREA.md), [AI actions](lib/features/ai_actions/AREA.md), and [change review](lib/features/change_review/AREA.md)

## Infrastructure

- [UI](lib/infrastructure/ui/AREA.md), [HTTP](lib/infrastructure/http/AREA.md), and [localization](lib/infrastructure/localization/AREA.md)
- [Device support](lib/infrastructure/platform/AREA.md), [media](lib/infrastructure/media/AREA.md), and [notifications](lib/infrastructure/notifications/AREA.md)

Keep product decisions in their owning unit. Composition opens features and coordinates shared state. The [architecture map](../docs/architecture/system-map.html) shows how the Flutter units connect to Flask.
