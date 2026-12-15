"""Pure-Python WebAuthn / FIDO2 verification helpers using stdlib and cryptography."""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
import re
import struct
from typing import Any

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric import ec, padding, rsa
from cryptography.hazmat.primitives.asymmetric.utils import encode_dss_signature

_HEX_CLEAN_RE = re.compile(r"[^0-9a-fA-F]")


def b64url_encode(data: bytes) -> str:
    """Encode bytes as unpadded base64url ASCII string."""
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def b64url_decode(val: str) -> bytes:
    """Decode an unpadded or padded base64url string into bytes."""
    if not isinstance(val, str):
        raise ValueError("Expected base64url string")
    cleaned = val.strip()
    if not cleaned:
        raise ValueError("Empty base64url string")
    pad = "=" * ((-len(cleaned)) % 4)
    try:
        return base64.urlsafe_b64decode((cleaned + pad).encode("ascii"))
    except Exception as exc:
        raise ValueError("Invalid base64url encoding") from exc


def sha256_fingerprint_to_android_origin(fp_hex: str) -> str:
    """Convert a colon-separated SHA-256 hex certificate fingerprint to an Android APK origin."""
    cleaned = _HEX_CLEAN_RE.sub("", fp_hex or "")
    if len(cleaned) != 64:
        raise ValueError("SHA-256 certificate fingerprint must be 32 bytes (64 hex chars)")
    raw = bytes.fromhex(cleaned)
    return f"android:apk-key-hash:{b64url_encode(raw)}"


def _cbor_read_uint(data: bytes, ai: int, offset: int) -> tuple[int, int]:
    if ai < 24:
        return ai, offset
    if ai == 24:
        if offset + 1 > len(data):
            raise ValueError("Truncated CBOR uint8")
        return data[offset], offset + 1
    if ai == 25:
        if offset + 2 > len(data):
            raise ValueError("Truncated CBOR uint16")
        return int.from_bytes(data[offset : offset + 2], "big"), offset + 2
    if ai == 26:
        if offset + 4 > len(data):
            raise ValueError("Truncated CBOR uint32")
        return int.from_bytes(data[offset : offset + 4], "big"), offset + 4
    if ai == 27:
        if offset + 8 > len(data):
            raise ValueError("Truncated CBOR uint64")
        return int.from_bytes(data[offset : offset + 8], "big"), offset + 8
    raise ValueError(f"Unsupported CBOR additional info: {ai}")


def cbor_decode(data: bytes, offset: int = 0) -> tuple[Any, int]:
    """Decode a single RFC 8949 CBOR data item starting at offset, returning (value, next_offset)."""
    if offset >= len(data):
        raise ValueError("Unexpected end of CBOR data")

    initial = data[offset]
    major = initial >> 5
    ai = initial & 0x1F
    pos = offset + 1

    if major == 0:  # Unsigned integer
        val, pos = _cbor_read_uint(data, ai, pos)
        return val, pos

    if major == 1:  # Negative integer
        val, pos = _cbor_read_uint(data, ai, pos)
        return -1 - val, pos

    if major == 2:  # Byte string
        length, pos = _cbor_read_uint(data, ai, pos)
        if pos + length > len(data):
            raise ValueError("Truncated CBOR byte string")
        return bytes(data[pos : pos + length]), pos + length

    if major == 3:  # Text string
        length, pos = _cbor_read_uint(data, ai, pos)
        if pos + length > len(data):
            raise ValueError("Truncated CBOR text string")
        try:
            text = data[pos : pos + length].decode("utf-8")
        except UnicodeDecodeError as exc:
            raise ValueError("Invalid UTF-8 in CBOR text string") from exc
        return text, pos + length

    if major == 4:  # Array
        count, pos = _cbor_read_uint(data, ai, pos)
        items: list[Any] = []
        for _ in range(count):
            item, pos = cbor_decode(data, pos)
            items.append(item)
        return items, pos

    if major == 5:  # Map
        count, pos = _cbor_read_uint(data, ai, pos)
        mapping: dict[Any, Any] = {}
        for _ in range(count):
            key, pos = cbor_decode(data, pos)
            val, pos = cbor_decode(data, pos)
            mapping[key] = val
        return mapping, pos

    if major == 6:  # Semantic tag
        _tag, pos = _cbor_read_uint(data, ai, pos)
        return cbor_decode(data, pos)

    if major == 7:  # Simple values & floats
        if ai == 20:
            return False, pos
        if ai == 21:
            return True, pos
        if ai in (22, 23):
            return None, pos
        if ai == 24:
            if pos + 1 > len(data):
                raise ValueError("Truncated CBOR simple value")
            return data[pos], pos + 1
        if ai == 25:
            if pos + 2 > len(data):
                raise ValueError("Truncated CBOR float16")
            return struct.unpack(">e", data[pos : pos + 2])[0], pos + 2
        if ai == 26:
            if pos + 4 > len(data):
                raise ValueError("Truncated CBOR float32")
            return struct.unpack(">f", data[pos : pos + 4])[0], pos + 4
        if ai == 27:
            if pos + 8 > len(data):
                raise ValueError("Truncated CBOR float64")
            return struct.unpack(">d", data[pos : pos + 8])[0], pos + 8
        raise ValueError(f"Unsupported CBOR major=7 ai={ai}")

    raise ValueError(f"Unsupported CBOR major type: {major}")


