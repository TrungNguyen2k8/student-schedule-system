"""SQLAlchemy ORM models for users, unique login analytics, schedules, and sync logs."""

from __future__ import annotations

import json
import uuid
from datetime import datetime, timezone

from sqlalchemy import Boolean, DateTime, Float, ForeignKey, Integer, String, Text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.database import Base


def utc_now() -> datetime:
    """Return a naive UTC timestamp without Python 3.12+ deprecation warnings."""
    return datetime.now(timezone.utc).replace(tzinfo=None)


class User(Base):
    """Registered student or administrator account."""

    __tablename__ = "users"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    email: Mapped[str] = mapped_column(String(255), unique=True, index=True, nullable=False)
    username: Mapped[str] = mapped_column(String(100), unique=True, index=True, nullable=False)
    password_hash: Mapped[str] = mapped_column(String(255), nullable=False)
    role: Mapped[str] = mapped_column(String(20), default="student", nullable=False)

    hcmut_username: Mapped[str | None] = mapped_column(String(120), nullable=True)
    hcmut_password_enc: Mapped[str | None] = mapped_column(Text, nullable=True)
    hcmut_semester: Mapped[str | None] = mapped_column(String(20), nullable=True)

    schedule_version: Mapped[int] = mapped_column(Integer, default=1, nullable=False)
    last_sync_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utc_now, nullable=False)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime, default=utc_now, onupdate=utc_now, nullable=False
    )

    schedules: Mapped[list["Schedule"]] = relationship(
        "Schedule", back_populates="user", cascade="all, delete-orphan"
    )
    sync_logs: Mapped[list["SyncLog"]] = relationship(
        "SyncLog", back_populates="user", cascade="all, delete-orphan"
    )

    @property
    def has_hcmut_linked(self) -> bool:
        """Whether this user currently has linked HCMUT credentials stored."""
        return bool(self.hcmut_username and self.hcmut_password_enc)


class UniqueLoginEmail(Base):
    """Deduplicated login analytics tracking each unique email exactly once."""

    __tablename__ = "unique_login_emails"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    email: Mapped[str] = mapped_column(String(255), unique=True, index=True, nullable=False)
    first_login_at: Mapped[datetime] = mapped_column(DateTime, default=utc_now, nullable=False)
    last_login_at: Mapped[datetime] = mapped_column(DateTime, default=utc_now, nullable=False)
    login_count: Mapped[int] = mapped_column(Integer, default=1, nullable=False)
    last_device_id: Mapped[str | None] = mapped_column(String(255), nullable=True)


class Schedule(Base):
    """Weekly timetable entry owned by a user."""

    __tablename__ = "schedules"

    id: Mapped[str] = mapped_column(
        String(36), primary_key=True, default=lambda: str(uuid.uuid4())
    )
    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False
    )
    source: Mapped[str] = mapped_column(String(30), default="manual", nullable=False)
    event_type: Mapped[str] = mapped_column(String(20), default="class", nullable=False)
    exam_type: Mapped[str | None] = mapped_column(String(20), nullable=True)
    exact_date: Mapped[str | None] = mapped_column(String(10), nullable=True)
    semester: Mapped[str] = mapped_column(String(20), default="", nullable=False)
    course_code: Mapped[str] = mapped_column(String(50), default="", nullable=False)
    subject_name: Mapped[str] = mapped_column(String(255), nullable=False)
    room: Mapped[str] = mapped_column(String(100), default="", nullable=False)
    campus: Mapped[str] = mapped_column(String(100), default="", nullable=False)
    group_section: Mapped[str] = mapped_column(String(50), default="", nullable=False)
    instructor: Mapped[str] = mapped_column(String(255), default="", nullable=False)
    credits: Mapped[float] = mapped_column(Float, default=0.0, nullable=False)
    iso_weekday: Mapped[int] = mapped_column(Integer, nullable=False)
    period_range: Mapped[str] = mapped_column(String(50), default="", nullable=False)
    start_time: Mapped[str] = mapped_column(String(10), nullable=False)
    end_time: Mapped[str] = mapped_column(String(10), nullable=False)
    specific_weeks_json: Mapped[str] = mapped_column(Text, default="[]", nullable=False)
    color_hex: Mapped[str] = mapped_column(String(20), default="#3B82F6", nullable=False)
    reminder_enabled: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    reminder_lead_minutes: Mapped[int] = mapped_column(Integer, default=60, nullable=False)
    is_deleted: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime, default=utc_now, onupdate=utc_now, nullable=False
    )

    user: Mapped["User"] = relationship("User", back_populates="schedules")

    @property
    def specific_weeks(self) -> list[int]:
        """Return parsed integer ISO week numbers from specific_weeks_json."""
        if not self.specific_weeks_json:
            return []
        try:
            data = json.loads(self.specific_weeks_json)
            return [int(w) for w in data]
        except (ValueError, TypeError):
            return []

    @specific_weeks.setter
    def specific_weeks(self, weeks: list[int]) -> None:
        self.specific_weeks_json = json.dumps([int(w) for w in weeks])


class SyncLog(Base):
    """Audit record for each MyBK snapshot synchronization attempt."""

    __tablename__ = "sync_logs"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False
    )
    snapshot_hash: Mapped[str] = mapped_column(String(128), default="", nullable=False)
    changed: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    courses_count: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    status: Mapped[str] = mapped_column(String(30), nullable=False)
    message: Mapped[str | None] = mapped_column(Text, nullable=True)
    synced_at: Mapped[datetime] = mapped_column(DateTime, default=utc_now, nullable=False)

    user: Mapped["User"] = relationship("User", back_populates="sync_logs")
