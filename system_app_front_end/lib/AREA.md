# Flutter startup · Flutter

[Parent guide](../STRUCTURE.md)

![Dart main → Binding and key guard → SystemApp](architecture.svg)

Initialize Flutter bindings and install the hardware keyboard guard before runApp. Application composition takes over in app/app.dart.

Start with [main.dart](main.dart).

## Verification

Launch the app and check keyboard input in the first editable field.
