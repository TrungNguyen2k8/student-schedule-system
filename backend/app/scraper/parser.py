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
