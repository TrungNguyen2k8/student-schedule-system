"""Authentication and HCMUT MyBK credential linking endpoints."""

from __future__ import annotations

from dataclasses import asdict, is_dataclass

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import func, or_
from sqlalchemy.orm import Session

from app.database import get_db
from app.models import User
from app.schemas import (
    AuthResponse,
    ChangePasswordIn,
    HcmutLinkIn,
    HcmutLinkResponse,
    LoginIn,
    RegisterIn,
    UserOut,
)
from app.security import (
    create_access_token,
    encrypt_secret,
    get_current_user,
    hash_password,
    record_unique_login_email,
    verify_password,
)

router = APIRouter(prefix="/api/auth", tags=["auth"])


@router.post("/register", response_model=AuthResponse, status_code=status.HTTP_201_CREATED)
def register(payload: RegisterIn, db: Session = Depends(get_db)) -> AuthResponse:
    """Register a new student account, record unique login email, and return JWT."""
    email = payload.email.strip().lower()
    username = payload.username.strip()

    existing = (
        db.query(User)
        .filter(or_(func.lower(User.email) == email, User.username == username))
        .first()
    )
    if existing is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Email or username already registered",
        )

    user = User(
        email=email,
        username=username,
        password_hash=hash_password(payload.password),
        role="student",
    )
    db.add(user)
    db.flush()

    record_unique_login_email(db, user.email, payload.device_id)
    db.commit()
    db.refresh(user)

    token = create_access_token(user.id, user.role)
    return AuthResponse(access_token=token, user=UserOut.model_validate(user))


@router.post("/login", response_model=AuthResponse, status_code=status.HTTP_200_OK)
def login(payload: LoginIn, db: Session = Depends(get_db)) -> AuthResponse:
    """Authenticate by email or username, record unique login email, and return JWT."""
    identifier = payload.identifier.strip()
    user = (
        db.query(User)
        .filter(
            or_(
                func.lower(User.email) == identifier.lower(),
                User.username == identifier,
            )
        )
        .first()
    )
    if user is None or not verify_password(payload.password, user.password_hash):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid email/username or password",
        )

    record_unique_login_email(db, user.email, payload.device_id)
    db.commit()
    db.refresh(user)

    token = create_access_token(user.id, user.role)
    return AuthResponse(access_token=token, user=UserOut.model_validate(user))


@router.get("/me", response_model=UserOut)
def get_me(current_user: User = Depends(get_current_user)) -> UserOut:
    """Return the authenticated user's profile."""
    return UserOut.model_validate(current_user)


@router.post("/change-password", response_model=AuthResponse, status_code=status.HTTP_200_OK)
def change_password(
    payload: ChangePasswordIn,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> AuthResponse:
    """Verify current password, update bcrypt hash, and return a fresh JWT."""
    if not verify_password(payload.current_password, current_user.password_hash):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Current password is incorrect",
        )
    if payload.current_password == payload.new_password:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="New password must be different from current password",
        )
    current_user.password_hash = hash_password(payload.new_password)
    db.commit()
    db.refresh(current_user)
    token = create_access_token(current_user.id, current_user.role)
    return AuthResponse(access_token=token, user=UserOut.model_validate(current_user))


@router.put("/hcmut-credentials", response_model=HcmutLinkResponse)
def link_hcmut_credentials(
    payload: HcmutLinkIn,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> HcmutLinkResponse:
    """Store Fernet-encrypted HCMUT credentials and optionally trigger a MyBK sync."""
    current_user.hcmut_username = payload.hcmut_username.strip()
    current_user.hcmut_password_enc = encrypt_secret(payload.hcmut_password)
    if payload.hcmut_semester is not None:
        current_user.hcmut_semester = payload.hcmut_semester.strip() or None

    db.commit()
    db.refresh(current_user)

    sync_result: dict | None = None
    if payload.sync_now:
        try:
            from app.scraper.snapshot import sync_user_from_mybk

            res = sync_user_from_mybk(db, current_user)
            if is_dataclass(res):
                sync_result = asdict(res)
            elif isinstance(res, dict):
                sync_result = res
            else:
                sync_result = {
                    "changed": getattr(res, "changed", False),
                    "courses_count": getattr(res, "courses_count", 0),
                    "snapshot_hash": getattr(res, "snapshot_hash", ""),
                    "snapshot_path": getattr(res, "snapshot_path", ""),
                    "semester": getattr(res, "semester", None),
                    "error": getattr(res, "error", None),
                }
        except Exception as exc:
            sync_result = {
                "changed": False,
                "courses_count": 0,
                "snapshot_hash": "",
                "snapshot_path": "",
                "semester": current_user.hcmut_semester,
                "error": str(exc),
            }
        db.refresh(current_user)

    return HcmutLinkResponse(
        user=UserOut.model_validate(current_user),
        sync_result=sync_result,
    )


@router.delete("/hcmut-credentials", response_model=UserOut)
def unlink_hcmut_credentials(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> UserOut:
    """Remove stored HCMUT credentials from the user's account."""
    current_user.hcmut_username = None
    current_user.hcmut_password_enc = None
    current_user.hcmut_semester = None
    db.commit()
    db.refresh(current_user)
    return UserOut.model_validate(current_user)
