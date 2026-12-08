from __future__ import annotations

import hashlib
import json
import os
import tempfile
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Callable

from sqlalchemy.orm import Session

from app.config import settings
from app.models import Schedule, SyncLog, User, utc_now
from app.scraper.mybk_scraper import fetch_mybk_schedules_and_exams
from app.scraper.parser import (
    EXAM_COLOR_HEX,
    ParsedCourse,
    ParsedExam,
    parse_mybk_exam_rows,
    parse_mybk_rows,
    subject_color_hex,
)
from app.security import decrypt_secret

ScraperCallable = Callable[..., tuple[Any, ...]]


@dataclass
class SnapshotSyncResult:
    changed: bool
    courses_count: int
    snapshot_hash: str
    snapshot_path: str
    semester: str | None
    error: str | None = None


def build_canonical_snapshot(
    semester: str,
    courses: list[ParsedCourse],
    exams: list[ParsedExam] | None = None,
) -> dict:
    """Build a deterministically sorted canonical dict covering classes and exams for diffing."""
    normalized_courses = [
        {
            "semester": c.semester,
            "course_code": c.course_code,
            "subject_name": c.subject_name,
            "credits": float(c.credits),
            "group_section": c.group_section,
            "iso_weekday": int(c.iso_weekday),
            "period_range": c.period_range,
            "start_time": c.start_time,
            "end_time": c.end_time,
            "room": c.room,
            "campus": c.campus,
            "specific_weeks": sorted({int(w) for w in c.specific_weeks}),
            "instructor": c.instructor,
        }
        for c in courses
    ]

    normalized_courses.sort(
        key=lambda item: (
            item["semester"],
            item["course_code"],
            item["group_section"],
            item["iso_weekday"],
            item["start_time"],
            item["end_time"],
            item["room"],
            item["period_range"],
            tuple(item["specific_weeks"]),
        )
    )

    normalized_exams = [
        {
            "semester": e.semester,
            "course_code": e.course_code,
            "subject_name": e.subject_name,
            "group_section": e.group_section,
            "exact_date": e.exact_date,
            "exam_type": e.exam_type,
            "campus": e.campus,
            "room": e.room,
            "iso_weekday": int(e.iso_weekday),
            "iso_week": int(e.iso_week),
            "start_time": e.start_time,
            "end_time": e.end_time,
            "duration_minutes": int(e.duration_minutes),
            "last_updated": e.last_updated,
        }
        for e in (exams or [])
    ]

    normalized_exams.sort(
        key=lambda item: (
            item["semester"],
            item["exact_date"],
            item["start_time"],
            item["course_code"],
            item["exam_type"],
            item["group_section"],
            item["room"],
        )
    )

    return {
        "semester": semester,
        "courses": normalized_courses,
        "exams": normalized_exams,
    }


def _atomic_write_text(target_path: Path, content: str) -> None:
    target_path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(
        prefix=f".{target_path.stem}_",
        suffix=".tmp",
        dir=str(target_path.parent),
    )
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(content)
            fh.flush()
            os.fsync(fh.fileno())
        os.replace(tmp_name, target_path)
    except Exception:
        if os.path.exists(tmp_name):
            os.unlink(tmp_name)
        raise


