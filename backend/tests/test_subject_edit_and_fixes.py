import datetime
import io
import re
import shutil
import subprocess
import uuid
from pathlib import Path

import pytest
from openpyxl import Workbook

from app.models import Schedule, User
from app.scraper.demo_excel_parser import DEMO_TEMPLATE_HEADERS, parse_demo_excel
from app.scraper.parser import EXAM_COLOR_HEX, SUBJECT_COLOR_PALETTE
from app.scraper.snapshot import sync_user_from_mybk
from app.security import encrypt_secret, hash_password


def _register_and_auth_headers(client, email: str = "subj_edit@hcmut.edu.vn") -> dict[str, str]:
    resp = client.post(
        "/api/auth/register",
        json={
            "email": email,
            "username": email.split("@")[0],
            "password": "Password@123",
        },
    )
    assert resp.status_code == 201, resp.text
    token = resp.json()["access_token"]
    return {"Authorization": f"Bearer {token}"}


def test_subject_color_palette_has_20_unique_non_red_uppercase_hex_colors():
    assert len(SUBJECT_COLOR_PALETTE) == 20
    assert len(set(SUBJECT_COLOR_PALETTE)) == 20
    assert EXAM_COLOR_HEX == "#D32F2F"
    assert EXAM_COLOR_HEX not in SUBJECT_COLOR_PALETTE

    hex_re = re.compile(r"^#[0-9A-F]{6}$")
    for color_hex in SUBJECT_COLOR_PALETTE:
        assert hex_re.match(color_hex), f"Invalid or non-uppercase hex: {color_hex}"
        r = int(color_hex[1:3], 16)
        g = int(color_hex[3:5], 16)
        b = int(color_hex[5:7], 16)
        assert not (r > 180 and r > g * 1.6 and r > b * 1.4), (
            f"Color {color_hex} failed non-red exclusion predicate"
        )


def test_schedule_create_update_and_sync_persists_email_and_escalation(client):
    headers = _register_and_auth_headers(client)

    # 1. Default values on create
    resp_default = client.post(
        "/api/schedules",
        headers=headers,
        json={
            "semester": "20261",
            "course_code": "MT1007",
            "subject_name": "Linear Algebra",
            "room": "B6-GDB6",
            "iso_weekday": 2,
            "start_time": "09:00",
            "end_time": "10:50",
            "specific_weeks": [35, 36],
        },
    )
    assert resp_default.status_code == 201, resp_default.text
    data_default = resp_default.json()
    assert data_default["instructor_email"] == ""
    assert data_default["reminder_escalation_minutes"] == 10

    # 2. Custom values on create
    resp_custom = client.post(
        "/api/schedules",
        headers=headers,
        json={
            "semester": "20261",
            "course_code": "CO2003",
            "subject_name": "Data Structures",
            "room": "H6-301",
            "instructor": "Dr. Nguyen",
            "instructor_email": "nguyen@hcmut.edu.vn",
            "iso_weekday": 1,
            "start_time": "07:00",
            "end_time": "08:50",
            "specific_weeks": [35, 36, 37],
            "reminder_escalation_minutes": 15,
        },
    )
    assert resp_custom.status_code == 201, resp_custom.text
    custom_id = resp_custom.json()["id"]
    assert resp_custom.json()["instructor_email"] == "nguyen@hcmut.edu.vn"
    assert resp_custom.json()["reminder_escalation_minutes"] == 15

    # 3. PATCH update
    resp_patch = client.patch(
        f"/api/schedules/{custom_id}",
        headers=headers,
        json={
            "instructor_email": "prof.nguyen@hcmut.edu.vn",
            "reminder_escalation_minutes": 25,
        },
    )
    assert resp_patch.status_code == 200, resp_patch.text
    assert resp_patch.json()["instructor_email"] == "prof.nguyen@hcmut.edu.vn"
    assert resp_patch.json()["reminder_escalation_minutes"] == 25

    # 4. Sync upsert
    sync_id = str(uuid.uuid4())
    resp_sync = client.post(
        "/api/schedules/sync",
        headers=headers,
        json={
            "client_schedule_version": 0,
            "run_mybk_scrape": False,
            "dirty_changes": [
                {
                    "id": sync_id,
                    "action": "upsert",
                    "data": {
                        "id": sync_id,
                        "source": "manual",
                        "semester": "20261",
                        "course_code": "PH1003",
                        "subject_name": "General Physics",
                        "room": "B8-304",
                        "instructor": "Dr. Tran",
                        "instructor_email": "tran@hcmut.edu.vn",
                        "iso_weekday": 4,
                        "start_time": "13:00",
                        "end_time": "14:50",
                        "specific_weeks": [35],
                        "reminder_escalation_minutes": 15,
                    },
                }
            ],
        },
    )
    assert resp_sync.status_code == 200, resp_sync.text
    sync_body = resp_sync.json()
    assert sync_body["changed"] is True
    by_id = {row["id"]: row for row in sync_body["schedules"]}
    assert by_id[custom_id]["instructor_email"] == "prof.nguyen@hcmut.edu.vn"
    assert by_id[custom_id]["reminder_escalation_minutes"] == 25
    assert by_id[sync_id]["instructor_email"] == "tran@hcmut.edu.vn"
    assert by_id[sync_id]["reminder_escalation_minutes"] == 15


