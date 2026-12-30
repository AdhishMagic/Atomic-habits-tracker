CREATE TABLE projects (
 id TEXT PRIMARY KEY, owner TEXT NOT NULL, name TEXT NOT NULL COLLATE NOCASE, description TEXT NOT NULL DEFAULT '',
 color TEXT NOT NULL DEFAULT 'mint', created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
 UNIQUE(owner,name)
);
--> statement-breakpoint
ALTER TABLE tasks ADD COLUMN project_id TEXT REFERENCES projects(id);
--> statement-breakpoint
CREATE INDEX tasks_project_idx ON tasks(owner,project_id,deleted_at);
--> statement-breakpoint
CREATE TABLE subtasks (
 id TEXT PRIMARY KEY, owner TEXT NOT NULL, task_id TEXT NOT NULL REFERENCES tasks(id),
 title TEXT NOT NULL, done INTEGER NOT NULL DEFAULT 0 CHECK(done IN (0,1)),
 created_at TEXT NOT NULL, updated_at TEXT NOT NULL, deleted_at TEXT
);
--> statement-breakpoint
CREATE INDEX subtasks_task_idx ON subtasks(owner,task_id,deleted_at);
--> statement-breakpoint
CREATE TABLE task_history (
 id TEXT PRIMARY KEY, owner TEXT NOT NULL, task_id TEXT NOT NULL REFERENCES tasks(id),
 event TEXT NOT NULL, detail TEXT NOT NULL DEFAULT '', created_at TEXT NOT NULL
);
--> statement-breakpoint
CREATE INDEX history_task_idx ON task_history(owner,task_id,created_at);
