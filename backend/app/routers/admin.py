from __future__ import annotations

import csv
import datetime
import io
import json
import re
from pathlib import Path
from typing import Any

import jwt
from fastapi import APIRouter, Depends, File, Form, HTTPException, Request, UploadFile, status
from fastapi.responses import HTMLResponse, RedirectResponse, Response
from fastapi.templating import Jinja2Templates
from openpyxl import Workbook, load_workbook
from pydantic import BaseModel, ConfigDict, Field, field_validator
from sqlalchemy import func
from sqlalchemy.orm import Session

from app.database import get_db
from app.models import DemoSchedule, Schedule, UniqueLoginEmail, User
from app.schemas import ScheduleOut
from app.scraper.demo_excel_parser import build_demo_template_xlsx, parse_demo_excel
from app.scraper.parser import EXAM_COLOR_HEX, parse_weekday_to_iso, subject_color_hex
from app.security import (
    create_access_token,
    decode_access_token,
    record_unique_login_email,
    verify_password,
)

router = APIRouter(prefix="/admin", tags=["admin"])

TEMPLATES_DIR = Path(__file__).resolve().parent.parent / "templates"
templates = Jinja2Templates(directory=str(TEMPLATES_DIR))

ADMIN_COOKIE_NAME = "admin_token"
_TIME_RE = re.compile(r"^\s*(\d{1,2}):(\d{2})(?::\d{2})?\s*$")

TEMPLATE_HEADERS = [
    "user_email",
    "semester",
    "course_code",
    "subject_name",
    "room",
    "group_section",
    "instructor",
    "credits",
    "day_of_week",
    "periods",
    "start_time",
    "end_time",
    "specific_weeks",
]

TEMPLATE_EXAMPLE_ROWS = [
    [
        "student@hcmut.edu.vn",
        "20261",
        "MT1019",
        "Giai tich 1",
        "B4-305",
        "CC02",
        "Nguyen Van A",
        4,
        "2",
        "10 - 12",
        "15:00",
        "17:50",
        "35|36|37|38",
    ],
    [
        "student@hcmut.edu.vn",
        "20261",
        "PH1011",
        "Vat ly - Co hoc",
        "B8-304",
        "CC03",
        "",
        4,
        "CN",
        "4 - 6",
        "09:00",
        "11:50",
        "35|37|39",
    ],
]


def _extract_token(request: Request) -> str | None:
    cookie_token = request.cookies.get(ADMIN_COOKIE_NAME)
    if cookie_token:
        return cookie_token
    auth_header = request.headers.get("Authorization", "")
    if auth_header.lower().startswith("bearer "):
        return auth_header[7:].strip() or None
    return None


def _resolve_authenticated_user(request: Request, db: Session) -> User | None:
    token = _extract_token(request)
    if not token:
        return None
    try:
        payload = decode_access_token(token)
        user_id = int(payload.get("sub", ""))
    except (jwt.PyJWTError, ValueError, TypeError):
        return None
    return db.get(User, user_id)


def _require_admin_api(request: Request, db: Session = Depends(get_db)) -> User:
    user = _resolve_authenticated_user(request, db)
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Admin authentication required",
        )
    if user.role != "admin":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Administrator privileges required",
        )
    return user


def _default_demo_semester() -> str:
    today = datetime.date.today()
    year, month = today.year, today.month
    if month >= 11:
        return f"{year}2"
    if 1 <= month <= 5:
        return f"{year - 1}2"
    if 6 <= month <= 7:
        return f"{year - 1}3"
    return f"{year}1"


class DemoEntryIn(BaseModel):
    """Validated demo schedule entry submitted from preview confirmation."""

    model_config = ConfigDict(extra="ignore")

    semester: str = ""
    course_code: str = ""
    subject_name: str = Field(..., min_length=1, max_length=255)
    room: str = ""
    campus: str = ""
    group_section: str = ""
    instructor: str = ""
    credits: float = 0.0
    iso_weekday: int = Field(..., ge=1, le=7)
    period_range: str = ""
    start_time: str
    end_time: str
    specific_weeks: list[int] = Field(default_factory=list)
    color_hex: str = "#3B82F6"

    @field_validator("start_time", "end_time")
    @classmethod
    def _validate_hhmm(cls, value: str) -> str:
        normalized = _normalize_hhmm(value)
        if normalized is None:
            raise ValueError("Time must be in HH:MM format")
        return normalized

    @field_validator("specific_weeks")
    @classmethod
    def _validate_weeks(cls, value: list[int]) -> list[int]:
        return sorted({int(w) for w in value if 1 <= int(w) <= 53})


