# Automation input · Flutter

[Parent guide](../AREA.md)

![Input dialog → Answer service → Flask input endpoint](architecture.svg)

Collect answers for the requested automation steps and submit through the service. Run execution belongs to Flask.

Start with [automation_input_dialog.dart](automation_input_dialog.dart), [automation_input_service.dart](automation_input_service.dart).

## Verification

Submit an answer and verify the pending input state clears.
