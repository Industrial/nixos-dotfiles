-- Windows (#501, src/tabs.vlt): each saved tab's window, numbered from 0 in
-- window order (private windows are never saved). A tab's parent_pos stays
-- a pos of the whole table. Only a column with a default is added, so an
-- older browser still reads and writes the table (its rows come back in
-- one window).
ALTER TABLE session_tabs ADD COLUMN win INTEGER NOT NULL DEFAULT 0;
