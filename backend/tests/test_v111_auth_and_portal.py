from __future__ import annotations

import datetime
from urllib.parse import parse_qs, urlparse

from sqlalchemy import create_engine, text

from app.config import settings
from app.database import init_db
from app.models import DemoSchedule, Schedule, UniqueLoginEmail, User, WebLoginCode
from app.routers import auth as auth_router
from app.security import derive_unique_username, hash_password


def _login_admin(client) -> str:
    resp = client.post(
        "/api/auth/login",
        json={
            "identifier": settings.ADMIN_EMAIL,
            "password": settings.ADMIN_PASSWORD,
        },
    )
    assert resp.status_code == 200, resp.text
    return resp.json()["access_token"]


def test_init_db_migrates_legacy_users_table_idempotently(tmp_path):
    legacy_db = tmp_path / "legacy_v110.db"
    eng = create_engine(f"sqlite:///{legacy_db.as_posix()}", future=True)
    with eng.begin() as conn:
        conn.execute(
            text(
                """
                CREATE TABLE users (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    email VARCHAR(255) NOT NULL UNIQUE,
                    username VARCHAR(100) NOT NULL UNIQUE,
                    password_hash VARCHAR(255) NOT NULL,
                    role VARCHAR(20) NOT NULL DEFAULT 'student',
                    hcmut_username VARCHAR(120),
                    hcmut_password_enc TEXT,
                    hcmut_semester VARCHAR(20),
                    demo_enabled BOOLEAN NOT NULL DEFAULT 0,
                    demo_semester VARCHAR(20),
                    demo_filename VARCHAR(255),
                    schedule_version INTEGER NOT NULL DEFAULT 1,
                    last_sync_at DATETIME,
                    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
                    updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """
            )
        )
        conn.execute(
            text(
                """
                INSERT INTO users (email, username, password_hash, role)
                VALUES ('legacy@hcmut.edu.vn', 'legacy', 'hash', 'student')
                """
            )
        )

    # Run twice to confirm idempotency
    init_db(eng)
    init_db(eng)

    with eng.begin() as conn:
        user_cols = {
            row[1] for row in conn.execute(text("PRAGMA table_info(users)")).fetchall()
        }
        assert {
            "full_name",
            "avatar_url",
            "auth_provider",
            "google_sub",
            "demo_show_badge",
        }.issubset(user_cols)

        indexes = {
            row[1] for row in conn.execute(text("PRAGMA index_list(users)")).fetchall()
        }
        assert "ix_users_google_sub" in indexes

        tables = {
            row[0]
            for row in conn.execute(
                text("SELECT name FROM sqlite_master WHERE type='table'")
            ).fetchall()
        }
        assert "web_login_codes" in tables
    eng.dispose()


def test_derive_unique_username_handles_collisions_and_sanitization(
    client, db_session
):
    u1 = User(
        email="nguyen.van+1@hcmut.edu.vn",
        username=derive_unique_username(db_session, "nguyen.van+1@hcmut.edu.vn"),
        password_hash=hash_password("Pass@123"),
        role="student",
    )
    assert u1.username == "nguyen.van_1"
    db_session.add(u1)
    db_session.commit()

    second_username = derive_unique_username(db_session, "nguyen.van+1@gmail.com")
    assert second_username == "nguyen.van_1_2"

    u2 = User(
        email="nguyen.van+1@gmail.com",
        username=second_username,
        password_hash=hash_password("Pass@123"),
        role="student",
    )
    db_session.add(u2)
    db_session.commit()

    third_username = derive_unique_username(db_session, "nguyen.van_1@yahoo.com")
    assert third_username == "nguyen.van_1_3"


