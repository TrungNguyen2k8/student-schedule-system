"""Authentication, OAuth, profile, web-code, and HCMUT MyBK credential endpoints."""

from __future__ import annotations

import json
import secrets
import uuid
from dataclasses import asdict, is_dataclass
from datetime import timedelta
from typing import Any
from urllib.parse import quote, urlencode

import httpx
import jwt
from fastapi import APIRouter, Body, Depends, HTTPException, Query, Request, status
from fastapi.responses import JSONResponse, RedirectResponse
from sqlalchemy import func, or_
from sqlalchemy.orm import Session

from app.config import settings
from app.database import get_db
from app.models import User, UserPasskey, WebLoginCode, WebauthnChallenge, utc_now
from app.schemas import (
    AuthResponse,
    ChangePasswordIn,
    GoogleCompleteIn,
    HcmutLinkIn,
    HcmutLinkResponse,
    HcmutLoginIn,
    LoginIn,
    PasskeyLoginOptionsIn,
    PasskeyLoginVerifyIn,
    PasskeyOut,
    PasskeyRegisterVerifyIn,
    ProfileUpdateIn,
    RegisterIn,
    UserOut,
    WebCodeExchangeIn,
    WebCodeOut,
)
from app.security import (
    create_access_token,
    derive_unique_username,
    encrypt_secret,
    get_current_user,
    get_current_user_or_cookie,
    hash_password,
    record_unique_login_email,
    sign_short_token,
    validate_avatar_url,
    verify_password,
    verify_short_token,
)
from app.webauthn_utils import (
    b64url_encode,
    sha256_fingerprint_to_android_origin,
    verify_authentication,
    verify_registration,
)

router = APIRouter(prefix="/api/auth", tags=["auth"])

ADMIN_COOKIE_NAME = "admin_token"
GOOGLE_AUTH_URL = "https://accounts.google.com/o/oauth2/v2/auth"
GOOGLE_TOKEN_URL = "https://oauth2.googleapis.com/token"
GOOGLE_USERINFO_URL = "https://openidconnect.googleapis.com/v1/userinfo"


def _safe_google_avatar(picture: str | None) -> str:
    if not picture:
        return ""
    cleaned = picture.strip()
    if cleaned.startswith("https://") and len(cleaned) <= 2048:
        return cleaned
    return ""


async def exchange_google_oauth_code(code: str, redirect_uri: str) -> dict[str, Any]:
    """Exchange a Google authorization code for OpenID Connect userinfo."""
    async with httpx.AsyncClient(timeout=15.0) as client:
        token_resp = await client.post(
            GOOGLE_TOKEN_URL,
            data={
                "code": code,
                "client_id": settings.GOOGLE_CLIENT_ID,
                "client_secret": settings.GOOGLE_CLIENT_SECRET,
                "redirect_uri": redirect_uri,
                "grant_type": "authorization_code",
            },
        )
        if token_resp.status_code != 200:
            raise ValueError("Google token exchange failed")
        token_data = token_resp.json()
        access_token = token_data.get("access_token")
        if not access_token:
            raise ValueError("Google access token missing")

        info_resp = await client.get(
            GOOGLE_USERINFO_URL,
            headers={"Authorization": f"Bearer {access_token}"},
        )
        if info_resp.status_code != 200:
            raise ValueError("Google userinfo lookup failed")
        return info_resp.json()