class DemoConfirmIn(BaseModel):
    """Payload to persist and activate a previewed demo timetable."""

    semester: str = ""
    filename: str = ""
    entries: list[DemoEntryIn]


class DemoToggleIn(BaseModel):
    """Payload to enable or disable the saved demo timetable."""

    enabled: bool


def _serialize_demo_state(db: Session, admin_user: User) -> dict[str, Any]:
    rows = (
        db.query(DemoSchedule)
        .filter(DemoSchedule.user_id == admin_user.id)
        .order_by(
            DemoSchedule.iso_weekday,
            DemoSchedule.start_time,
            DemoSchedule.subject_name,
        )
        .all()
    )
    entries = [ScheduleOut.model_validate(row).model_dump(mode="json") for row in rows]
    weeks = sorted({w for row in rows for w in row.specific_weeks})
    return {
        "demo_enabled": bool(admin_user.demo_enabled),
        "semester": admin_user.demo_semester,
        "filename": admin_user.demo_filename,
        "schedule_version": admin_user.schedule_version,
        "entries_count": len(entries),
        "weeks": weeks,
        "entries": entries,
    }


def _build_dashboard_context(
    request: Request,
    db: Session,
    admin_user: User,
    imported_count: int | None = None,
    import_errors: list[str] | None = None,
) -> dict[str, Any]:
    unique_emails = (
        db.query(UniqueLoginEmail)
        .order_by(UniqueLoginEmail.last_login_at.desc())
        .all()
    )
    counts_rows = (
        db.query(Schedule.user_id, func.count(Schedule.id))
        .filter(Schedule.is_deleted.is_(False))
        .group_by(Schedule.user_id)
        .all()
    )
    count_by_user = {uid: cnt for uid, cnt in counts_rows}
    all_users = db.query(User).order_by(User.id.asc()).all()
    users_data = [
        {"user": u, "schedule_count": count_by_user.get(u.id, 0)}
        for u in all_users
    ]
    default_semester = _default_demo_semester()
    demo_entries_count = (
        db.query(func.count(DemoSchedule.id))
        .filter(DemoSchedule.user_id == admin_user.id)
        .scalar()
        or 0
    )
    return {
        "request": request,
        "admin_user": admin_user,
        "unique_emails": unique_emails,
        "users": users_data,
        "total_users": len(all_users),
        "unique_emails_count": len(unique_emails),
        "demo_enabled": bool(admin_user.demo_enabled),
        "demo_semester": admin_user.demo_semester or default_semester,
        "demo_filename": admin_user.demo_filename,
        "demo_entries_count": demo_entries_count,
        "default_demo_semester": default_semester,
        "imported_count": imported_count,
        "import_errors": import_errors or [],
    }


def _normalize_hhmm(value: object) -> str | None:
    if isinstance(value, datetime.datetime):
        return f"{value.hour:02d}:{value.minute:02d}"
    if isinstance(value, datetime.time):
        return f"{value.hour:02d}:{value.minute:02d}"
    text = str(value or "").strip()
    match = _TIME_RE.match(text)
    if not match:
        return None
    hour, minute = int(match.group(1)), int(match.group(2))
    if not (0 <= hour <= 23 and 0 <= minute <= 59):
        return None
    return f"{hour:02d}:{minute:02d}"


def _cell_to_str(value: object) -> str:
    if value is None:
        return ""
    if isinstance(value, datetime.datetime):
        return f"{value.hour:02d}:{value.minute:02d}"
    if isinstance(value, datetime.time):
        return f"{value.hour:02d}:{value.minute:02d}"
    if isinstance(value, float) and value.is_integer():
        return str(int(value))
    return str(value).strip()


def _parse_specific_weeks(value: object) -> list[int] | None:
    text = str(value or "").strip()
    if not text:
        return None
    tokens = [tok.strip() for tok in re.split(r"[|,]", text) if tok.strip()]
    if not tokens:
        return None
    weeks: list[int] = []
    seen: set[int] = set()
    for tok in tokens:
        if not tok.isdigit():
            return None
        week = int(tok)
        if not 1 <= week <= 53:
            return None
        if week not in seen:
            seen.add(week)
            weeks.append(week)
    return weeks if weeks else None


