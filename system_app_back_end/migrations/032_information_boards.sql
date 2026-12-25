ALTER TABLE information_pieces ADD COLUMN IF NOT EXISTS content_revision integer NOT NULL DEFAULT 1;
CREATE TABLE IF NOT EXISTS information_boards (
 id serial PRIMARY KEY, workspace_id integer NOT NULL REFERENCES workspaces(id),
 name text NOT NULL, order_index integer NOT NULL DEFAULT 0,
 created_at timestamp NOT NULL DEFAULT now(), updated_at timestamp NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS information_windows (
 id serial PRIMARY KEY, board_id integer NOT NULL REFERENCES information_boards(id),
 information_id integer NOT NULL UNIQUE REFERENCES information_pieces(id),
 topic_id integer REFERENCES topics(id) ON DELETE SET NULL, custom_color text,
 order_index integer NOT NULL DEFAULT 0, created_at timestamp NOT NULL DEFAULT now(),
 updated_at timestamp NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_information_windows_board ON information_windows(board_id,order_index);
CREATE INDEX IF NOT EXISTS ix_information_windows_topic ON information_windows(topic_id);
CREATE TABLE IF NOT EXISTS information_board_reviews (
 id serial PRIMARY KEY, workspace_id integer NOT NULL REFERENCES workspaces(id),
 operation text NOT NULL, arguments jsonb NOT NULL, previous jsonb NOT NULL,
 proposed jsonb NOT NULL, created_at timestamp NOT NULL DEFAULT now()
);
