-- A mark per account that every write of a document raises (src/sync.ts), so that a device can ask
-- whether there is anything new instead of being sent everything. Run it before the new code goes
-- online: the code writes to it with every document.
-- Safe to run more than once. Already in schema.sql for new databases.
CREATE TABLE IF NOT EXISTS changes (
  account TEXT PRIMARY KEY,
  n INTEGER NOT NULL
);
INSERT INTO changes (account, n)
  SELECT id, CAST(strftime('%s', 'now') AS INTEGER) * 1000 FROM users WHERE true ON CONFLICT DO NOTHING;
