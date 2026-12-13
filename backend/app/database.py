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
