BEGIN;

ALTER TABLE agent_pending_reviews
    ALTER COLUMN file_id DROP NOT NULL,
    ADD COLUMN IF NOT EXISTS lifecycle JSONB NOT NULL DEFAULT '{}'::jsonb;

COMMIT;
