CREATE TABLE tasks (
 id TEXT PRIMARY KEY, owner TEXT NOT NULL, title TEXT NOT NULL, project TEXT NOT NULL DEFAULT '',
 notes TEXT NOT NULL DEFAULT '', starts_at TEXT NOT NULL DEFAULT '', due_at TEXT NOT NULL DEFAULT '',
 priority TEXT NOT NULL DEFAULT 'normal' CHECK(priority IN ('low','normal','high')),
 status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','progress','done')),
 color TEXT NOT NULL DEFAULT 'mint', created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
 completed_at TEXT, deleted_at TEXT
);
--> statement-breakpoint
CREATE INDEX tasks_owner_idx ON tasks(owner, deleted_at, due_at);
--> statement-breakpoint
CREATE TABLE checkins (
 owner TEXT NOT NULL, day TEXT NOT NULL, mood TEXT NOT NULL, reflection TEXT NOT NULL DEFAULT '',
 updated_at TEXT NOT NULL, PRIMARY KEY(owner,day)
);