def _cose_key_to_public_key(
    cose_key: dict[Any, Any],
) -> tuple[int, ec.EllipticCurvePublicKey | rsa.RSAPublicKey]:
    if not isinstance(cose_key, dict):
        raise ValueError("COSE key must be a CBOR map")

    kty = cose_key.get(1)
    alg = cose_key.get(3)

    if alg == -7:  # ES256 (ECDSA with P-256 & SHA-256)
        if kty != 2 or cose_key.get(-1) != 1:
            raise ValueError("ES256 COSE key must be EC2 P-256")
        x_bytes = cose_key.get(-2)
        y_bytes = cose_key.get(-3)
        if not isinstance(x_bytes, bytes) or not isinstance(y_bytes, bytes):
            raise ValueError("Missing EC2 x/y coordinates")
        if len(x_bytes) != 32 or len(y_bytes) != 32:
            raise ValueError("Invalid P-256 coordinate length")
        pub_key = ec.EllipticCurvePublicNumbers(
            int.from_bytes(x_bytes, "big"),
            int.from_bytes(y_bytes, "big"),
            ec.SECP256R1(),
        ).public_key()
        return -7, pub_key

    if alg == -257:  # RS256 (RSASSA-PKCS1-v1_5 with SHA-256)
        if kty != 3:
            raise ValueError("RS256 COSE key must have kty=3 (RSA)")
        n_bytes = cose_key.get(-1)
        e_bytes = cose_key.get(-2)
        if not isinstance(n_bytes, bytes) or not isinstance(e_bytes, bytes):
            raise ValueError("Missing RSA modulus or exponent")
        if not n_bytes or not e_bytes:
            raise ValueError("Empty RSA modulus or exponent")
        pub_key = rsa.RSAPublicNumbers(
            int.from_bytes(e_bytes, "big"),
            int.from_bytes(n_bytes, "big"),
        ).public_key()
        return -257, pub_key

    raise ValueError(f"Unsupported COSE algorithm: {alg}")


def _verify_client_data(
    client_data_b64: str,
    expected_type: str,
    expected_challenge: str,
    expected_origins: set[str] | list[str] | tuple[str, ...],
) -> bytes:
    client_data_bytes = b64url_decode(client_data_b64)
    try:
        client_data = json.loads(client_data_bytes.decode("utf-8"))
    except Exception as exc:
        raise ValueError("Invalid clientDataJSON") from exc

    if not isinstance(client_data, dict):
        raise ValueError("clientDataJSON must be a JSON object")
    if client_data.get("type") != expected_type:
        raise ValueError(f"Unexpected clientDataJSON.type: {client_data.get('type')}")

    actual_challenge = client_data.get("challenge")
    if not isinstance(actual_challenge, str) or not hmac.compare_digest(
        actual_challenge, expected_challenge
    ):
        raise ValueError("Challenge mismatch")

    origin = client_data.get("origin")
    if not isinstance(origin, str) or origin not in expected_origins:
        raise ValueError(f"Origin not allowed: {origin}")

    return client_data_bytes


def _verify_rp_id_hash(auth_data: bytes, expected_rp_id: str) -> None:
    expected_hash = hashlib.sha256(expected_rp_id.encode("utf-8")).digest()
    if not hmac.compare_digest(auth_data[:32], expected_hash):
        raise ValueError("rpIdHash mismatch")


