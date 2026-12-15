"""SQLAlchemy engine, SQLite WAL configuration, and session management."""

from __future__ import annotations

from collections.abc import Generator
from pathlib import Path
from sqlalchemy import create_engine, event, text
from sqlalchemy.engine import Engine
from sqlalchemy.orm import DeclarativeBase, Session, sessionmaker

from app.config import settings


class Base(DeclarativeBase):
    """Base declarative class for all ORM models."""


def configure_sqlite_pragmas(db_engine: Engine) -> None:
    """Attach SQLite WAL and foreign-key PRAGMAs on every new connection."""

    @event.listens_for(db_engine, "connect")
    def _set_sqlite_pragmas(dbapi_connection, _connection_record) -> None:
        cursor = dbapi_connection.cursor()
        cursor.execute("PRAGMA journal_mode=WAL;")
        cursor.execute("PRAGMA synchronous=NORMAL;")
        cursor.execute("PRAGMA foreign_keys=ON;")
        cursor.execute("PRAGMA busy_timeout=5000;")
        cursor.close()


def migrate_sqlite_schema(db_engine: Engine) -> None:
    """Ensure newly added columns exist on pre-existing SQLite tables."""
    if db_engine.dialect.name != "sqlite":
        return

    with db_engine.begin() as conn:
        schedule_cols = {
            row[1]
            for row in conn.execute(text("PRAGMA table_info(schedules)")).fetchall()
        }
        if schedule_cols:
            if "event_type" not in schedule_cols:
                conn.execute(
                    text(
                        "ALTER TABLE schedules ADD COLUMN event_type VARCHAR(20) NOT NULL DEFAULT 'class'"
                    )
                )
            if "exam_type" not in schedule_cols:
                conn.execute(
                    text("ALTER TABLE schedules ADD COLUMN exam_type VARCHAR(20)")
                )
            if "exact_date" not in schedule_cols:
                conn.execute(
                    text("ALTER TABLE schedules ADD COLUMN exact_date VARCHAR(10)")
                )
            if "instructor_email" not in schedule_cols:
                conn.execute(
                    text(
                        "ALTER TABLE schedules ADD COLUMN instructor_email VARCHAR(255) NOT NULL DEFAULT ''"
                    )
                )
            if "reminder_escalation_minutes" not in schedule_cols:
                conn.execute(
                    text(
                        "ALTER TABLE schedules ADD COLUMN reminder_escalation_minutes INTEGER NOT NULL DEFAULT 10"
                    )
                )

        user_cols = {
            row[1]
            for row in conn.execute(text("PRAGMA table_info(users)")).fetchall()
        }
        if user_cols:
            if "demo_enabled" not in user_cols:
                conn.execute(
                    text(
                        "ALTER TABLE users ADD COLUMN demo_enabled BOOLEAN NOT NULL DEFAULT 0"
                    )
                )
            if "demo_semester" not in user_cols:
                conn.execute(
                    text("ALTER TABLE users ADD COLUMN demo_semester VARCHAR(20)")
                )
            if "demo_filename" not in user_cols:
                conn.execute(
                    text("ALTER TABLE users ADD COLUMN demo_filename VARCHAR(255)")
                )
            if "full_name" not in user_cols:
                conn.execute(
                    text(
                        "ALTER TABLE users ADD COLUMN full_name VARCHAR(120) NOT NULL DEFAULT ''"
                    )
                )
            if "avatar_url" not in user_cols:
                conn.execute(
                    text(
                        "ALTER TABLE users ADD COLUMN avatar_url TEXT NOT NULL DEFAULT ''"
                    )
                )
            if "auth_provider" not in user_cols:
                conn.execute(
                    text(
                        "ALTER TABLE users ADD COLUMN auth_provider VARCHAR(20) NOT NULL DEFAULT 'sso'"
                    )
                )
            if "google_sub" not in user_cols:
                conn.execute(
                    text("ALTER TABLE users ADD COLUMN google_sub VARCHAR(255)")
                )
            if "demo_show_badge" not in user_cols:
                conn.execute(
                    text(
                        "ALTER TABLE users ADD COLUMN demo_show_badge BOOLEAN NOT NULL DEFAULT 1"
                    )
                )

            conn.execute(
                text(
                    "CREATE UNIQUE INDEX IF NOT EXISTS ix_users_google_sub "
                    "ON users(google_sub) WHERE google_sub IS NOT NULL"
                )
            )

        conn.execute(
            text(
                """
                CREATE TABLE IF NOT EXISTS web_login_codes (
                    code VARCHAR(16) PRIMARY KEY,
                    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                    expires_at DATETIME NOT NULL,
                    used_at DATETIME,
                    created_at DATETIME NOT NULL
                )
                """
            )
        )
        conn.execute(
            text(
                "CREATE INDEX IF NOT EXISTS ix_web_login_codes_user_id "
                "ON web_login_codes(user_id)"
            )
        )

        conn.execute(
            text(
                """
                CREATE TABLE IF NOT EXISTS user_passkeys (
                    id VARCHAR(36) PRIMARY KEY,
                    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                    credential_id VARCHAR(512) NOT NULL UNIQUE,
                    public_key TEXT NOT NULL,
                    counter INTEGER NOT NULL DEFAULT 0,
                    transports TEXT NOT NULL DEFAULT '[]',
                    device_type VARCHAR(32) NOT NULL DEFAULT 'multiDevice',
                    backed_up BOOLEAN NOT NULL DEFAULT 0,
                    device_name VARCHAR(100) NOT NULL DEFAULT '',
                    created_at DATETIME NOT NULL,
                    last_used_at DATETIME
                )
                """
            )
        )
        conn.execute(
            text(
                "CREATE INDEX IF NOT EXISTS ix_user_passkeys_user_id "
                "ON user_passkeys(user_id)"
            )
        )
        conn.execute(
            text(
                "CREATE UNIQUE INDEX IF NOT EXISTS ix_user_passkeys_cred_id "
                "ON user_passkeys(credential_id)"
            )
        )

        conn.execute(
            text(
                """
                CREATE TABLE IF NOT EXISTS webauthn_challenges (
                    id VARCHAR(36) PRIMARY KEY,
                    challenge VARCHAR(255) NOT NULL UNIQUE,
                    user_id INTEGER REFERENCES users(id) ON DELETE CASCADE,
                    purpose VARCHAR(20) NOT NULL,
                    expires_at DATETIME NOT NULL,
                    created_at DATETIME NOT NULL
                )
                """
            )
        )
        conn.execute(
            text(
                "CREATE INDEX IF NOT EXISTS ix_webauthn_challenges_exp "
                "ON webauthn_challenges(expires_at)"
            )
        )
        conn.execute(
            text(
                "CREATE INDEX IF NOT EXISTS ix_webauthn_challenges_user_id "
                "ON webauthn_challenges(user_id)"
            )
        )


def init_db(db_engine: Engine | None = None) -> None:
    """Create tables if missing and apply idempotent SQLite column/index migrations."""
    target_engine = db_engine or engine
    Base.metadata.create_all(bind=target_engine)
    migrate_sqlite_schema(target_engine)


def create_db_engine(database_url: str) -> Engine:
    """Create a configured SQLAlchemy engine for the given database URL."""
    is_sqlite = database_url.startswith("sqlite")
    connect_args = {"check_same_thread": False} if is_sqlite else {}

    if is_sqlite and not database_url.endswith(":memory:"):
        raw_path = database_url.replace("sqlite:///", "", 1)
        if raw_path and not raw_path.startswith("file:"):
            Path(raw_path).parent.mkdir(parents=True, exist_ok=True)

    db_engine = create_engine(database_url, connect_args=connect_args, future=True)
    if is_sqlite:
        configure_sqlite_pragmas(db_engine)
    return db_engine


engine = create_db_engine(settings.DATABASE_URL)
SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine, class_=Session)


def get_db() -> Generator[Session, None, None]:
    """Yield a database session per request and close it afterward."""
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()
