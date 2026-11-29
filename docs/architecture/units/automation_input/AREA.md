# Automation Input

Collect answers for an automation task, submit them once per submission ID, and let the user recover from an unconfirmed submission. The unit owns input fields, the topic-by-topic dialog, answer validation and formatting, and the client retry draft.

![Automation Input architecture](architecture.svg)

## Entry points and dependencies

- The task surface decides whether its title is actionable, then calls [`openAutomationInput`](../../../../system_app_front_end/lib/features/automation_input/automation_input_dialog.dart). The dialog asks before discarding edited answers, including changes on another topic. It returns answers only on Submit and run.
- [`AutomationInputService`](../../../../system_app_front_end/lib/features/automation_input/automation_input_service.dart) loads versioned fields and retains an in-memory retry draft if the request fails or times out after 20 seconds. An unchanged retry resends the same submission ID. A confirmed run failure can reopen with the input stored on the server. [`AppState`](../../../../system_app_front_end/lib/core/app_state.dart) wires the service to the shared HTTP client and coordinates the task spinner and section refresh.
- The Flask [input routes](../../../../system_app_back_end/features/automation_input/routes.py) retain the existing `input-fields`, `input-topics`, and `submit-input` URLs. Under the automation row lock, submission finds any existing run for that ID, rejects another active submission, validates answers, and commits the answers, task receipt and queued run together before returning 202.
- [`answers.py`](../../../../system_app_back_end/features/automation_input/answers.py) matches answers by step position and ordered step version. It accepts legacy shared input, caps each trimmed note at 12,000 characters, and formats per-topic notes as full text for the AI prompt.
- [The automation queue](../../../../system_app_back_end/areas/automations/services/input_queue.py) owns execution and updates the current task occurrence through section-window services. Task placement and window lifecycle stay with those services.

## Verification

- [Flutter widget test](../../../../system_app_front_end/test/features/automation_input/automation_input_test.dart) exercises the public dialog entry, topic navigation, keeping and discarding edits, submission, and retry.
- [Flask integration test](../../../../system_app_back_end/tests/automations/test_input_queue.py) exercises registered routes, durable queuing, deduplication, and execution.