def verify_registration(
    credential_dict: dict[str, Any],
    expected_challenge: str,
    expected_origins: set[str] | list[str] | tuple[str, ...],
    expected_rp_id: str,
) -> dict[str, Any]:
    """Verify a WebAuthn registration response and return extracted credential metadata."""
    if not isinstance(credential_dict, dict):
        raise ValueError("Invalid credential payload")
    response = credential_dict.get("response")
    if not isinstance(response, dict):
        raise ValueError("Missing credential.response")

    client_data_b64 = response.get("clientDataJSON")
    attestation_b64 = response.get("attestationObject")
    if not isinstance(client_data_b64, str) or not isinstance(attestation_b64, str):
        raise ValueError("Missing clientDataJSON or attestationObject")

    _verify_client_data(
        client_data_b64,
        expected_type="webauthn.create",
        expected_challenge=expected_challenge,
        expected_origins=expected_origins,
    )

    attestation_bytes = b64url_decode(attestation_b64)
    attestation_obj, _ = cbor_decode(attestation_bytes, 0)
    if not isinstance(attestation_obj, dict):
        raise ValueError("attestationObject must be a CBOR map")

    auth_data = attestation_obj.get("authData")
    if not isinstance(auth_data, bytes) or len(auth_data) < 55:
        raise ValueError("Invalid or truncated authData in attestationObject")

    _verify_rp_id_hash(auth_data, expected_rp_id)

    flags = auth_data[32]
    if not (flags & 0x01):
        raise ValueError("User Present (UP) flag is not set")
    if not (flags & 0x40):
        raise ValueError("Attested Credential Data (AT) flag is not set")

    device_type = "multiDevice" if (flags & 0x08) else "singleDevice"
    backed_up = bool(flags & 0x10)
    counter = int.from_bytes(auth_data[33:37], "big")

    cred_id_len = int.from_bytes(auth_data[53:55], "big")
    if cred_id_len <= 0 or 55 + cred_id_len >= len(auth_data):
        raise ValueError("Invalid credentialId length in attestedCredentialData")

    cred_id_bytes = auth_data[55 : 55 + cred_id_len]
    cose_offset = 55 + cred_id_len
    cose_key, cose_end = cbor_decode(auth_data, cose_offset)
    _cose_key_to_public_key(cose_key)

    cose_key_bytes = auth_data[cose_offset:cose_end]
    credential_id = b64url_encode(cred_id_bytes)

    provided_id = credential_dict.get("id")
    if isinstance(provided_id, str) and provided_id and provided_id != credential_id:
        raise ValueError("credential.id does not match attested credentialId")

    raw_transports = response.get("transports")
    if not isinstance(raw_transports, list):
        raw_transports = credential_dict.get("transports")
    transports = (
        [t for t in raw_transports if isinstance(t, str)]
        if isinstance(raw_transports, list)
        else []
    )

    return {
        "credential_id": credential_id,
        "public_key_b64": b64url_encode(cose_key_bytes),
        "counter": counter,
        "transports": transports,
        "device_type": device_type,
        "backed_up": backed_up,
    }


def _verify_ecdsa_p256(
    pub_key: ec.EllipticCurvePublicKey,
    signature: bytes,
    signed_data: bytes,
) -> None:
    if len(signature) == 64:
        # Try ASN.1 DER first only if it starts with SEQUENCE tag 0x30; otherwise raw R||S
        if signature[0] == 0x30:
            try:
                pub_key.verify(signature, signed_data, ec.ECDSA(hashes.SHA256()))
                return
            except (InvalidSignature, ValueError):
                pass
        r = int.from_bytes(signature[:32], "big")
        s = int.from_bytes(signature[32:], "big")
        der_sig = encode_dss_signature(r, s)
        pub_key.verify(der_sig, signed_data, ec.ECDSA(hashes.SHA256()))
        return

    pub_key.verify(signature, signed_data, ec.ECDSA(hashes.SHA256()))


def verify_authentication(
    credential_dict: dict[str, Any],
    stored_cose_key_b64: str,
    stored_counter: int,
    expected_challenge: str,
    expected_origins: set[str] | list[str] | tuple[str, ...],
    expected_rp_id: str,
) -> int:
    """Verify a WebAuthn assertion response and return the updated signature counter."""
    if not isinstance(credential_dict, dict):
        raise ValueError("Invalid credential payload")
    response = credential_dict.get("response")
    if not isinstance(response, dict):
        raise ValueError("Missing credential.response")

    client_data_b64 = response.get("clientDataJSON")
    auth_data_b64 = response.get("authenticatorData")
    signature_b64 = response.get("signature")
    if (
        not isinstance(client_data_b64, str)
        or not isinstance(auth_data_b64, str)
        or not isinstance(signature_b64, str)
    ):
        raise ValueError("Missing clientDataJSON, authenticatorData, or signature")

    client_data_bytes = _verify_client_data(
        client_data_b64,
        expected_type="webauthn.get",
        expected_challenge=expected_challenge,
        expected_origins=expected_origins,
    )

    auth_data = b64url_decode(auth_data_b64)
    if len(auth_data) < 37:
        raise ValueError("Invalid or truncated authenticatorData")

    _verify_rp_id_hash(auth_data, expected_rp_id)

    flags = auth_data[32]
    if not (flags & 0x01):
        raise ValueError("User Present (UP) flag is not set")

    new_counter = int.from_bytes(auth_data[33:37], "big")
    if (stored_counter > 0 or new_counter > 0) and new_counter <= stored_counter:
        raise ValueError("Authenticator counter did not increase")

    cose_key_bytes = b64url_decode(stored_cose_key_b64)
    cose_key, _ = cbor_decode(cose_key_bytes, 0)
    alg, pub_key = _cose_key_to_public_key(cose_key)

    signed_data = auth_data + hashlib.sha256(client_data_bytes).digest()
    sig_bytes = b64url_decode(signature_b64)

    try:
        if alg == -7 and isinstance(pub_key, ec.EllipticCurvePublicKey):
            _verify_ecdsa_p256(pub_key, sig_bytes, signed_data)
        elif alg == -257 and isinstance(pub_key, rsa.RSAPublicKey):
            pub_key.verify(sig_bytes, signed_data, padding.PKCS1v15(), hashes.SHA256())
        else:
            raise ValueError(f"Unsupported COSE algorithm: {alg}")
    except InvalidSignature as exc:
        raise ValueError("Invalid passkey assertion signature") from exc

    return new_counter
