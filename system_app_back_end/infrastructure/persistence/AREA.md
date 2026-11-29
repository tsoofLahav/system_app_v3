# Persistence (Flask)

Owns the shared SQLAlchemy [models](models.py), relationships and version columns. Deployment applies the SQL [migrations](../../migrations/) from their existing directory. Business units own their write and transaction policies.

![Persistence (Flask) architecture](architecture.svg)
