from __future__ import annotations

import hashlib
import json
import os
import secrets
from datetime import timedelta
from typing import Any

from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric import ec, padding, rsa
from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature
from sqlalchemy import create_engine, text

from app.config import settings
from app.database import init_db
from app.models import UniqueLoginEmail, User, UserPasskey, WebauthnChallenge, utc_now
from app.webauthn_utils import (
    b64url_encode,
    cbor_decode,
    sha256_fingerprint_to_android_origin,
)


def _cbor_encode_uint(major: int, value: int) -> bytes:
    prefix = major << 5
    if value < 24:
        return bytes([prefix | value])
    if value < 0x100:
        return bytes([prefix | 24, value])
    if value < 0x10000:
        return bytes([prefix | 25]) + value.to_bytes(2, "big")
    if value < 0x100000000:
        return bytes([prefix | 26]) + value.to_bytes(4, "big")
    return bytes([prefix | 27]) + value.to_bytes(8, "big")


def _cbor_encode(value: Any) -> bytes:
    if isinstance(value, bool):
        return b"\xf5" if value else b"\xf4"
    if value is None:
        return b"\xf6"
    if isinstance(value, int):
        if value >= 0:
            return _cbor_encode_uint(0, value)
        return _cbor_encode_uint(1, -1 - value)
    if isinstance(value, bytes):
        return _cbor_encode_uint(2, len(value)) + value
    if isinstance(value, str):
        raw = value.encode("utf-8")
        return _cbor_encode_uint(3, len(raw)) + raw
    if isinstance(value, list):
        return _cbor_encode_uint(4, len(value)) + b"".join(_cbor_encode(v) for v in value)
    if isinstance(value, dict):
        return _cbor_encode_uint(5, len(value)) + b"".join(
            _cbor_encode(k) + _cbor_encode(v) for k, v in value.items()
        )
    raise TypeError(f"Unsupported CBOR test type: {type(value)}")


def _make_es256_cose_key(priv_key: ec.EllipticCurvePrivateKey) -> bytes:
    nums = priv_key.public_key().public_numbers()
    cose_map = {
        1: 2,  # kty: EC2
        3: -7,  # alg: ES256
        -1: 1,  # crv: P-256
        -2: nums.x.to_bytes(32, "big"),
        -3: nums.y.to_bytes(32, "big"),
    }
    return _cbor_encode(cose_map)


