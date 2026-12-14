import { Hono } from "hono";
import {
  createAccessToken,
  encryptSecret,
  getCurrentUser,
  hashPassword,
  recordUniqueLoginEmail,
  serializeUser,
  utcNowIso,
  verifyPassword,
} from "../security";
import type { AppEnv, UserRow } from "../types";

export const authRoutes = new Hono<AppEnv>();

function unauthorizedResponse(c: { json: (body: unknown, status?: number, headers?: Record<string, string>) => Response }) {
  return c.json(
    { detail: "Not authenticated" },
    401,
    { "WWW-Authenticate": "Bearer" }
  );
}

authRoutes.post("/register", async (c) => {
  let body: Record<string, unknown>;
  try {
    body = (await c.req.json()) as Record<string, unknown>;
  } catch {
    return c.json({ detail: "Invalid JSON payload" }, 400);
  }

  const rawEmail = typeof body.email === "string" ? body.email.trim().toLowerCase() : "";
  const rawUsername = typeof body.username === "string" ? body.username.trim() : "";
  const password = typeof body.password === "string" ? body.password : "";
  const deviceId =
    typeof body.device_id === "string" && body.device_id.trim()
      ? body.device_id.trim().slice(0, 255)
      : null;

  if (rawEmail.length < 3 || rawEmail.length > 255) {
    return c.json({ detail: "Email must be between 3 and 255 characters" }, 422);
  }
  if (rawUsername.length < 2 || rawUsername.length > 100) {
    return c.json({ detail: "Username must be between 2 and 100 characters" }, 422);
  }
  if (password.length < 4 || password.length > 128) {
    return c.json({ detail: "Password must be between 4 and 128 characters" }, 422);
  }

  const existing = await c.env.DB.prepare(
    "SELECT id FROM users WHERE LOWER(email) = ? OR username = ? LIMIT 1"
  )
    .bind(rawEmail, rawUsername)
    .first<{ id: number }>();

  if (existing) {
    return c.json({ detail: "Email or username already registered" }, 409);
  }

  const passwordHash = await hashPassword(password);
  const now = utcNowIso();

  const user = await c.env.DB.prepare(
    `INSERT INTO users (
       email, username, password_hash, role,
       demo_enabled, schedule_version, created_at, updated_at
     ) VALUES (?, ?, ?, 'student', 0, 1, ?, ?)
     RETURNING *`
  )
    .bind(rawEmail, rawUsername, passwordHash, now, now)
    .first<UserRow>();

  if (!user) {
    return c.json({ detail: "Failed to create user" }, 500);
  }

  await recordUniqueLoginEmail(c.env.DB, user.email, deviceId);
  const token = await createAccessToken(user.id, user.role, c.env);

  return c.json(
    {
      access_token: token,
      token_type: "bearer",
      user: serializeUser(user),
    },
    201
  );
});

authRoutes.post("/login", async (c) => {
  let body: Record<string, unknown>;
  try {
    body = (await c.req.json()) as Record<string, unknown>;
  } catch {
    return c.json({ detail: "Invalid JSON payload" }, 400);
  }

  const identifier = typeof body.identifier === "string" ? body.identifier.trim() : "";
  const password = typeof body.password === "string" ? body.password : "";
  const deviceId =
    typeof body.device_id === "string" && body.device_id.trim()
      ? body.device_id.trim().slice(0, 255)
      : null;

  if (!identifier || !password) {
    return c.json({ detail: "Identifier and password are required" }, 422);
  }

  const user = await c.env.DB.prepare(
    "SELECT * FROM users WHERE LOWER(email) = ? OR username = ? LIMIT 1"
  )
    .bind(identifier.toLowerCase(), identifier)
    .first<UserRow>();

  if (!user || !(await verifyPassword(password, user.password_hash))) {
    return c.json({ detail: "Invalid email/username or password" }, 401);
  }

  await recordUniqueLoginEmail(c.env.DB, user.email, deviceId);
  const token = await createAccessToken(user.id, user.role, c.env);

  return c.json(
    {
      access_token: token,
      token_type: "bearer",
      user: serializeUser(user),
    },
    200
  );
});

authRoutes.get("/me", async (c) => {
  const user = await getCurrentUser(c);
  if (!user) {
    return unauthorizedResponse(c);
  }
  return c.json(serializeUser(user), 200);
});

