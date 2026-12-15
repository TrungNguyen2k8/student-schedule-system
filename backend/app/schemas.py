"""Pydantic v2 request and response schemas."""

from __future__ import annotations

import re
from datetime import datetime
from typing import Any, Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator

_TIME_RE = re.compile(r"^(\d{1,2}):(\d{2})$")


def _normalize_hhmm(value: str) -> str:
    match = _TIME_RE.match(value.strip())
    if not match:
        raise ValueError("Time must be in HH:MM format")
    hour, minute = int(match.group(1)), int(match.group(2))
    if not (0 <= hour <= 23 and 0 <= minute <= 59):
        raise ValueError("Time hour/minute out of range")
    return f"{hour:02d}:{minute:02d}"


class UserOut(BaseModel):
    """Public user representation returned by auth endpoints."""

    model_config = ConfigDict(from_attributes=True)

    id: int
    email: str
    username: str
    role: str
    full_name: str = ""
    avatar_url: str = ""
    auth_provider: str = "sso"
    has_hcmut_linked: bool
    hcmut_username: str | None = None
    hcmut_semester: str | None = None
    schedule_version: int
    last_sync_at: datetime | None = None


class RegisterIn(BaseModel):
    """Payload for student registration."""

    email: str = Field(..., min_length=3, max_length=255)
    username: str = Field(..., min_length=2, max_length=100)
    password: str = Field(..., min_length=4, max_length=128)
    device_id: str | None = Field(default=None, max_length=255)


class LoginIn(BaseModel):
    """Payload for email/username login."""

    identifier: str = Field(..., min_length=1, max_length=255)
    password: str = Field(..., min_length=1, max_length=128)
    device_id: str | None = Field(default=None, max_length=255)


class HcmutLoginIn(BaseModel):
    """Payload for HCMUT CAS student login."""

    email: str = Field(..., min_length=3, max_length=255)
    full_name: str = Field(..., min_length=1, max_length=120)
    hcmut_username: str | None = Field(default=None, max_length=120)
    device_id: str | None = Field(default=None, max_length=255)


class GoogleCompleteIn(BaseModel):
    """Payload to complete first-time Google OAuth onboarding."""

    pending_token: str = Field(..., min_length=1)
    full_name: str = Field(..., min_length=1, max_length=120)
    device_id: str | None = Field(default=None, max_length=255)


class ProfileUpdateIn(BaseModel):
    """Payload to update the authenticated user's profile."""

    full_name: str | None = Field(default=None, max_length=120)
    avatar_url: str | None = None


class WebCodeOut(BaseModel):
    """Response for generating a 6-digit web login code."""

    code: str
    expires_in_seconds: int = 180
    expires_at: datetime


class WebCodeExchangeIn(BaseModel):
    """Payload to exchange a 6-digit web login code for a JWT."""

    code: str = Field(..., min_length=1, max_length=16)


class AuthResponse(BaseModel):
    """Token and user bundle returned after register/login."""

    access_token: str
    token_type: str = "bearer"
    user: UserOut


TokenResponse = AuthResponse


class PasskeyOut(BaseModel):
    """Public metadata for a registered WebAuthn passkey."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    credential_id: str
    device_name: str = ""
    device_type: str = "multiDevice"
    backed_up: bool = False
    created_at: datetime
    last_used_at: datetime | None = None


class PasskeyRegisterVerifyIn(BaseModel):
    """Payload to verify a new WebAuthn passkey registration."""

    challenge_id: str = Field(..., min_length=1, max_length=64)
    credential: dict[str, Any]
    device_name: str = Field(default="", max_length=100)


class PasskeyLoginOptionsIn(BaseModel):
    """Optional identifier payload when requesting passkey login options."""

    identifier: str | None = Field(default=None, max_length=255)


class PasskeyLoginVerifyIn(BaseModel):
    """Payload to verify a WebAuthn passkey authentication assertion."""

    challenge_id: str = Field(..., min_length=1, max_length=64)
    credential: dict[str, Any]
    device_id: str | None = Field(default=None, max_length=255)
    set_cookie: bool = False


class ChangePasswordIn(BaseModel):
    """Payload for changing the authenticated user's password."""

    current_password: str = Field(..., min_length=1, max_length=128)
    new_password: str = Field(..., min_length=4, max_length=128)


class HcmutLinkIn(BaseModel):
    """Payload to link and optionally sync HCMUT MyBK credentials."""

    hcmut_username: str = Field(..., min_length=1, max_length=120)
    hcmut_password: str = Field(..., min_length=1, max_length=255)
    hcmut_semester: str | None = Field(default=None, max_length=20)
    sync_now: bool = True


