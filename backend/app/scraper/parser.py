from __future__ import annotations

import datetime
import re
from dataclasses import dataclass

_TIME_RANGE_RE = re.compile(r"^\s*(\d{1,2}):(\d{2})\s*-\s*(\d{1,2}):(\d{2})\s*$")
_EXAM_TIME_RE = re.compile(r"^\s*(\d{1,2})\s*[gG:]\s*(\d{2})\s*$")
_WHITESPACE_RE = re.compile(r"\s+")
_HYPHEN_BREAK_RE = re.compile(r"-\s+")

EXAM_COLOR_HEX = "#D32F2F"
EXAM_PREP_BUFFER_MINUTES = 15

# Strictly non-red colors so red (#D32F2F) remains unmistakably reserved for exams.
SUBJECT_COLOR_PALETTE: tuple[str, ...] = (
    "#3B82F6",  # Blue
    "#10B981",  # Emerald
    "#F59E0B",  # Amber
    "#8B5CF6",  # Violet
    "#06B6D4",  # Cyan
    "#6366F1",  # Indigo
    "#14B8A6",  # Teal
    "#84CC16",  # Lime
    "#0EA5E9",  # Sky
    "#22C55E",  # Green
    "#A855F7",  # Purple
    "#EAB308",  # Yellow/Gold
    "#1D4ED8",  # Royal Blue
    "#059669",  # Deep Emerald
    "#0891B2",  # Deep Cyan
    "#4F46E5",  # Deep Indigo
    "#65A30D",  # Deep Lime
    "#7C3AED",  # Deep Violet
    "#CA8A04",  # Deep Gold
    "#475569",  # Slate
)


@dataclass
class ParsedCourse:
    semester: str
    course_code: str
    subject_name: str
    credits: float
    group_section: str
    iso_weekday: int
    period_range: str
    start_time: str
    end_time: str
    room: str
    campus: str
    specific_weeks: list[int]
    instructor: str = ""
    instructor_email: str = ""


@dataclass
class ParsedExam:
    semester: str
    course_code: str
    subject_name: str
    group_section: str
    exact_date: str  # YYYY-MM-DD
    exam_type: str  # GK | CK
    campus: str
    room: str
    iso_weekday: int
    iso_week: int
    start_time: str  # HH:MM
    end_time: str  # HH:MM
    duration_minutes: int
    last_updated: str = ""
    instructor: str = ""
    credits: float = 0.0


def resolve_iso_year(semester: str, week: int) -> int:
    """Resolve the ISO week-year for a MyBK semester code and week number."""
    sem = semester.strip()
    if len(sem) < 5 or not sem[:4].isdigit():
        raise ValueError(f"Invalid semester code: {semester!r}")
    base_year = int(sem[:4])
    if sem.endswith("1"):
        return base_year + 1 if week < 20 else base_year
    if sem.endswith("2") or sem.endswith("3"):
        return base_year + 1
    return base_year


def iso_week_to_date(year: int, week: int, iso_weekday: int) -> datetime.date:
    """Convert ISO week-year, ISO week (1..53), and ISO weekday (1..7) to date."""
    return datetime.date.fromisocalendar(year, week, iso_weekday)


def parse_weekday_to_iso(value: str) -> int | None:
    """Convert MyBK Vietnamese weekday token ('2'..'8', 'CN', 'Chủ nhật') to ISO weekday 1..7."""
    token = (value or "").strip()
    if not token or token == "--":
        return None
    if token in {"2", "3", "4", "5", "6", "7"}:
        return int(token) - 1
    if token.casefold() in {"8", "cn", "chủ nhật"}:
        return 7
    return None


def _clean_cell_text(value: object, *, collapse_hyphen_breaks: bool = False) -> str:
    text = _WHITESPACE_RE.sub(" ", str(value) if value is not None else "").strip()
    if collapse_hyphen_breaks:
        text = _HYPHEN_BREAK_RE.sub("-", text)
    return text


