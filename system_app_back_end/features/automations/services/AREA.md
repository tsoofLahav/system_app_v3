# Run coordination · Flask

[Parent guide](../AREA.md)

![Scheduled or queued run → Scope and step runner → Run record](architecture.svg)

Resolve scope before dispatch through ACTIONS. Queue handling and schedule calculation are separate from step execution.

Start with [run_automation.py](run_automation.py), [scope.py](scope.py), [input_queue.py](input_queue.py).

## Verification

Run a scoped fixture and verify the recorded result and affected files.

[Section windows](section_windows.py) calls delete_task_cascade for completed one-time work after leftover resolution. Verify expiry and list order with tests/automations/test_skipped_tasks.py.

[Step validation](steps.py) accepts template_name for shell creation. Preserve exact file_name spelling. Legacy slot references remain readable.
