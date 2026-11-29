# Home workspace (Flask)

Owns the built-in Home identity, files shown temporarily on Home, and the mixed canvas order. A visiting file retains its source topic and file ID.

![Home workspace in Flask](architecture.svg)

- [Routes](routes.py) handle GET and PUT `/home-visits` through the Files blueprint, preserving the endpoint names.
- [Visit service](home_visits.py) validates live visits and manages `Workspace.home_visit_file_ids` and `home_canvas_file_ids`. Project to Home uses the same service.
- Home is a working topic separate from Reports. The bootstrapped Daily marker identifies it. Older workspaces fall back to the first house-icon topic, then the literal Home name. Bootstrap and topic listing restore the expected name, neutral color, and lack of a topic type. Topic and agent mutations protect this identity.

Run `python -m pytest -q tests/files/test_home_visits.py tests/automations/test_file_targets.py` from the backend.