def test_sso_restriction_and_contributor_management(client, db_session):
    admin_token = _login_admin(client)
    admin_headers = {"Authorization": f"Bearer {admin_token}"}

    # Register student
    reg = client.post(
        "/api/auth/register",
        json={
            "email": "stud_sso@hcmut.edu.vn",
            "username": "stud_sso",
            "password": "Password@123",
        },
    )
    assert reg.status_code == 201
    stud_id = reg.json()["user"]["id"]
    stud_token = reg.json()["access_token"]
    stud_headers = {"Authorization": f"Bearer {stud_token}"}

    # Student blocked from SSO /api/auth/login -> 403
    sso_resp = client.post(
        "/api/auth/login",
        json={"identifier": "stud_sso@hcmut.edu.vn", "password": "Password@123"},
    )
    assert sso_resp.status_code == 403
    assert (
        sso_resp.json()["detail"]
        == "SSO sign-in is restricted to Admin and Contributor accounts."
    )

    # Student blocked from admin-only contributor endpoints -> 403
    assert (
        client.post(
            "/admin/contributors",
            headers=stud_headers,
            json={
                "email": "newc@hcmut.edu.vn",
                "full_name": "New Contrib",
                "password": "Password@123",
            },
        ).status_code
        == 403
    )
    assert (
        client.post(
            f"/admin/users/{stud_id}/role",
            headers=stud_headers,
            json={"role": "contributor"},
        ).status_code
        == 403
    )

    # Admin creates a Contributor
    contrib_resp = client.post(
        "/admin/contributors",
        headers=admin_headers,
        json={
            "email": "contrib1@hcmut.edu.vn",
            "full_name": "Contributor One",
            "password": "ContribPassword@123",
        },
    )
    assert contrib_resp.status_code == 201, contrib_resp.text
    contrib_user = contrib_resp.json()["user"]
    assert contrib_user["role"] == "contributor"
    assert contrib_user["auth_provider"] == "sso"
    assert contrib_user["username"] == "contrib1"
    assert contrib_user["full_name"] == "Contributor One"

    # Contributor CAN log in via SSO /api/auth/login and /admin/login
    contrib_login = client.post(
        "/api/auth/login",
        json={
            "identifier": "contrib1@hcmut.edu.vn",
            "password": "ContribPassword@123",
            "device_id": "contrib-dev",
        },
    )
    assert contrib_login.status_code == 200, contrib_login.text
    contrib_token = contrib_login.json()["access_token"]
    contrib_headers = {"Authorization": f"Bearer {contrib_token}"}

    # Contributor STILL gets 403 on admin-only routes (/admin/contributors, /admin/users/{id}/role, /admin/template.csv, /admin/import)
    assert (
        client.post(
            "/admin/contributors",
            headers=contrib_headers,
            json={
                "email": "c2@hcmut.edu.vn",
                "full_name": "C2",
                "password": "Password@123",
            },
        ).status_code
        == 403
    )
    assert (
        client.post(
            f"/admin/users/{stud_id}/role",
            headers=contrib_headers,
            json={"role": "contributor"},
        ).status_code
        == 403
    )
    assert client.get("/admin/template.csv", headers=contrib_headers).status_code == 403
    assert (
        client.post(
            "/admin/import",
            headers=contrib_headers,
            files={"file": ("test.csv", b"user_email\n", "text/csv")},
        ).status_code
        == 403
    )

    # Admin promotes student -> contributor with new password, then demotes back
    promote_resp = client.post(
        f"/admin/users/{stud_id}/role",
        headers=admin_headers,
        json={"role": "contributor", "password": "Promoted@123"},
    )
    assert promote_resp.status_code == 200
    assert promote_resp.json()["user"]["role"] == "contributor"

    promoted_login = client.post(
        "/api/auth/login",
        json={"identifier": "stud_sso@hcmut.edu.vn", "password": "Promoted@123"},
    )
    assert promoted_login.status_code == 200

    # Admin cannot modify another admin's role
    admin_row = db_session.query(User).filter(User.role == "admin").first()
    assert (
        client.post(
            f"/admin/users/{admin_row.id}/role",
            headers=admin_headers,
            json={"role": "student"},
        ).status_code
        == 400
    )


