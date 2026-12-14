#!/usr/bin/env python3
"""Export local SQLite schedule.db to a Cloudflare D1 seed SQL file.

Takes a consistent SQLite backup snapshot first, converts any bcrypt ($2a$/$2b$/$2y$)
hash on the admin user to Workers-compatible PBKDF2-HMAC-SHA256 (100,000 iterations),
and writes INSERT OR REPLACE statements for users, unique_login_emails, schedules,
and demo_schedules.
"""

from __future__ import annotations

import argparse
import base64
import hashlib
import os
import secrets
import sqlite3
from datetime import datetime, timezone
from pathlib import Path

TARGET_COLUMNS: dict[str, list[str]] = {
    "users": [
        "id",
        "email",
        "username",
        "password_hash",
        "role",
        "hcmut_username",
        "hcmut_password_enc",
        "hcmut_semester",
        "demo_enabled",
        "demo_semester",
        "demo_filename",
        "schedule_version",
        "last_sync_at",
        "created_at",
        "updated_at",
    ],
    "unique_login_emails": [
        "id",
        "email",
        "first_login_at",
        "last_login_at",
        "login_count",
        "last_device_id",
    ],
    "schedules": [
        "id",
        "user_id",
        "source",
        "event_type",
        "exam_type",
        "exact_date",
        "semester",
        "course_code",
        "subject_name",
        "room",
        "campus",
        "group_section",
        "instructor",
        "instructor_email",
        "credits",
        "iso_weekday",
        "period_range",
        "start_time",
        "end_time",
        "specific_weeks_json",
        "color_hex",
        "reminder_enabled",
        "reminder_lead_minutes",
        "reminder_escalation_minutes",
        "is_deleted",
        "updated_at",
    ],
    "demo_schedules": [
        "id",
        "user_id",
        "semester",
        "course_code",
        "subject_name",
        "room",
        "campus",
        "group_section",
        "instructor",
        "credits",
        "iso_weekday",
        "period_range",
        "start_time",
        "end_time",
        "specific_weeks_json",
        "color_hex",
        "updated_at",
    ],
}


def hash_pbkdf2_sha256(password: str, iterations: int = 100_000) -> str:
    """Hash password as pbkdf2_sha256$100000$<b64url_no_pad>$<b64url_no_pad>."""
    salt = secrets.token_bytes(16)
    dk = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt, iterations, dklen=32)
    b64_salt = base64.urlsafe_b64encode(salt).decode("ascii").rstrip("=")
    b64_dk = base64.urlsafe_b64encode(dk).decode("ascii").rstrip("=")
    return f"pbkdf2_sha256${iterations}${b64_salt}${b64_dk}"


def sql_literal(value: object) -> str:
    if value is None:
        return "NULL"
    if isinstance(value, bool):
        return "1" if value else "0"
    if isinstance(value, (int, float)):
        return str(value)
    if isinstance(value, bytes):
        return f"X'{value.hex()}'"
    text = str(value).replace("'", "''")
    return f"'{text}'"


def resolve_admin_password(repo_root: Path, cli_password: str | None) -> str:
    if cli_password:
        return cli_password
    env_pw = os.environ.get("ADMIN_PASSWORD", "").strip()
    if env_pw:
        return env_pw
    env_file = repo_root / "backend" / ".env"
    if env_file.exists():
        for raw_line in env_file.read_text(encoding="utf-8").splitlines():
            line = raw_line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, val = line.split("=", 1)
            if key.strip() == "ADMIN_PASSWORD":
                cleaned = val.strip().strip('"').strip("'")
                if cleaned:
                    return cleaned
    return "Admin@123456"


def main() -> int:
    repo_root = Path(__file__).resolve().parent.parent.parent
    default_db = repo_root / "backend" / "data" / "schedule.db"
    backups_dir = repo_root / "backend" / "data" / "backups"

    parser = argparse.ArgumentParser(description="Export local SQLite DB to D1 seed SQL.")
    parser.add_argument("--db", type=Path, default=default_db, help="Path to source schedule.db")
    parser.add_argument(
        "--admin-password",
        default=None,
        help="Admin plaintext password used if converting a bcrypt admin hash.",
    )
    args = parser.parse_args()

    source_db = args.db.resolve()
    if not source_db.exists():
        raise FileNotFoundError(f"Source database not found: {source_db}")

    backups_dir.mkdir(parents=True, exist_ok=True)
    ts = datetime.now(timezone.utc).strftime("%Y%m%d_%H%M%S")
    snapshot_path = backups_dir / f"schedule_export_snapshot_{ts}.db"
    sql_path = backups_dir / f"d1_seed_{ts}.sql"

    src_uri = f"{source_db.as_uri()}?mode=ro"
    src_conn = sqlite3.connect(src_uri, uri=True)
    try:
        snap_conn = sqlite3.connect(snapshot_path)
        try:
            src_conn.backup(snap_conn)
        finally:
            snap_conn.close()
    finally:
        src_conn.close()

    admin_pw = resolve_admin_password(repo_root, args.admin_password)
    snap_ro_uri = f"{snapshot_path.resolve().as_uri()}?mode=ro"
    conn = sqlite3.connect(snap_ro_uri, uri=True)
    conn.row_factory = sqlite3.Row

    counts: dict[str, int] = {}
    lines: list[str] = [
        f"-- D1 seed generated from local SQLite snapshot at {ts} UTC",
        "",
    ]

    try:
        for table, expected_cols in TARGET_COLUMNS.items():
            table_exists = conn.execute(
                "SELECT 1 FROM sqlite_master WHERE type='table' AND name = ?",
                (table,),
            ).fetchone()
            if not table_exists:
                counts[table] = 0
                continue

            existing_cols = {
                row["name"]
                for row in conn.execute(f'PRAGMA table_info("{table}")').fetchall()
            }
            cols = [c for c in expected_cols if c in existing_cols]
            if not cols:
                counts[table] = 0
                continue

            col_list = ", ".join(f'"{c}"' for c in cols)
            rows = conn.execute(f'SELECT {col_list} FROM "{table}"').fetchall()
            counts[table] = len(rows)

            if rows:
                lines.append(f"-- Table: {table} ({len(rows)} rows)")
            for row in rows:
                values: list[str] = []
                row_dict = dict(row)
                if (
                    table == "users"
                    and row_dict.get("role") == "admin"
                    and isinstance(row_dict.get("password_hash"), str)
                    and row_dict["password_hash"].startswith(("$2a$", "$2b$", "$2y$"))
                ):
                    row_dict["password_hash"] = hash_pbkdf2_sha256(admin_pw)

                for c in cols:
                    values.append(sql_literal(row_dict[c]))
                val_list = ", ".join(values)
                lines.append(
                    f'INSERT OR REPLACE INTO "{table}" ({col_list}) VALUES ({val_list});'
                )
            if rows:
                lines.append("")
    finally:
        conn.close()

    sql_path.write_text("\n".join(lines), encoding="utf-8")

    print(f"Snapshot: {snapshot_path}")
    print(f"D1 Seed SQL: {sql_path}")
    for table, cnt in counts.items():
        print(f"  {table}: {cnt} rows")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
