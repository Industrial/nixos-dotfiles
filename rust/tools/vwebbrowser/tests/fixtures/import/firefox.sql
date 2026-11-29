-- The Firefox fixture profile's places.sqlite (make.sh): the columns
-- src/import.vlt reads, with Firefox's names. Times are microseconds since
-- 1970 (1700000000000000 = 2023-11-14T22:13:20Z).
CREATE TABLE moz_places (id INTEGER PRIMARY KEY, url LONGVARCHAR, title LONGVARCHAR);
CREATE TABLE moz_bookmarks (id INTEGER PRIMARY KEY, type INTEGER, fk INTEGER DEFAULT NULL, parent INTEGER, position INTEGER, title LONGVARCHAR, guid TEXT);
CREATE TABLE moz_historyvisits (id INTEGER PRIMARY KEY, place_id INTEGER, visit_date INTEGER);

INSERT INTO moz_places VALUES
  (1, 'https://rust.test/book', 'The Rust Book'),
  (2, 'https://news.test/', 'News'),
  (3, 'place:sort=8&maxResults=10', 'Most Visited'),
  (4, 'https://tagged.test/', 'Tagged'),
  (5, 'https://deep.test/x', 'Deep'),
  (6, 'javascript:void(0)', 'A bookmarklet');

-- The roots, then: the toolbar holds a bookmark, a folder with one and a
-- separator; the menu a bookmark and a bookmarklet (skipped); unfiled a
-- place: query (skipped) and a second bookmark of the Rust Book (skipped:
-- the URL is already imported); tags a tag folder (skipped whole).
INSERT INTO moz_bookmarks VALUES
  (1, 2, NULL, 0, 0, '', 'root________'),
  (2, 2, NULL, 1, 0, 'menu', 'menu________'),
  (3, 2, NULL, 1, 1, 'toolbar', 'toolbar_____'),
  (4, 2, NULL, 1, 2, 'tags', 'tags________'),
  (5, 2, NULL, 1, 3, 'unfiled', 'unfiled_____'),
  (6, 2, NULL, 1, 4, 'mobile', 'mobile______'),
  (10, 1, 1, 3, 0, 'The Rust Book', 'aaaaaaaaaa10'),
  (11, 2, NULL, 3, 1, 'Reading', 'aaaaaaaaaa11'),
  (12, 1, 5, 11, 0, 'Deep', 'aaaaaaaaaa12'),
  (13, 3, NULL, 3, 2, NULL, 'aaaaaaaaaa13'),
  (14, 1, 2, 2, 0, 'News', 'aaaaaaaaaa14'),
  (15, 1, 3, 5, 0, 'Most Visited', 'aaaaaaaaaa15'),
  (16, 2, NULL, 4, 0, 'rust', 'aaaaaaaaaa16'),
  (17, 1, 4, 16, 0, NULL, 'aaaaaaaaaa17'),
  (18, 1, 1, 5, 1, 'Rust again', 'aaaaaaaaaa18'),
  (19, 1, 6, 2, 1, 'A bookmarklet', 'aaaaaaaaaa19');

-- Three visits to keep; a place: visit (skipped) and a repeat of the
-- first one at the same time (skipped).
INSERT INTO moz_historyvisits VALUES
  (1, 1, 1700000000000000),
  (2, 1, 1700000060000000),
  (3, 2, 1700000120000000),
  (4, 3, 1700000130000000),
  (5, 1, 1700000000000000);
