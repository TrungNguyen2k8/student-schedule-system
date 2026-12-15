from __future__ import annotations

import json
from pathlib import Path

import httpx
import pytest

from app.models import Schedule, User
from app.scraper.mybk_api_client import (
    MyBkAuthError,
    MyBkFallbackNeeded,
    fetch_mybk_json_api,
)
from app.scraper.parser import (
    format_instructor_name,
    parse_mybk_class_json,
    parse_mybk_exam_json,
    resolve_semester_from_short_list,
)
from app.scraper.snapshot import sync_user_from_mybk
from app.security import hash_password

FAKE_JWT = (
    "eyJhbGciOiJIUzUxMiJ9."
    "eyJzdWIiOiIyNDExMjM0IiwiaWF0IjoxNzAwMDAwMDAwfQ."
    "synthetic_signature_token_for_unit_tests_only"
)


def test_format_instructor_name():
    assert format_instructor_name("NGUYỄN QUANG", "NAM") == "Nguyễn Quang Nam"
    assert format_instructor_name("Văn Phụng Trường", "Sơn") == "Văn Phụng Trường Sơn"
    assert format_instructor_name(None, None) == ""
    assert format_instructor_name("", "   ") == ""


def test_resolve_semester_from_short_list_unordered_ids():
    payload = [
        {"id": 710, "isCurrent": False, "code": 20262, "nameVi": "Học kỳ 2"},
        {"id": 711, "isCurrent": True, "code": 20261, "nameVi": "Học kỳ 1"},
        {"id": 712, "isCurrent": False, "code": 20253, "nameVi": "Học kỳ 3"},
    ]
    assert resolve_semester_from_short_list(payload) == "20261"
    assert resolve_semester_from_short_list({"data": payload}) == "20261"
    assert resolve_semester_from_short_list(payload, "20262") == "20262"


def test_parse_mybk_class_json_with_employee_and_null_employee():
    items = [
        {
            "semesterYearCode": "20261",
            "dayOfWeek": 5,
            "startLesson": 8,
            "numOfLesson": 2,
            "startTime": "13:00",
            "endTime": "14:50",
            "weekSeriesDisplay": "35|36|1|--|50|",
            "subject": {
                "code": "EE2407",
                "nameVi": "Nguyên lý Tự luận",
                "nameEn": "Principle of Composition",
                "numOfCredits": 3,
                "numOfCourseCredits": 3,
            },
            "subjectClassGroup": {"classGroup": "CC01"},
            "room": {
                "code": "B4-406",
                "building": {"code": "B4", "campus": {"code": "BK-CS1"}},
            },
            "employee": {
                "firstName": "NAM",
                "lastName": "NGUYỄN QUANG",
                "email": "nqnam@hcmut.edu.vn",
            },
        },
        {
            "semesterYearCode": "20261",
            "dayOfWeek": 2,
            "startLesson": 10,
            "numOfLesson": 3,
            "startTime": "15:00",
            "endTime": "17:50",
            "weekSeriesDisplay": "35|37|",
            "subject": {
                "code": "MT1019",
                "nameVi": "Giải tích 1",
                "numOfCredits": 4,
            },
            "subjectClassGroup": {"classGroup": "CC02"},
            "room": {"code": "B4-305", "building": {"campus": {"code": "BK-CS1"}}},
            "employee": None,
        },
        {
            "semesterYearCode": "20261",
            "dayOfWeek": None,
            "startTime": "--",
            "endTime": "--",
            "weekSeriesDisplay": "35|36|",
            "subject": {"code": "SA0001", "nameVi": "Sinh hoạt Sinh viên"},
        },
    ]

    courses = parse_mybk_class_json(items)
    assert len(courses) == 2

    c0 = courses[0]
    assert c0.course_code == "EE2407"
    assert c0.credits == 3.0
    assert c0.period_range == "8 - 9"
    assert c0.iso_weekday == 4
    assert c0.specific_weeks == [35, 36, 1, 50]
    assert c0.campus == "BK-CS1"
    assert c0.room == "B4-406"
    assert c0.instructor == "Nguyễn Quang Nam"
    assert c0.instructor_email == "nqnam@hcmut.edu.vn"

    c1 = courses[1]
    assert c1.period_range == "10 - 12"
    assert c1.instructor == ""
    assert c1.instructor_email == ""


