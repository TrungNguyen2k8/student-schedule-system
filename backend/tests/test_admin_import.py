import csv
import io
import json

from openpyxl import Workbook, load_workbook

from app.config import settings
from app.models import Schedule, User

EXPECTED_HEADERS = [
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


def test_student_forbidden_on_admin_routes(client):
    reg = client.post(
        "/api/auth/register",
        json={
            "email": "student1@hcmut.edu.vn",
            "username": "student1",
            "password": "Password@123",
        },
    )
    assert reg.status_code == 201
    student_token = reg.json()["access_token"]

    # Student attempting POST /admin/login -> 403
    login_resp = client.post(
        "/admin/login",
        data={"identifier": "student1@hcmut.edu.vn", "password": "Password@123"},
        follow_redirects=False,
    )
    assert login_resp.status_code == 403

    # Student token presented as admin_token cookie -> allowed on /admin portal (without admin sections), 403 on admin-only routes
    client.cookies.set("admin_token", student_token)
    portal_resp = client.get("/admin", follow_redirects=False)
    assert portal_resp.status_code == 200
    assert "Excel Timetable Manager" in portal_resp.text
    assert "Total Registered Accounts" not in portal_resp.text
    assert "Create Contributor" not in portal_resp.text
    assert "Legacy Bulk Schedule Import" not in portal_resp.text

    assert client.get("/admin/template.csv", follow_redirects=False).status_code == 403
    assert (
        client.post(
            "/admin/import",
            files={"file": ("test.csv", b"user_email\n", "text/csv")},
            follow_redirects=False,
        ).status_code
        == 403
    )
    assert (
        client.post(
            "/admin/contributors",
            json={
                "email": "c@hcmut.edu.vn",
                "full_name": "Contrib",
                "password": "Password@123",
            },
            follow_redirects=False,
        ).status_code
        == 403
    )


def test_admin_dashboard_templates_and_bulk_import_csv_xlsx(client, db_session):
    # Register a target student so unique login email & target user exist
    reg = client.post(
        "/api/auth/register",
        json={
            "email": "target@hcmut.edu.vn",
            "username": "target",
            "password": "Password@123",
            "device_id": "pixel-9",
        },
    )
    assert reg.status_code == 201

    # Admin login sets cookie and redirects to /admin
    login_resp = client.post(
        "/admin/login",
        data={
            "identifier": settings.ADMIN_EMAIL,
            "password": settings.ADMIN_PASSWORD,
        },
        follow_redirects=False,
    )
    assert login_resp.status_code in (302, 303)
    assert "admin_token" in login_resp.cookies

    # GET /admin lists unique logged-in emails
    dash_resp = client.get("/admin")
    assert dash_resp.status_code == 200
    assert "target@hcmut.edu.vn" in dash_resp.text

    # GET /admin/template.csv returns valid headers
    csv_tpl = client.get("/admin/template.csv")
    assert csv_tpl.status_code == 200
    csv_reader = list(csv.reader(io.StringIO(csv_tpl.text)))
    assert csv_reader[0] == EXPECTED_HEADERS

    # GET /admin/template.xlsx returns valid headers
    xlsx_tpl = client.get("/admin/template.xlsx")
    assert xlsx_tpl.status_code == 200
    wb_tpl = load_workbook(io.BytesIO(xlsx_tpl.content))
    ws_tpl = wb_tpl.active
    xlsx_headers = [cell.value for cell in next(ws_tpl.iter_rows(min_row=1, max_row=1))]
    assert xlsx_headers == EXPECTED_HEADERS

    target_user = db_session.query(User).filter(User.email == "target@hcmut.edu.vn").one()
    v_before = target_user.schedule_version

    # POST /admin/import with CSV (including Sunday '8')
    csv_buf = io.StringIO()
    writer = csv.writer(csv_buf)
    writer.writerow(EXPECTED_HEADERS)
    writer.writerow(
        [
            "target@hcmut.edu.vn",
            "20261",
            "CO3001",
            "Software Engineering",
            "H6-401",
            "L01",
            "Prof. Tran",
            "3.0",
            "2",
            "4 - 5",
            "09:00",
            "10:50",
            "35|36|37",
        ]
    )
    import_csv = client.post(
        "/admin/import",
        files={"file": ("import.csv", csv_buf.getvalue().encode("utf-8"), "text/csv")},
    )
    assert import_csv.status_code == 200, import_csv.text

    db_session.expire_all()
    target_user = db_session.query(User).filter(User.email == "target@hcmut.edu.vn").one()
    assert target_user.schedule_version > v_before
    v_after_csv = target_user.schedule_version

    # POST /admin/import with XLSX (Sunday 'CN')
    wb = Workbook()
    ws = wb.active
    ws.append(EXPECTED_HEADERS)
    ws.append(
        [
            "target@hcmut.edu.vn",
            "20261",
            "CO3099",
            "Capstone Seminar",
            "H1-105",
            "L02",
            "Dr. Le",
            2.0,
            "CN",
            "7 - 8",
            "13:00",
            "14:50",
            "38,39",
        ]
    )
    xlsx_stream = io.BytesIO()
    wb.save(xlsx_stream)
    xlsx_stream.seek(0)

    import_xlsx = client.post(
        "/admin/import",
        files={
            "file": (
                "import.xlsx",
                xlsx_stream.getvalue(),
                "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
            )
        },
    )
    assert import_xlsx.status_code == 200, import_xlsx.text

    db_session.expire_all()
    target_user = db_session.query(User).filter(User.email == "target@hcmut.edu.vn").one()
    assert target_user.schedule_version > v_after_csv

    imported = (
        db_session.query(Schedule)
        .filter(
            Schedule.user_id == target_user.id,
            Schedule.source == "admin_import",
        )
        .all()
    )
    assert len(imported) == 2
    by_code = {s.course_code: s for s in imported}
    assert by_code["CO3001"].iso_weekday == 1
    assert json.loads(by_code["CO3001"].specific_weeks_json) == [35, 36, 37]
    assert by_code["CO3099"].iso_weekday == 7
    assert json.loads(by_code["CO3099"].specific_weeks_json) == [38, 39]
