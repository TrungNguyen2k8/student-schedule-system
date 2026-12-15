import datetime
import io
import json
import uuid

from openpyxl import Workbook, load_workbook

from app.config import settings
from app.models import DemoSchedule, Schedule, User
from app.scraper.demo_excel_parser import (
    DEMO_TEMPLATE_HEADERS,
    build_demo_template_xlsx,
    parse_demo_excel,
)
from app.scraper.parser import EXAM_COLOR_HEX, SUBJECT_COLOR_PALETTE

_LEGACY_DEMO_HEADERS = [
    "Thứ",
    "Buổi",
    "Tiết",
    "Khung giờ",
    "Môn học",
    "Nhóm",
    "Phòng",
    "Tuần học",
]


def _build_sample_demo_xlsx_bytes() -> bytes:
    """Build an in-memory .xlsx matching the legacy 10-row sample + Class_Schedule title row."""
    wb = Workbook()
    ws = wb.active
    ws.title = "Class_Schedule"
    ws.append(["Class_Schedule"])
    ws.append(_LEGACY_DEMO_HEADERS)

    rows = [
        # 1. Monday
        [
            "Thứ 2",
            "Sáng",
            "2 - 3",
            "07:00 - 08:50",
            "MT1003 - Giải tích 1",
            "L01",
            "H6-301",
            "1-3, 6-8",
        ],
        # 2. Blank Thứ forward-fill -> Monday (1)
        [
            "",
            "Sáng",
            "4 - 5",
            "09:00 - 10:50",
            "MT1021 - Giải tích 2",
            "L02",
            "H6-302",
            "1-4",
        ],
        # 3. Tuesday -> internal hyphen & week ranges
        [
            "Thứ 3",
            "Chiều",
            "7 - 9",
            "12:00 - 14:50",
            "PH1013 - Vật lý - nhiệt, lượng tử (Trùng bạn)",
            "L03",
            "B4-201",
            "1–3, 6–8, 12, 14–21",
        ],
        # 4. Wednesday
        [
            "Thứ 4",
            "Sáng",
            "2 - 4",
            "07:00 - 09:50",
            "CH1003 - Hóa đại cương",
            "L01",
            "B1-101",
            "1-5",
        ],
        # 5. Blank Thứ forward-fill -> Wednesday (3), blank Khung giờ -> Tiết fallback
        [
            "",
            "Chiều",
            "7 - 9",
            "",
            "CH1015 (TN) - Thực hành Hóa đại cương",
            "TN01",
            "B2-304",
            "2, 4, 6",
        ],
        # 6. Thursday
        [
            "Thứ 5",
            "Sáng",
            "3 - 5",
            "08:00 - 10:50",
            "EE1039 - CSKT Điện - ĐT (LT) (Trùng bạn)",
            "L04",
            "H1-202",
            "1-8",
        ],
        # 7. Friday
        [
            "Thứ 6",
            "Sáng",
            "2 - 3",
            "07:00 - 08:50",
            "PE1003 - Giáo dục thể chất 1",
            "CC01",
            "Sân B",
            "1-10",
        ],
        # 8. Blank Thứ forward-fill -> Friday (5), blank Khung giờ -> Tiết fallback
        [
            "",
            "Chiều",
            "8 - 9",
            "",
            "PE1033 - Cầu lông",
            "CC02",
            "Nhà thi đấu",
            "1-10",
        ],
        # 9. Saturday
        [
            "Thứ 7",
            "Sáng",
            "4 - 6",
            "09:00 - 11:50",
            "LA1003 - Anh văn 1",
            "CC05",
            "H3-105",
            "1-12",
        ],
        # 10. T2 – CN -> expands to 7 ISO weekdays (1..7)
        [
            "T2 – CN",
            "Tối",
            "13 - 14",
            "18:00 - 19:50",
            "MI1003 - Giáo dục Quốc phòng",
            "QS01",
            "CS Dĩ An",
            "1-4",
        ],
    ]
    for row in rows:
        ws.append(row)

    stream = io.BytesIO()
    wb.save(stream)
    wb.close()
    return stream.getvalue()


def _register_student(client, email="student_demo@hcmut.edu.vn", username="student_demo"):
    resp = client.post(
        "/api/auth/register",
        json={
            "email": email,
            "username": username,
            "password": "Password@123",
        },
    )
    assert resp.status_code == 201, resp.text
    return resp.json()["access_token"], resp.json()["user"]


