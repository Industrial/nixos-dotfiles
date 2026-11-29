-- The Chromium fixture profile's History (make.sh): the columns
-- src/import.vlt reads, with Chromium's names. visit_time is microseconds
-- since 1601 (13345000000000000 = 2023-11-21T00:26:40Z).
CREATE TABLE urls (id INTEGER PRIMARY KEY, url LONGVARCHAR, title LONGVARCHAR);
CREATE TABLE visits (id INTEGER PRIMARY KEY, url INTEGER NOT NULL, visit_time INTEGER NOT NULL);

INSERT INTO urls VALUES
  (1, 'https://chrome.test/', 'Chrome Test'),
  (2, 'chrome://newtab/', 'New Tab');

INSERT INTO visits VALUES
  (1, 1, 13345000000000000),
  (2, 2, 13345000060000000);
