import json
import uuid

from sqlalchemy import create_engine, text

from app.database import migrate_sqlite_schema
from app.models import Schedule, SyncLog, User
from app.scraper.parser import EXAM_COLOR_HEX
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


def test_snapshot_sync_includes_exams_and_diffs_on_exam_change(
    db_session, snapshots_dir
):
    user = _make_user(db_session)

    class_rows = [
        [
            "20261",
            "EE2407",
            "Nguyên lý Tự luận",
            "3",
            "3",
            "CC01",
            "5",
            "8 - 9",
            "13:00 - 14:50",
            "B4-406",
            "BK-CS1",
            "35|36|37|",
        ],
    ]
    exam_rows_v1 = [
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
    ]
    exam_rows_v2 = [
        [
            "20261",
            "EE2407 - Nguyên lý Tự luận",
            "CC01_A_Ktr",
            "2026-10-12",
            "GK",
            "BK-CS1",
            "C5-402",
            "2",
            "09g00",
            "50",
            "2026-09-26 11:00",
        ],
    ]

    res1 = sync_user_from_mybk(
        db_session,
        user,
        snapshots_dir=snapshots_dir,
        scraper_fn=lambda u, p, s=None: ("20261", class_rows, exam_rows_v1),
    )
    db_session.refresh(user)
    assert res1.changed is True
    assert res1.courses_count == 2
    assert user.schedule_version == 2

    snap_data = json.loads(
        (snapshots_dir / f"schedules_{user.id}.json").read_text(encoding="utf-8")
    )
    assert len(snap_data["courses"]) == 1
    assert len(snap_data["exams"]) == 1

    exam_db = (
        db_session.query(Schedule)
        .filter(Schedule.user_id == user.id, Schedule.event_type == "exam")
        .one()
    )
    class_db = (
        db_session.query(Schedule)
        .filter(Schedule.user_id == user.id, Schedule.event_type == "class")
        .one()
    )
    assert exam_db.exam_type == "GK"
    assert exam_db.exact_date == "2026-10-12"
    assert exam_db.period_range == "50 + 15 min"
    assert exam_db.start_time == "09:00"
    assert exam_db.end_time == "10:05"
    assert exam_db.color_hex == EXAM_COLOR_HEX
    assert exam_db.reminder_enabled is True
    assert exam_db.reminder_lead_minutes == 60
    assert class_db.color_hex != EXAM_COLOR_HEX

    # Identical classes + exams -> unchanged
    res2 = sync_user_from_mybk(
        db_session,
        user,
        snapshots_dir=snapshots_dir,
        scraper_fn=lambda u, p, s=None: ("20261", class_rows, exam_rows_v1),
    )
    db_session.refresh(user)
    assert res2.changed is False
    assert user.schedule_version == 2

    # Changed exam room -> changed=True and version bumps to 3
    res3 = sync_user_from_mybk(
        db_session,
        user,
        snapshots_dir=snapshots_dir,
        scraper_fn=lambda u, p, s=None: ("20261", class_rows, exam_rows_v2),
    )
    db_session.refresh(user)
    assert res3.changed is True
    assert user.schedule_version == 3
    updated_exam = (
        db_session.query(Schedule)
        .filter(Schedule.user_id == user.id, Schedule.event_type == "exam")
        .one()
    )
    assert updated_exam.room == "C5-402"


def test_sqlite_migration_adds_exam_columns(tmp_path):
    legacy_db = tmp_path / "legacy.db"
    eng = create_engine(f"sqlite:///{legacy_db.as_posix()}", future=True)
    with eng.begin() as conn:
        conn.execute(
            text(
                """
                CREATE TABLE schedules (
                    id VARCHAR(36) PRIMARY KEY,
                    user_id INTEGER NOT NULL,
                    source VARCHAR(30) NOT NULL DEFAULT 'manual',
                    semester VARCHAR(20) NOT NULL DEFAULT '',
                    course_code VARCHAR(50) NOT NULL DEFAULT '',
                    subject_name VARCHAR(255) NOT NULL,
                    room VARCHAR(100) NOT NULL DEFAULT '',
                    campus VARCHAR(100) NOT NULL DEFAULT '',
                    group_section VARCHAR(50) NOT NULL DEFAULT '',
                    instructor VARCHAR(255) NOT NULL DEFAULT '',
                    credits FLOAT NOT NULL DEFAULT 0.0,
                    iso_weekday INTEGER NOT NULL,
                    period_range VARCHAR(50) NOT NULL DEFAULT '',
                    start_time VARCHAR(10) NOT NULL,
                    end_time VARCHAR(10) NOT NULL,
                    specific_weeks_json TEXT NOT NULL DEFAULT '[]',
                    color_hex VARCHAR(20) NOT NULL DEFAULT '#3B82F6',
                    reminder_enabled BOOLEAN NOT NULL DEFAULT 1,
                    reminder_lead_minutes INTEGER NOT NULL DEFAULT 60,
                    is_deleted BOOLEAN NOT NULL DEFAULT 0,
                    updated_at DATETIME NOT NULL
                )
                """
            )
        )
        conn.execute(
            text(
                """
                INSERT INTO schedules (id, user_id, subject_name, iso_weekday, start_time, end_time, updated_at)
                VALUES ('row-1', 1, 'Legacy Class', 1, '07:00', '08:50', '2026-09-01 00:00:00')
                """
            )
        )

    migrate_sqlite_schema(eng)

    with eng.begin() as conn:
        cols = {row[1] for row in conn.execute(text("PRAGMA table_info(schedules)")).fetchall()}
        assert {"event_type", "exam_type", "exact_date"}.issubset(cols)
        row = conn.execute(
            text("SELECT event_type, exam_type, exact_date FROM schedules WHERE id = 'row-1'")
        ).one()
        assert row[0] == "class"
        assert row[1] is None
        assert row[2] is None
    eng.dispose()
