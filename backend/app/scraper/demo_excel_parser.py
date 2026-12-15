"""Flexible parser and template generator for unofficial Excel demo timetables."""

from __future__ import annotations

import datetime
import io
import math
import re
import unicodedata
from typing import Any

from openpyxl import Workbook, load_workbook
from openpyxl.styles import Alignment, Font, PatternFill
from openpyxl.utils import get_column_letter

from app.scraper.parser import subject_color_hex

_WHITESPACE_RE = re.compile(r"\s+")
_TIME_RANGE_RE = re.compile(
    r"^\s*(\d{1,2}):(\d{2})\s*[-–—~]\s*(\d{1,2}):(\d{2})\s*$"
)
_WEEKDAY_TOKEN_RE = re.compile(r"^(?:thu\s*|t)?([2-8])$")
_WEEK_RANGE_RE = re.compile(r"^(\d+)\s*[-–—~]\s*(\d+)$")
_SUBJECT_SPLIT_RE = re.compile(r"\s+[-–—]\s+")
_COURSE_PREFIX_RE = re.compile(r"^([A-Za-z]{2,6}\d{3,5})\s*[-–—]\s+(.+)$")

DEMO_TEMPLATE_HEADERS = [
    "Thứ",
    "Tiết",
    "Mã môn",
    "Môn học",
    "Số tín chỉ",
    "Nhóm",
    "Phòng",
    "Tuần học",
]

DEMO_TEMPLATE_EXAMPLE_ROWS = [
    [2, "2 - 3", "MT1003", "Giải tích 1", 4, "L01", "H6-301", "1, 2, 3, 5, 6, 7, 8"],
    ["", "1 - 13", "MI1003", "Tự học / Sinh hoạt", 0, "TN01", "Thư viện", "11, 12, 13, 14"],
    [3, "7 - 9", "PH1013", "Vật lý - nhiệt, lượng tử", 3, "L02", "B4-201", "1, 2, 3, 5, 6, 7, 9"],
    ["", "1 - 13", "MI1003", "Tự học / Sinh hoạt", 0, "TN01", "Thư viện", "11, 12, 13, 15"],
    [4, "13 - 14", "MI1003", "Tự học / Sinh hoạt", 0, "TN01", "Thư viện", "1, 2, 3, 5, 6, 7, 10"],
    ["", "1 - 13", "MI1003", "Tự học / Sinh hoạt", 0, "TN01", "Thư viện", "11, 12, 13, 16"],
    [5, "2 - 3", "MT1003", "Giải tích 1", 4, "L01", "H6-301", "1, 2, 3, 5, 6, 7, 11"],
    ["", "1 - 13", "MI1003", "Tự học / Sinh hoạt", 0, "TN01", "Thư viện", "11, 12, 13, 17"],
    [6, "7 - 9", "PH1013", "Vật lý - nhiệt, lượng tử", 3, "L02", "B4-201", "1, 2, 3, 5, 6, 7, 12"],
    ["", "1 - 13", "MI1003", "Tự học / Sinh hoạt", 0, "TN01", "Thư viện", "11, 12, 13, 17"],
    [7, "1 - 13", "MI1003", "Tự học / Sinh hoạt", 0, "TN01", "Thư viện", "11, 12, 13, 17"],
]


def _cell_to_str(value: object) -> str:
    if value is None:
        return ""
    if isinstance(value, datetime.datetime):
        return f"{value.hour:02d}:{value.minute:02d}"
    if isinstance(value, datetime.time):
        return f"{value.hour:02d}:{value.minute:02d}"
    if isinstance(value, float) and value.is_integer():
        return str(int(value))
    return _WHITESPACE_RE.sub(" ", str(value)).strip()


def _strip_accents_lower(text: str) -> str:
    replaced = text.replace("đ", "d").replace("Đ", "D")
    normalized = unicodedata.normalize("NFD", replaced)
    stripped = "".join(ch for ch in normalized if unicodedata.category(ch) != "Mn")
    return _WHITESPACE_RE.sub(" ", stripped).strip().casefold()