def test_hcmut_login_and_profile_update_and_refresh(client, db_session):
    # Invalid domain rejected -> 422
    bad_domain = client.post(
        "/api/auth/hcmut-login",
        json={"email": "student@gmail.com", "full_name": "Nguyen Van A"},
    )
    assert bad_domain.status_code == 422

    # Valid @hcmut.edu.vn upserts user with auth_provider='hcmut' and has_hcmut_linked=True
    resp1 = client.post(
        "/api/auth/hcmut-login",
        json={
            "email": "2410123@hcmut.edu.vn",
            "full_name": "Nguyen Van An",
            "hcmut_username": "2410123",
            "device_id": "pixel-8",
        },
    )
    assert resp1.status_code == 200, resp1.text
    data1 = resp1.json()
    assert data1["token_type"] == "bearer"
    assert data1["user"]["email"] == "2410123@hcmut.edu.vn"
    assert data1["user"]["full_name"] == "Nguyen Van An"
    assert data1["user"]["auth_provider"] == "hcmut"
    assert data1["user"]["has_hcmut_linked"] is True
    assert data1["user"]["hcmut_username"] == "2410123"

    token = data1["access_token"]
    headers = {"Authorization": f"Bearer {token}"}

    # PATCH /api/auth/profile updates full_name & avatar_url
    patch_resp = client.patch(
        "/api/auth/profile",
        headers=headers,
        json={
            "full_name": "Nguyen Van An (Updated)",
            "avatar_url": "data:image/jpeg;base64,/9j/4AAQSkZJRg==",
        },
    )
    assert patch_resp.status_code == 200, patch_resp.text
    assert patch_resp.json()["full_name"] == "Nguyen Van An (Updated)"
    assert patch_resp.json()["avatar_url"].startswith("data:image/jpeg;base64,")

    # Invalid avatar URL rejected -> 422
    bad_avatar = client.patch(
        "/api/auth/profile",
        headers=headers,
        json={"avatar_url": "http://insecure.example.com/a.png"},
    )
    assert bad_avatar.status_code == 422

    # POST /api/auth/refresh reissues JWT
    refresh_resp = client.post("/api/auth/refresh", headers=headers)
    assert refresh_resp.status_code == 200
    assert refresh_resp.json()["access_token"]
    assert refresh_resp.json()["user"]["full_name"] == "Nguyen Van An (Updated)"

    # Unique login email recorded
    analytics = (
        db_session.query(UniqueLoginEmail)
        .filter(UniqueLoginEmail.email == "2410123@hcmut.edu.vn")
        .one()
    )
    assert analytics.login_count == 1
    assert analytics.last_device_id == "pixel-8"


