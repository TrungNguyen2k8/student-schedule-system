"""Schedule CRUD and offline-first mobile synchronization endpoints."""

from __future__ import annotations

import json
import uuid

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app.database import get_db
from app.models import DemoSchedule, Schedule, User
from app.schemas import (
    DeleteScheduleResponse,
    ScheduleCreate,
    ScheduleListResponse,
    ScheduleOut,
    ScheduleUpdate,
    SyncRequest,
    SyncResponse,
)
from app.security import get_current_user

router = APIRouter(prefix="/api/schedules", tags=["schedules"])


def _get_user_schedule(db: Session, user_id: int, schedule_id: str) -> Schedule:
    schedule = (
        db.query(Schedule)
        .filter(
            Schedule.id == schedule_id,
            Schedule.user_id == user_id,
            Schedule.is_deleted.is_(False),
        )
        .first()
    )
    if schedule is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Schedule entry not found",
        )
    return schedule


def _list_active_schedules(db: Session, user: User) -> list[ScheduleOut]:
    query = db.query(Schedule).filter(
        Schedule.user_id == user.id,
        Schedule.is_deleted.is_(False),
    )
    if not user.demo_enabled:
        query = query.filter(Schedule.source != "web_import")
    rows = query.order_by(
        Schedule.iso_weekday, Schedule.start_time, Schedule.subject_name
    ).all()
    items = [ScheduleOut.model_validate(row) for row in rows]
    if user.demo_enabled:
        demo_rows = (
            db.query(DemoSchedule)
            .filter(DemoSchedule.user_id == user.id)
            .order_by(
                DemoSchedule.iso_weekday,
                DemoSchedule.start_time,
                DemoSchedule.subject_name,
            )
            .all()
        )
        items.extend(ScheduleOut.model_validate(row) for row in demo_rows)
    return items


EXAM_COLOR_HEX = "#D32F2F"


def _apply_schedule_updates(schedule: Schedule, updates: dict) -> None:
    if "specific_weeks" in updates:
        weeks = updates.pop("specific_weeks")
        schedule.specific_weeks = weeks if weeks is not None else []
    for field, value in updates.items():
        setattr(schedule, field, value)
    if schedule.event_type == "exam":
        schedule.color_hex = EXAM_COLOR_HEX


def _create_schedule_from_schema(user_id: int, payload: ScheduleCreate) -> Schedule:
    schedule_id = payload.id or str(uuid.uuid4())
    color_hex = EXAM_COLOR_HEX if payload.event_type == "exam" else payload.color_hex
    return Schedule(
        id=schedule_id,
        user_id=user_id,
        source=payload.source,
        event_type=payload.event_type,
        exam_type=payload.exam_type,
        exact_date=payload.exact_date,
        semester=payload.semester,
        course_code=payload.course_code,
        subject_name=payload.subject_name,
        room=payload.room,
        campus=payload.campus,
        group_section=payload.group_section,
        instructor=payload.instructor,
        instructor_email=payload.instructor_email,
        credits=payload.credits,
        iso_weekday=payload.iso_weekday,
        period_range=payload.period_range,
        start_time=payload.start_time,
        end_time=payload.end_time,
        specific_weeks_json=json.dumps(payload.specific_weeks),
        color_hex=color_hex,
        reminder_enabled=payload.reminder_enabled,
        reminder_lead_minutes=payload.reminder_lead_minutes,
        reminder_escalation_minutes=payload.reminder_escalation_minutes,
        is_deleted=False,
    )