def _match_header_key(raw_cell: object) -> str | None:
    h = _strip_accents_lower(_cell_to_str(raw_cell))
    if not h:
        return None
    if h in {"thu", "day", "day of week", "weekday"} or h.startswith(("thu ", "thu/")):
        return "weekday"
    if h in {"buoi", "session"} or h.startswith("buoi "):
        return "session"
    if h in {"tiet", "tiet hoc", "period", "periods"} or h.startswith("tiet "):
        return "period"
    if (
        h in {"khung gio", "gio hoc", "gio", "time", "time range"}
        or "khung gio" in h
        or "gio hoc" in h
    ):
        return "time"
    if (
        h in {"ma mon", "ma mh", "ma mon hoc", "course code", "code"}
        or h.startswith(("ma mon", "ma mh"))
    ):
        return "course_code"
    if (
        h in {"mon hoc", "mon", "ten mon", "ten mon hoc", "subject", "subject name"}
        or "mon hoc" in h
    ):
        return "subject"
    if h in {"so tin chi", "tin chi", "tc", "credits", "credit"} or "tin chi" in h:
        return "credits"
    if h in {"nhom", "nhom lop", "group", "group section"} or h.startswith("nhom "):
        return "group"
    if h in {"phong", "phong hoc", "room"} or h.startswith("phong "):
        return "room"
    if (
        h in {"tuan hoc", "tuan", "weeks", "week", "specific weeks"}
        or "tuan hoc" in h
    ):
        return "weeks"
    return None


def _detect_header_row(rows: list[tuple[Any, ...]]) -> tuple[int, dict[str, int]]:
    for idx, row in enumerate(rows[:10]):
        col_map: dict[str, int] = {}
        for col_idx, cell in enumerate(row):
            key = _match_header_key(cell)
            if key and key not in col_map:
                col_map[key] = col_idx
        if "subject" in col_map and len(col_map) >= 3:
            return idx, col_map
    raise ValueError(
        "Could not detect schedule header row in the first 10 rows. "
        "Expected Vietnamese or English columns such as Thứ, Tiết/Khung giờ, Môn học, Phòng, Tuần học."
    )


def _parse_single_weekday_token(token: str) -> int | None:
    norm = _strip_accents_lower(token)
    if not norm or norm == "--":
        return None
    if norm in {"cn", "chu nhat", "sun", "sunday"}:
        return 7
    match = _WEEKDAY_TOKEN_RE.match(norm)
    if match:
        day_num = int(match.group(1))
        return 7 if day_num == 8 else day_num - 1
    english_map = {
        "mon": 1,
        "monday": 1,
        "tue": 2,
        "tuesday": 2,
        "wed": 3,
        "wednesday": 3,
        "thu": 4,
        "thursday": 4,
        "fri": 5,
        "friday": 5,
        "sat": 6,
        "saturday": 6,
    }
    return english_map.get(norm)


def _parse_weekday_cell(raw_text: str) -> list[int]:
    cleaned = raw_text.strip()
    if not cleaned or cleaned == "--":
        return []

    if re.search(r"[-–—~]", cleaned):
        parts = [p.strip() for p in re.split(r"[-–—~]", cleaned, maxsplit=1)]
        if len(parts) == 2:
            start = _parse_single_weekday_token(parts[0])
            end = _parse_single_weekday_token(parts[1])
            if start is not None and end is not None and 1 <= start <= end <= 7:
                return list(range(start, end + 1))
        return []

    if re.search(r"[,;|]", cleaned):
        days: list[int] = []
        for tok in re.split(r"[,;|]", cleaned):
            day = _parse_single_weekday_token(tok)
            if day is None:
                return []
            if day not in days:
                days.append(day)
        return days

    single = _parse_single_weekday_token(cleaned)
    return [single] if single is not None else []