def _login_admin_web(client):
    resp = client.post(
        "/admin/login",
        data={
            "identifier": settings.ADMIN_EMAIL,
            "password": settings.ADMIN_PASSWORD,
        },
        follow_redirects=False,
    )
    assert resp.status_code in (302, 303), resp.text


def _login_admin_api(client) -> str:
    resp = client.post(
        "/api/auth/login",
        json={
            "identifier": settings.ADMIN_EMAIL,
            "password": settings.ADMIN_PASSWORD,
        },
    )
    assert resp.status_code == 200, resp.text
    return resp.json()["access_token"]


def test_demo_routes_require_auth_and_allow_portal_users(client):
    xlsx_bytes = _build_sample_demo_xlsx_bytes()

    # 1. Unauthenticated -> 401 on all /admin/demo* routes
    assert client.get("/admin/demo/template.xlsx").status_code == 401
    assert client.get("/admin/demo/state").status_code == 401
    assert (
        client.post(
            "/admin/demo/preview",
            files={
                "file": (
                    "demo.xlsx",
                    xlsx_bytes,
                    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                )
            },
        ).status_code
        == 401
    )
    assert (
        client.post(
            "/admin/demo/confirm",
            json={"semester": "20262", "filename": "demo.xlsx", "entries": []},
        ).status_code
        == 401
    )
    assert (
        client.post("/admin/demo/toggle", json={"enabled": True}).status_code == 401
    )
    assert (
        client.post("/admin/demo/badge", json={"show_demo_badge": False}).status_code
        == 401
    )
    assert client.delete("/admin/demo").status_code == 401

    # 2. Authenticated student is allowed on /admin/demo* (scoped to self)
    student_token, _ = _register_student(client)
    client.cookies.set("admin_token", student_token)

    assert client.get("/admin/demo/template.xlsx").status_code == 200
    state_resp = client.get("/admin/demo/state")
    assert state_resp.status_code == 200
    assert state_resp.json()["show_demo_badge"] is True
    assert state_resp.json()["entries_count"] == 0


def test_parse_demo_excel_sample_features():
    xlsx_bytes = _build_sample_demo_xlsx_bytes()
    parsed = parse_demo_excel(xlsx_bytes, "20262")

    assert parsed["semester"] == "20262"
    assert parsed["raw_row_count"] == 10
    entries = parsed["entries"]
    assert len(entries) == 16

    # Forward-filled weekdays
    mt1021 = [e for e in entries if e["course_code"] == "MT1021"]
    assert len(mt1021) == 1
    assert mt1021[0]["iso_weekday"] == 1

    ch1015 = [e for e in entries if e["course_code"] == "CH1015 (TN)"]
    assert len(ch1015) == 1
    assert ch1015[0]["iso_weekday"] == 3
    # Blank Khung giờ falling back to Tiết 7 - 9 -> 12:00 - 14:50
    assert ch1015[0]["start_time"] == "12:00"
    assert ch1015[0]["end_time"] == "14:50"

    pe1033 = [e for e in entries if e["course_code"] == "PE1033"]
    assert len(pe1033) == 1
    assert pe1033[0]["iso_weekday"] == 5
    # Blank Khung giờ falling back to Tiết 8 - 9 -> 13:00 - 14:50
    assert pe1033[0]["start_time"] == "13:00"
    assert pe1033[0]["end_time"] == "14:50"

    # Internal hyphen preserved and week ranges parsed
    ph1013 = [e for e in entries if e["course_code"] == "PH1013"]
    assert len(ph1013) == 1
    assert ph1013[0]["subject_name"] == "Vật lý - nhiệt, lượng tử (Trùng bạn)"
    assert ph1013[0]["specific_weeks"] == [
        1,
        2,
        3,
        6,
        7,
        8,
        12,
        14,
        15,
        16,
        17,
        18,
        19,
        20,
        21,
    ]

    # T2 – CN expanded to ISO weekdays 1..7
    mi1003 = [e for e in entries if e["course_code"] == "MI1003"]
    assert len(mi1003) == 7
    assert [e["iso_weekday"] for e in mi1003] == [1, 2, 3, 4, 5, 6, 7]

    # Colors strictly in SUBJECT_COLOR_PALETTE and never EXAM_COLOR_HEX
    for entry in entries:
        assert entry["color_hex"] in SUBJECT_COLOR_PALETTE
        assert entry["color_hex"] != EXAM_COLOR_HEX
        assert entry["source"] == "demo"
        assert entry["event_type"] == "class"


