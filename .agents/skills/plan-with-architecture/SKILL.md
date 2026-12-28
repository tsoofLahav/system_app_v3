---
name: plan-with-architecture
description: Plan System App changes using folder guides, diagrams and code before editing Flutter or Flask. Also use for planning-only requests.
---

# Plan with the architecture

Resolve paths from the repository root. Read STRUCTURE.md, DEVELOPMENT.md, the relevant NOTES.md section and each affected side's STRUCTURE.md. Locate the workflow in docs/architecture/system-map.html and the corresponding frontend-units.svg or backend-units.svg.

Trace the user action, route or scheduled job through the code. Read AREA.md and architecture.svg in each affected folder and owning unit. Follow redirects. Where documentation is missing, use the closest documented parent and verify ownership against imports, callers and tests. Record gaps and discrepancies for implementation.

Identify entry points, owners, dependencies, contracts and storage. Follow calls across Flutter and Flask when relevant. Reuse existing units and shared services. Include affected documentation and a normal-entry-point check in the plan.

Before editing a significant change, show the user a diagram covering every affected unit. Label relevant previous steps, highlight the proposed path and mark Flutter–Flask and persistence boundaries. Apply this to changes in responsibilities, API contracts, persisted state and workflows spanning units. Stop before editing for planning-only requests.