def _parse_uploaded_rows(filename: str, raw_bytes: bytes) -> list[dict[str, str]]:
    lower_name = filename.lower()
    if lower_name.endswith(".csv"):
        text = raw_bytes.decode("utf-8-sig")
        reader = csv.DictReader(io.StringIO(text))
        if not reader.fieldnames:
            raise ValueError("CSV file is missing a header row.")
        normalized_rows: list[dict[str, str]] = []
        for row in reader:
            normalized = {
                (k or "").strip(): ("" if v is None else str(v).strip())
                for k, v in row.items()
                if k is not None
            }
            normalized_rows.append(normalized)
        return normalized_rows

    if lower_name.endswith(".xlsx"):
        wb = load_workbook(io.BytesIO(raw_bytes), read_only=True, data_only=True)
        try:
            ws = wb.active
            rows_iter = ws.iter_rows(values_only=True)
            header_row = next(rows_iter, None)
            if not header_row:
                raise ValueError("XLSX workbook is missing a header row.")
            headers = [str(col or "").strip() for col in header_row]
            parsed: list[dict[str, str]] = []
            for values in rows_iter:
                row_dict = {
                    headers[idx]: ("" if idx >= len(values) else _cell_to_str(values[idx]))
                    for idx in range(len(headers))
                    if headers[idx]
                }
                parsed.append(row_dict)
            return parsed
        finally:
            wb.close()

    raise ValueError("Unsupported file format. Please upload a .csv or .xlsx file.")


@router.get("/login", response_class=HTMLResponse)
def admin_login_page(request: Request, db: Session = Depends(get_db)):
    user = _resolve_authenticated_user(request, db)
    if user is not None and user.role == "admin":
        return RedirectResponse(url="/admin", status_code=status.HTTP_303_SEE_OTHER)
    return templates.TemplateResponse(
        request=request,
        name="login.html",
        context={"admin_user": None, "error": None},
    )


@router.post("/login")
def admin_login_submit(
    request: Request,
    identifier: str | None = Form(default=None),
    email: str | None = Form(default=None),
    username: str | None = Form(default=None),
    password: str = Form(...),
    db: Session = Depends(get_db),
):
    login_id = (identifier or email or username or "").strip()
    user = (
        db.query(User)
        .filter((User.email == login_id.lower()) | (User.username == login_id))
        .first()
    )
    if user is None or not verify_password(password, user.password_hash):
        return templates.TemplateResponse(
            request=request,
            name="login.html",
            context={"admin_user": None, "error": "Invalid email/username or password."},
            status_code=status.HTTP_401_UNAUTHORIZED,
        )

    if user.role != "admin":
        return templates.TemplateResponse(
            request=request,
            name="login.html",
            context={"admin_user": None, "error": "Administrator privileges required."},
            status_code=status.HTTP_403_FORBIDDEN,
        )

    record_unique_login_email(db, user.email, device_id="admin-web")
    db.commit()

    token = create_access_token(subject=user.id, role=user.role)
    response = RedirectResponse(url="/admin", status_code=status.HTTP_303_SEE_OTHER)
    response.set_cookie(
        key=ADMIN_COOKIE_NAME,
        value=token,
        httponly=True,
        samesite="lax",
        path="/",
    )
    return response


@router.post("/logout")
def admin_logout():
    response = RedirectResponse(url="/admin/login", status_code=status.HTTP_303_SEE_OTHER)
    response.delete_cookie(key=ADMIN_COOKIE_NAME, path="/")
    return response


@router.get("", response_class=HTMLResponse)
@router.get("/", response_class=HTMLResponse, include_in_schema=False)
def admin_dashboard(request: Request, db: Session = Depends(get_db)):
    user = _resolve_authenticated_user(request, db)
    if user is None:
        return RedirectResponse(url="/admin/login", status_code=status.HTTP_303_SEE_OTHER)
    if user.role != "admin":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Administrator privileges required",
        )
    context = _build_dashboard_context(request, db, user)
    return templates.TemplateResponse(request=request, name="dashboard.html", context=context)


@router.get("/template.csv")
def download_template_csv(_admin: User = Depends(_require_admin_api)):
    buffer = io.StringIO()
    writer = csv.writer(buffer)
    writer.writerow(TEMPLATE_HEADERS)
    for example_row in TEMPLATE_EXAMPLE_ROWS:
        writer.writerow(example_row)

    return Response(
        content=buffer.getvalue().encode("utf-8"),
        media_type="text/csv; charset=utf-8",
        headers={"Content-Disposition": 'attachment; filename="schedule_template.csv"'},
    )


