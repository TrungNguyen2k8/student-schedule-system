"""SQLAlchemy ORM models for users, unique login analytics, schedules, and sync logs."""

from __future__ import annotations

import json
import uuid
from datetime import datetime, timezone

from sqlalchemy import Boolean, DateTime, Float, ForeignKey, Index, Integer, String, Text, text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.database import Base


def utc_now() -> datetime:
    """Return a naive UTC timestamp without Python 3.12+ deprecation warnings."""
    return datetime.now(timezone.utc).replace(tzinfo=None)


class User(Base):
    """Registered student or administrator account."""

    __tablename__ = "users"
    __table_args__ = (
        Index(
            "ix_users_google_sub",
            "google_sub",
            unique=True,
            sqlite_where=text("google_sub IS NOT NULL"),
        ),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    email: Mapped[str] = mapped_column(String(255), unique=True, index=True, nullable=False)
    username: Mapped[str] = mapped_column(String(100), unique=True, index=True, nullable=False)
    password_hash: Mapped[str] = mapped_column(String(255), nullable=False)
    role: Mapped[str] = mapped_column(String(20), default="student", nullable=False)
    full_name: Mapped[str] = mapped_column(String(120), default="", nullable=False)
    avatar_url: Mapped[str] = mapped_column(Text, default="", nullable=False)
    auth_provider: Mapped[str] = mapped_column(String(20), default="sso", nullable=False)
    google_sub: Mapped[str | None] = mapped_column(String(255), nullable=True)

    hcmut_username: Mapped[str | None] = mapped_column(String(120), nullable=True)
    hcmut_password_enc: Mapped[str | None] = mapped_column(Text, nullable=True)
    hcmut_semester: Mapped[str | None] = mapped_column(String(20), nullable=True)

    demo_enabled: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    demo_show_badge: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    demo_semester: Mapped[str | None] = mapped_column(String(20), nullable=True)
    demo_filename: Mapped[str | None] = mapped_column(String(255), nullable=True)

    schedule_version: Mapped[int] = mapped_column(Integer, default=1, nullable=False)
    last_sync_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utc_now, nullable=False)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime, default=utc_now, onupdate=utc_now, nullable=False
    )

    schedules: Mapped[list["Schedule"]] = relationship(
        "Schedule", back_populates="user", cascade="all, delete-orphan"
    )
    demo_schedules: Mapped[list["DemoSchedule"]] = relationship(
        "DemoSchedule", back_populates="user", cascade="all, delete-orphan"
    )
    sync_logs: Mapped[list["SyncLog"]] = relationship(
        "SyncLog", back_populates="user", cascade="all, delete-orphan"
    )
    web_login_codes: Mapped[list["WebLoginCode"]] = relationship(
        "WebLoginCode", back_populates="user", cascade="all, delete-orphan"
    )
    passkeys: Mapped[list["UserPasskey"]] = relationship(
        "UserPasskey", back_populates="user", cascade="all, delete-orphan"
    )
    webauthn_challenges: Mapped[list["WebauthnChallenge"]] = relationship(
        "WebauthnChallenge", back_populates="user", cascade="all, delete-orphan"
    )

    @property
    def has_hcmut_linked(self) -> bool:
        """Whether this user currently has linked HCMUT credentials or HCMUT auth."""
        return bool(
            self.hcmut_username
            and (self.hcmut_password_enc or self.auth_provider == "hcmut")
        )


class WebLoginCode(Base):
    """Short-lived 6-digit one-time code for logging into the Web Portal."""

    __tablename__ = "web_login_codes"

    code: Mapped[str] = mapped_column(String(16), primary_key=True)
    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False
    )
    expires_at: Mapped[datetime] = mapped_column(DateTime, nullable=False)
    used_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utc_now, nullable=False)

    user: Mapped["User"] = relationship("User", back_populates="web_login_codes")


class UserPasskey(Base):
    """Registered WebAuthn / Passkey credential owned by a user."""

    __tablename__ = "user_passkeys"

    id: Mapped[str] = mapped_column(
        String(36), primary_key=True, default=lambda: str(uuid.uuid4())
    )
    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False
    )
    credential_id: Mapped[str] = mapped_column(
        String(512), unique=True, index=True, nullable=False
    )
    public_key: Mapped[str] = mapped_column(Text, nullable=False)
    counter: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    transports: Mapped[str] = mapped_column(Text, default="[]", nullable=False)
    device_type: Mapped[str] = mapped_column(String(32), default="multiDevice", nullable=False)
    backed_up: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    device_name: Mapped[str] = mapped_column(String(100), default="", nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utc_now, nullable=False)
    last_used_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)

    user: Mapped["User"] = relationship("User", back_populates="passkeys")