def test_sync_user_from_mybk_sets_exam_credits_and_preserves_subject_edits(
    db_session, snapshots_dir
):
    user = User(
        email="edit_sync@hcmut.edu.vn",
        username="edit_sync",
        password_hash=hash_password("Secret@123"),
        role="student",
        hcmut_username="2410999",
        hcmut_password_enc=encrypt_secret("mybk_pass"),
        hcmut_semester="20261",
        schedule_version=1,
    )
    db_session.add(user)
    db_session.commit()
    db_session.refresh(user)

    class_rows_v1 = [
        [
            "20261",
            "CO2003",
            "Data Structures",
            "4",
            "4",
            "L01",
            "2",
            "4 - 5",
            "9:00 - 10:50",
            "H6-301",
            "BK-CS2",
            "35|36|37|",
        ],
    ]
    exam_rows_v1 = [
        [
            "20261",
            "CO2003 - Data Structures",
            "L01_A_Ktr",
            "2026-10-12",
            "GK",
            "BK-CS2",
            "H6-302",
            "2",
            "09g00",
            "60",
            "2026-09-25 10:00",
        ],
    ]

    res1 = sync_user_from_mybk(
        db_session,
        user,
        snapshots_dir=snapshots_dir,
        scraper_fn=lambda u, p, semester=None: ("20261", class_rows_v1, exam_rows_v1),
    )
    assert res1.changed is True

    cls_row = (
        db_session.query(Schedule)
        .filter(
            Schedule.user_id == user.id,
            Schedule.source == "mybk",
            Schedule.event_type == "class",
        )
        .one()
    )
    exam_row = (
        db_session.query(Schedule)
        .filter(
            Schedule.user_id == user.id,
            Schedule.source == "mybk",
            Schedule.event_type == "exam",
        )
        .one()
    )
    assert exam_row.credits == 4.0

    # User edits class and exam preferences/metadata
    cls_row.instructor = "Assoc. Prof. Le"
    cls_row.instructor_email = "le@hcmut.edu.vn"
    cls_row.color_hex = "#14B8A6"
    cls_row.reminder_enabled = False
    cls_row.reminder_lead_minutes = 45
    cls_row.reminder_escalation_minutes = 20

    exam_row.reminder_enabled = False
    exam_row.reminder_lead_minutes = 90
    exam_row.reminder_escalation_minutes = 15
    db_session.commit()

    # Re-sync with room change so snapshot diff triggers full MyBK row replacement
    class_rows_v2 = [
        [
            "20261",
            "CO2003",
            "Data Structures",
            "4",
            "4",
            "L01",
            "2",
            "4 - 5",
            "9:00 - 10:50",
            "H6-405",
            "BK-CS2",
            "35|36|37|",
        ],
    ]
    res2 = sync_user_from_mybk(
        db_session,
        user,
        snapshots_dir=snapshots_dir,
        scraper_fn=lambda u, p, semester=None: ("20261", class_rows_v2, exam_rows_v1),
    )
    assert res2.changed is True

    cls_after = (
        db_session.query(Schedule)
        .filter(
            Schedule.user_id == user.id,
            Schedule.source == "mybk",
            Schedule.event_type == "class",
        )
        .one()
    )
    exam_after = (
        db_session.query(Schedule)
        .filter(
            Schedule.user_id == user.id,
            Schedule.source == "mybk",
            Schedule.event_type == "exam",
        )
        .one()
    )

    assert cls_after.room == "H6-405"
    assert cls_after.instructor == "Assoc. Prof. Le"
    assert cls_after.instructor_email == "le@hcmut.edu.vn"
    assert cls_after.color_hex == "#14B8A6"
    assert cls_after.reminder_enabled is False
    assert cls_after.reminder_lead_minutes == 45
    assert cls_after.reminder_escalation_minutes == 20

    assert exam_after.credits == 4.0
    assert exam_after.color_hex == EXAM_COLOR_HEX
    assert exam_after.instructor == ""
    assert exam_after.instructor_email == ""
    assert exam_after.reminder_enabled is False
    assert exam_after.reminder_lead_minutes == 90
    assert exam_after.reminder_escalation_minutes == 15