def subject_color_hex(
    course_code: str,
    subject_name: str,
    assigned: dict[str, str],
) -> str:
    """Assign a deterministic palette color per unique subject across a schedule batch."""
    key = (course_code or subject_name).strip().upper()
    if key not in assigned:
        assigned[key] = SUBJECT_COLOR_PALETTE[len(assigned) % len(SUBJECT_COLOR_PALETTE)]
    return assigned[key]


def _is_blank_or_dash(value: object) -> bool:
    text = _clean_cell_text(value)
    return not text or text == "--"


def _parse_credits(value: object) -> float:
    text = _clean_cell_text(value)
    if not text or text == "--":
        return 0.0
    try:
        return float(text)
    except ValueError:
        return 0.0


def _parse_time_range(value: str) -> tuple[str, str] | None:
    normalized = _clean_cell_text(value)
    match = _TIME_RANGE_RE.match(normalized)
    if not match:
        return None
    sh, sm, eh, em = map(int, match.groups())
    if not (0 <= sh <= 23 and 0 <= sm <= 59 and 0 <= eh <= 23 and 0 <= em <= 59):
        return None
    return f"{sh:02d}:{sm:02d}", f"{eh:02d}:{em:02d}"


def parse_mybk_rows(rows: list[list]) -> list[ParsedCourse]:
    """Parse 12-column MyBK schedule rows into validated ParsedCourse objects."""
    courses: list[ParsedCourse] = []

    for row in rows:
        if not row or len(row) < 12:
            continue

        semester = str(row[0]).strip()
        if len(semester) < 5 or not semester[:4].isdigit():
            continue

        # Skip placeholder/unscheduled rows where Day, Period, or Time is '--' or blank
        if _is_blank_or_dash(row[6]) or _is_blank_or_dash(row[7]) or _is_blank_or_dash(row[8]):
            continue

        iso_weekday = parse_weekday_to_iso(str(row[6]))
        if iso_weekday is None:
            continue

        parsed_times = _parse_time_range(str(row[8]))
        if parsed_times is None:
            continue
        start_time, end_time = parsed_times

        raw_weeks = str(row[-1]).split("|")
        valid_weeks: list[int] = []
        seen_weeks: set[int] = set()
        for token in raw_weeks:
            cleaned = token.strip()
            if not cleaned.isdigit():
                continue
            week_num = int(cleaned)
            if not 1 <= week_num <= 53 or week_num in seen_weeks:
                continue
            try:
                iso_year = resolve_iso_year(semester, week_num)
                iso_week_to_date(iso_year, week_num, iso_weekday)
            except ValueError:
                continue
            seen_weeks.add(week_num)
            valid_weeks.append(week_num)

        if not valid_weeks:
            continue

        courses.append(
            ParsedCourse(
                semester=semester,
                course_code=_clean_cell_text(row[1]),
                subject_name=_clean_cell_text(row[2]),
                credits=_parse_credits(row[3]),
                group_section=_clean_cell_text(row[5]),
                iso_weekday=iso_weekday,
                period_range=_clean_cell_text(row[7]),
                start_time=start_time,
                end_time=end_time,
                room=_clean_cell_text(row[9], collapse_hyphen_breaks=True),
                campus=_clean_cell_text(row[10], collapse_hyphen_breaks=True),
                specific_weeks=valid_weeks,
                instructor="",
            )
        )

    return courses


def parse_exam_start_time(value: str) -> tuple[int, int] | None:
    """Parse MyBK exam start time (e.g. '09g00', '15g30', '09:00') into (hour, minute)."""
    normalized = _clean_cell_text(value)
    match = _EXAM_TIME_RE.match(normalized)
    if not match:
        return None
    hour, minute = int(match.group(1)), int(match.group(2))
    if not (0 <= hour <= 23 and 0 <= minute <= 59):
        return None
    return hour, minute


def _split_exam_subject(raw_subject: str) -> tuple[str, str]:
    cleaned = _clean_cell_text(raw_subject)
    if " - " in cleaned:
        code, name = cleaned.split(" - ", 1)
        return code.strip(), name.strip()
    return "", cleaned


