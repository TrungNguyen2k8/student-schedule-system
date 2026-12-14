"""FastAPI application entrypoint with database initialization and admin seeding."""

from __future__ import annotations

from contextlib import asynccontextmanager
from pathlib import Path

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles

from app.config import settings
from app.database import SessionLocal, engine, init_db
from app.models import User
from app.routers.admin import portal_router, router as admin_router
from app.routers.auth import router as auth_router
from app.routers.schedules import router as schedules_router
from app.security import hash_password

APP_DIR = Path(__file__).resolve().parent
STATIC_DIR = APP_DIR / "static"


def seed_initial_admin() -> None:
    """Create the default administrator account if no admin user exists."""
    db = SessionLocal()
    try:
        admin_exists = db.query(User).filter(User.role == "admin").first() is not None
        if not admin_exists:
            admin_email = settings.ADMIN_EMAIL.strip().lower()
            admin_user = User(
                email=admin_email,
                username="admin",
                password_hash=hash_password(settings.ADMIN_PASSWORD),
                role="admin",
                full_name="Administrator",
                auth_provider="sso",
            )
            db.add(admin_user)
            db.commit()
    finally:
        db.close()


@asynccontextmanager
async def lifespan(_app: FastAPI):
    """Initialize SQLite schema and seed the default admin account on startup."""
    init_db(engine)
    seed_initial_admin()
    yield


STATIC_DIR.mkdir(parents=True, exist_ok=True)

app = FastAPI(
    title="Student Schedule System API",
    version="1.11.0",
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.mount("/static", StaticFiles(directory=str(STATIC_DIR)), name="static")

app.include_router(auth_router)
app.include_router(schedules_router)
app.include_router(portal_router)
app.include_router(admin_router)


@app.get("/health")
def health() -> dict[str, str]:
    """Liveness check endpoint."""
    return {"status": "ok"}
