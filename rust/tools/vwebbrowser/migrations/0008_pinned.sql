-- Pinned tabs (#634, src/tabtree.vlt): whether each saved tab is pinned (a
-- pinned tab is a top-level tab, saved ahead of its window's other
-- top-level tabs). Only a column with a default is added, so an older
-- browser still reads and writes the table (its rows come back unpinned).
ALTER TABLE session_tabs ADD COLUMN pinned INTEGER NOT NULL DEFAULT 0;
