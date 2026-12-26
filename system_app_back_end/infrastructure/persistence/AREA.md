# Persistence (Flask)

Owns the shared SQLAlchemy [models](models.py), relationships and version columns. Deployment applies the SQL [migrations](../../migrations/) from their existing directory. Business units own their write and transaction policies.

![Persistence (Flask) architecture](architecture.svg)

## Versioned write receipts

[Receipt helpers](versioned_writes.py) validate write identity and persist the response by workspace, resource and operation ID. A feature locks its resource row before checking receipts and revisions, then commits the mutation and receipt in one transaction. A replay returns the saved result. Reusing a receipt ID for different input is rejected.

Apply [migration 029](../../migrations/029_versioned_writes.sql) before deploying the backend that uses this protocol.

Home visits and topic arrangement lock the workspace row with a fresh revision before using the shared snapshot receipt helper. Arrangement also locks the affected file rows before validating positions.

[Migration 030](../../migrations/030_document_lifecycle_reviews.sql) adds lifecycle metadata and allows a pending review to exist before its document is created.

Migration 031 adds ai_actions.model. Empty means inherit at run time.

Migration 032 adds versioned information, standalone board windows and board proposals. Apply it before deploying both services.

Window writes accept ordered, distinct topic_ids. Omission preserves links, [] clears them. The first ID supplies color and remains available as topic_id for compatibility. A topic filter matches any membership in information_window_topics.

## System guide

Migration 034 adds purpose revisions, guide entries and reviews. Hosted API and MCP boot serialize the additive migration with a PostgreSQL transaction lock. Apply the SQL manually for local installations.

Migration 035 adds workspace-owned agent_images for shared MCP and API storage. Hosted workers install it under the existing startup lock.
