# Home workspace (Flask)

Owns the built-in Home identity, files shown temporarily on Home, and the mixed canvas order. A visiting file retains its source topic and file ID.

![Home workspace in Flask](architecture.svg)

- [Routes](routes.py) handle GET and PUT `/home-visits` through the Files blueprint, preserving the endpoint names.
- [Visit service](home_visits.py) validates live visits and manages `Workspace.home_visit_file_ids` and `home_canvas_file_ids`. Project to Home uses the same service.
- Home is a working topic separate from Reports. The bootstrapped Daily marker identifies it. Older workspaces fall back to the first house-icon topic, then the literal Home name. Bootstrap and topic listing restore the expected name, neutral color, and lack of a topic type. Topic and agent mutations protect this identity.

Run `python -m pytest -q tests/files/test_home_visits.py tests/automations/test_file_targets.py` from the backend.

## Write contract

GET `/home-visits` includes the workspace revision. A versioned PUT supplies `base_revision` and `operation_id`. It returns the new revision and the echoed operation ID, or HTTP 409 with the current Home state. The receipt is committed with the update. Existing callers can continue to omit both fields during rollout.

Apply [migration 029](../../migrations/029_versioned_writes.sql), then deploy Flask before using the versioned Flutter client.

An arrange request can also supply `owned_file_order`. The full list of live Home-owned files, visit membership, canvas order and receipt commit together. Project to Home takes the same workspace lock before changing visits.

## Show a document on Home

The agent tool `bring_file` uses the same locked membership update as an automation step. Existing visitors keep their position and Home-owned files need no visit. GET /home-visits exposes the result.
