-- Per-site settings: one JSON document per host (zoom, permissions, ...),
-- read and written whole by the leaf that owns each key.
CREATE TABLE site_settings (host TEXT PRIMARY KEY NOT NULL, json TEXT NOT NULL);