def parse_mybk_exam_rows(rows: list[list]) -> list[ParsedExam]:
    """Parse 11-column MyBK exam rows (`lich-thi`) into validated ParsedExam objects."""
    exams: list[ParsedExam] = []

    for row in rows:
        if not row or len(row) < 10:
            continue

        semester = _clean_cell_text(row[0])
        if not semester or semester == "--" or not semester[:4].isdigit():
            continue

        date_str = _clean_cell_text(row[3])
        if not date_str or date_str == "--":
            continue
        try:
            exam_date = datetime.date.fromisoformat(date_str)
        except ValueError:
            continue

        start_hm = parse_exam_start_time(str(row[8]))
        if start_hm is None:
            continue
        start_hour, start_minute = start_hm

        duration_raw = _clean_cell_text(row[9])
        if not duration_raw.isdigit():
            continue
        duration_minutes = int(duration_raw)
        if duration_minutes <= 0:
            continue

        start_dt = datetime.datetime.combine(
            exam_date, datetime.time(start_hour, start_minute)
        )
        end_dt = start_dt + datetime.timedelta(
            minutes=duration_minutes + EXAM_PREP_BUFFER_MINUTES
        )
        if end_dt.date() > exam_date:
            end_dt = datetime.datetime.combine(exam_date, datetime.time(23, 59))

        course_code, subject_name = _split_exam_subject(str(row[1]))
        if not subject_name:
            continue

        exam_type = _clean_cell_text(row[4]).upper()
        iso_cal = exam_date.isocalendar()
        last_updated = _clean_cell_text(row[10]) if len(row) > 10 else ""

        exams.append(
            ParsedExam(
                semester=semester,
                course_code=course_code,
                subject_name=subject_name,
                group_section=_clean_cell_text(row[2]),
                exact_date=exam_date.isoformat(),
                exam_type=exam_type,
                campus=_clean_cell_text(row[5], collapse_hyphen_breaks=True),
                room=_clean_cell_text(row[6], collapse_hyphen_breaks=True),
                iso_weekday=exam_date.isoweekday(),
                iso_week=iso_cal.week,
                start_time=f"{start_hour:02d}:{start_minute:02d}",
                end_time=f"{end_dt.hour:02d}:{end_dt.minute:02d}",
                duration_minutes=duration_minutes,
                last_updated=last_updated,
                instructor="",
            )
        )

    return exams


def _extract_valid_weeks(semester: str, iso_weekday: int, raw_weeks_text: str) -> list[int]:
    valid_weeks: list[int] = []
    seen_weeks: set[int] = set()
    for token in raw_weeks_text.split("|"):
        cleaned = token.strip()
        if not cleaned.isdigit():
            continue
        week_num = int(cleaned)
        if not 1 <= week_num <= 53 or week_num in seen_weeks:
            continue
        try:
            iso_year = resolve_iso_year(semester, week_num)
            iso_week_to_date(iso_year, week_num, iso_weekday)
        except ValueError:
            continue
        seen_weeks.add(week_num)
        valid_weeks.append(week_num)
    return valid_weeks


def format_instructor_name(last_name: object, first_name: object) -> str:
    """Join MyBK employee last/first name and normalize ALL-CAPS to clean Title Case."""
    parts = [p for p in (_clean_cell_text(last_name), _clean_cell_text(first_name)) if p]
    if not parts:
        return ""
    joined = " ".join(parts)
    if joined == joined.upper() and joined != joined.lower():
        return " ".join(word[0].upper() + word[1:].lower() for word in joined.split())
    return joined


def unwrap_mybk_json_data(payload: object) -> object:
    """Unwrap MyBK `{code, msg, data}` responses when wrapped, or return payload as-is."""
    if isinstance(payload, dict) and "data" in payload:
        return payload["data"]
    return payload