def complete_google_onboarding_user(
    db: Session,
    pending_payload: dict[str, Any],
    full_name: str,
    device_id: str | None = None,
) -> User:
    """Upsert a user from a verified Google onboarding token and record login analytics."""
    cleaned_name = full_name.strip()
    if not (1 <= len(cleaned_name) <= 120):
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail="Full name must be between 1 and 120 characters.",
        )

    sub = str(pending_payload.get("sub") or "").strip()
    email = str(pending_payload.get("email") or "").strip().lower()
    picture = _safe_google_avatar(pending_payload.get("picture"))
    state_device_id = pending_payload.get("device_id")

    if not sub or not email:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid Google onboarding token.",
        )

    existing = (
        db.query(User)
        .filter(or_(User.google_sub == sub, func.lower(User.email) == email))
        .first()
    )
    if existing is not None:
        existing.full_name = cleaned_name
        existing.google_sub = existing.google_sub or sub
        if not existing.avatar_url and picture:
            existing.avatar_url = picture
        if existing.role not in ("admin", "contributor"):
            existing.auth_provider = "google"
        user = existing
    else:
        username = derive_unique_username(db, email)
        user = User(
            email=email,
            username=username,
            password_hash=hash_password(secrets.token_urlsafe(24)),
            role="student",
            full_name=cleaned_name,
            avatar_url=picture,
            auth_provider="google",
            google_sub=sub,
        )
        db.add(user)
        db.flush()

    effective_device_id = (device_id or state_device_id or "").strip()[:255] or None
    record_unique_login_email(db, user.email, effective_device_id)
    db.commit()
    db.refresh(user)
    return user


def exchange_web_login_code(
    db: Session,
    code: str,
    device_id: str = "web-portal",
) -> User:
    """Validate and consume a 6-digit web login code, returning the authenticated User."""
    cleaned_code = code.strip()
    if not cleaned_code:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired login code.",
        )

    entry = db.get(WebLoginCode, cleaned_code)
    now = utc_now()
    if entry is None or entry.used_at is not None or entry.expires_at <= now:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired login code.",
        )

    user = db.get(User, entry.user_id)
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="User not found.",
        )

    entry.used_at = now
    record_unique_login_email(db, user.email, device_id)
    db.commit()
    db.refresh(user)
    return user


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
        auth_provider="sso",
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
    """Authenticate Admin/Contributor via SSO credentials, record unique login email, and return JWT."""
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
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid email/username or password",
        )
    if user.role not in ("admin", "contributor"):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="SSO sign-in is restricted to Admin and Contributor accounts.",
        )
    if not verify_password(payload.password, user.password_hash):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid email/username or password",
        )

    record_unique_login_email(db, user.email, payload.device_id)
    db.commit()
    db.refresh(user)

    token = create_access_token(user.id, user.role)
    return AuthResponse(access_token=token, user=UserOut.model_validate(user))


@router.post("/hcmut-login", response_model=AuthResponse, status_code=status.HTTP_200_OK)
def hcmut_login(payload: HcmutLoginIn, db: Session = Depends(get_db)) -> AuthResponse:
    """Upsert an authenticated HCMUT CAS student account and return a JWT."""
    email = payload.email.strip().lower()
    if not email.endswith("@hcmut.edu.vn") or not email.split("@", 1)[0]:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail="Email must be a valid @hcmut.edu.vn address.",
        )

    full_name = payload.full_name.strip()
    if not (1 <= len(full_name) <= 120):
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail="Full name must be between 1 and 120 characters.",
        )

    cas_username = (payload.hcmut_username or "").strip() or email.split("@", 1)[0]
    existing = db.query(User).filter(func.lower(User.email) == email).first()

    if existing is not None:
        existing.full_name = full_name
        existing.hcmut_username = cas_username
        if existing.role not in ("admin", "contributor"):
            existing.role = "student"
            existing.auth_provider = "hcmut"
        user = existing
    else:
        username = derive_unique_username(db, email)
        user = User(
            email=email,
            username=username,
            password_hash=hash_password(secrets.token_urlsafe(24)),
            role="student",
            full_name=full_name,
            avatar_url="",
            auth_provider="hcmut",
            hcmut_username=cas_username,
        )
        db.add(user)
        db.flush()

    record_unique_login_email(db, user.email, payload.device_id)
    db.commit()
    db.refresh(user)

    token = create_access_token(user.id, user.role)
    return AuthResponse(access_token=token, user=UserOut.model_validate(user))


