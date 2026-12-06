-- One row per account document. `value` is JSON text: the sealed vault documents and the
-- link/device lists, never anything readable about a profile.
CREATE TABLE IF NOT EXISTS docs (
  account TEXT NOT NULL,
  key TEXT NOT NULL,
  rev INTEGER NOT NULL,
  at TEXT NOT NULL,
  value TEXT NOT NULL,
  PRIMARY KEY (account, key)
);
