---
name: update-architecture-docs
description: Synchronize System App guides and diagrams during Flutter or Flask implementation or explicit documentation updates. Exclude read-only audits and planning.
---

# Update architecture documentation

Compare the final implementation and diff with the planned flow. Include new, moved and deleted code and affected callers on both sides. Limit repairs to the requested scope.

- Ensure each affected application source folder has AREA.md and architecture.svg, including new subfolders. Cover Flutter lib and Flask application code. Skip generated output and empty package markers. Explain local responsibilities and link to the parent owner without duplicating its guide.
- Update the owning AREA.md in the same change. Describe entry points, dependencies, contracts and verification paths. Link the local diagram and relevant code using relative paths.
- Draw the implemented flow in architecture.svg using neighboring diagrams for style. Label calls, data direction and storage boundaries. Remove obsolete paths.
- For changed boundaries or flows, update docs/architecture/system-map.html and affected frontend-units.svg or backend-units.svg views. Reflect additions, moves and removals in the relevant STRUCTURE.md indexes. Check API documentation when contracts change. Repair references to moved or deleted files.

Follow DEVELOPMENT.md to verify behavior through its normal entry point. Check relative links and map targets, parse changed SVGs as XML and inspect rendering for clipping or overlaps. Compare the documented sequence with the final code. Report remaining gaps and checks that could not run.