@router.get("/template.xlsx")
def download_template_xlsx(_admin: User = Depends(_require_admin_api)):
    wb = Workbook()
    ws = wb.active
    ws.title = "Schedules"
    ws.append(TEMPLATE_HEADERS)
    for example_row in TEMPLATE_EXAMPLE_ROWS:
        ws.append(example_row)

    output = io.BytesIO()
    wb.save(output)
    wb.close()

    return Response(
        content=output.getvalue(),
        media_type="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        headers={"Content-Disposition": 'attachment; filename="schedule_template.xlsx"'},
    )


@router.post("/import", response_class=HTMLResponse)
async def admin_import_schedules(
    request: Request,
    file: UploadFile = File(...),
    admin_user: User = Depends(_require_admin_api),
    db: Session = Depends(get_db),
):
    raw_bytes = await file.read()
    filename = file.filename or ""
    import_errors: list[str] = []
    imported_count = 0

    try:
        rows = _parse_uploaded_rows(filename, raw_bytes)
    except Exception as exc:
        context = _build_dashboard_context(
            request,
            db,
            admin_user,
            imported_count=0,
            import_errors=[str(exc)],
        )
        return templates.TemplateResponse(
            request=request,
            name="dashboard.html",
            context=context,
            status_code=status.HTTP_400_BAD_REQUEST,
        )

    touched_users: dict[int, User] = {}
    for row_idx, row in enumerate(rows, start=2):
        if not any(v for v in row.values()):
            continue

        user_email = row.get("user_email", "").strip().lower()
        if not user_email:
            import_errors.append(f"Row {row_idx}: missing user_email.")
            continue

        target_user = db.query(User).filter(User.email == user_email).first()
        if target_user is None:
            import_errors.append(f"Row {row_idx}: user '{user_email}' not found.")
            continue

        subject_name = row.get("subject_name", "").strip()
        if not subject_name:
            import_errors.append(f"Row {row_idx}: missing subject_name.")
            continue

        iso_weekday = parse_weekday_to_iso(row.get("day_of_week", ""))
        if iso_weekday is None:
            import_errors.append(
                f"Row {row_idx}: invalid day_of_week '{row.get('day_of_week', '')}'."
            )
            continue

        start_time = _normalize_hhmm(row.get("start_time", ""))
        end_time = _normalize_hhmm(row.get("end_time", ""))
        if start_time is None or end_time is None:
            import_errors.append(
                f"Row {row_idx}: invalid start_time or end_time (expected HH:MM)."
            )
            continue

        weeks = _parse_specific_weeks(row.get("specific_weeks", ""))
        if weeks is None:
            import_errors.append(
                f"Row {row_idx}: invalid specific_weeks '{row.get('specific_weeks', '')}'."
            )
            continue

        credits_raw = row.get("credits", "").strip()
        try:
            credits = float(credits_raw) if credits_raw else 0.0
        except ValueError:
            import_errors.append(f"Row {row_idx}: invalid credits '{credits_raw}'.")
            continue

        db.add(
            Schedule(
                user_id=target_user.id,
                source="admin_import",
                semester=row.get("semester", "").strip(),
                course_code=row.get("course_code", "").strip(),
                subject_name=subject_name,
                room=row.get("room", "").strip(),
                campus="",
                group_section=row.get("group_section", "").strip(),
                instructor=row.get("instructor", "").strip(),
                credits=credits,
                iso_weekday=iso_weekday,
                period_range=row.get("periods", "").strip(),
                start_time=start_time,
                end_time=end_time,
                specific_weeks_json=json.dumps(weeks),
                is_deleted=False,
            )
        )
        touched_users[target_user.id] = target_user
        imported_count += 1

    for target_user in touched_users.values():
        target_user.schedule_version += 1

    db.commit()

    context = _build_dashboard_context(
        request,
        db,
        admin_user,
        imported_count=imported_count,
        import_errors=import_errors,
    )
    return templates.TemplateResponse(request=request, name="dashboard.html", context=context)


@router.get("/demo/template.xlsx")
def download_demo_template_xlsx(_admin: User = Depends(_require_admin_api)):
    """Download an example .xlsx file matching the unofficial demo timetable format."""
    return Response(
        content=build_demo_template_xlsx(),
        media_type="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        headers={
            "Content-Disposition": 'attachment; filename="demo_schedule_template.xlsx"'
        },
    )


