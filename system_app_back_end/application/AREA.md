# Application composition (Flask)

Owns [blueprint registration](registration.py), workspace scoping and bootstrap. The deployed [app.py](../app.py) and configuration retain their entry paths. Feature services implement business operations.

![Application composition (Flask) architecture](architecture.svg)

Register the board routes. Workspace scope resolves information through either an embedded object or an owned board window.
