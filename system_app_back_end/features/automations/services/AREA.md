# Run coordination · Flask

[Parent guide](../AREA.md)

![Scheduled or queued run → Scope and step runner → Run record](architecture.svg)

Resolve scope before dispatch through ACTIONS. Queue handling and schedule calculation are separate from step execution.

Start with [run_automation.py](run_automation.py), [scope.py](scope.py), [input_queue.py](input_queue.py).

## Verification

Run a scoped fixture and verify the recorded result and affected files.
