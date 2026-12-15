import csv
import datetime
import io
from pathlib import Path

import pytest

from app.scraper.parser import (
    EXAM_COLOR_HEX,
    SUBJECT_COLOR_PALETTE,
    ParsedCourse,
    ParsedExam,
    iso_week_to_date,
    parse_exam_start_time,
    parse_mybk_exam_rows,
    parse_mybk_rows,
    parse_weekday_to_iso,
    resolve_iso_year,
)

TABLES_CSV = Path(r"D:\python_project\bklendar\tables_cleaned.csv")

BKLENDAR_SAMPLE_CSV = """20261,SA0001,Sinh hoạt Sinh viên,0,0,TT03,--,--,--,CS-LTK,BK-CS1,35|36|37|38|39|40|41|--|43|44|45|46|47|48|49|50|
20261,PE1009,Bóng đá (Học phần 1),0,0,CC02,2,4 - 6,9:00 - 11:50,B12-SAN1,BK-CS1,35|--|37|38|39|40|41|--|43|44|45|46|47|48|49|50|
20261,MT1019,Giải tích 1 (CT Tiên tiến),4,4,CC02,2,10 - 12,15:00 - 17:50,B4-305,BK-CS1,35|--|37|38|39|40|41|--|43|44|45|46|47|48|49|50|
20261,PH1011,Vật lý - Cơ Học,4,4,CC03,3,10 - 12,15:00 - 17:50,B8-304,BK-CS1,35|--|37|38|39|40|41|--|43|44|45|46|47|48|49|50|
20261,EE1026,Nhập môn Về kỹ Thuật (Thí nghiệm),0,0,CC06,4,8 - 12,13:00 - 17:50,C2-PTTDT2,BK-CS1,--|--|--|--|--|--|--|--|43|44|45|46|47|48|
20261,MT1007,Đại số Tuyến tính,3,3,CC09,5,4 - 5,9:00 - 10:50,B6-GDB6,BK-CS1,35|36|37|38|39|40|41|--|43|44|45|46|47|48|49|50|
20261,EE2407,Nguyên lý Tự luận,3,3,CC01,5,8 - 9,13:00 - 14:50,B4-406,BK-CS1,35|36|37|38|39|40|41|--|43|44|45|46|47|48|49|50|
20261,EE2408,Nguyên lý Tự luận (Bài tập),0,0,CC01,5,10 - 11,15:00 - 16:50,B4-406,BK-CS1,--|--|37|--|39|--|41|--|43|--|45|--|47|
20261,SK1001,Kỹ năng Giao tiếp hiệu quả,0,0,CC33,6,7 - 9,12:00 - 14:50,C5-302,BK-CS1,--|--|--|--|--|40|41|--|43|44|45|
20261,EE1025,Nhập môn Về kỹ Thuật,3,3,CC03,6,11 - 12,16:00 - 17:50,B4-303,BK-CS1,35|36|37|38|39|40|41|--|43|44|45|46|47|48|49|50|
20261,MT1019,Giải tích 1 (CT Tiên tiến),4,4,CC02,7,10 - 12,15:00 - 17:50,B4-305,BK-CS1,--|--|37|"""


def _assert_bklendar_dataset_valid(rows: list[list[str]]) -> None:
    assert len(rows) == 11
    courses = parse_mybk_rows(rows)

    # SA0001 has '--' for day/period/time and must be skipped, leaving 10 valid rows
    assert len(courses) == 10
    assert all(isinstance(c, ParsedCourse) for c in courses)
    assert all(c.course_code != "SA0001" for c in courses)
    assert all(c.instructor == "" for c in courses)

    for course in courses:
        assert isinstance(course.specific_weeks, list)
        assert all(isinstance(w, int) for w in course.specific_weeks)
        assert len(course.specific_weeks) > 0
        # Zero-padded HH:MM
        assert len(course.start_time) == 5 and ":" in course.start_time
        assert len(course.end_time) == 5 and ":" in course.end_time

    # PE1009 starts at 9:00 -> normalized to 09:00 and specific_weeks starts with [35, 37, 38, ...]
    pe = next(c for c in courses if c.course_code == "PE1009")
    assert pe.start_time == "09:00"
    assert pe.end_time == "11:50"
    assert pe.iso_weekday == 1
    assert pe.specific_weeks[:3] == [35, 37, 38]

    # MT1019 has two rows: day '2' (iso 1) and day '7' (iso 6)
    mt_rows = [c for c in courses if c.course_code == "MT1019"]
    assert len(mt_rows) == 2
    sat_mt = next(c for c in mt_rows if c.iso_weekday == 6)
    assert sat_mt.specific_weeks == [37]


