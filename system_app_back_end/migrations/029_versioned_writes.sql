-- Apply before deploying the versioned Home workspace API.
ALTER TABLE workspaces ADD COLUMN IF NOT EXISTS revision INTEGER NOT NULL DEFAULT 1;

CREATE TABLE IF NOT EXISTS write_receipts (
    workspace_id INTEGER NOT NULL REFERENCES workspaces(id) ON DELETE CASCADE,
    resource TEXT NOT NULL,
    operation_id VARCHAR(32) NOT NULL,
    request_hash VARCHAR(64) NOT NULL,
    response JSONB NOT NULL,
    PRIMARY KEY (workspace_id, resource, operation_id)
);
