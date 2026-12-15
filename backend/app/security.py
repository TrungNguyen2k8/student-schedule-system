"""Authentication, bcrypt hashing, JWT, Fernet encryption, and unique login tracking."""

from __future__ import annotations

import re
from datetime import datetime, timedelta, timezone
from typing import Any

import bcrypt
import jwt
from cryptography.fernet import Fernet, InvalidToken
from fastapi import Depends, HTTPException, Request, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import func
from sqlalchemy.dialects.sqlite import insert as sqlite_insert
from sqlalchemy.orm import Session

from app.config import settings
from app.database import get_db
from app.models import UniqueLoginEmail, User, utc_now

ALGORITHM = "HS256"
_bearer_scheme = HTTPBearer(auto_error=False)
_AVATAR_DATA_URL_RE = re.compile(
    r"^data:image/(jpeg|jpg|png|webp);base64,[A-Za-z0-9+/=]+$",
    re.IGNORECASE,
)
_USERNAME_SANITIZE_RE = re.compile(r"[^a-z0-9._-]+")


def hash_password(password: str) -> str:
    """Hash a plaintext password using bcrypt directly."""
    hashed = bcrypt.hashpw(password.encode("utf-8"), bcrypt.gensalt())
    return hashed.decode("utf-8")


def verify_password(plain_password: str, hashed_password: str) -> bool:
    """Verify a plaintext password against a stored bcrypt hash."""
    if not plain_password or not hashed_password:
        return False
    try:
        return bcrypt.checkpw(
            plain_password.encode("utf-8"),
            hashed_password.encode("utf-8"),
        )
    except ValueError:
        return False


def create_access_token(
    subject: int | str,
    role: str,
    expires_delta: timedelta | None = None,
) -> str:
    """Create a signed HS256 JWT access token."""
    now = datetime.now(timezone.utc)
    expire = now + (
        expires_delta
        if expires_delta is not None
        else timedelta(minutes=settings.ACCESS_TOKEN_EXPIRE_MINUTES)
    )
    payload = {
        "sub": str(subject),
        "role": role,
        "iat": int(now.timestamp()),
        "exp": int(expire.timestamp()),
    }
    token = jwt.encode(payload, settings.SECRET_KEY, algorithm=ALGORITHM)
    return token.decode("utf-8") if isinstance(token, bytes) else token


def decode_access_token(token: str) -> dict:
    """Decode and validate an HS256 JWT access token."""
    return jwt.decode(token, settings.SECRET_KEY, algorithms=[ALGORITHM])


def _get_fernet() -> Fernet:
    return Fernet(settings.FERNET_KEY.encode("ascii"))


def encrypt_secret(plaintext: str) -> str:
    """Encrypt a sensitive string (e.g. HCMUT password) with Fernet."""
    return _get_fernet().encrypt(plaintext.encode("utf-8")).decode("ascii")


def decrypt_secret(ciphertext: str) -> str:
    """Decrypt a Fernet-encrypted secret string."""
    try:
        return _get_fernet().decrypt(ciphertext.encode("ascii")).decode("utf-8")
    except InvalidToken as exc:
        raise ValueError("Invalid encrypted secret token") from exc


def record_unique_login_email(
    db: Session,
    email: str,
    device_id: str | None = None,
) -> None:
    """Record or update a unique login email using SQLite UPSERT."""
    normalized_email = email.strip().lower()
    if not normalized_email:
        return

    now = utc_now()
    stmt = sqlite_insert(UniqueLoginEmail).values(
        email=normalized_email,
        first_login_at=now,
        last_login_at=now,
        login_count=1,
        last_device_id=device_id,
    )
    upsert_stmt = stmt.on_conflict_do_update(
        index_elements=[UniqueLoginEmail.email],
        set_={
            "last_login_at": now,
            "login_count": UniqueLoginEmail.login_count + 1,
            "last_device_id": func.coalesce(
                stmt.excluded.last_device_id,
                UniqueLoginEmail.last_device_id,
            ),
        },
    )
    db.execute(upsert_stmt)


