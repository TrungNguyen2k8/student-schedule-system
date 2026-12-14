-- Initial D1 schema matching backend/app/models.py

CREATE TABLE IF NOT EXISTS users (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    email TEXT NOT NULL UNIQUE,
    username TEXT NOT NULL UNIQUE,
    password_hash TEXT NOT NULL,
    role TEXT NOT NULL DEFAULT 'student',
    hcmut_username TEXT,
    hcmut_password_enc TEXT,
    hcmut_semester TEXT,
    demo_enabled INTEGER NOT NULL DEFAULT 0,
    demo_semester TEXT,
    demo_filename TEXT,
    schedule_version INTEGER NOT NULL DEFAULT 1,
    last_sync_at TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    updated_at TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE INDEX IF NOT EXISTS ix_users_email ON users(email);
CREATE INDEX IF NOT EXISTS ix_users_username ON users(username);
CREATE INDEX IF NOT EXISTS ix_users_role ON users(role);

CREATE TABLE IF NOT EXISTS unique_login_emails (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    email TEXT NOT NULL UNIQUE,
    first_login_at TEXT NOT NULL DEFAULT (datetime('now')),
    last_login_at TEXT NOT NULL DEFAULT (datetime('now')),
    login_count INTEGER NOT NULL DEFAULT 1,
    last_device_id TEXT
);

CREATE INDEX IF NOT EXISTS ix_unique_login_emails_email ON unique_login_emails(email);

CREATE TABLE IF NOT EXISTS schedules (
    id TEXT PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    source TEXT NOT NULL DEFAULT 'manual',
    event_type TEXT NOT NULL DEFAULT 'class',
    exam_type TEXT,
    exact_date TEXT,
    semester TEXT NOT NULL DEFAULT '',
    course_code TEXT NOT NULL DEFAULT '',
    subject_name TEXT NOT NULL,
    room TEXT NOT NULL DEFAULT '',
    campus TEXT NOT NULL DEFAULT '',
    group_section TEXT NOT NULL DEFAULT '',
    instructor TEXT NOT NULL DEFAULT '',
    instructor_email TEXT NOT NULL DEFAULT '',
    credits REAL NOT NULL DEFAULT 0.0,
    iso_weekday INTEGER NOT NULL,
    period_range TEXT NOT NULL DEFAULT '',
    start_time TEXT NOT NULL,
    end_time TEXT NOT NULL,
    specific_weeks_json TEXT NOT NULL DEFAULT '[]',
    color_hex TEXT NOT NULL DEFAULT '#3B82F6',
    reminder_enabled INTEGER NOT NULL DEFAULT 1,
    reminder_lead_minutes INTEGER NOT NULL DEFAULT 60,
    reminder_escalation_minutes INTEGER NOT NULL DEFAULT 10,
    is_deleted INTEGER NOT NULL DEFAULT 0,
    updated_at TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE INDEX IF NOT EXISTS ix_schedules_user_id ON schedules(user_id);
CREATE INDEX IF NOT EXISTS ix_schedules_user_active ON schedules(user_id, is_deleted);

CREATE TABLE IF NOT EXISTS demo_schedules (
    id TEXT PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    semester TEXT NOT NULL DEFAULT '',
    course_code TEXT NOT NULL DEFAULT '',
    subject_name TEXT NOT NULL,
    room TEXT NOT NULL DEFAULT '',
    campus TEXT NOT NULL DEFAULT '',
    group_section TEXT NOT NULL DEFAULT '',
    instructor TEXT NOT NULL DEFAULT '',
    credits REAL NOT NULL DEFAULT 0.0,
    iso_weekday INTEGER NOT NULL,
    period_range TEXT NOT NULL DEFAULT '',
    start_time TEXT NOT NULL,
    end_time TEXT NOT NULL,
    specific_weeks_json TEXT NOT NULL DEFAULT '[]',
    color_hex TEXT NOT NULL DEFAULT '#3B82F6',
    updated_at TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE INDEX IF NOT EXISTS ix_demo_schedules_user_id ON demo_schedules(user_id);

CREATE TABLE IF NOT EXISTS sync_logs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    snapshot_hash TEXT NOT NULL DEFAULT '',
    changed INTEGER NOT NULL DEFAULT 0,
    courses_count INTEGER NOT NULL DEFAULT 0,
    status TEXT NOT NULL,
    message TEXT,
    synced_at TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE INDEX IF NOT EXISTS ix_sync_logs_user_id ON sync_logs(user_id);