class WebauthnChallenge(Base):
    """Short-lived single-use WebAuthn registration or authentication challenge."""

    __tablename__ = "webauthn_challenges"

    id: Mapped[str] = mapped_column(
        String(36), primary_key=True, default=lambda: str(uuid.uuid4())
    )
    challenge: Mapped[str] = mapped_column(String(255), unique=True, nullable=False)
    user_id: Mapped[int | None] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=True
    )
    purpose: Mapped[str] = mapped_column(String(20), nullable=False)
    expires_at: Mapped[datetime] = mapped_column(DateTime, index=True, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utc_now, nullable=False)

    user: Mapped["User | None"] = relationship("User", back_populates="webauthn_challenges")


class UniqueLoginEmail(Base):
    """Deduplicated login analytics tracking each unique email exactly once."""

    __tablename__ = "unique_login_emails"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    email: Mapped[str] = mapped_column(String(255), unique=True, index=True, nullable=False)
    first_login_at: Mapped[datetime] = mapped_column(DateTime, default=utc_now, nullable=False)
    last_login_at: Mapped[datetime] = mapped_column(DateTime, default=utc_now, nullable=False)
    login_count: Mapped[int] = mapped_column(Integer, default=1, nullable=False)
    last_device_id: Mapped[str | None] = mapped_column(String(255), nullable=True)


def _parse_weeks_json(raw: str) -> list[int]:
    if not raw:
        return []
    try:
        data = json.loads(raw)
        return [int(w) for w in data]
    except (ValueError, TypeError):
        return []


def _dump_weeks_json(weeks: list[int]) -> str:
    return json.dumps([int(w) for w in weeks])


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
    instructor_email: Mapped[str] = mapped_column(String(255), default="", nullable=False)
    credits: Mapped[float] = mapped_column(Float, default=0.0, nullable=False)
    iso_weekday: Mapped[int] = mapped_column(Integer, nullable=False)
    period_range: Mapped[str] = mapped_column(String(50), default="", nullable=False)
    start_time: Mapped[str] = mapped_column(String(10), nullable=False)
    end_time: Mapped[str] = mapped_column(String(10), nullable=False)
    specific_weeks_json: Mapped[str] = mapped_column(Text, default="[]", nullable=False)
    color_hex: Mapped[str] = mapped_column(String(20), default="#3B82F6", nullable=False)
    reminder_enabled: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    reminder_lead_minutes: Mapped[int] = mapped_column(Integer, default=60, nullable=False)
    reminder_escalation_minutes: Mapped[int] = mapped_column(Integer, default=10, nullable=False)
    is_deleted: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime, default=utc_now, onupdate=utc_now, nullable=False
    )

    user: Mapped["User"] = relationship("User", back_populates="schedules")

    @property
    def specific_weeks(self) -> list[int]:
        """Return parsed integer ISO week numbers from specific_weeks_json."""
        return _parse_weeks_json(self.specific_weeks_json)

    @specific_weeks.setter
    def specific_weeks(self, weeks: list[int]) -> None:
        self.specific_weeks_json = _dump_weeks_json(weeks)


class DemoSchedule(Base):
    """Unofficial Excel demo timetable entry owned by an administrator."""

    __tablename__ = "demo_schedules"

    id: Mapped[str] = mapped_column(
        String(50), primary_key=True, default=lambda: f"demo-{uuid.uuid4().hex[:28]}"
    )
    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False
    )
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
    updated_at: Mapped[datetime] = mapped_column(
        DateTime, default=utc_now, onupdate=utc_now, nullable=False
    )

    user: Mapped["User"] = relationship("User", back_populates="demo_schedules")

    @property
    def specific_weeks(self) -> list[int]:
        """Return parsed integer ISO week numbers from specific_weeks_json."""
        return _parse_weeks_json(self.specific_weeks_json)

    @specific_weeks.setter
    def specific_weeks(self, weeks: list[int]) -> None:
        self.specific_weeks_json = _dump_weeks_json(weeks)

    @property
    def source(self) -> str:
        """Identify row as an admin-only demo schedule entry."""
        return "demo"

    @property
    def event_type(self) -> str:
        """Demo timetable entries are always rendered as class sessions."""
        return "class"

    @property
    def exam_type(self) -> str | None:
        return None

    @property
    def exact_date(self) -> str | None:
        return None

    @property
    def reminder_enabled(self) -> bool:
        """Demo timetable entries never trigger alarms."""
        return False

    @property
    def reminder_lead_minutes(self) -> int:
        return 60

    @property
    def instructor_email(self) -> str:
        return ""

    @property
    def reminder_escalation_minutes(self) -> int:
        return 10

    @property
    def is_deleted(self) -> bool:
        return False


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
