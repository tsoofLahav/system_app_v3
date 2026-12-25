-- Existing information_windows.topic_id stays the primary link for old clients.
CREATE TABLE IF NOT EXISTS information_window_topics (
    window_id integer NOT NULL REFERENCES information_windows(id) ON DELETE CASCADE,
    topic_id integer NOT NULL REFERENCES topics(id) ON DELETE CASCADE,
    order_index integer NOT NULL,
    PRIMARY KEY (window_id, topic_id)
);
CREATE INDEX IF NOT EXISTS ix_window_topics_by_topic ON information_window_topics(topic_id,window_id);
INSERT INTO information_window_topics(window_id,topic_id,order_index)
SELECT id,topic_id,0 FROM information_windows WHERE topic_id IS NOT NULL
ON CONFLICT DO NOTHING;
