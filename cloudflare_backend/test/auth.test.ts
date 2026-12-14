/// <reference types="@cloudflare/vitest-pool-workers" />
import { applyD1Migrations, env, SELF, type D1Migration } from "cloudflare:test";
import { beforeEach, describe, expect, it } from "vitest";
import { decryptSecret, verifyPassword } from "../src/security";
import type { Env, UniqueLoginEmailRow, UserRow } from "../src/types";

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
        device_id: "device-A",
      }),
    });
    expect(regResp.status).toBe(201);
    const regData = (await regResp.json()) as {
      access_token: string;
      token_type: string;
      user: {
        id: number;
        email: string;
        username: string;
        role: string;
        has_hcmut_linked: boolean;
        schedule_version: number;
      };
    };
    expect(regData.token_type).toBe("bearer");
    expect(regData.access_token).toBeTruthy();
    expect(regData.user.email).toBe("alice@hcmut.edu.vn");
    expect(regData.user.username).toBe("alice");
    expect(regData.user.role).toBe("student");
    expect(regData.user.has_hcmut_linked).toBe(false);
    expect(regData.user.schedule_version).toBe(1);

    // Password stored as PBKDF2-HMAC-SHA256, never plaintext
    const dbUser = await testEnv.DB.prepare(
      "SELECT * FROM users WHERE email = ?"
    )
      .bind("alice@hcmut.edu.vn")
      .first<UserRow>();
    expect(dbUser).not.toBeNull();
    expect(dbUser!.password_hash).not.toBe("Password@123");
    expect(dbUser!.password_hash.startsWith("pbkdf2_sha256$100000$")).toBe(true);

    // Duplicate email -> 409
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

    // Duplicate username -> 409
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

  it("logs in by email or username (200), rejects wrong password (401), and deduplicates unique_login_emails", async () => {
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
    const regBody = (await regResp.json()) as { access_token: string };

    // Wrong password -> 401
    const badLogin = await SELF.fetch("http://example.com/api/auth/login", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        identifier: "bob@hcmut.edu.vn",
        password: "WrongPassword",
      }),
    });
    expect(badLogin.status).toBe(401);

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
      user: { email: string; username: string };
    };
    expect(usernameLoginBody.user.email).toBe("bob@hcmut.edu.vn");

    // unique_login_emails has exactly 1 row for bob with login_count = 3
    const uniqueRows = await testEnv.DB.prepare(
      "SELECT * FROM unique_login_emails WHERE email = ?"
    )
      .bind("bob@hcmut.edu.vn")
      .all<UniqueLoginEmailRow>();
    expect(uniqueRows.results?.length).toBe(1);
    expect(uniqueRows.results?.[0].login_count).toBe(3);
    expect(uniqueRows.results?.[0].last_device_id).toBe("iphone-15");

    // /api/auth/me without token -> 401, with token -> 200
    const meUnauth = await SELF.fetch("http://example.com/api/auth/me");
    expect(meUnauth.status).toBe(401);

    const meAuth = await SELF.fetch("http://example.com/api/auth/me", {
      headers: { Authorization: `Bearer ${regBody.access_token}` },
    });
    expect(meAuth.status).toBe(200);
    const meData = (await meAuth.json()) as { email: string; username: string };
    expect(meData.email).toBe("bob@hcmut.edu.vn");
    expect(meData.username).toBe("bob_bk");
  });

  it("changes password, checks token behavior, and authenticates with new password", async () => {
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
    const { access_token: oldToken } = (await regResp.json()) as {
      access_token: string;
    };

    // Wrong current password -> 400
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

    // Same password -> 400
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

    // Valid password change -> 200 with fresh token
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
      user: { email: string };
    };
    expect(changeData.access_token).toBeTruthy();
    expect(changeData.user.email).toBe("pwuser@hcmut.edu.vn");

    // Stateless JWT old token still resolves /api/auth/me (matching FastAPI parity)
    const oldTokenMe = await SELF.fetch("http://example.com/api/auth/me", {
      headers: { Authorization: `Bearer ${oldToken}` },
    });
    expect(oldTokenMe.status).toBe(200);

    // New token works on /api/auth/me
    const newTokenMe = await SELF.fetch("http://example.com/api/auth/me", {
      headers: { Authorization: `Bearer ${changeData.access_token}` },
    });
    expect(newTokenMe.status).toBe(200);

    // Old password login rejected, new password login accepted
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
      user: {
        has_hcmut_linked: boolean;
        hcmut_username: string | null;
        hcmut_semester: string | null;
      };
      sync_result: { changed: boolean; error: string | null } | null;
    };
    expect(putBody.user.has_hcmut_linked).toBe(true);
    expect(putBody.user.hcmut_username).toBe("2410123");
    expect(putBody.user.hcmut_semester).toBe("20261");
    expect(putBody.sync_result?.changed).toBe(false);
    expect(putBody.sync_result?.error).toContain("Cloudflare Workers");

    // Stored secret is AES-256-GCM encrypted and decryptable
    const dbRow = await testEnv.DB.prepare(
      "SELECT hcmut_password_enc FROM users WHERE email = ?"
    )
      .bind("hcmut_user@hcmut.edu.vn")
      .first<{ hcmut_password_enc: string }>();
    expect(dbRow?.hcmut_password_enc.startsWith("aes256gcm$")).toBe(true);
    expect(await decryptSecret(dbRow!.hcmut_password_enc, testEnv)).toBe(
      "MyBkSecretPassword!"
    );

    // DELETE unlinks credentials
    const delResp = await SELF.fetch(
      "http://example.com/api/auth/hcmut-credentials",
      {
        method: "DELETE",
        headers: { Authorization: `Bearer ${token}` },
      }
    );
    expect(delResp.status).toBe(200);
    const delBody = (await delResp.json()) as {
      has_hcmut_linked: boolean;
      hcmut_username: string | null;
      hcmut_semester: string | null;
    };
    expect(delBody.has_hcmut_linked).toBe(false);
    expect(delBody.hcmut_username).toBeNull();
    expect(delBody.hcmut_semester).toBeNull();
  });

  it("verifies PBKDF2-HMAC-SHA256 (100000 iters) hashes produced by Python hashlib.pbkdf2_hmac", async () => {
    // Generated by Python:
    // hashlib.pbkdf2_hmac("sha256", b"PySecret@2026", b"0123456789abcdef", 100000, dklen=32)
    const pythonHash =
      "pbkdf2_sha256$100000$MDEyMzQ1Njc4OWFiY2RlZg$eFF3KEcauudhyst7sVe1ZLpD8pJWmk6-7FKoHeRoINs";

    expect(await verifyPassword("PySecret@2026", pythonHash)).toBe(true);
    expect(await verifyPassword("WrongPassword", pythonHash)).toBe(false);

    // Also verify end-to-end login against a seeded user whose hash came from Python export
    await testEnv.DB.prepare(
      `INSERT INTO users (email, username, password_hash, role, demo_enabled, schedule_version)
       VALUES (?, ?, ?, 'student', 0, 1)`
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
});
