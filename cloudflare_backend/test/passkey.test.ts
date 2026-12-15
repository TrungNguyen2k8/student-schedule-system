/// <reference types="@cloudflare/vitest-pool-workers" />
import { applyD1Migrations, env, SELF, type D1Migration } from "cloudflare:test";
import { beforeEach, describe, expect, it } from "vitest";
import {
  bytesToBase64Url,
  DEFAULT_ANDROID_CERT_SHA256,
  hexToBase64UrlNoPad,
} from "../src/security";
import type {
  Env,
  UniqueLoginEmailRow,
  UserOut,
  UserPasskeyOut,
  UserPasskeyRow,
} from "../src/types";

type TestEnv = Env & { TEST_MIGRATIONS: D1Migration[] };
const testEnv = env as unknown as TestEnv;

const encoder = new TextEncoder();

// Minimal deterministic CBOR encoder for WebAuthn COSE keys & attestationObject
function cborEncodeUint(majorType: number, n: number): Uint8Array {
  const mt = majorType << 5;
  if (n < 24) return new Uint8Array([mt | n]);
  if (n < 0x100) return new Uint8Array([mt | 24, n]);
  if (n < 0x10000) return new Uint8Array([mt | 25, (n >> 8) & 0xff, n & 0xff]);
  return new Uint8Array([
    mt | 26,
    (n >>> 24) & 0xff,
    (n >>> 16) & 0xff,
    (n >>> 8) & 0xff,
    n & 0xff,
  ]);
}

function concatBytes(...chunks: Uint8Array[]): Uint8Array {
  const total = chunks.reduce((sum, c) => sum + c.length, 0);
  const out = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    out.set(chunk, offset);
    offset += chunk.length;
  }
  return out;
}

function cborEncode(value: unknown): Uint8Array {
  if (typeof value === "number") {
    if (value >= 0) {
      return cborEncodeUint(0, value);
    }
    return cborEncodeUint(1, -1 - value);
  }
  if (typeof value === "string") {
    const utf8 = encoder.encode(value);
    return concatBytes(cborEncodeUint(3, utf8.length), utf8);
  }
  if (value instanceof Uint8Array) {
    return concatBytes(cborEncodeUint(2, value.length), value);
  }
  if (Array.isArray(value)) {
    const items = value.map(cborEncode);
    return concatBytes(cborEncodeUint(4, value.length), ...items);
  }
  if (value instanceof Map) {
    const entries: Uint8Array[] = [cborEncodeUint(5, value.size)];
    for (const [k, v] of value.entries()) {
      entries.push(cborEncode(k), cborEncode(v));
    }
    return concatBytes(...entries);
  }
  if (value && typeof value === "object") {
    const keys = Object.keys(value);
    const entries: Uint8Array[] = [cborEncodeUint(5, keys.length)];
    for (const k of keys) {
      entries.push(cborEncode(k), cborEncode((value as Record<string, unknown>)[k]));
    }
    return concatBytes(...entries);
  }
  throw new Error(`Unsupported CBOR value: ${String(value)}`);
}

function base64UrlToUint8Array(b64url: string): Uint8Array {
  let b64 = b64url.replace(/-/g, "+").replace(/_/g, "/");
  const mod = b64.length % 4;
  if (mod === 2) b64 += "==";
  else if (mod === 3) b64 += "=";
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) {
    out[i] = bin.charCodeAt(i);
  }
  return out;
}

// Convert 64-byte IEEE P1363 (r || s) ECDSA signature into ASN.1 DER format
function p1363ToDer(sigBytes: Uint8Array): Uint8Array {
  if (sigBytes.length !== 64) {
    throw new Error(`Expected 64-byte P-256 signature, got ${sigBytes.length}`);
  }
  const encodeInt = (raw: Uint8Array): Uint8Array => {
    let start = 0;
    while (start < raw.length - 1 && raw[start] === 0) {
      start++;
    }
    const trimmed = raw.slice(start);
    const needsPad = (trimmed[0] & 0x80) !== 0;
    const body = needsPad ? concatBytes(new Uint8Array([0x00]), trimmed) : trimmed;
    return concatBytes(new Uint8Array([0x02, body.length]), body);
  };
  const rDer = encodeInt(sigBytes.slice(0, 32));
  const sDer = encodeInt(sigBytes.slice(32, 64));
  const seqBody = concatBytes(rDer, sDer);
  return concatBytes(new Uint8Array([0x30, seqBody.length]), seqBody);
}

