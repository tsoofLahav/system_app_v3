ALTER TABLE topic_types ADD COLUMN IF NOT EXISTS purpose text NOT NULL DEFAULT '',
 ADD COLUMN IF NOT EXISTS purpose_revision integer NOT NULL DEFAULT 1;
ALTER TABLE ai_actions ADD COLUMN IF NOT EXISTS purpose text NOT NULL DEFAULT '',
 ADD COLUMN IF NOT EXISTS purpose_revision integer NOT NULL DEFAULT 1;
ALTER TABLE automations ADD COLUMN IF NOT EXISTS purpose text NOT NULL DEFAULT '',
 ADD COLUMN IF NOT EXISTS purpose_revision integer NOT NULL DEFAULT 1;

CREATE TABLE IF NOT EXISTS system_guide_entries (
 workspace_id integer REFERENCES workspaces(id) NOT NULL, entry_key text NOT NULL,
 information_id integer UNIQUE NOT NULL REFERENCES information_pieces(id),
 PRIMARY KEY(workspace_id,entry_key)
);
CREATE TABLE IF NOT EXISTS system_guide_reviews (
 id serial PRIMARY KEY, workspace_id integer REFERENCES workspaces(id) NOT NULL,
 entry_key text NOT NULL, base_revision integer NOT NULL, previous text NOT NULL,
 proposed text NOT NULL, reason text NOT NULL, created_at timestamp DEFAULT now()
);
-- Guidance notes stay attached to their stable entry keys when sources disappear.
-- Preserve purpose too, since its live value belongs to the deleted row.
CREATE OR REPLACE FUNCTION archive_system_guide_purpose() RETURNS trigger AS $$
DECLARE piece_id integer;
BEGIN
 IF length(trim(OLD.purpose)) > 0 THEN
  INSERT INTO information_pieces(title,body,metadata,archived_at,created_at,content_revision)
  VALUES (OLD.name,OLD.purpose,'{}'::jsonb,now(),now(),1) RETURNING id INTO piece_id;
  INSERT INTO system_guide_entries(workspace_id,entry_key,information_id)
  VALUES (OLD.workspace_id,'archive:' || TG_TABLE_NAME || ':' || OLD.id || ':' || piece_id,piece_id);
 END IF;
 RETURN OLD;
END;
$$ LANGUAGE plpgsql;
DROP TRIGGER IF EXISTS preserve_guide_purpose ON ai_actions;
CREATE TRIGGER preserve_guide_purpose BEFORE DELETE ON ai_actions
FOR EACH ROW EXECUTE FUNCTION archive_system_guide_purpose();
DROP TRIGGER IF EXISTS preserve_guide_purpose ON topic_types;
CREATE TRIGGER preserve_guide_purpose BEFORE DELETE ON topic_types
FOR EACH ROW EXECUTE FUNCTION archive_system_guide_purpose();
DROP TRIGGER IF EXISTS preserve_guide_purpose ON automations;
CREATE TRIGGER preserve_guide_purpose BEFORE DELETE ON automations
FOR EACH ROW EXECUTE FUNCTION archive_system_guide_purpose();