@router.get("/google/start")
def google_start(
    request: Request,
    client: str = Query(default="mobile"),
    device_id: str | None = Query(default=None),
) -> RedirectResponse:
    """Start Google OAuth2 flow for either mobile deep-link or web portal."""
    client_type = "web" if client == "web" else "mobile"
    if not settings.GOOGLE_CLIENT_ID or not settings.GOOGLE_CLIENT_SECRET:
        if client_type == "web":
            return RedirectResponse(
                url=f"/login?error={quote('Google Sign-In is not configured on this server.')}",
                status_code=status.HTTP_303_SEE_OTHER,
            )
        return RedirectResponse(
            url="bkcal://auth/google?error=google_not_configured",
            status_code=status.HTTP_302_FOUND,
        )

    state_token = sign_short_token(
        {
            "purpose": "google_state",
            "client": client_type,
            "device_id": device_id,
            "nonce": secrets.token_urlsafe(12),
        },
        ttl_seconds=600,
    )
    redirect_uri = str(request.url_for("google_callback"))
    params = urlencode(
        {
            "client_id": settings.GOOGLE_CLIENT_ID,
            "redirect_uri": redirect_uri,
            "response_type": "code",
            "scope": "openid email profile",
            "prompt": "select_account",
            "state": state_token,
        }
    )
    return RedirectResponse(
        url=f"{GOOGLE_AUTH_URL}?{params}",
        status_code=status.HTTP_302_FOUND,
    )


@router.get("/google/callback", name="google_callback")
async def google_callback(
    request: Request,
    code: str | None = Query(default=None),
    state: str | None = Query(default=None),
    error: str | None = Query(default=None),
    db: Session = Depends(get_db),
) -> RedirectResponse:
    """Handle Google OAuth2 callback, logging in returning users or onboarding new ones."""
    if not state:
        return RedirectResponse(
            url=f"/login?error={quote('Missing OAuth state.')}",
            status_code=status.HTTP_303_SEE_OTHER,
        )

    try:
        state_payload = verify_short_token(state, expected_purpose="google_state")
    except (jwt.PyJWTError, ValueError):
        return RedirectResponse(
            url=f"/login?error={quote('Google sign-in session expired or invalid.')}",
            status_code=status.HTTP_303_SEE_OTHER,
        )

    client_type = "web" if state_payload.get("client") == "web" else "mobile"
    device_id = state_payload.get("device_id")

    def _error_redirect(msg: str) -> RedirectResponse:
        if client_type == "web":
            return RedirectResponse(
                url=f"/login?error={quote(msg)}",
                status_code=status.HTTP_303_SEE_OTHER,
            )
        return RedirectResponse(
            url=f"bkcal://auth/google?error={quote(msg)}",
            status_code=status.HTTP_302_FOUND,
        )

    if error:
        return _error_redirect(error)
    if not code:
        return _error_redirect("missing_code")
    if not settings.GOOGLE_CLIENT_ID or not settings.GOOGLE_CLIENT_SECRET:
        return _error_redirect("google_not_configured")

    redirect_uri = str(request.url_for("google_callback"))
    try:
        userinfo = await exchange_google_oauth_code(code, redirect_uri)
    except Exception:
        return _error_redirect("google_exchange_failed")

    sub = str(userinfo.get("sub") or "").strip()
    email = str(userinfo.get("email") or "").strip().lower()
    name = str(userinfo.get("name") or "").strip()
    picture = _safe_google_avatar(userinfo.get("picture"))

    if not sub or not email:
        return _error_redirect("google_profile_incomplete")

    existing = (
        db.query(User)
        .filter(or_(User.google_sub == sub, func.lower(User.email) == email))
        .first()
    )

    if existing is not None and existing.full_name.strip():
        existing.google_sub = existing.google_sub or sub
        if not existing.avatar_url and picture:
            existing.avatar_url = picture
        if existing.role not in ("admin", "contributor") and not existing.auth_provider:
            existing.auth_provider = "google"
        effective_device = (
            device_id or ("web-portal" if client_type == "web" else None)
        )
        record_unique_login_email(db, existing.email, effective_device)
        db.commit()
        db.refresh(existing)

        token = create_access_token(existing.id, existing.role)
        if client_type == "web":
            response = RedirectResponse(url="/portal", status_code=status.HTTP_303_SEE_OTHER)
            response.set_cookie(
                key=ADMIN_COOKIE_NAME,
                value=token,
                httponly=True,
                samesite="lax",
                path="/",
            )
            return response
        return RedirectResponse(
            url=f"bkcal://auth/google?mode=login&access_token={quote(token)}",
            status_code=status.HTTP_302_FOUND,
        )

    pending_token = sign_short_token(
        {
            "purpose": "google_pending",
            "sub": sub,
            "email": email,
            "name": name,
            "picture": picture,
            "device_id": device_id,
        },
        ttl_seconds=600,
    )
    if client_type == "web":
        return RedirectResponse(
            url=f"/portal/google-onboarding?pending_token={quote(pending_token)}",
            status_code=status.HTTP_302_FOUND,
        )
    params = urlencode(
        {
            "mode": "onboarding",
            "pending_token": pending_token,
            "email": email,
            "name": name,
            "picture": picture,
        }
    )
    return RedirectResponse(
        url=f"bkcal://auth/google?{params}",
        status_code=status.HTTP_302_FOUND,
    )


