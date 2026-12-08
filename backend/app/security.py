"""Authentication, bcrypt hashing, JWT, Fernet encryption, and unique login tracking."""

from __future__ import annotations

from datetime import datetime, timedelta, timezone

import bcrypt
import jwt
from cryptography.fernet import Fernet, InvalidToken
from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import func
from sqlalchemy.dialects.sqlite import insert as sqlite_insert
from sqlalchemy.orm import Session

from app.config import settings
from app.database import get_db
from app.models import UniqueLoginEmail, User, utc_now

ALGORITHM = "HS256"
_bearer_scheme = HTTPBearer(auto_error=False)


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