def resolve_semester_from_short_list(
    payload: object, requested: str | None = None
) -> str | None:
    """Select semester code from `/api/v1/semester-year/short` using `isCurrent`."""
    unwrapped = unwrap_mybk_json_data(payload)
    items = unwrapped if isinstance(unwrapped, list) else []

    req = (requested or "").strip()
    if req:
        for item in items:
            if not isinstance(item, dict):
                continue
            code = _clean_cell_text(item.get("code"))
            name_vi = _clean_cell_text(item.get("nameVi"))
            name_en = _clean_cell_text(item.get("nameEn"))
            if code == req or req in name_vi or req in name_en:
                return code or req
        if len(req) >= 5 and req[:4].isdigit():
            return req
        return None

    for item in items:
        if not isinstance(item, dict):
            continue
        if bool(item.get("isCurrent")):
            code = _clean_cell_text(item.get("code"))
            if len(code) >= 5 and code[:4].isdigit():
                return code

    valid_codes: list[str] = []
    for item in items:
        if not isinstance(item, dict):
            continue
        code = _clean_cell_text(item.get("code"))
        if len(code) >= 5 and code[:4].isdigit() and code.isdigit():
            valid_codes.append(code)
    if valid_codes:
        return max(valid_codes, key=lambda c: int(c))
    return None


def _parse_single_time(value: object) -> str | None:
    hm = parse_exam_start_time(str(value or ""))
    if hm is None:
        return None
    return f"{hm[0]:02d}:{hm[1]:02d}"


def _is_truthy_flag(value: object) -> bool:
    if isinstance(value, bool):
        return value
    if isinstance(value, (int, float)):
        return value != 0
    if isinstance(value, str):
        return value.strip().lower() in {"1", "true", "yes", "y"}
    return False


def parse_mybk_class_json(
    payload: object, fallback_semester: str = ""
) -> list[ParsedCourse]:
    """Parse JSON objects from `/api/v1/student/schedule` into ParsedCourse objects."""
    unwrapped = unwrap_mybk_json_data(payload)
    if not isinstance(unwrapped, list):
        return []

    courses: list[ParsedCourse] = []
    for item in unwrapped:
        if not isinstance(item, dict):
            continue

        semester = _clean_cell_text(item.get("semesterYearCode") or fallback_semester)
        if not semester:
            ac_year = _clean_cell_text(item.get("academicYear") or item.get("calendarYear"))
            sem_num = _clean_cell_text(item.get("semester"))
            if ac_year.isdigit() and sem_num.isdigit():
                semester = f"{ac_year}{sem_num}"
        if len(semester) < 5 or not semester[:4].isdigit():
            continue

        day_raw = item.get("dayOfWeek")
        if day_raw is None or _is_blank_or_dash(day_raw):
            continue
        iso_weekday = parse_weekday_to_iso(str(day_raw))
        if iso_weekday is None:
            continue

        start_time = _parse_single_time(item.get("startTime"))
        end_time = _parse_single_time(item.get("endTime"))
        if start_time is None or end_time is None:
            continue

        weeks_raw = _clean_cell_text(item.get("weekSeriesDisplay"))
        valid_weeks = _extract_valid_weeks(semester, iso_weekday, weeks_raw)
        if not valid_weeks:
            continue

        subject = item.get("subject") if isinstance(item.get("subject"), dict) else {}
        course_code = _clean_cell_text(subject.get("code"))
        subject_name = _clean_cell_text(subject.get("nameVi") or subject.get("nameEn"))
        if not subject_name:
            continue

        credits_raw = subject.get("numOfCredits")
        if credits_raw is None:
            credits_raw = subject.get("numOfCourseCredits")
        credits = _parse_credits(credits_raw)

        group_obj = (
            item.get("subjectClassGroup")
            if isinstance(item.get("subjectClassGroup"), dict)
            else {}
        )
        group_section = _clean_cell_text(group_obj.get("classGroup"))

        period_range = ""
        start_lesson = item.get("startLesson")
        num_lesson = item.get("numOfLesson")
        if start_lesson is not None and num_lesson is not None:
            try:
                sl = int(start_lesson)
                nl = int(num_lesson)
                if sl > 0 and nl > 0:
                    period_range = f"{sl} - {sl + nl - 1}"
            except (TypeError, ValueError):
                period_range = ""

        room_obj = item.get("room") if isinstance(item.get("room"), dict) else {}
        room = _clean_cell_text(room_obj.get("code"), collapse_hyphen_breaks=True)
        building_obj = (
            room_obj.get("building") if isinstance(room_obj.get("building"), dict) else {}
        )
        campus_obj = (
            building_obj.get("campus")
            if isinstance(building_obj.get("campus"), dict)
            else {}
        )
        campus = _clean_cell_text(campus_obj.get("code"), collapse_hyphen_breaks=True)

        emp_obj = item.get("employee") if isinstance(item.get("employee"), dict) else {}
        instructor = format_instructor_name(
            emp_obj.get("lastName"), emp_obj.get("firstName")
        )
        instructor_email = _clean_cell_text(emp_obj.get("email"))

        courses.append(
            ParsedCourse(
                semester=semester,
                course_code=course_code,
                subject_name=subject_name,
                credits=credits,
                group_section=group_section,
                iso_weekday=iso_weekday,
                period_range=period_range,
                start_time=start_time,
                end_time=end_time,
                room=room,
                campus=campus,
                specific_weeks=valid_weeks,
                instructor=instructor,
                instructor_email=instructor_email,
            )
        )

    return courses