@router.get("", response_model=ScheduleListResponse)
def list_schedules(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> ScheduleListResponse:
    """Return all non-deleted schedule entries and the user's schedule_version."""
    return ScheduleListResponse(
        schedule_version=current_user.schedule_version,
        schedules=_list_active_schedules(db, current_user),
    )


@router.post("", response_model=ScheduleOut, status_code=status.HTTP_201_CREATED)
def create_schedule(
    payload: ScheduleCreate,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> ScheduleOut:
    """Create a new schedule entry and bump the user's schedule_version."""
    if payload.id and db.get(Schedule, payload.id) is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Schedule ID already exists",
        )

    schedule = _create_schedule_from_schema(current_user.id, payload)
    db.add(schedule)
    current_user.schedule_version += 1
    db.commit()
    db.refresh(schedule)
    return ScheduleOut.model_validate(schedule)


@router.patch("/{schedule_id}", response_model=ScheduleOut)
def update_schedule(
    schedule_id: str,
    payload: ScheduleUpdate,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> ScheduleOut:
    """Update an existing schedule entry and bump the user's schedule_version."""
    schedule = _get_user_schedule(db, current_user.id, schedule_id)
    updates = payload.model_dump(exclude_unset=True)
    _apply_schedule_updates(schedule, updates)
    current_user.schedule_version += 1
    db.commit()
    db.refresh(schedule)
    return ScheduleOut.model_validate(schedule)


@router.delete("/{schedule_id}", response_model=DeleteScheduleResponse)
def delete_schedule(
    schedule_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> DeleteScheduleResponse:
    """Soft-delete a schedule entry and bump the user's schedule_version."""
    schedule = _get_user_schedule(db, current_user.id, schedule_id)
    schedule.is_deleted = True
    current_user.schedule_version += 1
    db.commit()
    return DeleteScheduleResponse(
        deleted=True,
        schedule_version=current_user.schedule_version,
    )


@router.delete("/{schedule_id}/weeks/{week}", response_model=ScheduleOut)
def delete_schedule_week(
    schedule_id: str,
    week: int,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> ScheduleOut:
    """Remove a single ISO week from specific_weeks, soft-deleting if none remain."""
    schedule = _get_user_schedule(db, current_user.id, schedule_id)
    remaining_weeks = [w for w in schedule.specific_weeks if w != week]
    schedule.specific_weeks = remaining_weeks
    if not remaining_weeks:
        schedule.is_deleted = True
    current_user.schedule_version += 1
    db.commit()
    db.refresh(schedule)
    return ScheduleOut.model_validate(schedule)


@router.post("/sync", response_model=SyncResponse)
def sync_schedules(
    payload: SyncRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> SyncResponse:
    """Apply offline dirty changes, optionally run MyBK sync, and return deltas."""
    dirty_applied = False

    for change in payload.dirty_changes:
        if change.id.startswith("demo-") or (
            change.data is not None and change.data.get("source") == "demo"
        ):
            continue
        existing = (
            db.query(Schedule)
            .filter(Schedule.id == change.id, Schedule.user_id == current_user.id)
            .first()
        )
        if change.action == "delete":
            if existing is not None and not existing.is_deleted:
                existing.is_deleted = True
                dirty_applied = True
        elif change.action == "upsert" and change.data is not None:
            if existing is not None:
                parsed = ScheduleUpdate.model_validate(change.data)
                updates = parsed.model_dump(exclude_unset=True)
                if "is_deleted" not in updates:
                    updates["is_deleted"] = False
                _apply_schedule_updates(existing, updates)
                dirty_applied = True
            else:
                create_payload = dict(change.data)
                if db.get(Schedule, change.id) is None:
                    create_payload["id"] = change.id
                else:
                    create_payload["id"] = str(uuid.uuid4())
                parsed_create = ScheduleCreate.model_validate(create_payload)
                db.add(_create_schedule_from_schema(current_user.id, parsed_create))
                dirty_applied = True

    if dirty_applied:
        current_user.schedule_version += 1
        db.commit()

    mybk_changed = False
    mybk_error: str | None = None
    if payload.run_mybk_scrape and current_user.has_hcmut_linked:
        try:
            from app.scraper.snapshot import sync_user_from_mybk

            res = sync_user_from_mybk(db, current_user)
            mybk_changed = bool(getattr(res, "changed", False))
            mybk_error = getattr(res, "error", None)
        except Exception as exc:
            mybk_error = str(exc)
        db.refresh(current_user)

    changed = bool(
        dirty_applied
        or mybk_changed
        or payload.client_schedule_version < current_user.schedule_version
    )
    schedules = _list_active_schedules(db, current_user) if changed else None

    return SyncResponse(
        schedule_version=current_user.schedule_version,
        changed=changed,
        schedules=schedules,
        mybk_changed=mybk_changed,
        mybk_error=mybk_error,
        last_sync_at=current_user.last_sync_at,
    )
