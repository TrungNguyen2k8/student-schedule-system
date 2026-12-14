/// <reference types="@cloudflare/vitest-pool-workers" />
import { applyD1Migrations, env, SELF, type D1Migration } from "cloudflare:test";
import { beforeEach, describe, expect, it } from "vitest";
import {
  decryptSecret,
  deriveUniqueUsername,
  signShortToken,
  validateAvatarUrl,
  verifyPassword,
  verifyShortToken,
} from "../src/security";
import type {
  Env,
  UniqueLoginEmailRow,
  UserOut,
  UserRow,
  WebLoginCodeRow,
} from "../src/types";

type TestEnv = Env & { TEST_MIGRATIONS: D1Migration[] };
const testEnv = env as unknown as TestEnv;

describe("Auth & Security API", () => {
  beforeEach(async () => {
    await applyD1Migrations(testEnv.DB, testEnv.TEST_MIGRATIONS);
  });

  it("registers a new student (201), rejects duplicates (409), and records unique_login_emails", async () => {
    const regResp = await SELF.fetch("http://example.com/api/auth/register", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email: "Alice@hcmut.edu.vn",
        username: "alice",
        password: "Password@123",
        full_name: "Alice Nguyen",
        device_id: "device-A",
      }),
    });
    expect(regResp.status).toBe(201);
    const regData = (await regResp.json()) as {
      access_token: string;
      token_type: string;
      user: UserOut;
    };
    expect(regData.token_type).toBe("bearer");
    expect(regData.access_token).toBeTruthy();
    expect(regData.user.email).toBe("alice@hcmut.edu.vn");
    expect(regData.user.username).toBe("alice");
    expect(regData.user.full_name).toBe("Alice Nguyen");
    expect(regData.user.auth_provider).toBe("sso");
    expect(regData.user.avatar_url).toBe("");
    expect(regData.user.role).toBe("student");
    expect(regData.user.has_hcmut_linked).toBe(false);
    expect(regData.user.schedule_version).toBe(1);

    const dbUser = await testEnv.DB.prepare(
      "SELECT * FROM users WHERE email = ?"
    )
      .bind("alice@hcmut.edu.vn")
      .first<UserRow>();
    expect(dbUser).not.toBeNull();
    expect(dbUser!.password_hash).not.toBe("Password@123");
    expect(dbUser!.password_hash.startsWith("pbkdf2_sha256$100000$")).toBe(true);

    const dupEmail = await SELF.fetch("http://example.com/api/auth/register", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email: "alice@hcmut.edu.vn",
        username: "alice2",
        password: "Password@123",
      }),
    });
    expect(dupEmail.status).toBe(409);

    const dupUser = await SELF.fetch("http://example.com/api/auth/register", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email: "alice2@hcmut.edu.vn",
        username: "alice",
        password: "Password@123",
      }),
    });
    expect(dupUser.status).toBe(409);
  });

  it("restricts SSO /login to admin/contributor (403 for student), allows contributor email/username login (200), rejects wrong password (401)", async () => {
    const regResp = await SELF.fetch("http://example.com/api/auth/register", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email: "bob@hcmut.edu.vn",
        username: "bob_bk",
        password: "Password@123",
        device_id: "pixel-8",
      }),
    });
    expect(regResp.status).toBe(201);
    const regBody = (await regResp.json()) as {
      access_token: string;
      user: UserOut;
    };

    // Student cannot use SSO /login -> 403
    const studentLogin = await SELF.fetch("http://example.com/api/auth/login", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        identifier: "bob@hcmut.edu.vn",
        password: "Password@123",
      }),
    });
    expect(studentLogin.status).toBe(403);
    const studentLoginBody = (await studentLogin.json()) as { detail: string };
    expect(studentLoginBody.detail).toContain("Admin and Contributor");

    // Promote Bob to contributor so SSO login is allowed
    await testEnv.DB.prepare("UPDATE users SET role = 'contributor' WHERE id = ?")
      .bind(regBody.user.id)
      .run();

    // Wrong password on contributor -> 401
    const badLogin = await SELF.fetch("http://example.com/api/auth/login", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        identifier: "bob@hcmut.edu.vn",
        password: "WrongPassword",
      }),
    });
    expect(badLogin.status).toBe(401);

    // Wrong password on admin -> 401
    const badAdminLogin = await SELF.fetch("http://example.com/api/auth/login", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        identifier: testEnv.ADMIN_EMAIL,
        password: "WrongPassword",
      }),
    });
    expect(badAdminLogin.status).toBe(401);

    // Login by email -> 200
    const emailLogin = await SELF.fetch("http://example.com/api/auth/login", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        identifier: "BOB@hcmut.edu.vn",
        password: "Password@123",
        device_id: "pixel-8",
      }),
    });
    expect(emailLogin.status).toBe(200);

    // Login by username -> 200
    const usernameLogin = await SELF.fetch("http://example.com/api/auth/login", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        identifier: "bob_bk",
        password: "Password@123",
        device_id: "iphone-15",
      }),
    });
    expect(usernameLogin.status).toBe(200);
    const usernameLoginBody = (await usernameLogin.json()) as {
      access_token: string;
      user: UserOut;
    };
    expect(usernameLoginBody.user.email).toBe("bob@hcmut.edu.vn");
    expect(usernameLoginBody.user.role).toBe("contributor");

    const uniqueRows = await testEnv.DB.prepare(
      "SELECT * FROM unique_login_emails WHERE email = ?"
    )
      .bind("bob@hcmut.edu.vn")
      .all<UniqueLoginEmailRow>();
    expect(uniqueRows.results?.length).toBe(1);
    expect(uniqueRows.results?.[0].login_count).toBe(3);
    expect(uniqueRows.results?.[0].last_device_id).toBe("iphone-15");

    const meUnauth = await SELF.fetch("http://example.com/api/auth/me");
    expect(meUnauth.status).toBe(401);

    const meAuth = await SELF.fetch("http://example.com/api/auth/me", {
      headers: { Authorization: `Bearer ${regBody.access_token}` },
    });
    expect(meAuth.status).toBe(200);
    const meData = (await meAuth.json()) as UserOut;
    expect(meData.email).toBe("bob@hcmut.edu.vn");
    expect(meData.username).toBe("bob_bk");
  });

  it("changes password, checks token behavior, and authenticates contributor with new password", async () => {
    const regResp = await SELF.fetch("http://example.com/api/auth/register", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email: "pwuser@hcmut.edu.vn",
        username: "pwuser",
        password: "OldPassword@123",
      }),
    });
    expect(regResp.status).toBe(201);
    const { access_token: oldToken, user } = (await regResp.json()) as {
      access_token: string;
      user: UserOut;
    };
    await testEnv.DB.prepare("UPDATE users SET role = 'contributor' WHERE id = ?")
      .bind(user.id)
      .run();

    const wrongCurrent = await SELF.fetch(
      "http://example.com/api/auth/change-password",
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${oldToken}`,
        },
        body: JSON.stringify({
          current_password: "WrongPassword",
          new_password: "NewPassword@456",
        }),
      }
    );
    expect(wrongCurrent.status).toBe(400);

    const samePw = await SELF.fetch(
      "http://example.com/api/auth/change-password",
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${oldToken}`,
        },
        body: JSON.stringify({
          current_password: "OldPassword@123",
          new_password: "OldPassword@123",
        }),
      }
    );
    expect(samePw.status).toBe(400);

    const okChange = await SELF.fetch(
      "http://example.com/api/auth/change-password",
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${oldToken}`,
        },
        body: JSON.stringify({
          current_password: "OldPassword@123",
          new_password: "NewPassword@456",
        }),
      }
    );
    expect(okChange.status).toBe(200);
    const changeData = (await okChange.json()) as {
      access_token: string;
      user: UserOut;
    };
    expect(changeData.access_token).toBeTruthy();
    expect(changeData.user.email).toBe("pwuser@hcmut.edu.vn");

    const oldTokenMe = await SELF.fetch("http://example.com/api/auth/me", {
      headers: { Authorization: `Bearer ${oldToken}` },
    });
    expect(oldTokenMe.status).toBe(200);

    const newTokenMe = await SELF.fetch("http://example.com/api/auth/me", {
      headers: { Authorization: `Bearer ${changeData.access_token}` },
    });
    expect(newTokenMe.status).toBe(200);

    const oldLogin = await SELF.fetch("http://example.com/api/auth/login", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        identifier: "pwuser@hcmut.edu.vn",
        password: "OldPassword@123",
      }),
    });
    expect(oldLogin.status).toBe(401);

    const newLogin = await SELF.fetch("http://example.com/api/auth/login", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        identifier: "pwuser@hcmut.edu.vn",
        password: "NewPassword@456",
      }),
    });
    expect(newLogin.status).toBe(200);
  });

  it("links and unlinks HCMUT credentials with AES-256-GCM encryption", async () => {
    const regResp = await SELF.fetch("http://example.com/api/auth/register", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email: "hcmut_user@hcmut.edu.vn",
        username: "hcmut_user",
        password: "Password@123",
      }),
    });
    expect(regResp.status).toBe(201);
    const { access_token: token } = (await regResp.json()) as {
      access_token: string;
    };

    const putResp = await SELF.fetch(
      "http://example.com/api/auth/hcmut-credentials",
      {
        method: "PUT",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${token}`,
        },
        body: JSON.stringify({
          hcmut_username: "2410123",
          hcmut_password: "MyBkSecretPassword!",
          hcmut_semester: "20261",
          sync_now: true,
        }),
      }
    );
    expect(putResp.status).toBe(200);
    const putBody = (await putResp.json()) as {
      user: UserOut;
      sync_result: { changed: boolean; error: string | null } | null;
    };
    expect(putBody.user.has_hcmut_linked).toBe(true);
    expect(putBody.user.hcmut_username).toBe("2410123");
    expect(putBody.user.hcmut_semester).toBe("20261");
    expect(putBody.sync_result?.changed).toBe(false);
    expect(putBody.sync_result?.error).toContain("Cloudflare Workers");

    const dbRow = await testEnv.DB.prepare(
      "SELECT hcmut_password_enc FROM users WHERE email = ?"
    )
      .bind("hcmut_user@hcmut.edu.vn")
      .first<{ hcmut_password_enc: string }>();
    expect(dbRow?.hcmut_password_enc.startsWith("aes256gcm$")).toBe(true);
    expect(await decryptSecret(dbRow!.hcmut_password_enc, testEnv)).toBe(
      "MyBkSecretPassword!"
    );

    const delResp = await SELF.fetch(
      "http://example.com/api/auth/hcmut-credentials",
      {
        method: "DELETE",
        headers: { Authorization: `Bearer ${token}` },
      }
    );
    expect(delResp.status).toBe(200);
    const delBody = (await delResp.json()) as UserOut;
    expect(delBody.has_hcmut_linked).toBe(false);
    expect(delBody.hcmut_username).toBeNull();
    expect(delBody.hcmut_semester).toBeNull();
  });

  it("verifies PBKDF2-HMAC-SHA256 (100000 iters) hashes produced by Python hashlib.pbkdf2_hmac", async () => {
    const pythonHash =
      "pbkdf2_sha256$100000$MDEyMzQ1Njc4OWFiY2RlZg$eFF3KEcauudhyst7sVe1ZLpD8pJWmk6-7FKoHeRoINs";

    expect(await verifyPassword("PySecret@2026", pythonHash)).toBe(true);
    expect(await verifyPassword("WrongPassword", pythonHash)).toBe(false);

    await testEnv.DB.prepare(
      `INSERT INTO users (email, username, password_hash, role, demo_enabled, schedule_version)
       VALUES (?, ?, ?, 'contributor', 0, 1)`
    )
      .bind("pyexport@hcmut.edu.vn", "pyexport", pythonHash)
      .run();

    const loginResp = await SELF.fetch("http://example.com/api/auth/login", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        identifier: "pyexport@hcmut.edu.vn",
        password: "PySecret@2026",
      }),
    });
    expect(loginResp.status).toBe(200);
  });

  it("supports /hcmut-login upsert, validation, and privileged role preservation", async () => {
    // Rejects non-hcmut email
    const badEmail = await SELF.fetch("http://example.com/api/auth/hcmut-login", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email: "user@gmail.com",
        full_name: "Nguyen Van A",
      }),
    });
    expect(badEmail.status).toBe(422);

    // Rejects blank full_name
    const badName = await SELF.fetch("http://example.com/api/auth/hcmut-login", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email: "sv1@hcmut.edu.vn",
        full_name: "   ",
      }),
    });
    expect(badName.status).toBe(422);

    // Valid student login -> creates user with auth_provider='hcmut', has_hcmut_linked=true
    const resp = await SELF.fetch("http://example.com/api/auth/hcmut-login", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email: "SV.Nguyen@hcmut.edu.vn",
        full_name: "Nguyễn Văn A",
        hcmut_username: "2310001",
        device_id: "bk-android",
      }),
    });
    expect(resp.status).toBe(200);
    const data = (await resp.json()) as {
      access_token: string;
      user: UserOut;
    };
    expect(data.user.email).toBe("sv.nguyen@hcmut.edu.vn");
    expect(data.user.username).toBe("sv.nguyen");
    expect(data.user.full_name).toBe("Nguyễn Văn A");
    expect(data.user.auth_provider).toBe("hcmut");
    expect(data.user.has_hcmut_linked).toBe(true);
    expect(data.user.hcmut_username).toBe("2310001");
    expect(data.user.role).toBe("student");

    // Promote user to contributor, then login again via hcmut-login -> role & auth_provider preserved
    await testEnv.DB.prepare(
      "UPDATE users SET role = 'contributor', auth_provider = 'sso' WHERE id = ?"
    )
      .bind(data.user.id)
      .run();

    const resp2 = await SELF.fetch("http://example.com/api/auth/hcmut-login", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email: "sv.nguyen@hcmut.edu.vn",
        full_name: "Nguyễn Văn A Updated",
      }),
    });
    expect(resp2.status).toBe(200);
    const data2 = (await resp2.json()) as { user: UserOut };
    expect(data2.user.role).toBe("contributor");
    expect(data2.user.auth_provider).toBe("sso");
    expect(data2.user.full_name).toBe("Nguyễn Văn A Updated");
  });

  it("handles /google/start unconfigured redirects, /google/complete onboarding, PATCH /profile, and /refresh", async () => {
    // 1. Unconfigured Google start redirects
    const webStart = await SELF.fetch(
      "http://example.com/api/auth/google/start?client=web",
      { redirect: "manual" }
    );
    expect(webStart.status).toBe(303);
    expect(webStart.headers.get("location")).toContain("/login?error=");

    const mobileStart = await SELF.fetch(
      "http://example.com/api/auth/google/start?client=mobile",
      { redirect: "manual" }
    );
    expect(mobileStart.status).toBe(302);
    expect(mobileStart.headers.get("location")).toBe(
      "bkcal://auth/google?error=google_not_configured"
    );

    // 2. /google/complete with invalid token -> 401
    const badComplete = await SELF.fetch(
      "http://example.com/api/auth/google/complete",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          pending_token: "invalid.token",
          full_name: "Test User",
        }),
      }
    );
    expect(badComplete.status).toBe(401);

    // 3. /google/complete with valid pending_token -> creates google user
    const pendingToken = await signShortToken(
      {
        sub: "google-sub-12345",
        email: "GUser@gmail.com",
        name: "Google Name",
        picture: "https://lh3.googleusercontent.com/a/avatar.png",
        device_id: "pixel-google",
      },
      testEnv.JWT_SECRET,
      600
    );

    const completeResp = await SELF.fetch(
      "http://example.com/api/auth/google/complete",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          pending_token: pendingToken,
          full_name: "Trần Thị B",
        }),
      }
    );
    expect(completeResp.status).toBe(200);
    const completeBody = (await completeResp.json()) as {
      access_token: string;
      user: UserOut;
    };
    expect(completeBody.user.email).toBe("guser@gmail.com");
    expect(completeBody.user.username).toBe("guser");
    expect(completeBody.user.full_name).toBe("Trần Thị B");
    expect(completeBody.user.auth_provider).toBe("google");
    expect(completeBody.user.avatar_url).toBe(
      "https://lh3.googleusercontent.com/a/avatar.png"
    );

    // 4. PATCH /profile updates full_name & avatar_url (validates data URI and rejects http://)
    const badAvatar = await SELF.fetch("http://example.com/api/auth/profile", {
      method: "PATCH",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${completeBody.access_token}`,
      },
      body: JSON.stringify({ avatar_url: "http://insecure.example.com/a.png" }),
    });
    expect(badAvatar.status).toBe(422);

    const patchProfile = await SELF.fetch(
      "http://example.com/api/auth/profile",
      {
        method: "PATCH",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${completeBody.access_token}`,
        },
        body: JSON.stringify({
          full_name: "Trần Thị B Updated",
          avatar_url: "data:image/png;base64,iVBORw0KGgo=",
        }),
      }
    );
    expect(patchProfile.status).toBe(200);
    const updatedProfile = (await patchProfile.json()) as UserOut;
    expect(updatedProfile.full_name).toBe("Trần Thị B Updated");
    expect(updatedProfile.avatar_url).toBe("data:image/png;base64,iVBORw0KGgo=");

    // 5. POST /refresh issues new token
    const refreshResp = await SELF.fetch("http://example.com/api/auth/refresh", {
      method: "POST",
      headers: { Authorization: `Bearer ${completeBody.access_token}` },
    });
    expect(refreshResp.status).toBe(200);
    const refreshBody = (await refreshResp.json()) as {
      access_token: string;
      user: UserOut;
    };
    expect(refreshBody.access_token).toBeTruthy();
    expect(refreshBody.user.full_name).toBe("Trần Thị B Updated");
  });

  it("issues and exchanges single-use 6-digit /web-code tokens", async () => {
    const hcmutResp = await SELF.fetch("http://example.com/api/auth/hcmut-login", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email: "webcode@hcmut.edu.vn",
        full_name: "Web Code User",
      }),
    });
    expect(hcmutResp.status).toBe(200);
    const { access_token: token, user } = (await hcmutResp.json()) as {
      access_token: string;
      user: UserOut;
    };

    // Issue code 1 then code 2 -> code 1 should be deleted
    const code1Resp = await SELF.fetch("http://example.com/api/auth/web-code", {
      method: "POST",
      headers: { Authorization: `Bearer ${token}` },
    });
    expect(code1Resp.status).toBe(200);
    const code1Data = (await code1Resp.json()) as {
      code: string;
      expires_in_seconds: number;
    };
    expect(/^\d{6}$/.test(code1Data.code)).toBe(true);
    expect(code1Data.expires_in_seconds).toBe(180);

    const code2Resp = await SELF.fetch("http://example.com/api/auth/web-code", {
      method: "POST",
      headers: { Authorization: `Bearer ${token}` },
    });
    expect(code2Resp.status).toBe(200);
    const code2Data = (await code2Resp.json()) as { code: string };

    const activeCodes = await testEnv.DB.prepare(
      "SELECT * FROM web_login_codes WHERE user_id = ?"
    )
      .bind(user.id)
      .all<WebLoginCodeRow>();
    expect(activeCodes.results?.length).toBe(1);
    expect(activeCodes.results?.[0].code).toBe(code2Data.code);

    // Exchange code 2 -> 200 and records web-portal
    const exchResp = await SELF.fetch(
      "http://example.com/api/auth/web-code/exchange",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ code: code2Data.code }),
      }
    );
    expect(exchResp.status).toBe(200);
    const exchBody = (await exchResp.json()) as {
      access_token: string;
      user: UserOut;
    };
    expect(exchBody.user.email).toBe("webcode@hcmut.edu.vn");

    // Reusing code 2 -> 401
    const reuseResp = await SELF.fetch(
      "http://example.com/api/auth/web-code/exchange",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ code: code2Data.code }),
      }
    );
    expect(reuseResp.status).toBe(401);

    // Expired code -> 401
    await testEnv.DB.prepare(
      "INSERT INTO web_login_codes (code, user_id, expires_at) VALUES (?, ?, ?)"
    )
      .bind("999888", user.id, "2020-01-01T00:00:00.000Z")
      .run();
    const expiredResp = await SELF.fetch(
      "http://example.com/api/auth/web-code/exchange",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ code: "999888" }),
      }
    );
    expect(expiredResp.status).toBe(401);
  });

  it("tests deriveUniqueUsername, signShortToken/verifyShortToken, and validateAvatarUrl helpers", async () => {
    await testEnv.DB.prepare(
      `INSERT INTO users (email, username, password_hash, role)
       VALUES ('u1@hcmut.edu.vn', 'duptest', '', 'student'),
              ('u2@hcmut.edu.vn', 'duptest_2', '', 'student')`
    ).run();

    expect(await deriveUniqueUsername(testEnv.DB, "duptest@gmail.com")).toBe(
      "duptest_3"
    );
    expect(await deriveUniqueUsername(testEnv.DB, "!!!@gmail.com")).toBe("user");

    const shortTok = await signShortToken(
      { hello: "world" },
      testEnv.JWT_SECRET,
      60
    );
    const decoded = await verifyShortToken<{ hello: string }>(
      shortTok,
      testEnv.JWT_SECRET
    );
    expect(decoded.hello).toBe("world");
    await expect(
      verifyShortToken(shortTok, "wrong-secret")
    ).rejects.toThrow();

    expect(validateAvatarUrl("")).toBe("");
    expect(validateAvatarUrl("https://example.com/pic.jpg")).toBe(
      "https://example.com/pic.jpg"
    );
    expect(validateAvatarUrl("http://example.com/pic.jpg")).toBeNull();
    expect(validateAvatarUrl("data:image/webp;base64,UklGRg==")).toBe(
      "data:image/webp;base64,UklGRg=="
    );
    expect(validateAvatarUrl("data:image/svg+xml;base64,PHN2Zz4=")).toBeNull();
  });
});
