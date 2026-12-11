-- Harbor's own account and sync service. Nothing readable about a person beyond a username.
CREATE TABLE IF NOT EXISTS users (
  id TEXT PRIMARY KEY,
  username TEXT NOT NULL,
  username_key TEXT NOT NULL UNIQUE,
  salt TEXT NOT NULL,
  hash TEXT NOT NULL,
  iterations INTEGER NOT NULL,
  recovery TEXT NOT NULL,
  created TEXT NOT NULL
);

-- One row per signed-in device. `hash` is the current refresh secret; the one it replaced stays
-- valid for a short while, so a device that never saw the answer to its renewal is not signed out.
CREATE TABLE IF NOT EXISTS sessions (
  sid TEXT PRIMARY KEY,
  account TEXT NOT NULL,
  hash TEXT NOT NULL,
  prev_hash TEXT,
  prev_until INTEGER NOT NULL DEFAULT 0,
  expires INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS sessions_account ON sessions (account);

-- One row per account document. `value` is JSON text, mostly sealed by the apps.
CREATE TABLE IF NOT EXISTS docs (
  account TEXT NOT NULL,
  key TEXT NOT NULL,
  rev INTEGER NOT NULL,
  at TEXT NOT NULL,
  value TEXT NOT NULL,
  PRIMARY KEY (account, key)
);

-- Failed sign-ins and sign-ups, counted per address and per name.
CREATE TABLE IF NOT EXISTS attempts (
  key TEXT PRIMARY KEY,
  n INTEGER NOT NULL,
  until INTEGER NOT NULL
);

-- Bug reports and feedback sent from the apps.
CREATE TABLE IF NOT EXISTS reports (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  kind TEXT NOT NULL,
  at TEXT NOT NULL,
  body TEXT NOT NULL
);

-- Simkl community scores looked up for the apps' cards, kept so each title is asked about once.
CREATE TABLE IF NOT EXISTS simkl_ratings (
  spec TEXT PRIMARY KEY,
  rating REAL,
  at INTEGER NOT NULL
);

-- IMDb ratings, split over fixed-size pieces (see scripts/refresh-imdb.mjs); refreshed weekly.
CREATE TABLE IF NOT EXISTS imdb_shards (
  key TEXT PRIMARY KEY,
  body TEXT NOT NULL
);