def test_parse_mybk_exam_json_with_sotc_hidden_flag_and_15m_buffer():
    items = [
        {
            "MANAMHOCHOCKY": "20261",
            "MAMONHOC": "EE2407",
            "TENMONHOC": "Nguyên lý Tự luận",
            "SOTC": 3,
            "NHOMLOP": "CC01_A_Ktr",
            "MACOSO": "BK-CS1",
            "MAPHONG": "C5-401",
            "GIOBD": "09g00",
            "GIO_SOPHUT": "50",
            "NGAYTHI": "2026-10-17",
            "LOAITHI": "GK",
            "LASTUPDATED_TIME": "2026-09-21T07:33:05.000+00:00",
            "HIDDEN_FLAG": None,
        },
        {
            "MANAMHOCHOCKY": "20261",
            "MAMONHOC": "CS9999",
            "TENMONHOC": "Late Night Exam",
            "SOTC": 2,
            "NHOMLOP": "L01",
            "MACOSO": "BK-CS2",
            "MAPHONG": "H1-101",
            "GIOBD": "23g00",
            "GIO_SOPHUT": "60",
            "NGAYTHI": "2026-12-20",
            "LOAITHI": "CK",
            "HIDDEN_FLAG": False,
        },
        {
            "MANAMHOCHOCKY": "20261",
            "MAMONHOC": "HIDDEN1",
            "TENMONHOC": "Hidden Exam",
            "GIOBD": "08g00",
            "GIO_SOPHUT": "60",
            "NGAYTHI": "2026-10-18",
            "LOAITHI": "CK",
            "HIDDEN_FLAG": True,
        },
    ]

    exams = parse_mybk_exam_json({"data": items})
    assert len(exams) == 2
    assert exams[0].credits == 3.0
    assert exams[0].start_time == "09:00"
    assert exams[0].end_time == "10:05"
    assert exams[0].duration_minutes == 50
    assert exams[1].end_time == "23:59"


def test_fetch_mybk_json_api_success_and_auth_and_fallback():
    def handler(request: httpx.Request) -> httpx.Response:
        url = str(request.url)
        if "sso.hcmut.edu.vn/cas/login" in url and request.method == "GET":
            return httpx.Response(
                200,
                text='<form><input type="hidden" name="lt" value="LT-1"/><input type="hidden" name="execution" value="e1s1"/></form>',
            )
        if "sso.hcmut.edu.vn/cas/login" in url and request.method == "POST":
            body = request.content.decode("utf-8")
            if "badpass" in body:
                return httpx.Response(
                    200,
                    text='<div id="msg" class="errors">Invalid credentials</div><input id="password" type="password"/>',
                )
            if "nojwt" in body:
                return httpx.Response(
                    302,
                    headers={"Location": "https://mybk.hcmut.edu.vn/app/login/cas?ticket=ST-2"},
                )
            return httpx.Response(
                302,
                headers={
                    "Location": "https://mybk.hcmut.edu.vn/app/login/cas?ticket=ST-1"
                },
            )
        if "/app/login/cas" in url:
            return httpx.Response(
                302,
                headers={
                    "Location": "https://mybk.hcmut.edu.vn/app/",
                    "Set-Cookie": f"MYBK_TOKEN={FAKE_JWT}; Path=/",
                },
            )
        if "/api/v1/student/get-student-info" in url:
            assert request.headers.get("Authorization") == FAKE_JWT
            return httpx.Response(
                200,
                json={"code": "200", "data": {"id": 999, "code": "2410001"}},
            )
        if "/api/v1/semester-year/short" in url:
            return httpx.Response(
                200,
                json=[
                    {"id": 710, "isCurrent": False, "code": 20262},
                    {"id": 711, "isCurrent": True, "code": 20261},
                ],
            )
        if "/api/v1/student/schedule" in url:
            assert "studentId=999" in url
            assert "semesterYear=20261" in url
            return httpx.Response(
                200,
                json=[
                    {
                        "semesterYearCode": "20261",
                        "dayOfWeek": 2,
                        "startLesson": 4,
                        "numOfLesson": 2,
                        "startTime": "09:00",
                        "endTime": "10:50",
                        "weekSeriesDisplay": "35|36|",
                        "subject": {"code": "MT1007", "nameVi": "Giải tích 1", "numOfCredits": 4},
                        "subjectClassGroup": {"classGroup": "CC01"},
                        "room": {"code": "B4-305", "building": {"campus": {"code": "BK-CS1"}}},
                        "employee": {
                            "firstName": "Sơn",
                            "lastName": "Văn Phụng Trường",
                            "email": "vptson@hcmut.edu.vn",
                        },
                    }
                ],
            )
        if "/api/thoi-khoa-bieu/lich-thi-sinh-vien/v1" in url:
            assert "masv=2410001" in url
            assert "namhoc=2026" in url
            assert "hocky=1" in url
            return httpx.Response(500, text="Exam service unavailable")
        if "mybk.hcmut.edu.vn/app" in url:
            return httpx.Response(200, text="<html><body>No token here</body></html>")
        return httpx.Response(404)

    transport = httpx.MockTransport(handler)
    with httpx.Client(transport=transport, follow_redirects=False) as client:
        sem, classes, exams = fetch_mybk_json_api("2410001", "goodpass", client=client)
        assert sem == "20261"
        assert len(classes) == 1
        assert classes[0]["employee"]["email"] == "vptson@hcmut.edu.vn"
        # Exam endpoint 500 degrades gracefully without failing class sync
        assert exams == []

    with httpx.Client(transport=transport, follow_redirects=False) as client:
        with pytest.raises(MyBkAuthError):
            fetch_mybk_json_api("2410001", "badpass", client=client)