class HcmutLinkResponse(BaseModel):
    """Result of linking HCMUT credentials."""

    user: UserOut
    sync_result: dict[str, Any] | None = None


class ScheduleOut(BaseModel):
    """Exact Schedule DTO shared across backend, admin, and mobile clients."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    source: str
    event_type: str = "class"
    exam_type: str | None = None
    exact_date: str | None = None
    semester: str
    course_code: str
    subject_name: str
    room: str
    campus: str
    group_section: str
    instructor: str
    instructor_email: str = ""
    credits: float
    iso_weekday: int
    period_range: str
    start_time: str
    end_time: str
    specific_weeks: list[int]
    color_hex: str
    reminder_enabled: bool
    reminder_lead_minutes: int
    reminder_escalation_minutes: int = 10
    is_deleted: bool
    updated_at: datetime


class ScheduleCreate(BaseModel):
    """Payload for creating a manual schedule entry."""

    id: str | None = Field(default=None, max_length=36)
    source: str = "manual"
    event_type: Literal["class", "exam"] = "class"
    exam_type: str | None = Field(default=None, max_length=20)
    exact_date: str | None = Field(default=None, max_length=10)
    semester: str = ""
    course_code: str = ""
    subject_name: str = Field(..., min_length=1, max_length=255)
    room: str = ""
    campus: str = ""
    group_section: str = ""
    instructor: str = ""
    instructor_email: str = ""
    credits: float = 0.0
    iso_weekday: int = Field(..., ge=1, le=7)
    period_range: str = ""
    start_time: str
    end_time: str
    specific_weeks: list[int] = Field(default_factory=list)
    color_hex: str = "#3B82F6"
    reminder_enabled: bool = True
    reminder_lead_minutes: int = Field(default=60, ge=0, le=1440)
    reminder_escalation_minutes: int = Field(default=10, ge=1, le=120)

    @field_validator("start_time", "end_time")
    @classmethod
    def _validate_time(cls, value: str) -> str:
        return _normalize_hhmm(value)

    @field_validator("specific_weeks")
    @classmethod
    def _validate_weeks(cls, value: list[int]) -> list[int]:
        return [int(w) for w in value if 1 <= int(w) <= 53]


class ScheduleUpdate(BaseModel):
    """Partial update payload for an existing schedule entry."""

    source: str | None = None
    event_type: Literal["class", "exam"] | None = None
    exam_type: str | None = Field(default=None, max_length=20)
    exact_date: str | None = Field(default=None, max_length=10)
    semester: str | None = None
    course_code: str | None = None
    subject_name: str | None = Field(default=None, min_length=1, max_length=255)
    room: str | None = None
    campus: str | None = None
    group_section: str | None = None
    instructor: str | None = None
    instructor_email: str | None = None
    credits: float | None = None
    iso_weekday: int | None = Field(default=None, ge=1, le=7)
    period_range: str | None = None
    start_time: str | None = None
    end_time: str | None = None
    specific_weeks: list[int] | None = None
    color_hex: str | None = None
    reminder_enabled: bool | None = None
    reminder_lead_minutes: int | None = Field(default=None, ge=0, le=1440)
    reminder_escalation_minutes: int | None = Field(default=None, ge=1, le=120)
    is_deleted: bool | None = None

    @field_validator("start_time", "end_time")
    @classmethod
    def _validate_time(cls, value: str | None) -> str | None:
        if value is None:
            return None
        return _normalize_hhmm(value)

    @field_validator("specific_weeks")
    @classmethod
    def _validate_weeks(cls, value: list[int] | None) -> list[int] | None:
        if value is None:
            return None
        return [int(w) for w in value if 1 <= int(w) <= 53]


class ScheduleListResponse(BaseModel):
    """Response for GET /api/schedules."""

    schedule_version: int
    schedules: list[ScheduleOut]


class DeleteScheduleResponse(BaseModel):
    """Response for DELETE /api/schedules/{id}."""

    deleted: bool = True
    schedule_version: int


class DirtyChange(BaseModel):
    """Offline mutation pushed during mobile sync."""

    id: str = Field(..., min_length=1, max_length=36)
    action: Literal["upsert", "delete"]
    data: dict[str, Any] | None = None


class SyncRequest(BaseModel):
    """Client synchronization request."""

    client_schedule_version: int = 0
    run_mybk_scrape: bool = False
    dirty_changes: list[DirtyChange] = Field(default_factory=list)


class SyncResponse(BaseModel):
    """Server synchronization response."""

    schedule_version: int
    changed: bool
    schedules: list[ScheduleOut] | None = None
    mybk_changed: bool = False
    mybk_error: str | None = None
    last_sync_at: datetime | None = None