@router.post("/google/complete", response_model=AuthResponse, status_code=status.HTTP_200_OK)
def google_complete(payload: GoogleCompleteIn, db: Session = Depends(get_db)) -> AuthResponse:
    """Complete first-time Google onboarding with a user-confirmed Full Name."""
    try:
        pending_payload = verify_short_token(
            payload.pending_token, expected_purpose="google_pending"
        )
    except (jwt.PyJWTError, ValueError) as exc:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Google onboarding session expired or invalid.",
        ) from exc

    user = complete_google_onboarding_user(
        db,
        pending_payload,
        payload.full_name,
        device_id=payload.device_id,
    )
    token = create_access_token(user.id, user.role)
    return AuthResponse(access_token=token, user=UserOut.model_validate(user))


@router.get("/me", response_model=UserOut)
def get_me(current_user: User = Depends(get_current_user)) -> UserOut:
    """Return the authenticated user's profile."""
    return UserOut.model_validate(current_user)


@router.patch("/profile", response_model=UserOut)
def update_profile(
    payload: ProfileUpdateIn,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> UserOut:
    """Update the authenticated user's display name and/or avatar."""
    if payload.full_name is not None:
        cleaned_name = payload.full_name.strip()
        if not (1 <= len(cleaned_name) <= 120):
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                detail="Full name must be between 1 and 120 characters.",
            )
        current_user.full_name = cleaned_name

    if payload.avatar_url is not None:
        try:
            current_user.avatar_url = validate_avatar_url(payload.avatar_url)
        except ValueError as exc:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                detail=str(exc),
            ) from exc

    db.commit()
    db.refresh(current_user)
    return UserOut.model_validate(current_user)


@router.post("/refresh", response_model=AuthResponse, status_code=status.HTTP_200_OK)
def refresh_token(current_user: User = Depends(get_current_user)) -> AuthResponse:
    """Reissue a fresh JWT for the authenticated user."""
    token = create_access_token(current_user.id, current_user.role)
    return AuthResponse(access_token=token, user=UserOut.model_validate(current_user))