def test_google_oauth_unconfigured_onboarding_and_returning_user(
    client, db_session, monkeypatch
):
    # 1. When GOOGLE_CLIENT_ID/SECRET are not set -> graceful redirect
    monkeypatch.setattr(settings, "GOOGLE_CLIENT_ID", "")
    monkeypatch.setattr(settings, "GOOGLE_CLIENT_SECRET", "")

    mob_unconf = client.get(
        "/api/auth/google/start?client=mobile", follow_redirects=False
    )
    assert mob_unconf.status_code == 302
    assert mob_unconf.headers["location"].startswith(
        "bkcal://auth/google?error=google_not_configured"
    )

    web_unconf = client.get(
        "/api/auth/google/start?client=web", follow_redirects=False
    )
    assert web_unconf.status_code == 303
    assert web_unconf.headers["location"].startswith("/login?error=")

    # 2. When configured -> mobile onboarding -> POST /api/auth/google/complete -> returning login
    monkeypatch.setattr(settings, "GOOGLE_CLIENT_ID", "test-client-id")
    monkeypatch.setattr(settings, "GOOGLE_CLIENT_SECRET", "test-client-secret")

    async def fake_exchange(code: str, redirect_uri: str):
        assert code == "auth-code-123"
        return {
            "sub": "google-sub-999",
            "email": "gstudent@gmail.com",
            "name": "Google Student",
            "picture": "https://lh3.googleusercontent.com/a/avatar",
        }

    monkeypatch.setattr(auth_router, "exchange_google_oauth_code", fake_exchange)

    start_resp = client.get(
        "/api/auth/google/start?client=mobile&device_id=mob-1",
        follow_redirects=False,
    )
    assert start_resp.status_code == 302
    auth_url = urlparse(start_resp.headers["location"])
    state_val = parse_qs(auth_url.query)["state"][0]

    cb_resp = client.get(
        f"/api/auth/google/callback?code=auth-code-123&state={state_val}",
        follow_redirects=False,
    )
    assert cb_resp.status_code == 302
    deep_link = urlparse(cb_resp.headers["location"])
    assert deep_link.scheme == "bkcal"
    qs = parse_qs(deep_link.query)
    assert qs["mode"] == ["onboarding"]
    pending_token = qs["pending_token"][0]

    complete_resp = client.post(
        "/api/auth/google/complete",
        json={"pending_token": pending_token, "full_name": "Confirmed Google Name"},
    )
    assert complete_resp.status_code == 200, complete_resp.text
    c_data = complete_resp.json()
    assert c_data["user"]["email"] == "gstudent@gmail.com"
    assert c_data["user"]["full_name"] == "Confirmed Google Name"
    assert c_data["user"]["auth_provider"] == "google"

    # Returning web user gets direct login + cookie + redirect to /portal
    web_start = client.get(
        "/api/auth/google/start?client=web", follow_redirects=False
    )
    web_state = parse_qs(urlparse(web_start.headers["location"]).query)["state"][0]
    web_cb = client.get(
        f"/api/auth/google/callback?code=auth-code-123&state={web_state}",
        follow_redirects=False,
    )
    assert web_cb.status_code == 303
    assert web_cb.headers["location"] == "/portal"
    assert "admin_token" in web_cb.cookies


def test_web_login_code_exchange_single_use_and_portal_login(client, db_session):
    hcmut = client.post(
        "/api/auth/hcmut-login",
        json={"email": "codeuser@hcmut.edu.vn", "full_name": "Code User"},
    )
    assert hcmut.status_code == 200
    token = hcmut.json()["access_token"]
    headers = {"Authorization": f"Bearer {token}"}

    # Generate 6-digit code
    code_resp = client.post("/api/auth/web-code", headers=headers)
    assert code_resp.status_code == 200, code_resp.text
    code_data = code_resp.json()
    code = code_data["code"]
    assert len(code) == 6 and code.isdigit()
    assert code_data["expires_in_seconds"] == 180

    # Exchange via HTML form POST /login/code sets cookie and redirects to /portal
    portal_login = client.post(
        "/login/code", data={"code": code}, follow_redirects=False
    )
    assert portal_login.status_code == 303
    assert portal_login.headers["location"] == "/portal"
    assert "admin_token" in portal_login.cookies

    # Reusing the same code fails -> 401
    reuse = client.post("/api/auth/web-code/exchange", json={"code": code})
    assert reuse.status_code == 401

    # Expired code fails -> 401
    code_resp2 = client.post("/api/auth/web-code", headers=headers)
    code2 = code_resp2.json()["code"]
    row = db_session.get(WebLoginCode, code2)
    row.expires_at = datetime.datetime.now(datetime.timezone.utc).replace(
        tzinfo=None
    ) - datetime.timedelta(seconds=10)
    db_session.commit()

    expired = client.post("/api/auth/web-code/exchange", json={"code": code2})
    assert expired.status_code == 401


