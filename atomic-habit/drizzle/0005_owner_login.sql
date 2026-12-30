CREATE TABLE IF NOT EXISTS standalone_owner (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  email TEXT NOT NULL,
  salt TEXT NOT NULL,
  verifier TEXT NOT NULL,
  revision TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS standalone_auth_attempts (
  kind TEXT PRIMARY KEY CHECK (kind IN ('login','setup')),
  window_start INTEGER NOT NULL,
  attempts INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS standalone_sessions (
  token_hash TEXT PRIMARY KEY,
  revision TEXT NOT NULL,
  expires_at INTEGER NOT NULL
);