@router.post("/web-code", response_model=WebCodeOut, status_code=status.HTTP_200_OK)
def create_web_code(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> WebCodeOut:
    """Generate a single-use 6-digit 3-minute code for Web Portal sign-in."""
    db.query(WebLoginCode).filter(
        WebLoginCode.user_id == current_user.id,
        WebLoginCode.used_at.is_(None),
    ).delete(synchronize_session=False)

    now = utc_now()
    expires_at = now + timedelta(seconds=180)
    code = ""
    for _ in range(10):
        candidate = f"{secrets.randbelow(1_000_000):06d}"
        if db.get(WebLoginCode, candidate) is None:
            code = candidate
            break
    if not code:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Failed to allocate web login code.",
        )

    db.add(
        WebLoginCode(
            code=code,
            user_id=current_user.id,
            expires_at=expires_at,
            created_at=now,
        )
    )
    db.commit()
    return WebCodeOut(code=code, expires_in_seconds=180, expires_at=expires_at)


@router.post("/web-code/exchange", response_model=AuthResponse, status_code=status.HTTP_200_OK)
def web_code_exchange(
    payload: WebCodeExchangeIn,
    db: Session = Depends(get_db),
) -> AuthResponse:
    """Exchange a valid 6-digit web login code for a JWT."""
    user = exchange_web_login_code(db, payload.code, device_id="web-portal")
    token = create_access_token(user.id, user.role)
    return AuthResponse(access_token=token, user=UserOut.model_validate(user))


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


# --- WebAuthn / Passkey endpoints (Web Portal + Android Credential Manager) ---


def _android_cert_fingerprints() -> list[str]:
    return [
        fp.strip()
        for fp in settings.ANDROID_CERT_SHA256.split(",")
        if fp.strip()
    ]


def _extract_rp_id_and_origins(request: Request) -> tuple[str, set[str]]:
    raw_proto = (
        (request.headers.get("x-forwarded-proto") or request.url.scheme or "http")
        .split(",")[0]
        .strip()
        .lower()
    )
    raw_host = (
        (
            request.headers.get("x-forwarded-host")
            or request.headers.get("host")
            or request.url.netloc
            or "localhost"
        )
        .split(",")[0]
        .strip()
    )

    if raw_host.startswith("["):
        bracket_end = raw_host.find("]")
        hostname = raw_host[1:bracket_end] if bracket_end != -1 else raw_host
    else:
        hostname = raw_host.split(":", 1)[0]
    rp_id = hostname.lower()

    clean_host = raw_host
    if raw_proto == "http" and clean_host.endswith(":80"):
        clean_host = clean_host[:-3]
    elif raw_proto == "https" and clean_host.endswith(":443"):
        clean_host = clean_host[:-4]

    origins: set[str] = {f"{raw_proto}://{clean_host}"}
    for fp in _android_cert_fingerprints():
        try:
            origins.add(sha256_fingerprint_to_android_origin(fp))
        except ValueError:
            continue
    return rp_id, origins


def _build_credential_descriptors(passkeys: list[UserPasskey]) -> list[dict[str, Any]]:
    descriptors: list[dict[str, Any]] = []
    for pk in passkeys:
        item: dict[str, Any] = {"id": pk.credential_id, "type": "public-key"}
        try:
            transports = json.loads(pk.transports)
            if isinstance(transports, list) and transports:
                item["transports"] = [str(t) for t in transports if isinstance(t, str)]
        except (ValueError, TypeError):
            pass
        descriptors.append(item)
    return descriptors