def test_multi_user_excel_portal_isolation_and_show_demo_badge_toggle(
    client, db_session
):
    # Two separate students
    s1 = client.post(
        "/api/auth/hcmut-login",
        json={"email": "stu1@hcmut.edu.vn", "full_name": "Student One"},
    ).json()
    s2 = client.post(
        "/api/auth/hcmut-login",
        json={"email": "stu2@hcmut.edu.vn", "full_name": "Student Two"},
    ).json()

    h1 = {"Authorization": f"Bearer {s1['access_token']}"}
    h2 = {"Authorization": f"Bearer {s2['access_token']}"}

    entry_payload = [
        {
            "semester": "20262",
            "course_code": "CO1005",
            "subject_name": "Nhap mon dien toan",
            "room": "H1-101",
            "campus": "BK-CS2",
            "group_section": "L01",
            "instructor": "",
            "credits": 3.0,
            "iso_weekday": 1,
            "period_range": "2 - 3",
            "start_time": "07:00",
            "end_time": "08:50",
            "specific_weeks": [1, 2, 3],
            "color_hex": "#3B82F6",
        }
    ]

    # Student 1 confirms with show_demo_badge=True
    confirm1 = client.post(
        "/admin/demo/confirm",
        headers=h1,
        json={
            "semester": "20262",
            "filename": "s1_tkb.xlsx",
            "show_demo_badge": True,
            "entries": entry_payload,
        },
    )
    assert confirm1.status_code == 200, confirm1.text
    assert confirm1.json()["show_demo_badge"] is True
    assert confirm1.json()["demo_enabled"] is True

    # Student 1 sees source='demo' in /api/schedules; Student 2 sees []
    list1 = client.get("/api/schedules", headers=h1).json()["schedules"]
    assert len(list1) == 1
    assert list1[0]["source"] == "demo"
    assert client.get("/api/schedules", headers=h2).json()["schedules"] == []

    # Student 1 toggles show_demo_badge -> False (moves to schedules with source='web_import')
    badge_off = client.post(
        "/admin/demo/badge",
        headers=h1,
        json={"show_demo_badge": False},
    )
    assert badge_off.status_code == 200, badge_off.text
    assert badge_off.json()["show_demo_badge"] is False
    assert badge_off.json()["entries_count"] == 1
    assert (
        db_session.query(DemoSchedule)
        .filter(DemoSchedule.user_id == s1["user"]["id"])
        .count()
        == 0
    )
    assert (
        db_session.query(Schedule)
        .filter(
            Schedule.user_id == s1["user"]["id"],
            Schedule.source == "web_import",
        )
        .count()
        == 1
    )

    list1_normal = client.get("/api/schedules", headers=h1).json()["schedules"]
    assert len(list1_normal) == 1
    assert list1_normal[0]["source"] == "web_import"
    assert list1_normal[0]["reminder_enabled"] is True

    # Student 1 toggles demo_enabled -> False: web_import rows hidden from /api/schedules
    toggle_off = client.post(
        "/admin/demo/toggle", headers=h1, json={"enabled": False}
    )
    assert toggle_off.status_code == 200
    assert client.get("/api/schedules", headers=h1).json()["schedules"] == []

    # Toggle back ON -> visible again
    toggle_on = client.post(
        "/admin/demo/toggle", headers=h1, json={"enabled": True}
    )
    assert toggle_on.status_code == 200
    assert len(client.get("/api/schedules", headers=h1).json()["schedules"]) == 1

    # Toggle show_demo_badge -> True moves rows back to demo_schedules
    badge_on = client.post(
        "/admin/demo/badge",
        headers=h1,
        json={"show_demo_badge": True},
    )
    assert badge_on.status_code == 200
    assert badge_on.json()["show_demo_badge"] is True
    assert client.get("/api/schedules", headers=h1).json()["schedules"][0]["source"] == "demo"

    # Portal HTML routes: / redirects appropriately, /portal hides admin sections for student
    client.cookies.set("admin_token", s1["access_token"])
    root_logged = client.get("/", follow_redirects=False)
    assert root_logged.status_code == 303
    assert root_logged.headers["location"] == "/portal"

    portal_html = client.get("/portal")
    assert portal_html.status_code == 200
    assert "Excel Timetable Manager" in portal_html.text
    assert "Total Registered Accounts" not in portal_html.text

    logout_resp = client.post("/logout", follow_redirects=False)
    assert logout_resp.status_code == 303
    assert logout_resp.headers["location"] == "/login"