def test_admin_demo_end_to_end_flow_and_student_isolation(client, db_session):
    student_token, student_user_data = _register_student(client)
    admin_api_token = _login_admin_api(client)
    _login_admin_web(client)

    admin_user = (
        db_session.query(User).filter(User.email == settings.ADMIN_EMAIL).one()
    )
    # Seed one real Schedule row for admin so we verify Schedule + DemoSchedule coexist
    real_admin_sched = Schedule(
        id=str(uuid.uuid4()),
        user_id=admin_user.id,
        source="manual",
        semester="20262",
        course_code="ADM101",
        subject_name="Real Admin Course",
        room="H1-101",
        campus="BK-CS1",
        group_section="L01",
        instructor="",
        credits=3.0,
        iso_weekday=1,
        period_range="2 - 3",
        start_time="07:00",
        end_time="08:50",
        specific_weeks_json=json.dumps([1, 2]),
        color_hex="#3B82F6",
        reminder_enabled=True,
        reminder_lead_minutes=60,
    )
    db_session.add(real_admin_sched)
    db_session.commit()
    initial_version = admin_user.schedule_version

    # 1. Template download
    tpl_resp = client.get("/admin/demo/template.xlsx")
    assert tpl_resp.status_code == 200
    wb_tpl = load_workbook(io.BytesIO(tpl_resp.content))
    ws_tpl = wb_tpl.active
    tpl_headers = [cell.value for cell in next(ws_tpl.iter_rows(min_row=1, max_row=1))]
    assert tpl_headers == DEMO_TEMPLATE_HEADERS

    # 2. Preview (must NOT modify DB or bump schedule_version)
    xlsx_bytes = _build_sample_demo_xlsx_bytes()
    preview_resp = client.post(
        "/admin/demo/preview",
        data={"semester": "20262"},
        files={
            "file": (
                "my_unofficial_tkb.xlsx",
                xlsx_bytes,
                "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
            )
        },
    )
    assert preview_resp.status_code == 200, preview_resp.text
    preview_data = preview_resp.json()
    assert preview_data["filename"] == "my_unofficial_tkb.xlsx"
    assert preview_data["semester"] == "20262"
    assert preview_data["entries_count"] == 16
    assert preview_data["raw_row_count"] == 10

    db_session.expire_all()
    admin_user = (
        db_session.query(User).filter(User.email == settings.ADMIN_EMAIL).one()
    )
    assert admin_user.schedule_version == initial_version
    assert admin_user.demo_enabled is False
    assert (
        db_session.query(DemoSchedule)
        .filter(DemoSchedule.user_id == admin_user.id)
        .count()
        == 0
    )

    # 3. Confirm -> demo_enabled=True, bumps version, saves 16 rows
    confirm_resp = client.post(
        "/admin/demo/confirm",
        json={
            "semester": preview_data["semester"],
            "filename": preview_data["filename"],
            "entries": preview_data["entries"],
        },
    )
    assert confirm_resp.status_code == 200, confirm_resp.text
    confirm_data = confirm_resp.json()
    assert confirm_data["demo_enabled"] is True
    assert confirm_data["semester"] == "20262"
    assert confirm_data["filename"] == "my_unofficial_tkb.xlsx"
    assert confirm_data["entries_count"] == 16
    version_after_confirm = confirm_data["schedule_version"]
    assert version_after_confirm == initial_version + 1

    # 4. Admin /api/schedules & /api/schedules/sync return real Schedule + 16 demo rows
    admin_headers = {"Authorization": f"Bearer {admin_api_token}"}
    admin_list = client.get("/api/schedules", headers=admin_headers)
    assert admin_list.status_code == 200
    admin_items = admin_list.json()["schedules"]
    assert len(admin_items) == 17
    demo_items = [s for s in admin_items if s["source"] == "demo"]
    assert len(demo_items) == 16
    assert all(s["reminder_enabled"] is False for s in demo_items)
    assert any(s["id"] == real_admin_sched.id for s in admin_items)

    admin_sync = client.post(
        "/api/schedules/sync",
        headers=admin_headers,
        json={
            "client_schedule_version": 0,
            "run_mybk_scrape": False,
            "dirty_changes": [],
        },
    )
    assert admin_sync.status_code == 200
    sync_data = admin_sync.json()
    assert sync_data["changed"] is True
    assert len(sync_data["schedules"]) == 17
    assert sum(1 for s in sync_data["schedules"] if s["source"] == "demo") == 16

    # 5. Student /api/schedules & /api/schedules/sync NEVER receive source="demo"
    student_headers = {"Authorization": f"Bearer {student_token}"}
    student_list = client.get("/api/schedules", headers=student_headers)
    assert student_list.status_code == 200
    assert all(s["source"] != "demo" for s in student_list.json()["schedules"])

    student_sync = client.post(
        "/api/schedules/sync",
        headers=student_headers,
        json={
            "client_schedule_version": 0,
            "run_mybk_scrape": False,
            "dirty_changes": [],
        },
    )
    assert student_sync.status_code == 200
    assert student_sync.json()["schedules"] == []

    # 6. /api/schedules/sync ignores dirty_changes with demo- prefix or source="demo"
    sample_demo_id = demo_items[0]["id"]
    assert sample_demo_id.startswith("demo-")
    sync_dirty = client.post(
        "/api/schedules/sync",
        headers=admin_headers,
        json={
            "client_schedule_version": version_after_confirm,
            "run_mybk_scrape": False,
            "dirty_changes": [
                {"id": sample_demo_id, "action": "delete"},
                {
                    "id": "custom-client-id-1",
                    "action": "upsert",
                    "data": {
                        "source": "demo",
                        "semester": "20262",
                        "course_code": "FAKE101",
                        "subject_name": "Injected Demo",
                        "iso_weekday": 1,
                        "start_time": "07:00",
                        "end_time": "08:50",
                        "specific_weeks": [1],
                    },
                },
            ],
        },
    )
    assert sync_dirty.status_code == 200
    assert sync_dirty.json()["schedule_version"] == version_after_confirm
    assert sync_dirty.json()["changed"] is False
    assert (
        db_session.query(Schedule)
        .filter(Schedule.id == "custom-client-id-1")
        .first()
        is None
    )

    # 7. Toggle OFF preserves rows in DB & hides from Admin sync
    toggle_off = client.post("/admin/demo/toggle", json={"enabled": False})
    assert toggle_off.status_code == 200
    assert toggle_off.json()["demo_enabled"] is False
    assert toggle_off.json()["entries_count"] == 16
    version_after_off = toggle_off.json()["schedule_version"]
    assert version_after_off == version_after_confirm + 1

    assert (
        db_session.query(DemoSchedule)
        .filter(DemoSchedule.user_id == admin_user.id)
        .count()
        == 16
    )
    admin_sync_off = client.post(
        "/api/schedules/sync",
        headers=admin_headers,
        json={
            "client_schedule_version": version_after_confirm,
            "run_mybk_scrape": False,
            "dirty_changes": [],
        },
    )
    assert admin_sync_off.status_code == 200
    assert admin_sync_off.json()["changed"] is True
    assert len(admin_sync_off.json()["schedules"]) == 1
    assert admin_sync_off.json()["schedules"][0]["id"] == real_admin_sched.id

    # 8. Toggle ON restores demo items in Admin sync
    toggle_on = client.post("/admin/demo/toggle", json={"enabled": True})
    assert toggle_on.status_code == 200
    assert toggle_on.json()["demo_enabled"] is True
    version_after_on = toggle_on.json()["schedule_version"]
    assert version_after_on == version_after_off + 1

    admin_sync_on = client.post(
        "/api/schedules/sync",
        headers=admin_headers,
        json={
            "client_schedule_version": version_after_off,
            "run_mybk_scrape": False,
            "dirty_changes": [],
        },
    )
    assert admin_sync_on.status_code == 200
    assert admin_sync_on.json()["changed"] is True
    assert len(admin_sync_on.json()["schedules"]) == 17
    assert sum(1 for s in admin_sync_on.json()["schedules"] if s["source"] == "demo") == 16

    # 9. DELETE /admin/demo clears rows & disables demo
    del_resp = client.delete("/admin/demo")
    assert del_resp.status_code == 200
    del_data = del_resp.json()
    assert del_data["demo_enabled"] is False
    assert del_data["semester"] is None
    assert del_data["filename"] is None
    assert del_data["entries_count"] == 0
    assert del_data["entries"] == []
    assert del_data["schedule_version"] == version_after_on + 1

    assert (
        db_session.query(DemoSchedule)
        .filter(DemoSchedule.user_id == admin_user.id)
        .count()
        == 0
    )

    # Enabling with 0 saved rows returns 400
    empty_toggle = client.post("/admin/demo/toggle", json={"enabled": True})
    assert empty_toggle.status_code == 400

    # Student record untouched
    assert (
        db_session.query(User)
        .filter(User.id == student_user_data["id"])
        .one()
        .demo_enabled
        is False
    )