def sync_user_from_mybk(
    db: Session,
    user: User,
    snapshots_dir: Path | None = None,
    scraper_fn: ScraperCallable | None = None,
) -> SnapshotSyncResult:
    """Scrape MyBK classes + exams, diff canonical JSON snapshot, and update DB on changes."""
    target_dir = Path(snapshots_dir) if snapshots_dir is not None else Path(settings.SNAPSHOTS_DIR)
    target_dir.mkdir(parents=True, exist_ok=True)
    snapshot_path = target_dir / f"schedules_{user.id}.json"

    try:
        if scraper_fn is None:
            if not user.hcmut_username or not user.hcmut_password_enc:
                raise ValueError("HCMUT credentials are not linked for this user.")
            decrypted_password = decrypt_secret(user.hcmut_password_enc)
            fn = fetch_mybk_schedules_and_exams
        else:
            decrypted_password = (
                decrypt_secret(user.hcmut_password_enc) if user.hcmut_password_enc else ""
            )
            fn = scraper_fn

        scraped = fn(
            user.hcmut_username or "",
            decrypted_password,
            user.hcmut_semester,
        )
        if len(scraped) == 3:
            resolved_semester, raw_class_rows, raw_exam_rows = scraped
        elif len(scraped) == 2:
            resolved_semester, raw_class_rows = scraped
            raw_exam_rows = []
        else:
            raise ValueError("Scraper returned unexpected tuple shape.")

        courses = parse_mybk_rows(raw_class_rows)
        exams = parse_mybk_exam_rows(raw_exam_rows)
        canonical = build_canonical_snapshot(resolved_semester or "", courses, exams)
        canonical_json = json.dumps(canonical, sort_keys=True, ensure_ascii=False, indent=2)
        snapshot_hash = hashlib.sha256(canonical_json.encode("utf-8")).hexdigest()

        prev_hash: str | None = None
        if snapshot_path.exists():
            try:
                prev_data = json.loads(snapshot_path.read_text(encoding="utf-8"))
                prev_canonical_json = json.dumps(
                    prev_data, sort_keys=True, ensure_ascii=False, indent=2
                )
                prev_hash = hashlib.sha256(prev_canonical_json.encode("utf-8")).hexdigest()
            except (OSError, ValueError, TypeError):
                prev_hash = None

        changed = prev_hash != snapshot_hash
        _atomic_write_text(snapshot_path, canonical_json)

        if changed:
            existing_mybk = (
                db.query(Schedule)
                .filter(Schedule.user_id == user.id, Schedule.source == "mybk")
                .all()
            )
            reminder_prefs: dict[tuple[str, str, str], tuple[bool, int]] = {}
            for row in existing_mybk:
                key = (row.event_type or "class", row.course_code, row.subject_name)
                if key not in reminder_prefs or not row.is_deleted:
                    reminder_prefs[key] = (row.reminder_enabled, row.reminder_lead_minutes)

            db.query(Schedule).filter(
                Schedule.user_id == user.id,
                Schedule.source == "mybk",
            ).delete(synchronize_session=False)

            color_by_subject: dict[str, str] = {}
            for course in courses:
                pref_enabled, pref_lead = reminder_prefs.get(
                    ("class", course.course_code, course.subject_name),
                    (True, 60),
                )
                color_hex = subject_color_hex(
                    course.course_code, course.subject_name, color_by_subject
                )
                db.add(
                    Schedule(
                        user_id=user.id,
                        source="mybk",
                        event_type="class",
                        exam_type=None,
                        exact_date=None,
                        semester=course.semester,
                        course_code=course.course_code,
                        subject_name=course.subject_name,
                        room=course.room,
                        campus=course.campus,
                        group_section=course.group_section,
                        instructor=course.instructor,
                        credits=course.credits,
                        iso_weekday=course.iso_weekday,
                        period_range=course.period_range,
                        start_time=course.start_time,
                        end_time=course.end_time,
                        specific_weeks_json=json.dumps(course.specific_weeks),
                        color_hex=color_hex,
                        reminder_enabled=pref_enabled,
                        reminder_lead_minutes=pref_lead,
                        is_deleted=False,
                    )
                )

            for exam in exams:
                pref_enabled, pref_lead = reminder_prefs.get(
                    ("exam", exam.course_code, exam.subject_name),
                    (True, 60),
                )
                db.add(
                    Schedule(
                        user_id=user.id,
                        source="mybk",
                        event_type="exam",
                        exam_type=exam.exam_type or None,
                        exact_date=exam.exact_date,
                        semester=exam.semester,
                        course_code=exam.course_code,
                        subject_name=exam.subject_name,
                        room=exam.room,
                        campus=exam.campus,
                        group_section=exam.group_section,
                        instructor=exam.instructor,
                        credits=0.0,
                        iso_weekday=exam.iso_weekday,
                        period_range=f"{exam.duration_minutes} min",
                        start_time=exam.start_time,
                        end_time=exam.end_time,
                        specific_weeks_json=json.dumps([exam.iso_week]),
                        color_hex=EXAM_COLOR_HEX,
                        reminder_enabled=pref_enabled,
                        reminder_lead_minutes=pref_lead,
                        is_deleted=False,
                    )
                )

            user.schedule_version += 1

        total_events = len(courses) + len(exams)
        user.last_sync_at = utc_now()
        if resolved_semester and not user.hcmut_semester:
            user.hcmut_semester = resolved_semester

        db.add(
            SyncLog(
                user_id=user.id,
                snapshot_hash=snapshot_hash,
                changed=changed,
                courses_count=total_events,
                status="updated" if changed else "unchanged",
                message=None,
            )
        )
        db.commit()
        db.refresh(user)

        return SnapshotSyncResult(
            changed=changed,
            courses_count=total_events,
            snapshot_hash=snapshot_hash,
            snapshot_path=str(snapshot_path),
            semester=resolved_semester or None,
            error=None,
        )
    except Exception as exc:
        db.rollback()
        db.add(
            SyncLog(
                user_id=user.id,
                snapshot_hash="",
                changed=False,
                courses_count=0,
                status="error",
                message=str(exc),
            )
        )
        db.commit()
        return SnapshotSyncResult(
            changed=False,
            courses_count=0,
            snapshot_hash="",
            snapshot_path=str(snapshot_path),
            semester=user.hcmut_semester,
            error=str(exc),
        )