def test_portal_sidebar_contributor_readonly_analytics_and_user_deletion(
    client, db_session
):
    from app.models import SyncLog

    admin_token = _login_admin(client)
    admin_headers = {"Authorization": f"Bearer {admin_token}"}

    # Create a student via HCMUT login (records UniqueLoginEmail row too)
    stu = client.post(
        "/api/auth/hcmut-login",
        json={
            "email": "delete.me@hcmut.edu.vn",
            "full_name": "Delete Me",
            "hcmut_username": "deleteme",
            "device_id": "test-dev",
        },
    )
    assert stu.status_code == 200
    stu_data = stu.json()
    stu_id = stu_data["user"]["id"]
    stu_token = stu_data["access_token"]
    stu_headers = {"Authorization": f"Bearer {stu_token}"}

    # Seed Schedule, DemoSchedule, SyncLog, and WebLoginCode for the student
    db_session.add(
        Schedule(
            id="sched-del-1",
            user_id=stu_id,
            source="manual",
            semester="20262",
            course_code="CO1001",
            subject_name="Intro CS",
            iso_weekday=1,
            start_time="07:00",
            end_time="08:50",
            specific_weeks_json="[1]",
        )
    )
    db_session.add(
        DemoSchedule(
            user_id=stu_id,
            semester="20262",
            course_code="CO1002",
            subject_name="Demo CS",
            iso_weekday=2,
            start_time="09:00",
            end_time="10:50",
            specific_weeks_json="[1]",
        )
    )
    db_session.add(
        SyncLog(
            user_id=stu_id,
            snapshot_hash="abc",
            changed=True,
            courses_count=1,
            status="ok",
        )
    )
    db_session.add(
        WebLoginCode(
            code="654321",
            user_id=stu_id,
            expires_at=datetime.datetime.now(datetime.timezone.utc).replace(
                tzinfo=None
            )
            + datetime.timedelta(minutes=3),
        )
    )
    db_session.commit()

    # Create a contributor
    contrib_resp = client.post(
        "/admin/contributors",
        headers=admin_headers,
        json={
            "email": "viewer@hcmut.edu.vn",
            "full_name": "Viewer Contributor",
            "password": "ViewerPassword@123",
        },
    )
    assert contrib_resp.status_code == 201
    contrib_login = client.post(
        "/api/auth/login",
        json={
            "identifier": "viewer@hcmut.edu.vn",
            "password": "ViewerPassword@123",
        },
    )
    assert contrib_login.status_code == 200
    contrib_token = contrib_login.json()["access_token"]
    contrib_headers = {"Authorization": f"Bearer {contrib_token}"}

    # 1. Static assets served with expected theme, sidebar, and i18n markers
    portal_js = client.get("/static/portal_ui.js")
    assert portal_js.status_code == 200
    assert "BKCalI18n" in portal_js.text
    assert "bkcal_theme" in portal_js.text

    admin_css = client.get("/static/admin.css")
    assert admin_css.status_code == 200
    assert '[data-theme="dark"]' in admin_css.text
    assert ".portal-sidebar" in admin_css.text

    # 2. Student sees sidebar + schedule tab ONLY (no analytics tab or data)
    client.cookies.set("admin_token", stu_token)
    stu_portal = client.get("/portal")
    assert stu_portal.status_code == 200
    assert "portal-sidebar" in stu_portal.text
    assert 'data-nav-tab="schedule"' in stu_portal.text
    assert 'data-nav-tab="analytics"' not in stu_portal.text
    assert 'id="panel-analytics"' not in stu_portal.text
    assert "Total Registered Accounts" not in stu_portal.text
    assert "delete.me@hcmut.edu.vn" in stu_portal.text  # user card email

    # Student gets 403 on DELETE /admin/users/{id}
    assert (
        client.delete(f"/admin/users/{stu_id}", headers=stu_headers).status_code == 403
    )

    # 3. Contributor sees read-only analytics & user tables in /portal
    client.cookies.set("admin_token", contrib_token)
    contrib_portal = client.get("/portal")
    assert contrib_portal.status_code == 200
    assert 'data-nav-tab="analytics"' in contrib_portal.text
    assert 'data-nav-tab="schedule"' in contrib_portal.text
    assert 'id="panel-analytics"' in contrib_portal.text
    assert "Total Registered Accounts" in contrib_portal.text
    assert "Unique Logged-in Emails" in contrib_portal.text
    assert "delete.me@hcmut.edu.vn" in contrib_portal.text
    assert 'data-is-admin="false"' in contrib_portal.text
    assert 'id="contributor-manager"' not in contrib_portal.text
    assert "btn-delete-user" not in contrib_portal.text
    assert "btn-toggle-role" not in contrib_portal.text
    assert "Legacy Bulk Schedule Import" not in contrib_portal.text

    # Contributor gets 403 on write endpoints
    assert (
        client.delete(f"/admin/users/{stu_id}", headers=contrib_headers).status_code
        == 403
    )
    assert (
        client.post(
            "/admin/contributors",
            headers=contrib_headers,
            json={
                "email": "blocked@hcmut.edu.vn",
                "full_name": "Blocked",
                "password": "Password@123",
            },
        ).status_code
        == 403
    )
    assert (
        client.post(
            f"/admin/users/{stu_id}/role",
            headers=contrib_headers,
            json={"role": "contributor"},
        ).status_code
        == 403
    )

    # 4. Admin sees full actions in /portal
    client.cookies.set("admin_token", admin_token)
    admin_portal = client.get("/portal")
    assert admin_portal.status_code == 200
    assert 'data-is-admin="true"' in admin_portal.text
    assert "btn-delete-user" in admin_portal.text
    assert "btn-toggle-role" in admin_portal.text
    assert 'id="contributor-manager"' in admin_portal.text

    # 5. Admin user deletion guards (404, 400 self-delete, 403 deleting another admin)
    assert (
        client.delete("/admin/users/999999", headers=admin_headers).status_code == 404
    )

    admin_row = db_session.query(User).filter(User.role == "admin").one()
    self_del = client.delete(
        f"/admin/users/{admin_row.id}", headers=admin_headers
    )
    assert self_del.status_code == 400
    assert self_del.json()["detail"] == "Cannot delete your own account."

    other_admin = User(
        email="other.admin@schedule.local",
        username="other_admin",
        password_hash=hash_password("Admin@123456"),
        role="admin",
        full_name="Other Admin",
        auth_provider="sso",
    )
    db_session.add(other_admin)
    db_session.commit()
    db_session.refresh(other_admin)

    admin_del = client.delete(
        f"/admin/users/{other_admin.id}", headers=admin_headers
    )
    assert admin_del.status_code == 403
    assert admin_del.json()["detail"] == "Cannot delete an administrator account."

    # 6. Admin DELETE /admin/users/{stu_id} removes User + cascading rows + UniqueLoginEmail
    assert (
        db_session.query(UniqueLoginEmail)
        .filter(UniqueLoginEmail.email == "delete.me@hcmut.edu.vn")
        .count()
        == 1
    )
    del_resp = client.delete(f"/admin/users/{stu_id}", headers=admin_headers)
    assert del_resp.status_code == 200, del_resp.text
    assert del_resp.json() == {
        "deleted": True,
        "user_id": stu_id,
        "email": "delete.me@hcmut.edu.vn",
    }

    db_session.expire_all()
    assert db_session.get(User, stu_id) is None
    assert (
        db_session.query(Schedule).filter(Schedule.user_id == stu_id).count() == 0
    )
    assert (
        db_session.query(DemoSchedule)
        .filter(DemoSchedule.user_id == stu_id)
        .count()
        == 0
    )
    assert db_session.query(SyncLog).filter(SyncLog.user_id == stu_id).count() == 0
    assert (
        db_session.query(WebLoginCode)
        .filter(WebLoginCode.user_id == stu_id)
        .count()
        == 0
    )
    assert (
        db_session.query(UniqueLoginEmail)
        .filter(UniqueLoginEmail.email == "delete.me@hcmut.edu.vn")
        .count()
        == 0
    )
