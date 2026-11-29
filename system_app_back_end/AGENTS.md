# Flask agent instructions

Follow the [project agent instructions](../AGENTS.md). Use the [Flask structure guide](STRUCTURE.md) to locate owning units and diagrams.

- Keep endpoints in the owning feature and register blueprints in application composition. Use the shared HTTP helpers and update the [API reference](docs/API.md) when a contract changes.
- Apply schema changes through migrations. Preserve rollback and retry behavior, serialize JSON-safe responses and keep credentials in environment configuration.
- Keep task state on the task record and view membership as a reference. Run the affected pytest coverage and follow the [deployment workflow](../DEVELOPMENT.md) for backend changes.
