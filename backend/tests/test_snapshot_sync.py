import json
import uuid

from app.models import Schedule, SyncLog, User
from app.scraper.snapshot import sync_user_from_mybk
from app.security import encrypt_secret, hash_password


def _make_user(db_session) -> User:
    user = User(
        email="snap_student@hcmut.edu.vn",
        username="snap_student",
        password_hash=hash_password("Secret@123"),
        role="student",
        hcmut_username="2410001",
        hcmut_password_enc=encrypt_secret("mybk_pass"),
        hcmut_semester="20261",
        schedule_version=1,
    )
    db_session.add(user)
    db_session.commit()
    db_session.refresh(user)
    return user


def test_snapshot_sync_preserves_manual_and_prefs_and_tracks_changes(
    db_session, snapshots_dir
):
    user = _make_user(db_session)

    # Add a manual course that must never be deleted by MyBK sync
    manual = Schedule(
        id=str(uuid.uuid4()),
        user_id=user.id,
        source="manual",
        semester="20261",
        course_code="MAN101",
        subject_name="Self Study Club",
        room="LIB-201",
        campus="BK-CS1",
        group_section="M1",
        instructor="Self",
        credits=0.0,
        iso_weekday=7,
        period_range="2 - 3",
        start_time="07:00",
        end_time="08:50",
        specific_weeks_json=json.dumps([35, 36]),
        color_hex="#10B981",
        reminder_enabled=False,
        reminder_lead_minutes=30,
    )
    # Pre-existing MyBK course with custom reminder prefs to verify preservation
    existing_mybk = Schedule(
        id=str(uuid.uuid4()),
        user_id=user.id,
        source="mybk",
        semester="20261",
        course_code="CO2003",
        subject_name="Data Structures",
        room="H6-301",
        campus="BK-CS2",
        group_section="L01",
        instructor="",
        credits=4.0,
        iso_weekday=1,
        period_range="4 - 5",
        start_time="09:00",
        end_time="10:50",
        specific_weeks_json=json.dumps([35, 36]),
        color_hex="#3B82F6",
        reminder_enabled=False,
        reminder_lead_minutes=25,
    )
    db_session.add_all([manual, existing_mybk])
    db_session.commit()

    scrape_v1 = [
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
        [
            "20261",
            "MT1007",
            "Linear Algebra",
            "3",
            "3",
            "CC09",
            "5",
            "4 - 5",
            "9:00 - 10:50",
            "B6-GDB6",
            "BK-CS1",
            "35|36|",
        ],
        [
            "20261",
            "CO2003",
            "Data Structures",
            "4",
            "4",
            "L01",
            "4",
            "7 - 8",
            "12:00 - 13:50",
            "H6-301",
            "BK-CS2",
            "35|36|",
        ],
    ]

    def scraper_v1(username, password, semester=None):
        assert username == "2410001"
        assert password == "mybk_pass"
        return ("20261", scrape_v1)

    res1 = sync_user_from_mybk(
        db_session, user, snapshots_dir=snapshots_dir, scraper_fn=scraper_v1
    )
    db_session.refresh(user)

    snap_file = snapshots_dir / f"schedules_{user.id}.json"
    assert snap_file.exists()
    assert res1.changed is True
    assert res1.courses_count == 3
    assert user.schedule_version == 2

    # Manual course preserved
    manual_rows = (
        db_session.query(Schedule)
        .filter(Schedule.user_id == user.id, Schedule.source == "manual")
        .all()
    )
    assert len(manual_rows) == 1
    assert manual_rows[0].course_code == "MAN101"

    # Per-subject reminder prefs preserved & shared color_hex for CO2003 vs distinct MT1007
    co_rows = (
        db_session.query(Schedule)
        .filter(
            Schedule.user_id == user.id,
            Schedule.source == "mybk",
            Schedule.course_code == "CO2003",
        )
        .all()
    )
    mt_row = (
        db_session.query(Schedule)
        .filter(
            Schedule.user_id == user.id,
            Schedule.source == "mybk",
            Schedule.course_code == "MT1007",
        )
        .one()
    )
    assert len(co_rows) == 2
    assert all(r.reminder_enabled is False and r.reminder_lead_minutes == 25 for r in co_rows)
    assert co_rows[0].color_hex == co_rows[1].color_hex
    assert co_rows[0].color_hex != mt_row.color_hex

    # Second identical scrape -> changed=False and version stays 2
    res2 = sync_user_from_mybk(
        db_session, user, snapshots_dir=snapshots_dir, scraper_fn=scraper_v1
    )
    db_session.refresh(user)
    assert res2.changed is False
    assert res2.snapshot_hash == res1.snapshot_hash
    assert user.schedule_version == 2

    # Third modified scrape (room change) -> changed=True and version increments to 3
    scrape_v2 = [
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
            "H1-101",
            "BK-CS2",
            "35|36|37|",
        ],
        [
            "20261",
            "MT1007",
            "Linear Algebra",
            "3",
            "3",
            "CC09",
            "5",
            "4 - 5",
            "9:00 - 10:50",
            "B6-GDB6",
            "BK-CS1",
            "35|36|",
        ],
    ]

    res3 = sync_user_from_mybk(
        db_session,
        user,
        snapshots_dir=snapshots_dir,
        scraper_fn=lambda u, p, semester=None: ("20261", scrape_v2),
    )
    db_session.refresh(user)
    assert res3.changed is True
    assert res3.snapshot_hash != res1.snapshot_hash
    assert user.schedule_version == 3

    co_row_updated = (
        db_session.query(Schedule)
        .filter(
            Schedule.user_id == user.id,
            Schedule.source == "mybk",
            Schedule.course_code == "CO2003",
        )
        .one()
    )
    assert co_row_updated.room == "H1-101"
    # Still preserved reminder prefs!
    assert co_row_updated.reminder_enabled is False
    assert co_row_updated.reminder_lead_minutes == 25

    logs = db_session.query(SyncLog).filter(SyncLog.user_id == user.id).all()
    assert len(logs) == 3