interface SimulatedAuthenticator {
  credentialId: Uint8Array;
  credentialIdB64: string;
  keyPair: CryptoKeyPair;
  counter: number;
}

async function createSimulatedAuthenticator(
  seedByte = 0x11
): Promise<SimulatedAuthenticator> {
  const keyPair = (await crypto.subtle.generateKey(
    { name: "ECDSA", namedCurve: "P-256" },
    true,
    ["sign", "verify"]
  )) as CryptoKeyPair;

  const credentialId = new Uint8Array(32);
  crypto.getRandomValues(credentialId);
  credentialId[0] = seedByte;

  return {
    credentialId,
    credentialIdB64: bytesToBase64Url(credentialId),
    keyPair,
    counter: 0,
  };
}

async function buildRegistrationCredential(
  auth: SimulatedAuthenticator,
  challenge: string,
  origin: string,
  rpId = "example.com"
) {
  const jwk = (await crypto.subtle.exportKey(
    "jwk",
    auth.keyPair.publicKey
  )) as JsonWebKey;
  const xBytes = base64UrlToUint8Array(jwk.x!);
  const yBytes = base64UrlToUint8Array(jwk.y!);

  // COSE EC2 P-256 key map: {1: 2, 3: -7, -1: 1, -2: x, -3: y}
  const coseKeyMap = new Map<number, unknown>([
    [1, 2],
    [3, -7],
    [-1, 1],
    [-2, xBytes],
    [-3, yBytes],
  ]);
  const cosePublicKey = cborEncode(coseKeyMap);

  const rpIdHash = new Uint8Array(
    await crypto.subtle.digest("SHA-256", encoder.encode(rpId))
  );
  // Flags: UP (0x01) | UV (0x04) | BE (0x08) | BS (0x10) | AT (0x40) = 0x5d
  const flags = new Uint8Array([0x5d]);
  const counterBytes = new Uint8Array(4);
  new DataView(counterBytes.buffer).setUint32(0, auth.counter, false);
  const aaguid = new Uint8Array(16); // zero AAGUID
  const credLen = new Uint8Array(2);
  new DataView(credLen.buffer).setUint16(0, auth.credentialId.length, false);

  const authData = concatBytes(
    rpIdHash,
    flags,
    counterBytes,
    aaguid,
    credLen,
    auth.credentialId,
    cosePublicKey
  );

  const attestationObject = cborEncode({
    fmt: "none",
    attStmt: {},
    authData,
  });

  const clientDataJSON = encoder.encode(
    JSON.stringify({
      type: "webauthn.create",
      challenge,
      origin,
      crossOrigin: false,
    })
  );

  return {
    id: auth.credentialIdB64,
    rawId: auth.credentialIdB64,
    type: "public-key",
    clientExtensionResults: {},
    response: {
      clientDataJSON: bytesToBase64Url(clientDataJSON),
      attestationObject: bytesToBase64Url(attestationObject),
      transports: ["internal", "hybrid"],
    },
  };
}

async function buildAuthenticationCredential(
  auth: SimulatedAuthenticator,
  challenge: string,
  origin: string,
  rpId = "example.com",
  nextCounter?: number
) {
  if (nextCounter !== undefined) {
    auth.counter = nextCounter;
  }

  const rpIdHash = new Uint8Array(
    await crypto.subtle.digest("SHA-256", encoder.encode(rpId))
  );
  // Flags: UP (0x01) | UV (0x04) | BE (0x08) | BS (0x10) = 0x1d
  const flags = new Uint8Array([0x1d]);
  const counterBytes = new Uint8Array(4);
  new DataView(counterBytes.buffer).setUint32(0, auth.counter, false);
  const authenticatorData = concatBytes(rpIdHash, flags, counterBytes);

  const clientDataJSON = encoder.encode(
    JSON.stringify({
      type: "webauthn.get",
      challenge,
      origin,
      crossOrigin: false,
    })
  );
  const clientDataHash = new Uint8Array(
    await crypto.subtle.digest("SHA-256", clientDataJSON)
  );
  const signatureBase = concatBytes(authenticatorData, clientDataHash);

  const rawSig = new Uint8Array(
    await crypto.subtle.sign(
      { name: "ECDSA", hash: "SHA-256" },
      auth.keyPair.privateKey,
      signatureBase
    )
  );
  const derSig = p1363ToDer(rawSig);

  return {
    id: auth.credentialIdB64,
    rawId: auth.credentialIdB64,
    type: "public-key",
    clientExtensionResults: {},
    response: {
      clientDataJSON: bytesToBase64Url(clientDataJSON),
      authenticatorData: bytesToBase64Url(authenticatorData),
      signature: bytesToBase64Url(derSig),
    },
  };
}