def _parse_time_range(raw_text: str) -> tuple[str, str] | None:
    match = _TIME_RANGE_RE.match(raw_text.strip())
    if not match:
        return None
    sh, sm, eh, em = map(int, match.groups())
    if not (0 <= sh <= 23 and 0 <= sm <= 59 and 0 <= eh <= 23 and 0 <= em <= 59):
        return None
    if (sh, sm) > (eh, em):
        return None
    return f"{sh:02d}:{sm:02d}", f"{eh:02d}:{em:02d}"


def _parse_period_fallback(period_text: str) -> tuple[str, str] | None:
    nums = [int(n) for n in re.findall(r"\d+", period_text)]
    if not nums:
        return None
    start_p = max(1, min(16, nums[0]))
    end_p = max(1, min(16, nums[-1]))
    if start_p > end_p:
        start_p, end_p = end_p, start_p
    return f"{5 + start_p:02d}:00", f"{5 + end_p:02d}:50"


def _parse_period_cell_raw(
    raw_cell: object,
) -> tuple[tuple[str, str] | None, str, str | None]:
    """Parse raw Excel period cell, recovering ranges coerced into dates."""
    if isinstance(raw_cell, (datetime.datetime, datetime.date)):
        start_p = max(1, min(16, raw_cell.month))
        end_p = max(1, min(16, raw_cell.day))
        if start_p > end_p:
            start_p, end_p = end_p, start_p
        normalized = f"{start_p} - {end_p}"
        times = (f"{5 + start_p:02d}:00", f"{5 + end_p:02d}:50")
        note = (
            f"auto-converted Excel date cell ({raw_cell.strftime('%Y-%m-%d')}) "
            f"to periods '{normalized}'"
        )
        return times, normalized, note
    period_text = _cell_to_str(raw_cell)
    times = _parse_period_fallback(period_text) if period_text else None
    return times, period_text, None


def _parse_credits_cell(raw_credits: str) -> tuple[float, str | None]:
    """Parse optional credits string into a float in [0, 30], returning a warning on error."""
    cleaned = raw_credits.strip()
    if not cleaned:
        return 0.0, None
    normalized = cleaned.replace(",", ".")
    try:
        val = float(normalized)
    except ValueError:
        return 0.0, f"invalid credits '{raw_credits}', defaulting to 0.0"
    if not math.isfinite(val) or not (0.0 <= val <= 30.0):
        return 0.0, f"out-of-range credits '{raw_credits}', defaulting to 0.0"
    return val, None


def _parse_subject_cell(raw_subject: str) -> tuple[str, str]:
    parts = _SUBJECT_SPLIT_RE.split(raw_subject.strip(), maxsplit=1)
    if len(parts) == 2:
        return parts[0].strip(), parts[1].strip()
    return "", raw_subject.strip()


def _parse_weeks_cell(raw_weeks: str) -> tuple[list[int], list[str]]:
    text = raw_weeks.strip()
    if not text:
        return [], []
    weeks: set[int] = set()
    invalid_tokens: list[str] = []
    for raw_tok in re.split(r"[,;|]", text):
        tok = raw_tok.strip()
        if not tok:
            continue
        range_match = _WEEK_RANGE_RE.match(tok)
        if range_match:
            start_w, end_w = int(range_match.group(1)), int(range_match.group(2))
            if start_w > end_w:
                start_w, end_w = end_w, start_w
            added = False
            for w in range(start_w, end_w + 1):
                if 1 <= w <= 53:
                    weeks.add(w)
                    added = True
            if not added:
                invalid_tokens.append(tok)
        elif tok.isdigit():
            w = int(tok)
            if 1 <= w <= 53:
                weeks.add(w)
            else:
                invalid_tokens.append(tok)
        else:
            invalid_tokens.append(tok)
    return sorted(weeks), invalid_tokens


