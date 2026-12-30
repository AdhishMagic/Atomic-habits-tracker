CREATE TABLE coach_profile (
 owner TEXT PRIMARY KEY,
 name TEXT NOT NULL DEFAULT '',
 notes TEXT NOT NULL DEFAULT '',
 updated_at TEXT NOT NULL
);
