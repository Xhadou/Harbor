-- A TV asking a phone for text or a sign-in (src/handover.ts), for ten minutes. `answer` is sealed
-- to the TV with a code the service never sees; `owner` is the hash of the TV's key to end it.
-- `oauth_state` and `oauth_verifier` hold a MyAnimeList sign-in in progress, used once.
-- Safe to run more than once. Already in schema.sql for new databases.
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