def _parse_weeks_cell_raw(
    raw_cell: object,
) -> tuple[list[int], list[str], str | None]:
    """Parse raw Excel weeks cell, recovering week numbers coerced into dates."""
    if isinstance(raw_cell, (datetime.datetime, datetime.date)):
        candidates = [raw_cell.month, raw_cell.day]
        year_suffix = raw_cell.year % 100
        if 1 <= year_suffix <= 53:
            candidates.append(year_suffix)
        weeks = sorted({w for w in candidates if 1 <= w <= 53})
        note = (
            f"auto-converted Excel date cell ({raw_cell.strftime('%Y-%m-%d')}) "
            f"to weeks {weeks}"
        )
        return weeks, [], note
    if (
        isinstance(raw_cell, (int, float))
        and not isinstance(raw_cell, bool)
        and float(raw_cell).is_integer()
        and 1 <= int(raw_cell) <= 53
    ):
        return [int(raw_cell)], [], None
    weeks, invalid_tokens = _parse_weeks_cell(_cell_to_str(raw_cell))
    return weeks, invalid_tokens, None


def parse_demo_excel(raw_bytes: bytes, semester: str) -> dict[str, Any]:
    """Parse an unofficial Excel demo timetable (.xlsx) into normalized entries."""
    if not raw_bytes:
        raise ValueError("Uploaded file is empty.")

    try:
        wb = load_workbook(io.BytesIO(raw_bytes), read_only=True, data_only=True)
    except Exception as exc:
        raise ValueError(f"Invalid .xlsx workbook: {exc}") from exc

    try:
        ws = wb.active
        all_rows = list(ws.iter_rows(values_only=True))
    finally:
        wb.close()

    if not all_rows:
        raise ValueError("Workbook has no rows.")

    header_idx, col_map = _detect_header_row(all_rows)
    clean_semester = (semester or "").strip()

    def _get(row: tuple[Any, ...], key: str) -> str:
        idx = col_map.get(key)
        if idx is None or idx >= len(row):
            return ""
        return _cell_to_str(row[idx])

    entries: list[dict[str, Any]] = []
    warnings: list[str] = []
    assigned_colors: dict[str, str] = {}
    last_weekdays: list[int] | None = None
    raw_row_count = 0

    for offset, row in enumerate(all_rows[header_idx + 1 :], start=header_idx + 2):
        weekday_raw = _get(row, "weekday")
        period_idx = col_map.get("period")
        raw_period_cell = (
            row[period_idx] if period_idx is not None and period_idx < len(row) else None
        )
        period_times, period_raw, period_note = _parse_period_cell_raw(raw_period_cell)
        time_raw = _get(row, "time")
        course_code_raw = _get(row, "course_code")
        subject_raw = _get(row, "subject")
        credits_raw = _get(row, "credits")
        group_raw = _get(row, "group")
        room_raw = _get(row, "room")
        weeks_idx = col_map.get("weeks")
        raw_weeks_cell = (
            row[weeks_idx] if weeks_idx is not None and weeks_idx < len(row) else None
        )
        weeks_raw = _cell_to_str(raw_weeks_cell)

        if not any(
            [
                weekday_raw,
                period_raw,
                time_raw,
                course_code_raw,
                subject_raw,
                credits_raw,
                group_raw,
                room_raw,
                weeks_raw,
            ]
        ):
            continue

        raw_row_count += 1

        if not subject_raw:
            warnings.append(f"Row {offset}: missing subject name; skipped.")
            continue

        if weekday_raw:
            weekdays = _parse_weekday_cell(weekday_raw)
            if not weekdays:
                warnings.append(
                    f"Row {offset}: unrecognized weekday '{weekday_raw}'; skipped."
                )
                continue
            last_weekdays = weekdays
        else:
            if not last_weekdays:
                warnings.append(
                    f"Row {offset}: blank weekday with no preceding row to carry forward; skipped."
                )
                continue
            weekdays = list(last_weekdays)

        times = _parse_time_range(time_raw) if time_raw else None
        if times is None:
            if time_raw:
                warnings.append(
                    f"Row {offset}: invalid time range '{time_raw}', falling back to period '{period_raw}'."
                )
            times = period_times

        if period_note:
            warnings.append(f"Row {offset}: {period_note}.")

        if times is None:
            warnings.append(
                f"Row {offset}: missing valid Khung giờ or Tiết for '{subject_raw}'; skipped."
            )
            continue

        start_time, end_time = times
        if "course_code" in col_map:
            if course_code_raw:
                course_code = course_code_raw.strip()
                subject_name = subject_raw.strip()
            else:
                prefix_match = _COURSE_PREFIX_RE.match(subject_raw.strip())
                if prefix_match:
                    course_code = prefix_match.group(1).strip()
                    subject_name = prefix_match.group(2).strip()
                else:
                    course_code = ""
                    subject_name = subject_raw.strip()
        else:
            course_code, subject_name = _parse_subject_cell(subject_raw)

        if not subject_name:
            warnings.append(f"Row {offset}: empty subject name after parsing; skipped.")
            continue

        credits, credits_note = _parse_credits_cell(credits_raw)
        if credits_note:
            warnings.append(f"Row {offset}: {credits_note}.")

        specific_weeks, invalid_week_tokens, weeks_note = _parse_weeks_cell_raw(
            raw_weeks_cell
        )
        if weeks_note:
            warnings.append(f"Row {offset}: {weeks_note}.")
        if invalid_week_tokens:
            warnings.append(
                f"Row {offset}: ignored invalid week token(s) {', '.join(invalid_week_tokens)}."
            )
        elif not specific_weeks:
            warnings.append(f"Row {offset}: no weeks specified for '{subject_name}'.")

        color_hex = subject_color_hex(course_code, subject_name, assigned_colors)

        for iso_weekday in weekdays:
            entries.append(
                {
                    "semester": clean_semester,
                    "course_code": course_code,
                    "subject_name": subject_name,
                    "room": room_raw,
                    "campus": "",
                    "group_section": group_raw,
                    "instructor": "",
                    "credits": credits,
                    "iso_weekday": iso_weekday,
                    "period_range": period_raw,
                    "start_time": start_time,
                    "end_time": end_time,
                    "specific_weeks": specific_weeks,
                    "color_hex": color_hex,
                    "source": "demo",
                    "event_type": "class",
                }
            )

    all_weeks = sorted({w for entry in entries for w in entry["specific_weeks"]})

    return {
        "entries": entries,
        "warnings": warnings,
        "weeks": all_weeks,
        "semester": clean_semester,
        "raw_row_count": raw_row_count,
    }


