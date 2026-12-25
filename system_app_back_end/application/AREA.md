# Application composition (Flask)

Owns [blueprint registration](registration.py), workspace scoping and bootstrap. The deployed [app.py](../app.py) and configuration retain their entry paths. Feature services implement business operations.

![Application composition (Flask) architecture](architecture.svg)

Register the board routes. Workspace scope resolves information through either an embedded object or an owned board window.

Window writes accept ordered, distinct topic_ids. Omission preserves links, [] clears them. The first ID supplies color and remains available as topic_id for compatibility. A topic filter matches any membership in information_window_topics.

## System guide

Register the workspace-scoped System Guide blueprint separately from Reports and virtual file routes.

GET /health returns X-System-Tool-Count for live catalog verification without reading workspace data.
