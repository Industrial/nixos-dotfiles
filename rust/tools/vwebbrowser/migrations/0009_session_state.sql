-- Each saved tab's back/forward history and scroll positions (#710): WebKit's
-- own session state, serialized (WebViewSessionState), kept as opaque bytes.
-- NULL for an older row, for a tab over the size cap (tabs::STATE_CAP_BYTES)
-- and for one never shown; such a tab loads its address from scratch, as
-- before. Only a nullable column is added, so an older browser still reads
-- and writes the table.
ALTER TABLE session_tabs ADD COLUMN state BLOB;
