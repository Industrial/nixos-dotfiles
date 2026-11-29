-- The LibreWolf fixture profile's places.sqlite (make.sh). Its Rust Book
-- bookmark and its visit at 2023-11-14T22:13:20Z repeat the Firefox
-- fixture's, so importing both adds them once.
CREATE TABLE moz_places (id INTEGER PRIMARY KEY, url LONGVARCHAR, title LONGVARCHAR);
CREATE TABLE moz_bookmarks (id INTEGER PRIMARY KEY, type INTEGER, fk INTEGER DEFAULT NULL, parent INTEGER, position INTEGER, title LONGVARCHAR, guid TEXT);
CREATE TABLE moz_historyvisits (id INTEGER PRIMARY KEY, place_id INTEGER, visit_date INTEGER);

INSERT INTO moz_places VALUES
  (1, 'https://libre.test/', 'Libre'),
  (2, 'https://rust.test/book', 'The Rust Book');

INSERT INTO moz_bookmarks VALUES
  (1, 2, NULL, 0, 0, '', 'root________'),
  (2, 2, NULL, 1, 0, 'menu', 'menu________'),
  (3, 2, NULL, 1, 1, 'toolbar', 'toolbar_____'),
  (10, 1, 1, 3, 0, 'Libre', 'bbbbbbbbbb10'),
  (11, 1, 2, 2, 0, 'Rust', 'bbbbbbbbbb11');

INSERT INTO moz_historyvisits VALUES
  (1, 1, 1700000180000000),
  (2, 2, 1700000000000000);
