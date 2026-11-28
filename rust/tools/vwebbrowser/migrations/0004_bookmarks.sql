-- Bookmarks and their folders (src/bookmarks.vlt).
--
-- folders: a tree; parent_id NULL is a top-level folder (under the page's
-- "Bookmarks" root, which is not a row). position orders siblings.
-- Deleting a folder (bookmarks::remove_folder) moves its bookmarks and
-- subfolders up to its parent first, in one transaction: no foreign keys
-- are declared, because SQLite enforces them only per connection.
CREATE TABLE folders (
  id INTEGER PRIMARY KEY NOT NULL,
  parent_id INTEGER,
  name TEXT NOT NULL,
  position INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX folders_parent ON folders (parent_id);

-- bookmarks: folder_id NULL is the root. position orders a folder's
-- bookmarks; created_at is UTC.
CREATE TABLE bookmarks (
  id INTEGER PRIMARY KEY NOT NULL,
  url TEXT NOT NULL,
  title TEXT NOT NULL DEFAULT '',
  folder_id INTEGER,
  position INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);
CREATE INDEX bookmarks_url ON bookmarks (url);
CREATE INDEX bookmarks_folder ON bookmarks (folder_id);