def test_parse_demo_excel_recovers_date_coerced_weeks_cell():
    wb = Workbook()
    ws = wb.active
    ws.title = "Class_Schedule"
    ws.append(
        [
            "Thứ",
            "Buổi",
            "Tiết",
            "Khung giờ",
            "Môn học",
            "Nhóm",
            "Phòng",
            "Tuần học",
        ]
    )
    ws.append(
        [
            "Thứ 2",
            "Sáng",
            "2 - 3",
            "07:00 - 08:50",
            "MI1003 - Giáo dục Quốc phòng",
            "QS01",
            "CS Dĩ An",
            datetime.datetime(2011, 9, 10, 0, 0),
        ]
    )
    stream = io.BytesIO()
    wb.save(stream)
    wb.close()

    parsed = parse_demo_excel(stream.getvalue(), "20262")
    assert len(parsed["entries"]) == 1
    assert parsed["entries"][0]["course_code"] == "MI1003"
    assert parsed["entries"][0]["specific_weeks"] == [9, 10, 11]
    assert parsed["warnings"], "Expected a warning for date-coerced weeks cell"


def test_run_server_ps1_has_zero_powershell_syntax_errors():
    ps_exe = shutil.which("powershell") or shutil.which("pwsh")
    if ps_exe is None:
        pytest.skip("PowerShell executable not available on this runner")

    script_path = Path(__file__).resolve().parents[1] / "run_server.ps1"
    assert script_path.exists()

    escaped = str(script_path).replace("'", "''")
    ps_cmd = (
        "$tokens = $null; $errors = $null; "
        f"[void][System.Management.Automation.Language.Parser]::ParseFile('{escaped}', [ref]$tokens, [ref]$errors); "
        "if ($errors -and $errors.Count -gt 0) { "
        "$errors | ForEach-Object { Write-Error $_.ToString() }; exit 1 "
        "} else { Write-Output 'OK:0' }"
    )
    proc = subprocess.run(
        [ps_exe, "-NoProfile", "-NonInteractive", "-Command", ps_cmd],
        capture_output=True,
        text=True,
        check=False,
    )
    assert proc.returncode == 0, f"stderr: {proc.stderr}\nstdout: {proc.stdout}"
    assert "OK:0" in proc.stdout
