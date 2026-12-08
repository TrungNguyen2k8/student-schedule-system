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
from sqlalchemy import func
from sqlalchemy.orm import Session

from app.database import get_db
from app.models import Schedule, UniqueLoginEmail, User
from app.scraper.parser import parse_weekday_to_iso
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
    return {
        "request": request,
        "admin_user": admin_user,
        "unique_emails": unique_emails,
        "users": users_data,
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
