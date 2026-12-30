ALTER TABLE coach_profile ADD COLUMN coach_name TEXT NOT NULL DEFAULT 'Atomic Habit';
--> statement-breakpoint
CREATE TABLE annual_exports (
 id TEXT PRIMARY KEY, owner TEXT NOT NULL, cutoff TEXT NOT NULL, created_at TEXT NOT NULL,
 task_count INTEGER NOT NULL, state TEXT NOT NULL DEFAULT 'ready' CHECK(state IN ('ready','deleting','deleted')),
 deleted_at TEXT
);
--> statement-breakpoint
CREATE TABLE annual_export_items (
 export_id TEXT NOT NULL REFERENCES annual_exports(id) ON DELETE CASCADE, task_id TEXT NOT NULL,
 task_updated TEXT NOT NULL, history_count INTEGER NOT NULL, history_latest TEXT NOT NULL,
 subtask_count INTEGER NOT NULL, subtask_latest TEXT NOT NULL, PRIMARY KEY(export_id,task_id)
);
--> statement-breakpoint
CREATE INDEX annual_exports_owner_idx ON annual_exports(owner,created_at);