def parse_mybk_exam_json(
    payload: object, fallback_semester: str = ""
) -> list[ParsedExam]:
    """Parse JSON objects from `/api/thoi-khoa-bieu/lich-thi-sinh-vien/v1` with +15m buffer."""
    unwrapped = unwrap_mybk_json_data(payload)
    if not isinstance(unwrapped, list):
        return []

    exams: list[ParsedExam] = []
    for item in unwrapped:
        if not isinstance(item, dict):
            continue
        if _is_truthy_flag(item.get("HIDDEN_FLAG")):
            continue

        semester = _clean_cell_text(item.get("MANAMHOCHOCKY") or fallback_semester)
        if not semester:
            namhoc = _clean_cell_text(item.get("NAMHOC"))
            hocky = _clean_cell_text(item.get("HOCKY"))
            if namhoc.isdigit() and hocky.isdigit():
                semester = f"{namhoc}{hocky}"
        if not semester or semester == "--" or not semester[:4].isdigit():
            continue

        date_str = _clean_cell_text(item.get("NGAYTHI"))
        if len(date_str) >= 10 and "T" in date_str:
            date_str = date_str[:10]
        if not date_str or date_str == "--":
            continue
        try:
            exam_date = datetime.date.fromisoformat(date_str)
        except ValueError:
            continue

        start_hm = parse_exam_start_time(str(item.get("GIOBD") or ""))
        if start_hm is None:
            continue
        start_hour, start_minute = start_hm

        duration_raw = _clean_cell_text(item.get("GIO_SOPHUT"))
        if not duration_raw.isdigit():
            continue
        duration_minutes = int(duration_raw)
        if duration_minutes <= 0:
            continue

        start_dt = datetime.datetime.combine(
            exam_date, datetime.time(start_hour, start_minute)
        )
        end_dt = start_dt + datetime.timedelta(
            minutes=duration_minutes + EXAM_PREP_BUFFER_MINUTES
        )
        if end_dt.date() > exam_date:
            end_dt = datetime.datetime.combine(exam_date, datetime.time(23, 59))

        course_code = _clean_cell_text(item.get("MAMONHOC"))
        subject_name = _clean_cell_text(item.get("TENMONHOC"))
        if not subject_name:
            continue

        exam_type = _clean_cell_text(item.get("LOAITHI")).upper()
        iso_cal = exam_date.isocalendar()

        exams.append(
            ParsedExam(
                semester=semester,
                course_code=course_code,
                subject_name=subject_name,
                group_section=_clean_cell_text(item.get("NHOMLOP")),
                exact_date=exam_date.isoformat(),
                exam_type=exam_type,
                campus=_clean_cell_text(item.get("MACOSO"), collapse_hyphen_breaks=True),
                room=_clean_cell_text(item.get("MAPHONG"), collapse_hyphen_breaks=True),
                iso_weekday=exam_date.isoweekday(),
                iso_week=iso_cal.week,
                start_time=f"{start_hour:02d}:{start_minute:02d}",
                end_time=f"{end_dt.hour:02d}:{end_dt.minute:02d}",
                duration_minutes=duration_minutes,
                last_updated=_clean_cell_text(item.get("LASTUPDATED_TIME")),
                instructor="",
                credits=_parse_credits(item.get("SOTC")),
            )
        )

    return exams