def test_iso_week_to_date():
    assert iso_week_to_date(2027, 1, 1) == datetime.date(2027, 1, 4)
    # 2026-W50 Monday is 2026-12-07; Sunday (7) is 2026-12-13
    assert iso_week_to_date(2026, 50, 1) == datetime.date(2026, 12, 7)
    assert iso_week_to_date(2026, 50, 7) == datetime.date(2026, 12, 13)


def test_resolve_iso_year_cross_year_semester():
    assert resolve_iso_year("20261", 50) == 2026
    assert resolve_iso_year("20261", 1) == 2027
    assert resolve_iso_year("20261", 19) == 2027
    assert resolve_iso_year("20262", 5) == 2027
    assert resolve_iso_year("20263", 25) == 2027


def test_parse_weekday_to_iso():
    assert parse_weekday_to_iso("8") == 7
    assert parse_weekday_to_iso("CN") == 7
    assert parse_weekday_to_iso("cn") == 7
    assert parse_weekday_to_iso("Chủ nhật") == 7
    assert parse_weekday_to_iso("2") == 1
    assert parse_weekday_to_iso("7") == 6
    assert parse_weekday_to_iso("--") is None
    assert parse_weekday_to_iso("") is None


def test_parse_bklendar_dataset_portable():
    rows = list(csv.reader(io.StringIO(BKLENDAR_SAMPLE_CSV)))
    _assert_bklendar_dataset_valid(rows)


@pytest.mark.skipif(not TABLES_CSV.exists(), reason="Local bklendar CSV not present in CI")
def test_parse_real_bklendar_csv_on_disk():
    with TABLES_CSV.open("r", encoding="utf-8") as f:
        rows = list(csv.reader(f))
    _assert_bklendar_dataset_valid(rows)


def test_parse_synthetic_sunday_rows():
    synthetic_rows = [
        [
            "20261",
            "CS9001",
            "Sunday Lab 8",
            "2",
            "2",
            "CC01",
            "8",
            "2 - 3",
            "7:00 - 8:50",
            "H1-101",
            "BK-CS2",
            "35|36|1|",
        ],
        [
            "20261",
            "CS9002",
            "Sunday Lab CN",
            "1",
            "1",
            "CC02",
            "CN",
            "4 - 5",
            "9:00 - 10:50",
            "H6-202",
            "BK-CS2",
            "37|--|2|",
        ],
    ]
    courses = parse_mybk_rows(synthetic_rows)
    assert len(courses) == 2
    assert courses[0].iso_weekday == 7
    assert courses[0].start_time == "07:00"
    assert courses[0].specific_weeks == [35, 36, 1]
    assert courses[0].instructor == ""

    assert courses[1].iso_weekday == 7
    assert courses[1].start_time == "09:00"
    assert courses[1].specific_weeks == [37, 2]
    assert courses[1].instructor == ""


