-- Schema 1: the store's bookkeeping and per-site settings.
--
-- `meta` holds the schema version (key 'schema_version'). The migration
-- engine in src/state.vlt creates it with this same definition before it can
-- read a version, hence IF NOT EXISTS.
CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY NOT NULL, value INTEGER NOT NULL);

-- One JSON SiteSettings record per host: later leaves add fields to the
-- record, not columns, so they need no migration. updated_at is UTC
-- (YYYY-MM-DDTHH:MM:SS.SSSZ), set on every write.
CREATE TABLE site_settings (host TEXT PRIMARY KEY NOT NULL, json TEXT NOT NULL, updated_at TEXT NOT NULL);