@router.get("/demo/state")
def get_demo_state(
    admin_user: User = Depends(_require_admin_api),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """Return the admin's saved demo timetable status and entries."""
    return _serialize_demo_state(db, admin_user)


@router.post("/demo/preview")
async def preview_demo_excel(
    file: UploadFile = File(...),
    semester: str = Form(""),
    admin_user: User = Depends(_require_admin_api),
) -> dict[str, Any]:
    """Parse an uploaded .xlsx demo timetable without writing to the database."""
    filename = (file.filename or "").strip()
    if not filename.lower().endswith(".xlsx"):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Please upload an .xlsx Excel file.",
        )

    raw_bytes = await file.read()
    effective_semester = (
        semester.strip() or admin_user.demo_semester or _default_demo_semester()
    )

    try:
        parsed = parse_demo_excel(raw_bytes, effective_semester)
    except ValueError as exc:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=str(exc),
        ) from exc

    if not parsed["entries"]:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="No valid schedule entries were found in the uploaded workbook.",
        )

    return {
        "filename": filename,
        "semester": parsed["semester"],
        "entries_count": len(parsed["entries"]),
        "raw_row_count": parsed["raw_row_count"],
        "weeks": parsed["weeks"],
        "warnings": parsed["warnings"],
        "entries": parsed["entries"],
    }


@router.post("/demo/confirm")
def confirm_demo_schedule(
    payload: DemoConfirmIn,
    admin_user: User = Depends(_require_admin_api),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """Persist previewed demo entries for the admin and enable demo timetable."""
    if not payload.entries:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Cannot save an empty demo timetable.",
        )

    effective_semester = (
        payload.semester.strip()
        or admin_user.demo_semester
        or _default_demo_semester()
    )
    effective_filename = payload.filename.strip() or "demo_schedule.xlsx"

    db.query(DemoSchedule).filter(DemoSchedule.user_id == admin_user.id).delete(
        synchronize_session=False
    )

    assigned_colors: dict[str, str] = {}
    for entry in payload.entries:
        raw_color = (entry.color_hex or "").strip()
        if not raw_color or raw_color.upper() == EXAM_COLOR_HEX:
            color_hex = subject_color_hex(
                entry.course_code, entry.subject_name, assigned_colors
            )
        else:
            color_hex = raw_color

        db.add(
            DemoSchedule(
                user_id=admin_user.id,
                semester=entry.semester.strip() or effective_semester,
                course_code=entry.course_code.strip(),
                subject_name=entry.subject_name.strip(),
                room=entry.room.strip(),
                campus=entry.campus.strip(),
                group_section=entry.group_section.strip(),
                instructor=entry.instructor.strip(),
                credits=entry.credits,
                iso_weekday=entry.iso_weekday,
                period_range=entry.period_range.strip(),
                start_time=entry.start_time,
                end_time=entry.end_time,
                specific_weeks_json=json.dumps(entry.specific_weeks),
                color_hex=color_hex,
            )
        )

    admin_user.demo_enabled = True
    admin_user.demo_semester = effective_semester
    admin_user.demo_filename = effective_filename
    admin_user.schedule_version += 1

    db.commit()
    db.refresh(admin_user)
    return _serialize_demo_state(db, admin_user)


@router.post("/demo/toggle")
def toggle_demo_schedule(
    payload: DemoToggleIn,
    admin_user: User = Depends(_require_admin_api),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """Enable or disable the saved demo timetable for the admin user."""
    if payload.enabled:
        saved_count = (
            db.query(func.count(DemoSchedule.id))
            .filter(DemoSchedule.user_id == admin_user.id)
            .scalar()
            or 0
        )
        if saved_count == 0:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Cannot enable demo timetable: no saved demo entries.",
            )

    admin_user.demo_enabled = payload.enabled
    admin_user.schedule_version += 1
    db.commit()
    db.refresh(admin_user)
    return _serialize_demo_state(db, admin_user)


@router.delete("/demo")
def delete_demo_schedule(
    admin_user: User = Depends(_require_admin_api),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """Delete all saved demo timetable entries and disable demo mode."""
    db.query(DemoSchedule).filter(DemoSchedule.user_id == admin_user.id).delete(
        synchronize_session=False
    )
    admin_user.demo_enabled = False
    admin_user.demo_semester = None
    admin_user.demo_filename = None
    admin_user.schedule_version += 1
    db.commit()
    db.refresh(admin_user)
    return _serialize_demo_state(db, admin_user)