@router.post("/passkey/register/options")
def passkey_register_options(
    request: Request,
    current_user: User = Depends(get_current_user_or_cookie),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """Generate WebAuthn registration options and store a single-use 5-minute challenge."""
    now = utc_now()
    db.query(WebauthnChallenge).filter(WebauthnChallenge.expires_at < now).delete(
        synchronize_session=False
    )

    existing_passkeys = (
        db.query(UserPasskey).filter(UserPasskey.user_id == current_user.id).all()
    )
    rp_id, _ = _extract_rp_id_and_origins(request)
    challenge = b64url_encode(secrets.token_bytes(32))
    challenge_id = str(uuid.uuid4())

    db.add(
        WebauthnChallenge(
            id=challenge_id,
            challenge=challenge,
            user_id=current_user.id,
            purpose="register",
            expires_at=now + timedelta(minutes=5),
            created_at=now,
        )
    )
    db.commit()

    options = {
        "rp": {"name": "BK Cal", "id": rp_id},
        "user": {
            "id": b64url_encode(f"user:{current_user.id}".encode("utf-8")),
            "name": current_user.email,
            "displayName": current_user.full_name or current_user.username,
        },
        "challenge": challenge,
        "pubKeyCredParams": [
            {"alg": -7, "type": "public-key"},
            {"alg": -257, "type": "public-key"},
        ],
        "timeout": 60000,
        "attestation": "none",
        "excludeCredentials": _build_credential_descriptors(existing_passkeys),
        "authenticatorSelection": {
            "residentKey": "required",
            "requireResidentKey": True,
            "userVerification": "preferred",
        },
        "extensions": {"credProps": True},
    }
    return {"challenge_id": challenge_id, "options": options}


@router.post("/passkey/register/verify", status_code=status.HTTP_201_CREATED)
def passkey_register_verify(
    request: Request,
    payload: PasskeyRegisterVerifyIn,
    current_user: User = Depends(get_current_user_or_cookie),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """Verify WebAuthn registration response and store the user's new passkey."""
    now = utc_now()
    ch = (
        db.query(WebauthnChallenge)
        .filter(
            WebauthnChallenge.id == payload.challenge_id,
            WebauthnChallenge.purpose == "register",
            WebauthnChallenge.user_id == current_user.id,
        )
        .first()
    )
    if ch is None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid or expired passkey registration challenge.",
        )

    expected_challenge = ch.challenge
    is_expired = ch.expires_at <= now
    db.delete(ch)
    if is_expired:
        db.commit()
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Passkey registration challenge has expired.",
        )

    rp_id, expected_origins = _extract_rp_id_and_origins(request)
    try:
        reg_info = verify_registration(
            payload.credential,
            expected_challenge=expected_challenge,
            expected_origins=expected_origins,
            expected_rp_id=rp_id,
        )
    except ValueError as exc:
        db.commit()
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Passkey registration verification failed: {exc}",
        ) from exc

    duplicate = (
        db.query(UserPasskey)
        .filter(UserPasskey.credential_id == reg_info["credential_id"])
        .first()
    )
    if duplicate is not None:
        db.commit()
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="This passkey credential is already registered.",
        )

    passkey = UserPasskey(
        id=str(uuid.uuid4()),
        user_id=current_user.id,
        credential_id=reg_info["credential_id"],
        public_key=reg_info["public_key_b64"],
        counter=reg_info["counter"],
        transports=json.dumps(reg_info["transports"]),
        device_type=reg_info["device_type"],
        backed_up=reg_info["backed_up"],
        device_name=(payload.device_name or "").strip()[:100],
        created_at=now,
        last_used_at=None,
    )
    db.add(passkey)
    db.commit()
    db.refresh(passkey)
    return {"passkey": PasskeyOut.model_validate(passkey).model_dump(mode="json")}


