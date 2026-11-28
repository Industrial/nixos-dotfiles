-- History and the saved session (src/history.vlt, src/session.vlt).
--
-- visits: one row per committed page load (vwb: and about: pages are not
-- recorded); the title follows the page's later title changes. visited_at
-- is UTC. Clear-on-exit (#488) must never touch this table.
CREATE TABLE visits (
  id INTEGER PRIMARY KEY NOT NULL,
  url TEXT NOT NULL,
  title TEXT NOT NULL DEFAULT '',
  host TEXT,
  visited_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);
CREATE INDEX visits_visited_at ON visits (visited_at);

-- session_tabs: the tab tree at its last change, rewritten whole in one
-- transaction. pos is the depth-first position (0 first), parent_pos the
-- parent's pos (NULL for a top-level tab). collapsed is reserved for the
-- sidebar's collapsed parents; it is not written yet (the GTK sidebar keeps
-- them), so it is always 0 for now.
CREATE TABLE session_tabs (
  pos INTEGER PRIMARY KEY NOT NULL,
  parent_pos INTEGER,
  url TEXT NOT NULL,
  title TEXT NOT NULL DEFAULT '',
  selected INTEGER NOT NULL DEFAULT 0 CHECK (selected IN (0, 1)),
  collapsed INTEGER NOT NULL DEFAULT 0 CHECK (collapsed IN (0, 1))
);