def build_demo_template_xlsx() -> bytes:
    """Build a downloadable .xlsx demo timetable template with Vietnamese headers."""
    wb = Workbook()
    ws = wb.active
    ws.title = "Class_Schedule"
    ws.append(DEMO_TEMPLATE_HEADERS)

    header_font = Font(bold=True, color="FFFFFF")
    header_fill = PatternFill(fill_type="solid", fgColor="1E3A8A")
    header_align = Alignment(horizontal="center", vertical="center")
    for col_idx in range(1, len(DEMO_TEMPLATE_HEADERS) + 1):
        cell = ws.cell(row=1, column=col_idx)
        cell.font = header_font
        cell.fill = header_fill
        cell.alignment = header_align

    for row in DEMO_TEMPLATE_EXAMPLE_ROWS:
        ws.append(row)

    column_widths = [8, 12, 12, 28, 12, 10, 14, 26]
    for col_idx, width in enumerate(column_widths, start=1):
        ws.column_dimensions[get_column_letter(col_idx)].width = width

    # Pre-format columns B (Tiết) and H (Tuần học) as Text so Excel never
    # coerces strings like "2 - 3" or "9, 10, 11" into date values.
    for row_idx in range(2, 101):
        ws.cell(row=row_idx, column=2).number_format = "@"
        ws.cell(row=row_idx, column=8).number_format = "@"

    output = io.BytesIO()
    wb.save(output)
    wb.close()
    return output.getvalue()
