import os
import shutil
import tempfile
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

_TEST_TMP_ROOT = Path(tempfile.mkdtemp(prefix="student_sched_test_"))
_TEST_DB_PATH = _TEST_TMP_ROOT / "test_schedule.db"
_TEST_SNAPSHOTS_DIR = _TEST_TMP_ROOT / "snapshots"
_TEST_SNAPSHOTS_DIR.mkdir(parents=True, exist_ok=True)

os.environ.setdefault("DATABASE_URL", f"sqlite:///{_TEST_DB_PATH.as_posix()}")
os.environ.setdefault("SNAPSHOTS_DIR", str(_TEST_SNAPSHOTS_DIR))
os.environ.setdefault("ADMIN_EMAIL", "admin@schedule.local")
os.environ.setdefault("ADMIN_PASSWORD", "Admin@123456")

from app.config import settings  # noqa: E402
from app.database import Base, SessionLocal, engine  # noqa: E402
from app.main import app  # noqa: E402


@pytest.fixture()
def snapshots_dir(tmp_path, monkeypatch):
    snap_dir = tmp_path / "snapshots"
    snap_dir.mkdir(parents=True, exist_ok=True)
    monkeypatch.setattr(settings, "SNAPSHOTS_DIR", str(snap_dir))
    return snap_dir


@pytest.fixture()
def client(snapshots_dir):
    Base.metadata.drop_all(bind=engine)
    Base.metadata.create_all(bind=engine)
    with TestClient(app) as test_client:
        yield test_client


@pytest.fixture()
def db_session(client):
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()