def test_build_demo_template_xlsx_formatting_and_roundtrip():
    template_bytes = build_demo_template_xlsx()
    wb = load_workbook(io.BytesIO(template_bytes))
    try:
        ws = wb.active
        assert ws.title == "Class_Schedule"

        headers = [ws.cell(row=1, column=c).value for c in range(1, 9)]
        assert headers == [
            "Thứ",
            "Tiết",
            "Mã môn",
            "Môn học",
            "Số tín chỉ",
            "Nhóm",
            "Phòng",
            "Tuần học",
        ]
        assert headers == DEMO_TEMPLATE_HEADERS

        # Header styling on A1:H1
        for col_idx in range(1, 9):
            cell = ws.cell(row=1, column=col_idx)
            assert cell.font.bold is True
            assert (cell.font.color.rgb or "").endswith("FFFFFF")
            assert cell.fill.fill_type == "solid"
            assert (cell.fill.fgColor.rgb or "").endswith("1E3A8A")
            assert cell.alignment.horizontal == "center"
            assert cell.alignment.vertical == "center"

        # Exact column widths
        expected_widths = {
            "A": 8,
            "B": 12,
            "C": 12,
            "D": 28,
            "E": 12,
            "F": 10,
            "G": 14,
            "H": 26,
        }
        for col_letter, expected_width in expected_widths.items():
            assert ws.column_dimensions[col_letter].width == expected_width

        # Text '@' format pre-applied on columns B and H for rows 2..100
        for r in range(2, 101):
            assert ws.cell(row=r, column=2).number_format == "@"
            assert ws.cell(row=r, column=8).number_format == "@"
    finally:
        wb.close()

    # Round-trip through parse_demo_excel cleanly into 11 entries
    parsed = parse_demo_excel(template_bytes, "20262")
    assert parsed["semester"] == "20262"
    assert parsed["raw_row_count"] == 11
    assert parsed["warnings"] == []

    entries = parsed["entries"]
    assert len(entries) == 11

    # Row 1: Thứ 2, Tiết 2 - 3 -> 07:00 - 08:50, MT1003, 4.0 credits
    assert entries[0]["iso_weekday"] == 1
    assert entries[0]["course_code"] == "MT1003"
    assert entries[0]["subject_name"] == "Giải tích 1"
    assert entries[0]["credits"] == 4.0
    assert entries[0]["period_range"] == "2 - 3"
    assert entries[0]["start_time"] == "07:00"
    assert entries[0]["end_time"] == "08:50"
    assert entries[0]["specific_weeks"] == [1, 2, 3, 5, 6, 7, 8]

    # Row 2: forward-filled Thứ 2, Tiết 1 - 13 -> 06:00 - 18:50, MI1003, 0.0 credits
    assert entries[1]["iso_weekday"] == 1
    assert entries[1]["course_code"] == "MI1003"
    assert entries[1]["subject_name"] == "Tự học / Sinh hoạt"
    assert entries[1]["credits"] == 0.0
    assert entries[1]["start_time"] == "06:00"
    assert entries[1]["end_time"] == "18:50"
    assert entries[1]["specific_weeks"] == [11, 12, 13, 14]

    # Row 3: Thứ 3, Tiết 7 - 9 -> 12:00 - 14:50, PH1013, subject hyphen intact, 3.0 credits
    assert entries[2]["iso_weekday"] == 2
    assert entries[2]["course_code"] == "PH1013"
    assert entries[2]["subject_name"] == "Vật lý - nhiệt, lượng tử"
    assert entries[2]["credits"] == 3.0
    assert entries[2]["start_time"] == "12:00"
    assert entries[2]["end_time"] == "14:50"

    # Row 5: Thứ 4, Tiết 13 - 14 -> 18:00 - 19:50
    assert entries[4]["iso_weekday"] == 3
    assert entries[4]["start_time"] == "18:00"
    assert entries[4]["end_time"] == "19:50"

    # Row 9: Thứ 6, PH1013 intact
    assert entries[8]["iso_weekday"] == 5
    assert entries[8]["course_code"] == "PH1013"
    assert entries[8]["subject_name"] == "Vật lý - nhiệt, lượng tử"
    assert entries[8]["credits"] == 3.0

    # Row 11: Thứ 7 (Saturday -> iso_weekday=6), Tiết 1 - 13 -> 06:00 - 18:50
    assert entries[10]["iso_weekday"] == 6
    assert entries[10]["course_code"] == "MI1003"
    assert entries[10]["start_time"] == "06:00"
    assert entries[10]["end_time"] == "18:50"


