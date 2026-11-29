# system_app_front_end

Flutter client for `system_app` (macOS desktop + iOS).

See the [Flutter structure guide](STRUCTURE.md) for source layout and unit documentation.

## Run

```bash
flutter pub get
flutter run -d macos
```

### iOS (phone shell)

On native iOS the app uses a separate shell: drawer sidebar, one-file-at-a-time `PageView` (every file in the topic, no layouts), a one-row bottom bar that scrolls sideways, a name-list bring-file sheet, and a phone-sized pending-review dialog. Desktop behavior is unchanged.

```bash
flutter run -d ios
```

Smoke check on simulator or device:

- Open the drawer, switch topics and task views
- Edit a file — type, add a list, add a table
- Add a file / create a topic
- Bring a file from another topic
- Open preferences and automations from the bottom bar