authRoutes.post("/change-password", async (c) => {
  const user = await getCurrentUser(c);
  if (!user) {
    return unauthorizedResponse(c);
  }

  let body: Record<string, unknown>;
  try {
    body = (await c.req.json()) as Record<string, unknown>;
  } catch {
    return c.json({ detail: "Invalid JSON payload" }, 400);
  }

  const currentPassword =
    typeof body.current_password === "string" ? body.current_password : "";
  const newPassword = typeof body.new_password === "string" ? body.new_password : "";

  if (!currentPassword || newPassword.length < 4 || newPassword.length > 128) {
    return c.json({ detail: "New password must be between 4 and 128 characters" }, 422);
  }

  if (!(await verifyPassword(currentPassword, user.password_hash))) {
    return c.json({ detail: "Current password is incorrect" }, 400);
  }
  if (currentPassword === newPassword) {
    return c.json(
      { detail: "New password must be different from current password" },
      400
    );
  }

  const newHash = await hashPassword(newPassword);
  const now = utcNowIso();
  const updated = await c.env.DB.prepare(
    "UPDATE users SET password_hash = ?, updated_at = ? WHERE id = ? RETURNING *"
  )
    .bind(newHash, now, user.id)
    .first<UserRow>();

  if (!updated) {
    return c.json({ detail: "User not found" }, 404);
  }

  const token = await createAccessToken(updated.id, updated.role, c.env);
  return c.json(
    {
      access_token: token,
      token_type: "bearer",
      user: serializeUser(updated),
    },
    200
  );
});

authRoutes.put("/hcmut-credentials", async (c) => {
  const user = await getCurrentUser(c);
  if (!user) {
    return unauthorizedResponse(c);
  }

  let body: Record<string, unknown>;
  try {
    body = (await c.req.json()) as Record<string, unknown>;
  } catch {
    return c.json({ detail: "Invalid JSON payload" }, 400);
  }

  const hcmutUsername =
    typeof body.hcmut_username === "string" ? body.hcmut_username.trim() : "";
  const hcmutPassword =
    typeof body.hcmut_password === "string" ? body.hcmut_password : "";
  const hasSemester = "hcmut_semester" in body;
  const rawSemester =
    typeof body.hcmut_semester === "string" ? body.hcmut_semester.trim() : "";
  const nextSemester = hasSemester
    ? rawSemester || null
    : user.hcmut_semester;
  const syncNow = body.sync_now === undefined ? true : Boolean(body.sync_now);

  if (!hcmutUsername || hcmutUsername.length > 120 || !hcmutPassword || hcmutPassword.length > 255) {
    return c.json({ detail: "HCMUT username and password are required" }, 422);
  }

  const encrypted = await encryptSecret(hcmutPassword, c.env);
  const now = utcNowIso();

  const updated = await c.env.DB.prepare(
    `UPDATE users
     SET hcmut_username = ?, hcmut_password_enc = ?, hcmut_semester = ?, updated_at = ?
     WHERE id = ?
     RETURNING *`
  )
    .bind(hcmutUsername, encrypted, nextSemester, now, user.id)
    .first<UserRow>();

  if (!updated) {
    return c.json({ detail: "User not found" }, 404);
  }

  const syncResult = syncNow
    ? {
        changed: false,
        courses_count: 0,
        snapshot_hash: "",
        snapshot_path: "",
        semester: updated.hcmut_semester,
        error: "Server-side MyBK scraping is unavailable on Cloudflare Workers; use mobile in-app MyBK sync.",
      }
    : null;

  return c.json(
    {
      user: serializeUser(updated),
      sync_result: syncResult,
    },
    200
  );
});

authRoutes.delete("/hcmut-credentials", async (c) => {
  const user = await getCurrentUser(c);
  if (!user) {
    return unauthorizedResponse(c);
  }

  const now = utcNowIso();
  const updated = await c.env.DB.prepare(
    `UPDATE users
     SET hcmut_username = NULL, hcmut_password_enc = NULL, hcmut_semester = NULL, updated_at = ?
     WHERE id = ?
     RETURNING *`
  )
    .bind(now, user.id)
    .first<UserRow>();

  if (!updated) {
    return c.json({ detail: "User not found" }, 404);
  }

  return c.json(serializeUser(updated), 200);
});
