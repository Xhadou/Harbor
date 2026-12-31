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
-- valid until the current one is used, so a device that never saw the answer to its renewal is
-- not signed out. `prev_until` is no longer read.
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

-- A mark per account that every write of a document raises (src/sync.ts), so that a device can ask
-- whether there is anything new. Follows the clock in milliseconds and never comes back to a number.
CREATE TABLE IF NOT EXISTS changes (
  account TEXT PRIMARY KEY,
  n INTEGER NOT NULL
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

-- Public profile pages, presence and friends. A person's page is their username.
CREATE TABLE IF NOT EXISTS profiles (
  account TEXT PRIMARY KEY,
  alias TEXT,
  slogan TEXT,
  description TEXT,
  location TEXT,
  pronouns TEXT,
  presence TEXT NOT NULL DEFAULT 'online',
  seen INTEGER NOT NULL DEFAULT 0,
  watching TEXT,
  watching_at INTEGER NOT NULL DEFAULT 0,
  stats TEXT,
  prefs TEXT,
  avatar TEXT,
  avatar_at INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS activity (
  account TEXT NOT NULL,
  key TEXT NOT NULL,
  kind TEXT NOT NULL,
  meta_id TEXT NOT NULL,
  title TEXT NOT NULL,
  poster TEXT,
  subtitle TEXT,
  rating REAL,
  at INTEGER NOT NULL,
  PRIMARY KEY (account, key)
);

-- One row per pair: a asked b; status is 'pending' until b accepts, then 'friends'.
CREATE TABLE IF NOT EXISTS friends (
  id TEXT PRIMARY KEY,
  a TEXT NOT NULL,
  b TEXT NOT NULL,
  status TEXT NOT NULL,
  at INTEGER NOT NULL
);
CREATE UNIQUE INDEX IF NOT EXISTS friends_pair ON friends (a, b);
CREATE INDEX IF NOT EXISTS friends_b ON friends (b, status);

CREATE TABLE IF NOT EXISTS notifications (
  id TEXT PRIMARY KEY,
  account TEXT NOT NULL,
  type TEXT NOT NULL,
  actor TEXT,
  entity_id TEXT,
  title TEXT NOT NULL,
  at INTEGER NOT NULL,
  read INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS notifications_account ON notifications (account, at DESC);
-- Deleting what a friend edge or a shared collection left behind looks notifications up by entity.
CREATE INDEX IF NOT EXISTS notifications_entity ON notifications (entity_id);

-- A collection one friend sent to another: a copy, kept 30 days or until the receiver answers.
CREATE TABLE IF NOT EXISTS shares (
  id TEXT PRIMARY KEY,
  sender TEXT NOT NULL,
  recipient TEXT NOT NULL,
  source_id TEXT NOT NULL,
  body TEXT NOT NULL,
  at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS shares_recipient ON shares (recipient, at DESC);

-- Moderation: a hidden profile is not served or found; extra blocked words are added without a deploy.
CREATE TABLE IF NOT EXISTS moderation (
  account TEXT PRIMARY KEY,
  hidden INTEGER NOT NULL DEFAULT 1,
  note TEXT,
  at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS blocked_terms (
  term TEXT PRIMARY KEY
);

-- People rankings, built weekly from TMDB by scripts/refresh-rankings.mjs: one row per list.
CREATE TABLE IF NOT EXISTS rank_lists (
  key TEXT PRIMARY KEY,
  body TEXT NOT NULL
);

-- A TV asking a phone for text or a sign-in (src/handover.ts), for ten minutes. `answer` is sealed
-- to the TV with a code the service never sees; `owner` is the hash of the TV's key to end it.
-- `oauth_state` and `oauth_verifier` hold a MyAnimeList sign-in in progress, used once.
CREATE TABLE IF NOT EXISTS handovers (
  id TEXT PRIMARY KEY,
  owner TEXT NOT NULL,
  pub TEXT NOT NULL,
  ask TEXT NOT NULL,
  mac TEXT NOT NULL,
  answer TEXT,
  oauth_state TEXT,
  oauth_verifier TEXT,
  expires INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS handovers_state ON handovers (oauth_state);
