CREATE TABLE coach_preferences (
 owner TEXT PRIMARY KEY,
 tone TEXT NOT NULL DEFAULT 'friendly' CHECK(tone IN ('friendly','humble','strict','sarcastic')),
 inspiration TEXT NOT NULL DEFAULT 'general' CHECK(inspiration IN ('general','books','films','history','leadership')),
 updated_at TEXT NOT NULL
);
