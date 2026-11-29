-- Containers (#495, src/containers.vlt): each saved tab's container key
-- ('' for Default). Only a column with a default is added, so an older
-- browser still reads and writes the table (its rows come back in Default).
ALTER TABLE session_tabs ADD COLUMN container TEXT NOT NULL DEFAULT '';
