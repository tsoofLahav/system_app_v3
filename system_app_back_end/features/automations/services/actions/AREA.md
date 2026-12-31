# Step adapters · Flask

[Parent guide](../../AREA.md)

![Resolved step → ACTIONS registry → File, task or AI operation](architecture.svg)

Adapters return results or an error to the runner. Keep commits in the runner so a failed series can roll back.

Start with [__init__.py](__init__.py), [files.py](files.py), [tasks.py](tasks.py), [ai.py](ai.py).

## Verification

Fail a later step and check earlier writes are rolled back.

[File actions](files.py) use the [catalog name index](../../../catalog/file_names.py) per topic. Skip missing and ambiguous names. Resolve old slots only against the source template. Verify with tests/automations/test_file_targets.py.
