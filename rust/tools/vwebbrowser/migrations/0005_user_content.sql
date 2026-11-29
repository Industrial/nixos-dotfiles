-- User scripts and styles switched on or off on vwb:scripts
-- (src/userscripts.vlt). `file` is the name under the configuration
-- directory ("scripts/a.user.js", "styles/site.test.css"); a file with no
-- row is on.
CREATE TABLE user_content (
  file TEXT PRIMARY KEY NOT NULL,
  enabled INTEGER NOT NULL
);