def get_current_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(_bearer_scheme),
    db: Session = Depends(get_db),
) -> User:
    """FastAPI dependency returning the authenticated User from Bearer JWT."""
    auth_error = HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Not authenticated",
        headers={"WWW-Authenticate": "Bearer"},
    )
    if credentials is None or credentials.scheme.lower() != "bearer":
        raise auth_error

    try:
        payload = decode_access_token(credentials.credentials)
        user_id = int(payload.get("sub", ""))
    except (jwt.PyJWTError, ValueError, TypeError) as exc:
        raise auth_error from exc

    user = db.get(User, user_id)
    if user is None:
        raise auth_error
    return user


def get_current_user_or_cookie(
    request: Request,
    credentials: HTTPAuthorizationCredentials | None = Depends(_bearer_scheme),
    db: Session = Depends(get_db),
) -> User:
    """FastAPI dependency accepting either Bearer JWT or the admin_token HttpOnly cookie."""
    auth_error = HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Not authenticated",
        headers={"WWW-Authenticate": "Bearer"},
    )
    token: str | None = None
    if credentials is not None and credentials.scheme.lower() == "bearer":
        token = credentials.credentials
    else:
        cookie_token = request.cookies.get("admin_token")
        if cookie_token:
            token = cookie_token

    if not token:
        raise auth_error

    try:
        payload = decode_access_token(token)
        user_id = int(payload.get("sub", ""))
    except (jwt.PyJWTError, ValueError, TypeError) as exc:
        raise auth_error from exc

    user = db.get(User, user_id)
    if user is None:
        raise auth_error
    return user


def derive_unique_username(
    db: Session,
    email: str,
    exclude_user_id: int | None = None,
) -> str:
    """Derive a unique sanitized username from the email prefix, appending _2/_3 on collision."""
    raw_prefix = email.strip().lower().split("@", 1)[0]
    sanitized = _USERNAME_SANITIZE_RE.sub("_", raw_prefix).strip("._-")[:90]
    base = sanitized or "user"

    candidate = base
    suffix = 2
    while True:
        query = db.query(User.id).filter(User.username == candidate)
        if exclude_user_id is not None:
            query = query.filter(User.id != exclude_user_id)
        if query.first() is None:
            return candidate
        candidate = f"{base[:85]}_{suffix}"
        suffix += 1


def sign_short_token(payload: dict[str, Any], ttl_seconds: int) -> str:
    """Sign a short-lived HS256 JWT token for OAuth state or onboarding."""
    now = datetime.now(timezone.utc)
    claims = {
        **payload,
        "iat": int(now.timestamp()),
        "exp": int((now + timedelta(seconds=ttl_seconds)).timestamp()),
    }
    token = jwt.encode(claims, settings.SECRET_KEY, algorithm=ALGORITHM)
    return token.decode("utf-8") if isinstance(token, bytes) else token


def verify_short_token(token: str, expected_purpose: str | None = None) -> dict[str, Any]:
    """Decode and validate a short-lived HS256 JWT token."""
    payload = jwt.decode(token, settings.SECRET_KEY, algorithms=[ALGORITHM])
    if expected_purpose is not None and payload.get("purpose") != expected_purpose:
        raise ValueError("Invalid token purpose")
    return payload


def validate_avatar_url(raw: str) -> str:
    """Validate avatar URL: empty string, https:// URL (<=2048), or base64 image data URI (<=140000)."""
    cleaned = raw.strip()
    if not cleaned:
        return ""
    if cleaned.startswith("https://"):
        if len(cleaned) > 2048:
            raise ValueError("Avatar HTTPS URL exceeds 2048 characters")
        return cleaned
    if _AVATAR_DATA_URL_RE.match(cleaned):
        if len(cleaned) > 140000:
            raise ValueError("Avatar image data URL exceeds 140000 characters")
        return cleaned
    raise ValueError(
        "Avatar URL must be empty, an https:// URL, or a base64 JPEG/PNG/WebP data URI"
    )