def test_parse_demo_excel_recovers_date_coerced_period_and_edge_cases():
    wb = Workbook()
    ws = wb.active
    ws.title = "Class_Schedule"
    ws.append(
        [
            "Thứ",
            "Tiết",
            "Mã môn học",
            "Môn học",
            "Số tín chỉ",
            "Nhóm",
            "Phòng",
            "Tuần học",
        ]
    )
    ws.append(
        [
            2,
            datetime.datetime(2026, 2, 3, 0, 0),
            "MT1003",
            "Giải tích 1",
            "3,5",
            "L01",
            "H6-301",
            "1, 2",
        ]
    )
    ws.append(
        [
            3,
            datetime.date(2026, 1, 13),
            "",
            "PH1013 - Vật lý - nhiệt, lượng tử",
            "bad",
            "L02",
            "B4-201",
            "3, 4",
        ]
    )
    ws.append(
        [
            4,
            datetime.date(2026, 10, 5),
            "",
            "Tự học - buổi tối",
            "99",
            "TN01",
            "Thư viện",
            "5",
        ]
    )
    ws.append(
        [
            5,
            datetime.date(2026, 12, 25),
            "EE1001",
            "Mạch điện",
            "2",
            "L03",
            "B1-102",
            "6",
        ]
    )

    stream = io.BytesIO()
    wb.save(stream)
    wb.close()

    parsed = parse_demo_excel(stream.getvalue(), "20262")
    entries = parsed["entries"]
    assert len(entries) == 4
    assert len(parsed["warnings"]) >= 6

    # Row 1: datetime(2026, 2, 3) -> 2 - 3 (07:00 - 08:50), credits "3,5" -> 3.5
    assert entries[0]["course_code"] == "MT1003"
    assert entries[0]["subject_name"] == "Giải tích 1"
    assert entries[0]["period_range"] == "2 - 3"
    assert entries[0]["start_time"] == "07:00"
    assert entries[0]["end_time"] == "08:50"
    assert entries[0]["credits"] == 3.5

    # Row 2: date(2026, 1, 13) -> 1 - 13 (06:00 - 18:50), blank Mã môn splits PH1013 prefix cleanly
    assert entries[1]["course_code"] == "PH1013"
    assert entries[1]["subject_name"] == "Vật lý - nhiệt, lượng tử"
    assert entries[1]["period_range"] == "1 - 13"
    assert entries[1]["start_time"] == "06:00"
    assert entries[1]["end_time"] == "18:50"
    assert entries[1]["credits"] == 0.0

    # Row 3: date(2026, 10, 5) -> swapped to 5 - 10 (10:00 - 15:50), no code prefix not split
    assert entries[2]["course_code"] == ""
    assert entries[2]["subject_name"] == "Tự học - buổi tối"
    assert entries[2]["period_range"] == "5 - 10"
    assert entries[2]["start_time"] == "10:00"
    assert entries[2]["end_time"] == "15:50"
    assert entries[2]["credits"] == 0.0

    # Row 4: date(2026, 12, 25) -> clamped to 12 - 16 (17:00 - 21:50)
    assert entries[3]["period_range"] == "12 - 16"
    assert entries[3]["start_time"] == "17:00"
    assert entries[3]["end_time"] == "21:50"
    assert entries[3]["credits"] == 2.0