def _make_rs256_cose_key(priv_key: rsa.RSAPrivateKey) -> bytes:
    nums = priv_key.public_key().public_numbers()
    n_len = max(1, (nums.n.bit_length() + 7) // 8)
    e_len = max(1, (nums.e.bit_length() + 7) // 8)
    cose_map = {
        1: 3,  # kty: RSA
        3: -257,  # alg: RS256
        -1: nums.n.to_bytes(n_len, "big"),
        -2: nums.e.to_bytes(e_len, "big"),
    }
    return _cbor_encode(cose_map)


def _build_registration_credential(
    *,
    priv_key: ec.EllipticCurvePrivateKey | rsa.RSAPrivateKey,
    cred_id: bytes,
    challenge: str,
    origin: str,
    rp_id: str,
    counter: int = 0,
    flags: int = 0x01 | 0x04 | 0x08 | 0x10 | 0x40,  # UP | UV | BE | BS | AT
    transports: list[str] | None = None,
) -> dict[str, Any]:
    if isinstance(priv_key, ec.EllipticCurvePrivateKey):
        cose_bytes = _make_es256_cose_key(priv_key)
    else:
        cose_bytes = _make_rs256_cose_key(priv_key)

    rp_hash = hashlib.sha256(rp_id.encode("utf-8")).digest()
    aaguid = b"\x00" * 16
    auth_data = (
        rp_hash
        + bytes([flags])
        + counter.to_bytes(4, "big")
        + aaguid
        + len(cred_id).to_bytes(2, "big")
        + cred_id
        + cose_bytes
    )
    attestation_obj = _cbor_encode({"fmt": "none", "attStmt": {}, "authData": auth_data})
    client_data = json.dumps(
        {
            "type": "webauthn.create",
            "challenge": challenge,
            "origin": origin,
            "crossOrigin": False,
        }
    ).encode("utf-8")
    cred_id_b64 = b64url_encode(cred_id)
    return {
        "id": cred_id_b64,
        "rawId": cred_id_b64,
        "type": "public-key",
        "response": {
            "clientDataJSON": b64url_encode(client_data),
            "attestationObject": b64url_encode(attestation_obj),
            "transports": transports or ["internal"],
        },
        "clientExtensionResults": {},
    }


def _build_authentication_credential(
    *,
    priv_key: ec.EllipticCurvePrivateKey | rsa.RSAPrivateKey,
    cred_id: bytes,
    challenge: str,
    origin: str,
    rp_id: str,
    counter: int = 1,
    flags: int = 0x01 | 0x04,  # UP | UV
    raw_ecdsa_sig: bool = False,
) -> dict[str, Any]:
    rp_hash = hashlib.sha256(rp_id.encode("utf-8")).digest()
    auth_data = rp_hash + bytes([flags]) + counter.to_bytes(4, "big")
    client_data = json.dumps(
        {
            "type": "webauthn.get",
            "challenge": challenge,
            "origin": origin,
            "crossOrigin": False,
        }
    ).encode("utf-8")
    signed_data = auth_data + hashlib.sha256(client_data).digest()

    if isinstance(priv_key, ec.EllipticCurvePrivateKey):
        der_sig = priv_key.sign(signed_data, ec.ECDSA(hashes.SHA256()))
        if raw_ecdsa_sig:
            r, s = decode_dss_signature(der_sig)
            sig = r.to_bytes(32, "big") + s.to_bytes(32, "big")
        else:
            sig = der_sig
    else:
        sig = priv_key.sign(signed_data, padding.PKCS1v15(), hashes.SHA256())

    cred_id_b64 = b64url_encode(cred_id)
    return {
        "id": cred_id_b64,
        "rawId": cred_id_b64,
        "type": "public-key",
        "response": {
            "clientDataJSON": b64url_encode(client_data),
            "authenticatorData": b64url_encode(auth_data),
            "signature": b64url_encode(sig),
            "userHandle": None,
        },
        "clientExtensionResults": {},
    }


def _register_student(client, email: str = "passkey_user@hcmut.edu.vn") -> tuple[str, int]:
    resp = client.post(
        "/api/auth/register",
        json={
            "email": email,
            "username": email.split("@", 1)[0],
            "password": "Password@123",
        },
    )
    assert resp.status_code == 201, resp.text
    data = resp.json()
    return data["access_token"], data["user"]["id"]


def test_assetlinks_and_android_origin_conversion(client):
    resp = client.get("/.well-known/assetlinks.json")
    assert resp.status_code == 200
    assert "max-age=3600" in resp.headers.get("cache-control", "")

    data = resp.json()
    assert isinstance(data, list)
    assert len(data) == 1
    assert data[0]["relation"] == [
        "delegate_permission/common.handle_all_urls",
        "delegate_permission/common.get_login_creds",
    ]
    assert data[0]["target"]["namespace"] == "android_app"
    assert data[0]["target"]["package_name"] == "com.student.schedule"
    assert settings.ANDROID_CERT_SHA256 in data[0]["target"]["sha256_cert_fingerprints"]

    android_origin = sha256_fingerprint_to_android_origin(settings.ANDROID_CERT_SHA256)
    assert (
        android_origin
        == "android:apk-key-hash:ONF-y61zFv0zxzAu4GniMqu_MNXsVw7xTDEBgbIgUuI"
    )


def test_cbor_decode_roundtrip_primitives():
    payload = {1: 2, 3: -7, -1: 1, "arr": [True, False, None, b"\x01\x02", 300, -500]}
    encoded = _cbor_encode(payload)
    decoded, next_offset = cbor_decode(encoded, 0)
    assert decoded == payload
    assert next_offset == len(encoded)


def test_init_db_creates_passkey_tables_idempotently(tmp_path):
    legacy_db = tmp_path / "legacy_passkey.db"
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
                    schedule_version INTEGER NOT NULL DEFAULT 1,
                    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
                    updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """
            )
        )

    init_db(eng)
    init_db(eng)

    with eng.begin() as conn:
        tables = {
            row[0]
            for row in conn.execute(
                text("SELECT name FROM sqlite_master WHERE type='table'")
            ).fetchall()
        }
        assert "user_passkeys" in tables
        assert "webauthn_challenges" in tables
    eng.dispose()


def test_passkey_web_and_android_full_lifecycle(client, db_session):
    # Unauthenticated calls must fail with 401
    assert client.post("/api/auth/passkey/register/options").status_code == 401
    assert client.get("/api/auth/passkeys").status_code == 401
    assert client.delete("/api/auth/passkeys/missing").status_code == 401

    token, user_id = _register_student(client)
    bearer_headers = {"Authorization": f"Bearer {token}"}

    # 1. Register Web passkey (ES256, DER signature) via Bearer token
    opt_resp = client.post("/api/auth/passkey/register/options", headers=bearer_headers)
    assert opt_resp.status_code == 200, opt_resp.text
    opt_data = opt_resp.json()
    assert opt_data["options"]["rp"]["name"] == "BK Cal"
    assert opt_data["options"]["rp"]["id"] == "testserver"
    assert opt_data["options"]["excludeCredentials"] == []

    web_key = ec.generate_private_key(ec.SECP256R1())
    web_cred_id = secrets.token_bytes(32)
    web_reg_cred = _build_registration_credential(
        priv_key=web_key,
        cred_id=web_cred_id,
        challenge=opt_data["options"]["challenge"],
        origin="http://testserver",
        rp_id="testserver",
        counter=0,
        transports=["internal", "hybrid"],
    )

    ver_resp = client.post(
        "/api/auth/passkey/register/verify",
        headers=bearer_headers,
        json={
            "challenge_id": opt_data["challenge_id"],
            "credential": web_reg_cred,
            "device_name": "Chrome Windows Hello",
        },
    )
    assert ver_resp.status_code == 201, ver_resp.text
    web_pk = ver_resp.json()["passkey"]
    assert web_pk["device_name"] == "Chrome Windows Hello"
    assert web_pk["device_type"] == "multiDevice"
    assert web_pk["backed_up"] is True
    assert web_pk["last_used_at"] is None

    # 2. Register Android passkey (ES256) using admin_token cookie auth & android origin
    android_origin = sha256_fingerprint_to_android_origin(settings.ANDROID_CERT_SHA256)
    cookie_headers = {"Cookie": f"admin_token={token}"}
    opt_resp_2 = client.post(
        "/api/auth/passkey/register/options",
        headers=cookie_headers,
    )
    assert opt_resp_2.status_code == 200, opt_resp_2.text
    opt_data_2 = opt_resp_2.json()
    assert len(opt_data_2["options"]["excludeCredentials"]) == 1
    assert opt_data_2["options"]["excludeCredentials"][0]["id"] == b64url_encode(web_cred_id)

    android_key = ec.generate_private_key(ec.SECP256R1())
    android_cred_id = secrets.token_bytes(32)
    android_reg_cred = _build_registration_credential(
        priv_key=android_key,
        cred_id=android_cred_id,
        challenge=opt_data_2["options"]["challenge"],
        origin=android_origin,
        rp_id="testserver",
        counter=1,
        transports=["internal"],
    )
    ver_resp_2 = client.post(
        "/api/auth/passkey/register/verify",
        headers=cookie_headers,
        json={
            "challenge_id": opt_data_2["challenge_id"],
            "credential": android_reg_cred,
            "device_name": "Pixel 8 Android",
        },
    )
    assert ver_resp_2.status_code == 201, ver_resp_2.text
    android_pk = ver_resp_2.json()["passkey"]

    # 3. List passkeys via cookie
    list_resp = client.get("/api/auth/passkeys", headers=cookie_headers)
    assert list_resp.status_code == 200
    listed_ids = {item["id"] for item in list_resp.json()["passkeys"]}
    assert listed_ids == {web_pk["id"], android_pk["id"]}

    # 4. Login options with identifier populates allowCredentials
    login_opt_resp = client.post(
        "/api/auth/passkey/login/options",
        json={"identifier": "passkey_user@hcmut.edu.vn"},
    )
    assert login_opt_resp.status_code == 200
    login_opt_data = login_opt_resp.json()
    assert len(login_opt_data["options"]["allowCredentials"]) == 2

    # 5. Web login verify with set_cookie=True + counter increment (0 -> 1)
    web_assertion = _build_authentication_credential(
        priv_key=web_key,
        cred_id=web_cred_id,
        challenge=login_opt_data["options"]["challenge"],
        origin="http://testserver",
        rp_id="testserver",
        counter=1,
        raw_ecdsa_sig=False,
    )
    login_ver = client.post(
        "/api/auth/passkey/login/verify",
        json={
            "challenge_id": login_opt_data["challenge_id"],
            "credential": web_assertion,
            "set_cookie": True,
        },
    )
    assert login_ver.status_code == 200, login_ver.text
    login_body = login_ver.json()
    assert login_body["token_type"] == "bearer"
    assert login_body["access_token"]
    assert login_body["user"]["id"] == user_id
    assert login_body["redirect"] == "/portal"
    assert "admin_token" in login_ver.cookies

    db_web_pk = db_session.get(UserPasskey, web_pk["id"])
    assert db_web_pk is not None
    assert db_web_pk.counter == 1
    assert db_web_pk.last_used_at is not None

    # 6. Android login verify using raw R||S 64-byte signature + counter increment (1 -> 5)
    login_opt_2 = client.post("/api/auth/passkey/login/options", json={}).json()
    android_assertion = _build_authentication_credential(
        priv_key=android_key,
        cred_id=android_cred_id,
        challenge=login_opt_2["options"]["challenge"],
        origin=android_origin,
        rp_id="testserver",
        counter=5,
        raw_ecdsa_sig=True,
    )
    login_ver_2 = client.post(
        "/api/auth/passkey/login/verify",
        json={
            "challenge_id": login_opt_2["challenge_id"],
            "credential": android_assertion,
            "device_id": "android-pixel-8",
            "set_cookie": False,
        },
    )
    assert login_ver_2.status_code == 200, login_ver_2.text
    assert "admin_token" not in login_ver_2.cookies

    db_session.expire_all()
    db_android_pk = db_session.get(UserPasskey, android_pk["id"])
    assert db_android_pk is not None
    assert db_android_pk.counter == 5

    analytics = (
        db_session.query(UniqueLoginEmail)
        .filter(UniqueLoginEmail.email == "passkey_user@hcmut.edu.vn")
        .first()
    )
    assert analytics is not None
    assert analytics.login_count >= 3
    assert analytics.last_device_id == "android-pixel-8"

    # 7. Delete passkey + 404 on repeat
    del_resp = client.delete(
        f"/api/auth/passkeys/{web_pk['id']}", headers=bearer_headers
    )
    assert del_resp.status_code == 200
    assert del_resp.json() == {"deleted": True, "id": web_pk["id"]}

    del_again = client.delete(
        f"/api/auth/passkeys/{web_pk['id']}", headers=bearer_headers
    )
    assert del_again.status_code == 404


def test_passkey_rs256_and_admin_redirect(client):
    admin_login = client.post(
        "/api/auth/login",
        json={
            "identifier": settings.ADMIN_EMAIL,
            "password": settings.ADMIN_PASSWORD,
        },
    )
    assert admin_login.status_code == 200
    admin_token = admin_login.json()["access_token"]
    headers = {"Authorization": f"Bearer {admin_token}"}

    opt = client.post("/api/auth/passkey/register/options", headers=headers).json()
    rsa_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    cred_id = secrets.token_bytes(24)
    reg_cred = _build_registration_credential(
        priv_key=rsa_key,
        cred_id=cred_id,
        challenge=opt["options"]["challenge"],
        origin="http://testserver",
        rp_id="testserver",
        counter=0,
    )
    ver = client.post(
        "/api/auth/passkey/register/verify",
        headers=headers,
        json={"challenge_id": opt["challenge_id"], "credential": reg_cred, "device_name": "RSA Key"},
    )
    assert ver.status_code == 201, ver.text

    login_opt = client.post("/api/auth/passkey/login/options").json()
    assertion = _build_authentication_credential(
        priv_key=rsa_key,
        cred_id=cred_id,
        challenge=login_opt["options"]["challenge"],
        origin="http://testserver",
        rp_id="testserver",
        counter=0,
    )
    login_ver = client.post(
        "/api/auth/passkey/login/verify",
        json={"challenge_id": login_opt["challenge_id"], "credential": assertion},
    )
    assert login_ver.status_code == 200, login_ver.text
    assert login_ver.json()["redirect"] == "/admin"


def test_passkey_security_rejections_and_user_cascade(client, db_session):
    token, user_id = _register_student(client, email="cascade_pk@hcmut.edu.vn")
    headers = {"Authorization": f"Bearer {token}"}

    # Register valid passkey
    opt = client.post("/api/auth/passkey/register/options", headers=headers).json()
    priv_key = ec.generate_private_key(ec.SECP256R1())
    cred_id = secrets.token_bytes(32)
    reg_cred = _build_registration_credential(
        priv_key=priv_key,
        cred_id=cred_id,
        challenge=opt["options"]["challenge"],
        origin="http://testserver",
        rp_id="testserver",
        counter=10,
    )
    reg_res = client.post(
        "/api/auth/passkey/register/verify",
        headers=headers,
        json={"challenge_id": opt["challenge_id"], "credential": reg_cred, "device_name": "Main"},
    )
    assert reg_res.status_code == 201
    pk_id = reg_res.json()["passkey"]["id"]

    # Reusing the same challenge_id fails with 400
    replay_res = client.post(
        "/api/auth/passkey/register/verify",
        headers=headers,
        json={"challenge_id": opt["challenge_id"], "credential": reg_cred},
    )
    assert replay_res.status_code == 400

    # Wrong origin rejected on registration (400)
    opt_bad = client.post("/api/auth/passkey/register/options", headers=headers).json()
    bad_origin_cred = _build_registration_credential(
        priv_key=ec.generate_private_key(ec.SECP256R1()),
        cred_id=secrets.token_bytes(16),
        challenge=opt_bad["options"]["challenge"],
        origin="https://evil.example.com",
        rp_id="testserver",
    )
    assert (
        client.post(
            "/api/auth/passkey/register/verify",
            headers=headers,
            json={"challenge_id": opt_bad["challenge_id"], "credential": bad_origin_cred},
        ).status_code
        == 400
    )

    # Invalid signature rejected with 401 and does not advance counter
    login_opt = client.post("/api/auth/passkey/login/options").json()
    wrong_key = ec.generate_private_key(ec.SECP256R1())
    bad_sig_assertion = _build_authentication_credential(
        priv_key=wrong_key,
        cred_id=cred_id,
        challenge=login_opt["options"]["challenge"],
        origin="http://testserver",
        rp_id="testserver",
        counter=11,
    )
    bad_sig_resp = client.post(
        "/api/auth/passkey/login/verify",
        json={"challenge_id": login_opt["challenge_id"], "credential": bad_sig_assertion},
    )
    assert bad_sig_resp.status_code == 401

    # Counter rollback rejected with 401 (stored is 10, assertion sends 9)
    login_opt_rb = client.post("/api/auth/passkey/login/options").json()
    rollback_assertion = _build_authentication_credential(
        priv_key=priv_key,
        cred_id=cred_id,
        challenge=login_opt_rb["options"]["challenge"],
        origin="http://testserver",
        rp_id="testserver",
        counter=9,
    )
    assert (
        client.post(
            "/api/auth/passkey/login/verify",
            json={"challenge_id": login_opt_rb["challenge_id"], "credential": rollback_assertion},
        ).status_code
        == 401
    )

    # Expired login challenge rejected with 400
    expired_ch = WebauthnChallenge(
        id=str(secrets.token_hex(16)),
        challenge=b64url_encode(secrets.token_bytes(32)),
        user_id=None,
        purpose="login",
        expires_at=utc_now() - timedelta(minutes=1),
        created_at=utc_now() - timedelta(minutes=6),
    )
    db_session.add(expired_ch)
    db_session.commit()
    expired_assertion = _build_authentication_credential(
        priv_key=priv_key,
        cred_id=cred_id,
        challenge=expired_ch.challenge,
        origin="http://testserver",
        rp_id="testserver",
        counter=12,
    )
    assert (
        client.post(
            "/api/auth/passkey/login/verify",
            json={"challenge_id": expired_ch.id, "credential": expired_assertion},
        ).status_code
        == 400
    )

    # Create a pending register challenge for cascade test, then delete user as admin
    client.post("/api/auth/passkey/register/options", headers=headers)
    admin_token = client.post(
        "/api/auth/login",
        json={
            "identifier": settings.ADMIN_EMAIL,
            "password": settings.ADMIN_PASSWORD,
        },
    ).json()["access_token"]
    del_user_resp = client.delete(
        f"/admin/users/{user_id}",
        headers={"Authorization": f"Bearer {admin_token}"},
    )
    assert del_user_resp.status_code == 200

    db_session.expire_all()
    assert db_session.get(UserPasskey, pk_id) is None
    assert (
        db_session.query(WebauthnChallenge)
        .filter(WebauthnChallenge.user_id == user_id)
        .count()
        == 0
    )


def test_portal_templates_render_passkey_ui(client):
    login_html = client.get("/login").text
    assert 'id="btn-passkey-login"' in login_html
    assert 'id="passkey-login-error"' in login_html

    token, _user_id = _register_student(client, email="ui_student@hcmut.edu.vn")
    portal_resp = client.get("/portal", headers={"Cookie": f"admin_token={token}"})
    assert portal_resp.status_code == 200
    portal_html = portal_resp.text
    assert 'data-nav-tab="security"' in portal_html
    assert 'id="panel-security"' in portal_html
    assert 'data-panel="security"' in portal_html
    assert 'id="passkey-device-name"' in portal_html
    assert 'id="btn-register-passkey"' in portal_html
    assert 'id="passkey-feedback"' in portal_html
    assert 'id="passkey-list"' in portal_html