def test_fetch_mybk_json_api_raises_fallback_when_jwt_missing():
    def handler(request: httpx.Request) -> httpx.Response:
        url = str(request.url)
        if "sso.hcmut.edu.vn/cas/login" in url and request.method == "GET":
            return httpx.Response(
                200,
                text='<form><input type="hidden" name="lt" value="LT-1"/><input type="hidden" name="execution" value="e1s1"/></form>',
            )
        if "sso.hcmut.edu.vn/cas/login" in url and request.method == "POST":
            return httpx.Response(
                302, headers={"Location": "https://mybk.hcmut.edu.vn/app/"}
            )
        return httpx.Response(200, text="<html><body>SPA loading</body></html>")

    with httpx.Client(
        transport=httpx.MockTransport(handler), follow_redirects=False
    ) as client:
        with pytest.raises(MyBkFallbackNeeded):
            fetch_mybk_json_api("2410001", "goodpass", client=client)


def test_sync_user_from_mybk_stores_instructor_and_email_from_json(
    db_session, tmp_path: Path
):
    user = User(
        email="json_sync@hcmut.edu.vn",
        username="jsonsync",
        password_hash=hash_password("pw"),
        hcmut_username="2410001",
    )
    db_session.add(user)
    db_session.commit()
    db_session.refresh(user)

    class_json = [
        {
            "semesterYearCode": "20261",
            "dayOfWeek": 5,
            "startLesson": 8,
            "numOfLesson": 2,
            "startTime": "13:00",
            "endTime": "14:50",
            "weekSeriesDisplay": "35|36|",
            "subject": {
                "code": "EE2407",
                "nameVi": "Nguyên lý Tự luận",
                "numOfCredits": 3,
            },
            "subjectClassGroup": {"classGroup": "CC01"},
            "room": {"code": "B4-406", "building": {"campus": {"code": "BK-CS1"}}},
            "employee": {
                "firstName": "NAM",
                "lastName": "NGUYỄN QUANG",
                "email": "nqnam@hcmut.edu.vn",
            },
        }
    ]
    exam_json = [
        {
            "MANAMHOCHOCKY": "20261",
            "MAMONHOC": "EE9999",
            "TENMONHOC": "Đồ án riêng",
            "SOTC": 2,
            "NHOMLOP": "L01",
            "MACOSO": "BK-CS1",
            "MAPHONG": "H1-202",
            "GIOBD": "09g00",
            "GIO_SOPHUT": "50",
            "NGAYTHI": "2026-10-17",
            "LOAITHI": "GK",
        }
    ]

    res = sync_user_from_mybk(
        db_session,
        user,
        snapshots_dir=tmp_path,
        scraper_fn=lambda u, p, s=None: ("20261", class_json, exam_json),
    )
    assert res.changed is True
    assert res.courses_count == 2

    cls = (
        db_session.query(Schedule)
        .filter(Schedule.user_id == user.id, Schedule.event_type == "class")
        .one()
    )
    exm = (
        db_session.query(Schedule)
        .filter(Schedule.user_id == user.id, Schedule.event_type == "exam")
        .one()
    )
    assert cls.instructor == "Nguyễn Quang Nam"
    assert cls.instructor_email == "nqnam@hcmut.edu.vn"
    assert exm.credits == 2.0
    assert exm.end_time == "10:05"

    snap = json.loads((tmp_path / f"schedules_{user.id}.json").read_text(encoding="utf-8"))
    assert snap["courses"][0]["instructor"] == "Nguyễn Quang Nam"
    assert snap["courses"][0]["instructor_email"] == "nqnam@hcmut.edu.vn"