async function registerStudent(
  email: string,
  username: string,
  fullName = "Student Test"
) {
  const resp = await SELF.fetch("http://example.com/api/auth/register", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      email,
      username,
      password: "Password@123",
      full_name: fullName,
    }),
  });
  expect(resp.status).toBe(201);
  return (await resp.json()) as {
    access_token: string;
    user: UserOut;
  };
}

async function loginAdminWeb(): Promise<string> {
  const form = new URLSearchParams();
  form.set("identifier", testEnv.ADMIN_EMAIL);
  form.set("password", testEnv.ADMIN_PASSWORD || "");

  const resp = await SELF.fetch("http://example.com/admin/login", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: form.toString(),
    redirect: "manual",
  });
  expect(resp.status).toBe(303);
  const setCookie = resp.headers.get("set-cookie") || "";
  const match = /admin_token=([^;]+)/.exec(setCookie);
  if (!match) {
    throw new Error(`Missing admin_token cookie: ${setCookie}`);
  }
  return `admin_token=${match[1]}`;
}

describe("WebAuthn / Passkey & Asset Links API", () => {
  beforeEach(async () => {
    await applyD1Migrations(testEnv.DB, testEnv.TEST_MIGRATIONS);
  });

  it("serves /.well-known/assetlinks.json with Android Credential Manager permissions and computes apk-key-hash", async () => {
    expect(hexToBase64UrlNoPad(DEFAULT_ANDROID_CERT_SHA256)).toBe(
      "ONF-y61zFv0zxzAu4GniMqu_MNXsVw7xTDEBgbIgUuI"
    );

    const resp = await SELF.fetch("http://example.com/.well-known/assetlinks.json");
    expect(resp.status).toBe(200);
    expect(resp.headers.get("content-type")).toContain("application/json");
    expect(resp.headers.get("cache-control")).toBe("public, max-age=3600");

    const body = (await resp.json()) as Array<{
      relation: string[];
      target: {
        namespace: string;
        package_name: string;
        sha256_cert_fingerprints: string[];
      };
    }>;
    expect(Array.isArray(body)).toBe(true);
    expect(body).toHaveLength(1);
    expect(body[0].relation).toEqual([
      "delegate_permission/common.handle_all_urls",
      "delegate_permission/common.get_login_creds",
    ]);
    expect(body[0].target).toEqual({
      namespace: "android_app",
      package_name: "com.student.schedule",
      sha256_cert_fingerprints: [DEFAULT_ANDROID_CERT_SHA256],
    });
  });

  it("enforces auth guards and supports full Web browser passkey registration, login with cookie, listing, and deletion", async () => {
    expect(
      (
        await SELF.fetch("http://example.com/api/auth/passkey/register/options", {
          method: "POST",
        })
      ).status
    ).toBe(401);
    expect(
      (
        await SELF.fetch("http://example.com/api/auth/passkey/register/verify", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({}),
        })
      ).status
    ).toBe(401);
    expect(
      (await SELF.fetch("http://example.com/api/auth/passkeys")).status
    ).toBe(401);
    expect(
      (
        await SELF.fetch("http://example.com/api/auth/passkeys/missing-id", {
          method: "DELETE",
        })
      ).status
    ).toBe(401);

    const student = await registerStudent(
      "passkey_web@hcmut.edu.vn",
      "passkey_web",
      "Passkey Web Student"
    );
    const other = await registerStudent(
      "other_user@hcmut.edu.vn",
      "other_user",
      "Other User"
    );

    const auth = await createSimulatedAuthenticator(0x21);

    // 1. Register options (Bearer)
    const regOptResp = await SELF.fetch(
      "http://example.com/api/auth/passkey/register/options",
      {
        method: "POST",
        headers: { Authorization: `Bearer ${student.access_token}` },
      }
    );
    expect(regOptResp.status).toBe(200);
    const regOpt = (await regOptResp.json()) as {
      challenge_id: string;
      options: {
        rp: { id: string; name: string };
        user: { name: string; displayName: string };
        challenge: string;
        pubKeyCredParams: Array<{ alg: number }>;
        excludeCredentials: Array<{ id: string }>;
      };
    };
    expect(regOpt.challenge_id).toBeTruthy();
    expect(regOpt.options.rp.id).toBe("example.com");
    expect(regOpt.options.rp.name).toBe("BK Cal");
    expect(regOpt.options.user.name).toBe("passkey_web@hcmut.edu.vn");
    expect(regOpt.options.pubKeyCredParams.map((p) => p.alg)).toEqual([-7, -257]);
    expect(regOpt.options.excludeCredentials).toEqual([]);

    // 2. Register verify (Web origin)
    const regCred = await buildRegistrationCredential(
      auth,
      regOpt.options.challenge,
      "http://example.com",
      "example.com"
    );
    const regVerifyResp = await SELF.fetch(
      "http://example.com/api/auth/passkey/register/verify",
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${student.access_token}`,
        },
        body: JSON.stringify({
          challenge_id: regOpt.challenge_id,
          credential: regCred,
          device_name: "Chrome on Windows",
        }),
      }
    );
    expect(regVerifyResp.status).toBe(201);
    const regVerified = (await regVerifyResp.json()) as {
      passkey: UserPasskeyOut;
    };
    expect(regVerified.passkey.credential_id).toBe(auth.credentialIdB64);
    expect(regVerified.passkey.device_name).toBe("Chrome on Windows");
    expect(regVerified.passkey.device_type).toBe("multiDevice");
    expect(regVerified.passkey.backed_up).toBe(true);
    expect(regVerified.passkey.last_used_at).toBeNull();

    // Challenge is single-use: replaying it fails with 400
    const replayRegResp = await SELF.fetch(
      "http://example.com/api/auth/passkey/register/verify",
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${student.access_token}`,
        },
        body: JSON.stringify({
          challenge_id: regOpt.challenge_id,
          credential: regCred,
        }),
      }
    );
    expect(replayRegResp.status).toBe(400);

    // Subsequent register/options includes existing credential in excludeCredentials (tested with admin_token cookie)
    const regOpt2Resp = await SELF.fetch(
      "http://example.com/api/auth/passkey/register/options",
      {
        method: "POST",
        headers: { Cookie: `admin_token=${student.access_token}` },
      }
    );
    expect(regOpt2Resp.status).toBe(200);
    const regOpt2 = (await regOpt2Resp.json()) as {
      options: { excludeCredentials: Array<{ id: string }> };
    };
    expect(regOpt2.options.excludeCredentials.map((c) => c.id)).toContain(
      auth.credentialIdB64
    );

    // 3. Login options (empty identifier -> empty allowCredentials; with identifier -> populated)
    const loginOptEmptyResp = await SELF.fetch(
      "http://example.com/api/auth/passkey/login/options",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({}),
      }
    );
    expect(loginOptEmptyResp.status).toBe(200);
    const loginOptEmpty = (await loginOptEmptyResp.json()) as {
      challenge_id: string;
      options: { challenge: string; allowCredentials: Array<{ id: string }> };
    };
    expect(loginOptEmpty.options.allowCredentials).toEqual([]);

    const loginOptIdResp = await SELF.fetch(
      "http://example.com/api/auth/passkey/login/options",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ identifier: "passkey_web@hcmut.edu.vn" }),
      }
    );
    expect(loginOptIdResp.status).toBe(200);
    const loginOptId = (await loginOptIdResp.json()) as {
      challenge_id: string;
      options: { challenge: string; allowCredentials: Array<{ id: string }> };
    };
    expect(loginOptId.options.allowCredentials.map((c) => c.id)).toEqual([
      auth.credentialIdB64,
    ]);

    // 4. Login verify (Web portal with set_cookie: true)
    const assertion = await buildAuthenticationCredential(
      auth,
      loginOptId.options.challenge,
      "http://example.com",
      "example.com",
      1
    );
    const loginVerifyResp = await SELF.fetch(
      "http://example.com/api/auth/passkey/login/verify",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          challenge_id: loginOptId.challenge_id,
          credential: assertion,
          set_cookie: true,
        }),
      }
    );
    expect(loginVerifyResp.status).toBe(200);
    const loginData = (await loginVerifyResp.json()) as {
      access_token: string;
      token_type: string;
      user: UserOut;
      redirect: string;
    };
    expect(loginData.token_type).toBe("bearer");
    expect(loginData.access_token).toBeTruthy();
    expect(loginData.user.email).toBe("passkey_web@hcmut.edu.vn");
    expect(loginData.redirect).toBe("/portal");
    const setCookieHeader = loginVerifyResp.headers.get("set-cookie") || "";
    expect(setCookieHeader).toContain("admin_token=");
    expect(setCookieHeader.toLowerCase()).toContain("httponly");

    // Verify counter & last_used_at updated in DB + unique_login_emails recorded
    const dbPk = await testEnv.DB.prepare(
      "SELECT * FROM user_passkeys WHERE id = ?"
    )
      .bind(regVerified.passkey.id)
      .first<UserPasskeyRow>();
    expect(dbPk!.counter).toBe(1);
    expect(dbPk!.last_used_at).not.toBeNull();

    const uniqueLogin = await testEnv.DB.prepare(
      "SELECT * FROM unique_login_emails WHERE email = ?"
    )
      .bind("passkey_web@hcmut.edu.vn")
      .first<UniqueLoginEmailRow>();
    expect(uniqueLogin).not.toBeNull();
    expect(uniqueLogin!.last_device_id).toBe("web-portal");

    // 5. List passkeys via admin_token cookie
    const listResp = await SELF.fetch("http://example.com/api/auth/passkeys", {
      headers: { Cookie: `admin_token=${loginData.access_token}` },
    });
    expect(listResp.status).toBe(200);
    const listData = (await listResp.json()) as { passkeys: UserPasskeyOut[] };
    expect(listData.passkeys).toHaveLength(1);
    expect(listData.passkeys[0].id).toBe(regVerified.passkey.id);
    expect(listData.passkeys[0].last_used_at).not.toBeNull();

    // 6. Another user cannot delete this passkey
    const crossDelResp = await SELF.fetch(
      `http://example.com/api/auth/passkeys/${regVerified.passkey.id}`,
      {
        method: "DELETE",
        headers: { Authorization: `Bearer ${other.access_token}` },
      }
    );
    expect(crossDelResp.status).toBe(404);

    // 7. Owner deletes passkey
    const delResp = await SELF.fetch(
      `http://example.com/api/auth/passkeys/${regVerified.passkey.id}`,
      {
        method: "DELETE",
        headers: { Cookie: `admin_token=${loginData.access_token}` },
      }
    );
    expect(delResp.status).toBe(200);
    expect(await delResp.json()).toEqual({
      deleted: true,
      id: regVerified.passkey.id,
    });

    // Second delete returns 404
    const delAgainResp = await SELF.fetch(
      `http://example.com/api/auth/passkeys/${regVerified.passkey.id}`,
      {
        method: "DELETE",
        headers: { Authorization: `Bearer ${student.access_token}` },
      }
    );
    expect(delAgainResp.status).toBe(404);
  });

  it("supports Android Credential Manager APK origin (android:apk-key-hash:...) and rejects unknown origins/signatures/counters", async () => {
    const student = await registerStudent(
      "android_pk@hcmut.edu.vn",
      "android_pk",
      "Android Passkey User"
    );
    const androidOrigin = `android:apk-key-hash:${hexToBase64UrlNoPad(
      DEFAULT_ANDROID_CERT_SHA256
    )}`;
    const auth = await createSimulatedAuthenticator(0x44);

    // Reject unknown Android APK origin during registration
    const badOptResp = await SELF.fetch(
      "http://example.com/api/auth/passkey/register/options",
      {
        method: "POST",
        headers: { Authorization: `Bearer ${student.access_token}` },
      }
    );
    const badOpt = (await badOptResp.json()) as {
      challenge_id: string;
      options: { challenge: string };
    };
    const badOriginCred = await buildRegistrationCredential(
      auth,
      badOpt.options.challenge,
      "android:apk-key-hash:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
      "example.com"
    );
    const badRegResp = await SELF.fetch(
      "http://example.com/api/auth/passkey/register/verify",
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${student.access_token}`,
        },
        body: JSON.stringify({
          challenge_id: badOpt.challenge_id,
          credential: badOriginCred,
          device_name: "Evil APK",
        }),
      }
    );
    expect(badRegResp.status).toBe(400);

    // Register with valid Android APK origin
    const regOptResp = await SELF.fetch(
      "http://example.com/api/auth/passkey/register/options",
      {
        method: "POST",
        headers: { Authorization: `Bearer ${student.access_token}` },
      }
    );
    expect(regOptResp.status).toBe(200);
    const regOpt = (await regOptResp.json()) as {
      challenge_id: string;
      options: { challenge: string };
    };
    const androidCred = await buildRegistrationCredential(
      auth,
      regOpt.options.challenge,
      androidOrigin,
      "example.com"
    );
    const regVerifyResp = await SELF.fetch(
      "http://example.com/api/auth/passkey/register/verify",
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${student.access_token}`,
        },
        body: JSON.stringify({
          challenge_id: regOpt.challenge_id,
          credential: androidCred,
          device_name: "Pixel 9",
        }),
      }
    );
    expect(regVerifyResp.status).toBe(201);

    // Authenticate from Android APK origin with counter = 5 and device_id
    const loginOptResp = await SELF.fetch(
      "http://example.com/api/auth/passkey/login/options",
      { method: "POST" }
    );
    expect(loginOptResp.status).toBe(200);
    const loginOpt = (await loginOptResp.json()) as {
      challenge_id: string;
      options: { challenge: string };
    };

    const androidAssertion = await buildAuthenticationCredential(
      auth,
      loginOpt.options.challenge,
      androidOrigin,
      "example.com",
      5
    );
    const loginVerifyResp = await SELF.fetch(
      "http://example.com/api/auth/passkey/login/verify",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          challenge_id: loginOpt.challenge_id,
          credential: androidAssertion,
          device_id: "pixel-9-credman",
        }),
      }
    );
    expect(loginVerifyResp.status).toBe(200);
    expect(loginVerifyResp.headers.get("set-cookie")).toBeNull();
    const loginData = (await loginVerifyResp.json()) as {
      access_token: string;
      user: UserOut;
    };
    expect(loginData.user.email).toBe("android_pk@hcmut.edu.vn");

    const uniqueLogin = await testEnv.DB.prepare(
      "SELECT * FROM unique_login_emails WHERE email = ?"
    )
      .bind("android_pk@hcmut.edu.vn")
      .first<UniqueLoginEmailRow>();
    expect(uniqueLogin!.last_device_id).toBe("pixel-9-credman");

    // Reject stale/replayed counter (counter = 4 <= stored 5) -> 401
    const replayOptResp = await SELF.fetch(
      "http://example.com/api/auth/passkey/login/options",
      { method: "POST" }
    );
    const replayOpt = (await replayOptResp.json()) as {
      challenge_id: string;
      options: { challenge: string };
    };
    const staleCounterAssertion = await buildAuthenticationCredential(
      auth,
      replayOpt.options.challenge,
      androidOrigin,
      "example.com",
      4
    );
    const staleResp = await SELF.fetch(
      "http://example.com/api/auth/passkey/login/verify",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          challenge_id: replayOpt.challenge_id,
          credential: staleCounterAssertion,
        }),
      }
    );
    expect(staleResp.status).toBe(401);

    // Reject invalid signature -> 401
    const badSigOptResp = await SELF.fetch(
      "http://example.com/api/auth/passkey/login/options",
      { method: "POST" }
    );
    const badSigOpt = (await badSigOptResp.json()) as {
      challenge_id: string;
      options: { challenge: string };
    };
    const tamperedAssertion = await buildAuthenticationCredential(
      auth,
      badSigOpt.options.challenge,
      androidOrigin,
      "example.com",
      6
    );
    const sigBytes = base64UrlToUint8Array(tamperedAssertion.response.signature);
    sigBytes[sigBytes.length - 1] ^= 0xff;
    tamperedAssertion.response.signature = bytesToBase64Url(sigBytes);

    const badSigResp = await SELF.fetch(
      "http://example.com/api/auth/passkey/login/verify",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          challenge_id: badSigOpt.challenge_id,
          credential: tamperedAssertion,
        }),
      }
    );
    expect(badSigResp.status).toBe(401);

    // Reject invalid/non-existent challenge -> 400
    const badChallengeResp = await SELF.fetch(
      "http://example.com/api/auth/passkey/login/verify",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          challenge_id: "nonexistent-challenge",
          credential: tamperedAssertion,
        }),
      }
    );
    expect(badChallengeResp.status).toBe(400);
  });

  it("deletes user_passkeys and webauthn_challenges on DELETE /admin/users/:id and serves Passkey UI elements", async () => {
    const adminCookie = await loginAdminWeb();
    const student = await registerStudent(
      "cascade_pk@hcmut.edu.vn",
      "cascade_pk",
      "Cascade Passkey User"
    );

    const auth = await createSimulatedAuthenticator(0x77);
    const regOptResp = await SELF.fetch(
      "http://example.com/api/auth/passkey/register/options",
      {
        method: "POST",
        headers: { Authorization: `Bearer ${student.access_token}` },
      }
    );
    const regOpt = (await regOptResp.json()) as {
      challenge_id: string;
      options: { challenge: string };
    };
    const cred = await buildRegistrationCredential(
      auth,
      regOpt.options.challenge,
      "http://example.com",
      "example.com"
    );
    const regVerify = await SELF.fetch(
      "http://example.com/api/auth/passkey/register/verify",
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${student.access_token}`,
        },
        body: JSON.stringify({
          challenge_id: regOpt.challenge_id,
          credential: cred,
          device_name: "To Be Deleted",
        }),
      }
    );
    expect(regVerify.status).toBe(201);

    // Leave an open registration challenge for this user as well
    const openChallengeResp = await SELF.fetch(
      "http://example.com/api/auth/passkey/register/options",
      {
        method: "POST",
        headers: { Authorization: `Bearer ${student.access_token}` },
      }
    );
    expect(openChallengeResp.status).toBe(200);

    expect(
      (
        await testEnv.DB.prepare(
          "SELECT COUNT(*) AS cnt FROM user_passkeys WHERE user_id = ?"
        )
          .bind(student.user.id)
          .first<{ cnt: number }>()
      )?.cnt
    ).toBe(1);
    expect(
      (
        await testEnv.DB.prepare(
          "SELECT COUNT(*) AS cnt FROM webauthn_challenges WHERE user_id = ?"
        )
          .bind(student.user.id)
          .first<{ cnt: number }>()
      )?.cnt
    ).toBe(1);

    // Delete user as admin
    const delUserResp = await SELF.fetch(
      `http://example.com/admin/users/${student.user.id}`,
      {
        method: "DELETE",
        headers: { Cookie: adminCookie },
      }
    );
    expect(delUserResp.status).toBe(200);

    expect(
      (
        await testEnv.DB.prepare(
          "SELECT COUNT(*) AS cnt FROM user_passkeys WHERE user_id = ?"
        )
          .bind(student.user.id)
          .first<{ cnt: number }>()
      )?.cnt
    ).toBe(0);
    expect(
      (
        await testEnv.DB.prepare(
          "SELECT COUNT(*) AS cnt FROM webauthn_challenges WHERE user_id = ?"
        )
          .bind(student.user.id)
          .first<{ cnt: number }>()
      )?.cnt
    ).toBe(0);

    // Verify Web Portal UI & static JS include Passkey elements and i18n
    const loginHtml = await (await SELF.fetch("http://example.com/login")).text();
    expect(loginHtml).toContain('id="btn-passkey-login"');
    expect(loginHtml).toContain('id="passkey-login-error"');

    const adminPortalHtml = await (
      await SELF.fetch("http://example.com/admin", {
        headers: { Cookie: adminCookie },
      })
    ).text();
    expect(adminPortalHtml).toContain('data-nav-tab="security"');
    expect(adminPortalHtml).toContain('id="panel-security"');
    expect(adminPortalHtml).toContain('id="passkey-device-name"');
    expect(adminPortalHtml).toContain('id="btn-register-passkey"');
    expect(adminPortalHtml).toContain('id="passkey-feedback"');
    expect(adminPortalHtml).toContain('id="passkey-list"');

    const portalJs = await (
      await SELF.fetch("http://example.com/static/portal_ui.js")
    ).text();
    expect(portalJs).toContain("btn-passkey-login");
    expect(portalJs).toContain("btn-register-passkey");
    expect(portalJs).toContain("btn-delete-passkey");
    expect(portalJs).toContain("bkcal:langchange");
    expect(portalJs).toContain("passkey.title");
  });
});