def test_parse_multiline_mybk_table_cells():
    multiline_rows = [
        [
            "20261",
            "MT1019",
            "Giải tích 1\n(CT Tiên tiến)",
            "4",
            "4",
            "CC02",
            "2",
            "10 -\n12",
            "15:00 -\n17:50",
            "B4-\n305",
            "BK-\nCS1",
            "35|--|37|\n43|44|",
        ]
    ]
    courses = parse_mybk_rows(multiline_rows)
    assert len(courses) == 1
    c = courses[0]
    assert c.subject_name == "Giải tích 1 (CT Tiên tiến)"
    assert c.period_range == "10 - 12"
    assert c.start_time == "15:00"
    assert c.end_time == "17:50"
    assert c.room == "B4-305"
    assert c.campus == "BK-CS1"
    assert c.specific_weeks == [35, 37, 43, 44]


def test_parse_exam_start_time_and_rows():
    assert parse_exam_start_time("09g00") == (9, 0)
    assert parse_exam_start_time("15g30") == (15, 30)
    assert parse_exam_start_time("9g05") == (9, 5)
    assert parse_exam_start_time("--") is None

    exam_rows = [
        [
            "20261",
            "EE2407 - Nguyên lý Tự luận",
            "CC01_A_Ktr",
            "2026-10-12",
            "GK",
            "BK-CS1",
            "C5-401",
            "2",
            "09g00",
            "50",
            "2026-09-25 10:00",
        ],
        [
            "20261",
            "MT1019 - Giải tích 1 (CT Tiên tiến)",
            "CC02_B",
            "2027-01-04",
            "CK",
            "BK-\nCS1",
            "B4-\n305",
            "2",
            "15g30",
            "100",
            "2026-11-20 08:30",
        ],
        [
            "20261",
            "SA0001 - Placeholder",
            "TT01",
            "--",
            "CK",
            "BK-CS1",
            "--",
            "--",
            "--",
            "0",
            "",
        ],
    ]

    exams = parse_mybk_exam_rows(exam_rows)
    assert len(exams) == 2
    assert all(isinstance(e, ParsedExam) for e in exams)

    gk = exams[0]
    assert gk.course_code == "EE2407"
    assert gk.subject_name == "Nguyên lý Tự luận"
    assert gk.group_section == "CC01_A_Ktr"
    assert gk.exact_date == "2026-10-12"
    assert gk.exam_type == "GK"
    assert gk.campus == "BK-CS1"
    assert gk.room == "C5-401"
    assert gk.iso_weekday == 1
    assert gk.iso_week == 42
    assert gk.start_time == "09:00"
    assert gk.end_time == "10:05"
    assert gk.duration_minutes == 50

    ck = exams[1]
    assert ck.course_code == "MT1019"
    assert ck.subject_name == "Giải tích 1 (CT Tiên tiến)"
    assert ck.exact_date == "2027-01-04"
    assert ck.exam_type == "CK"
    assert ck.campus == "BK-CS1"
    assert ck.room == "B4-305"
    assert ck.iso_weekday == 1
    assert ck.iso_week == 1
    assert ck.start_time == "15:30"
    assert ck.end_time == "17:25"
    assert ck.duration_minutes == 100


def test_parse_exam_clamps_late_night_end_time():
    late_rows = [
        [
            "20261",
            "CO3001 - Software Engineering",
            "CC01",
            "2026-12-20",
            "CK",
            "BK-CS2",
            "H6-101",
            "8",
            "23g00",
            "60",
            "2026-12-01 09:00",
        ]
    ]
    exams = parse_mybk_exam_rows(late_rows)
    assert len(exams) == 1
    exam = exams[0]
    assert exam.exact_date == "2026-12-20"
    assert exam.start_time == "23:00"
    assert exam.end_time == "23:59"
    assert exam.duration_minutes == 60


def test_class_color_palette_excludes_red():
    assert EXAM_COLOR_HEX == "#D32F2F"
    for hex_color in SUBJECT_COLOR_PALETTE:
        cleaned = hex_color.lstrip("#")
        r = int(cleaned[0:2], 16)
        g = int(cleaned[2:4], 16)
        b = int(cleaned[4:6], 16)
        # No red or rose/pink-red tones (where red dominates green & blue)
        assert not (r > 180 and r > g * 1.6 and r > b * 1.4), (
            f"Unexpected red shade in class palette: {hex_color}"
        )