@router.post("/passkey/login/options")
def passkey_login_options(
    request: Request,
    payload: PasskeyLoginOptionsIn | None = Body(default=None),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """Generate WebAuthn authentication options for discoverable or identifier-scoped login."""
    now = utc_now()
    db.query(WebauthnChallenge).filter(WebauthnChallenge.expires_at < now).delete(
        synchronize_session=False
    )

    allow_credentials: list[dict[str, Any]] = []
    identifier = (payload.identifier or "").strip() if payload else ""
    if identifier:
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
        if user is not None:
            user_passkeys = (
                db.query(UserPasskey).filter(UserPasskey.user_id == user.id).all()
            )
            allow_credentials = _build_credential_descriptors(user_passkeys)

    rp_id, _ = _extract_rp_id_and_origins(request)
    challenge = b64url_encode(secrets.token_bytes(32))
    challenge_id = str(uuid.uuid4())

    db.add(
        WebauthnChallenge(
            id=challenge_id,
            challenge=challenge,
            user_id=None,
            purpose="login",
            expires_at=now + timedelta(minutes=5),
            created_at=now,
        )
    )
    db.commit()

    options = {
        "challenge": challenge,
        "timeout": 60000,
        "rpId": rp_id,
        "allowCredentials": allow_credentials,
        "userVerification": "preferred",
    }
    return {"challenge_id": challenge_id, "options": options}


@router.post("/passkey/login/verify")
def passkey_login_verify(
    request: Request,
    payload: PasskeyLoginVerifyIn,
    db: Session = Depends(get_db),
) -> JSONResponse:
    """Verify WebAuthn assertion, update counter, issue JWT, and optionally set portal cookie."""
    now = utc_now()
    ch = (
        db.query(WebauthnChallenge)
        .filter(
            WebauthnChallenge.id == payload.challenge_id,
            WebauthnChallenge.purpose == "login",
        )
        .first()
    )
    if ch is None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid or expired passkey login challenge.",
        )

    expected_challenge = ch.challenge
    is_expired = ch.expires_at <= now
    db.delete(ch)
    if is_expired:
        db.commit()
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Passkey login challenge has expired.",
        )

    cred_id = str(payload.credential.get("id") or "").strip()
    if not cred_id:
        db.commit()
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Missing passkey credential id.",
        )

    passkey = (
        db.query(UserPasskey).filter(UserPasskey.credential_id == cred_id).first()
    )
    if passkey is None:
        db.commit()
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Passkey credential not recognized.",
        )

    user = db.get(User, passkey.user_id)
    if user is None:
        db.commit()
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="User not found for passkey.",
        )

    rp_id, expected_origins = _extract_rp_id_and_origins(request)
    try:
        new_counter = verify_authentication(
            payload.credential,
            stored_cose_key_b64=passkey.public_key,
            stored_counter=passkey.counter,
            expected_challenge=expected_challenge,
            expected_origins=expected_origins,
            expected_rp_id=rp_id,
        )
    except ValueError as exc:
        db.commit()
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail=f"Passkey authentication failed: {exc}",
        ) from exc

    passkey.counter = new_counter
    passkey.last_used_at = now
    effective_device_id = (
        (payload.device_id or ("web-portal" if payload.set_cookie else "") or "")
        .strip()[:255]
        or None
    )
    record_unique_login_email(db, user.email, effective_device_id)
    db.commit()
    db.refresh(user)

    token = create_access_token(user.id, user.role)
    redirect_url = "/admin" if user.role == "admin" else "/portal"
    response = JSONResponse(
        content={
            "access_token": token,
            "token_type": "bearer",
            "user": UserOut.model_validate(user).model_dump(mode="json"),
            "redirect": redirect_url,
        },
        status_code=status.HTTP_200_OK,
    )
    if payload.set_cookie:
        response.set_cookie(
            key=ADMIN_COOKIE_NAME,
            value=token,
            httponly=True,
            samesite="lax",
            path="/",
        )
    return response


@router.get("/passkeys")
def list_passkeys(
    current_user: User = Depends(get_current_user_or_cookie),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """List registered passkeys belonging to the authenticated user."""
    rows = (
        db.query(UserPasskey)
        .filter(UserPasskey.user_id == current_user.id)
        .order_by(UserPasskey.created_at.desc())
        .all()
    )
    return {
        "passkeys": [
            PasskeyOut.model_validate(row).model_dump(mode="json") for row in rows
        ]
    }


@router.delete("/passkeys/{passkey_id}")
def delete_passkey(
    passkey_id: str,
    current_user: User = Depends(get_current_user_or_cookie),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """Delete a registered passkey belonging to the authenticated user."""
    passkey = (
        db.query(UserPasskey)
        .filter(UserPasskey.id == passkey_id, UserPasskey.user_id == current_user.id)
        .first()
    )
    if passkey is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Passkey not found.",
        )
    db.delete(passkey)
    db.commit()
    return {"deleted": True, "id": passkey_id}
