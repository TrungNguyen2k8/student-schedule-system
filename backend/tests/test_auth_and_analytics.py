import uuid

from app.models import UniqueLoginEmail, User


def test_register_login_bcrypt_and_unique_email_analytics(client, db_session):
    # Register user 1
    reg_resp = client.post(
        "/api/auth/register",
        json={
            "email": "alice@hcmut.edu.vn",
            "username": "alice",
            "password": "Password@123",
            "device_id": "device-A",
        },
    )
    assert reg_resp.status_code == 201, reg_resp.text
    reg_data = reg_resp.json()
    assert reg_data["token_type"] == "bearer"
    assert reg_data["access_token"]
    assert reg_data["user"]["email"] == "alice@hcmut.edu.vn"
    assert reg_data["user"]["role"] == "student"

    # Verify bcrypt hash in DB is not plaintext
    alice = db_session.query(User).filter(User.email == "alice@hcmut.edu.vn").one()
    assert alice.password_hash != "Password@123"
    assert alice.password_hash.startswith(("$2b$", "$2a$", "$2y$"))

    # Student cannot use SSO /api/auth/login -> 403
    student_sso = client.post(
        "/api/auth/login",
        json={
            "identifier": "alice@hcmut.edu.vn",
            "password": "Password@123",
            "device_id": "device-A",
        },
    )
    assert student_sso.status_code == 403
    assert (
        student_sso.json()["detail"]
        == "SSO sign-in is restricted to Admin and Contributor accounts."
    )

    # Promote alice to contributor to verify SSO login, wrong password (401), and analytics
    alice.role = "contributor"
    db_session.commit()

    # Wrong password on privileged account -> 401
    bad_login = client.post(
        "/api/auth/login",
        json={
            "identifier": "alice@hcmut.edu.vn",
            "password": "WrongPassword",
            "device_id": "device-A",
        },
    )
    assert bad_login.status_code == 401

    # Register records login #1; login 2 more times -> total 3 for same email
    for _ in range(2):
        ok_login = client.post(
            "/api/auth/login",
            json={
                "identifier": "alice@hcmut.edu.vn",
                "password": "Password@123",
                "device_id": "device-A",
            },
        )
        assert ok_login.status_code == 200, ok_login.text

    alice_rows = (
        db_session.query(UniqueLoginEmail)
        .filter(UniqueLoginEmail.email == "alice@hcmut.edu.vn")
        .all()
    )
    assert len(alice_rows) == 1
    assert alice_rows[0].login_count == 3
    assert alice_rows[0].last_device_id == "device-A"

    # Second account on same device_id -> UniqueLoginEmail has 2 distinct rows
    reg2_resp = client.post(
        "/api/auth/register",
        json={
            "email": "bob@hcmut.edu.vn",
            "username": "bob",
            "password": "Password@456",
            "device_id": "device-A",
        },
    )
    assert reg2_resp.status_code == 201, reg2_resp.text

    all_unique = db_session.query(UniqueLoginEmail).all()
    assert len(all_unique) == 2
    assert {r.email for r in all_unique} == {
        "alice@hcmut.edu.vn",
        "bob@hcmut.edu.vn",
    }

    # Verify /api/auth/me with Bearer token
    me_resp = client.get(
        "/api/auth/me",
        headers={"Authorization": f"Bearer {reg_data['access_token']}"},
    )
    assert me_resp.status_code == 200
    assert me_resp.json()["email"] == "alice@hcmut.edu.vn"


