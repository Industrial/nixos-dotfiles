-- Downloads (src/downloads.vlt): one row per download, kept across runs.
-- status is active, done, failed or cancelled; a row left active by a
-- browser that stopped is marked failed on the next start.
CREATE TABLE downloads (
  id INTEGER PRIMARY KEY NOT NULL,
  uri TEXT NOT NULL,
  name TEXT NOT NULL,
  path TEXT,
  received INTEGER NOT NULL DEFAULT 0,
  total INTEGER,
  status TEXT NOT NULL CHECK (status IN ('active', 'done', 'failed', 'cancelled')),
  error TEXT,
  started_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);