def test_offline_dirty_sync_and_version_check(client):
    reg_resp = client.post(
        "/api/auth/register",
        json={
            "email": "syncuser@hcmut.edu.vn",
            "username": "syncuser",
            "password": "Password@123",
        },
    )
    assert reg_resp.status_code == 201
    token = reg_resp.json()["access_token"]
    initial_version = reg_resp.json()["user"]["schedule_version"]
    headers = {"Authorization": f"Bearer {token}"}

    # Clean sync at current version -> changed=False, schedules=None
    clean_sync = client.post(
        "/api/schedules/sync",
        headers=headers,
        json={
            "client_schedule_version": initial_version,
            "run_mybk_scrape": False,
            "dirty_changes": [],
        },
    )
    assert clean_sync.status_code == 200, clean_sync.text
    clean_body = clean_sync.json()
    assert clean_body["changed"] is False
    assert clean_body["schedules"] is None
    assert clean_body["schedule_version"] == initial_version

    # Offline dirty upsert
    course_id = str(uuid.uuid4())
    dirty_sync = client.post(
        "/api/schedules/sync",
        headers=headers,
        json={
            "client_schedule_version": initial_version,
            "run_mybk_scrape": False,
            "dirty_changes": [
                {
                    "id": course_id,
                    "action": "upsert",
                    "data": {
                        "source": "manual",
                        "semester": "20261",
                        "course_code": "CS101",
                        "subject_name": "Intro CS",
                        "room": "H1-102",
                        "campus": "BK-CS2",
                        "group_section": "L01",
                        "instructor": "Dr. A",
                        "credits": 3.0,
                        "iso_weekday": 2,
                        "period_range": "2 - 3",
                        "start_time": "07:00",
                        "end_time": "08:50",
                        "specific_weeks": [35, 36, 37],
                        "color_hex": "#3B82F6",
                        "reminder_enabled": True,
                        "reminder_lead_minutes": 45,
                    },
                }
            ],
        },
    )
    assert dirty_sync.status_code == 200, dirty_sync.text
    dirty_body = dirty_sync.json()
    assert dirty_body["changed"] is True
    assert dirty_body["schedule_version"] > initial_version
    assert len(dirty_body["schedules"]) == 1
    assert dirty_body["schedules"][0]["id"] == course_id
    assert dirty_body["schedules"][0]["reminder_lead_minutes"] == 45

    new_version = dirty_body["schedule_version"]

    # Outdated client version -> changed=True returns full schedules
    stale_sync = client.post(
        "/api/schedules/sync",
        headers=headers,
        json={
            "client_schedule_version": initial_version,
            "run_mybk_scrape": False,
            "dirty_changes": [],
        },
    )
    assert stale_sync.status_code == 200
    assert stale_sync.json()["changed"] is True
    assert len(stale_sync.json()["schedules"]) == 1

    # Up-to-date client version -> changed=False
    up_to_date = client.post(
        "/api/schedules/sync",
        headers=headers,
        json={
            "client_schedule_version": new_version,
            "run_mybk_scrape": False,
            "dirty_changes": [],
        },
    )
    assert up_to_date.status_code == 200
    assert up_to_date.json()["changed"] is False
    assert up_to_date.json()["schedules"] is None

    # Dirty delete
    del_sync = client.post(
        "/api/schedules/sync",
        headers=headers,
        json={
            "client_schedule_version": new_version,
            "run_mybk_scrape": False,
            "dirty_changes": [{"id": course_id, "action": "delete"}],
        },
    )
    assert del_sync.status_code == 200
    assert del_sync.json()["changed"] is True
    assert del_sync.json()["schedule_version"] > new_version
    assert del_sync.json()["schedules"] == []


def test_change_password(client, db_session):
    reg_resp = client.post(
        "/api/auth/register",
        json={
            "email": "pwuser@hcmut.edu.vn",
            "username": "pwuser",
            "password": "OldPassword@123",
        },
    )
    assert reg_resp.status_code == 201, reg_resp.text
    token = reg_resp.json()["access_token"]
    headers = {"Authorization": f"Bearer {token}"}

    # Wrong current password -> 400
    wrong_resp = client.post(
        "/api/auth/change-password",
        headers=headers,
        json={
            "current_password": "WrongPassword",
            "new_password": "NewPassword@456",
        },
    )
    assert wrong_resp.status_code == 400

    # Same new password as current -> 400
    same_resp = client.post(
        "/api/auth/change-password",
        headers=headers,
        json={
            "current_password": "OldPassword@123",
            "new_password": "OldPassword@123",
        },
    )
    assert same_resp.status_code == 400

    # Valid password change -> 200 + new token + DB hash updated
    ok_resp = client.post(
        "/api/auth/change-password",
        headers=headers,
        json={
            "current_password": "OldPassword@123",
            "new_password": "NewPassword@456",
        },
    )
    assert ok_resp.status_code == 200, ok_resp.text
    ok_data = ok_resp.json()
    assert ok_data["access_token"]
    assert ok_data["user"]["email"] == "pwuser@hcmut.edu.vn"

    db_session.expire_all()
    pwuser = db_session.query(User).filter(User.email == "pwuser@hcmut.edu.vn").one()
    assert pwuser.password_hash.startswith(("$2b$", "$2a$", "$2y$"))
    pwuser.role = "contributor"
    db_session.commit()

    # Old password rejected, new password accepted
    old_login = client.post(
        "/api/auth/login",
        json={"identifier": "pwuser@hcmut.edu.vn", "password": "OldPassword@123"},
    )
    assert old_login.status_code == 401

    new_login = client.post(
        "/api/auth/login",
        json={"identifier": "pwuser@hcmut.edu.vn", "password": "NewPassword@456"},
    )
    assert new_login.status_code == 200, new_login.text
