import { Hono, type Context } from "hono";
import { getCookie, setCookie } from "hono/cookie";
import {
  generateAuthenticationOptions,
  generateRegistrationOptions,
  verifyAuthenticationResponse,
  verifyRegistrationResponse,
  type AuthenticationResponseJSON,
  type RegistrationResponseJSON,
} from "@simplewebauthn/server";
import {
  base64UrlToBytes,
  bytesToBase64Url,
  completeGoogleUserUpsert,
  createAccessToken,
  deriveUniqueUsername,
  encryptSecret,
  getCurrentUser,
  getUserFromToken,
  getWebAuthnConfig,
  hashPassword,
  recordUniqueLoginEmail,
  redeemWebLoginCode,
  serializePasskey,
  serializeUser,
  signShortToken,
  utcNowIso,
  validateAvatarUrl,
  verifyPassword,
  verifyShortToken,
  type GooglePendingPayload,
} from "../security";
import type {
  AppEnv,
  UserPasskeyRow,
  UserRow,
  WebauthnChallengeRow,
} from "../types";

export const authRoutes = new Hono<AppEnv>();

const ADMIN_COOKIE_NAME = "admin_token";
const WEB_CODE_TTL_SECONDS = 180;
const SHORT_TOKEN_TTL_SECONDS = 600;
const WEBAUTHN_CHALLENGE_TTL_MS = 5 * 60 * 1000;

async function getAuthenticatedUserAny(c: Context<AppEnv>): Promise<UserRow | null> {
  const bearerUser = await getCurrentUser(c);
  if (bearerUser) {
    return bearerUser;
  }
  const cookieToken = getCookie(c, ADMIN_COOKIE_NAME);
  if (!cookieToken) {
    return null;
  }
  const cookieUser = await getUserFromToken(
    c.env.DB,
    cookieToken,
    c.env.JWT_SECRET
  );
  if (cookieUser) {
    c.set("currentUser", cookieUser);
  }
  return cookieUser;
}

function parseTransportsJson(raw: string | null | undefined): string[] {
  if (!raw) {
    return [];
  }
  try {
    const parsed = JSON.parse(raw);
    if (!Array.isArray(parsed)) {
      return [];
    }
    return parsed.filter((item): item is string => typeof item === "string" && item.length > 0);
  } catch {
    return [];
  }
}

function unauthorizedResponse(c: {
  json: (body: unknown, status?: number, headers?: Record<string, string>) => Response;
}) {
  return c.json(
    { detail: "Not authenticated" },
    401,
    { "WWW-Authenticate": "Bearer" }
  );
}

function generateSixDigitCode(): string {
  const arr = new Uint32Array(1);
  crypto.getRandomValues(arr);
  return String(arr[0] % 1_000_000).padStart(6, "0");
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
  const rawFullName = typeof body.full_name === "string" ? body.full_name.trim().slice(0, 120) : "";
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
       email, username, password_hash, role, full_name, avatar_url, auth_provider,
       demo_enabled, demo_show_badge, schedule_version, created_at, updated_at
     ) VALUES (?, ?, ?, 'student', ?, '', 'sso', 0, 1, 1, ?, ?)
     RETURNING *`
  )
    .bind(rawEmail, rawUsername, passwordHash, rawFullName, now, now)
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

  if (!user) {
    return c.json({ detail: "Invalid email/username or password" }, 401);
  }

  if (user.role !== "admin" && user.role !== "contributor") {
    return c.json(
      { detail: "SSO sign-in is restricted to Admin and Contributor accounts." },
      403
    );
  }

  if (!user.password_hash || !(await verifyPassword(password, user.password_hash))) {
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

authRoutes.post("/hcmut-login", async (c) => {
  let body: Record<string, unknown>;
  try {
    body = (await c.req.json()) as Record<string, unknown>;
  } catch {
    return c.json({ detail: "Invalid JSON payload" }, 400);
  }

  const email = typeof body.email === "string" ? body.email.trim().toLowerCase() : "";
  const fullName = typeof body.full_name === "string" ? body.full_name.trim() : "";
  const rawHcmutUsername =
    typeof body.hcmut_username === "string" ? body.hcmut_username.trim() : "";
  const deviceId =
    typeof body.device_id === "string" && body.device_id.trim()
      ? body.device_id.trim().slice(0, 255)
      : null;

  if (
    !email ||
    email.length > 255 ||
    !email.endsWith("@hcmut.edu.vn") ||
    email.indexOf("@") < 1
  ) {
    return c.json({ detail: "A valid @hcmut.edu.vn email is required" }, 422);
  }
  if (!fullName || fullName.length > 120) {
    return c.json({ detail: "full_name must be between 1 and 120 characters" }, 422);
  }

  const casUsername = (rawHcmutUsername || email.split("@")[0]).slice(0, 120);
  const now = utcNowIso();

  const existing = await c.env.DB.prepare(
    "SELECT * FROM users WHERE LOWER(email) = ? LIMIT 1"
  )
    .bind(email)
    .first<UserRow>();

  let user: UserRow | null = null;
  if (existing) {
    const isPrivileged = existing.role === "admin" || existing.role === "contributor";
    const nextRole = isPrivileged ? existing.role : "student";
    const nextProvider = isPrivileged ? existing.auth_provider : "hcmut";
    const username =
      existing.username || (await deriveUniqueUsername(c.env.DB, email, existing.id));

    user = await c.env.DB.prepare(
      `UPDATE users
       SET username = ?, full_name = ?, hcmut_username = ?,
           role = ?, auth_provider = ?, updated_at = ?
       WHERE id = ?
       RETURNING *`
    )
      .bind(username, fullName, casUsername, nextRole, nextProvider, now, existing.id)
      .first<UserRow>();
  } else {
    const username = await deriveUniqueUsername(c.env.DB, email);
    user = await c.env.DB.prepare(
      `INSERT INTO users (
         email, username, password_hash, role, full_name, avatar_url,
         auth_provider, hcmut_username, demo_enabled, demo_show_badge,
         schedule_version, created_at, updated_at
       ) VALUES (?, ?, '', 'student', ?, '', 'hcmut', ?, 0, 1, 1, ?, ?)
       RETURNING *`
    )
      .bind(email, username, fullName, casUsername, now, now)
      .first<UserRow>();
  }

  if (!user) {
    return c.json({ detail: "Failed to authenticate HCMUT account" }, 500);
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

authRoutes.get("/google/start", async (c) => {
  const client = c.req.query("client") === "web" ? "web" : "mobile";
  const rawDeviceId = (c.req.query("device_id") || "").trim().slice(0, 255);
  const deviceId = rawDeviceId || null;

  if (!c.env.GOOGLE_CLIENT_ID || !c.env.GOOGLE_CLIENT_SECRET) {
    if (client === "web") {
      return c.redirect(
        `/login?error=${encodeURIComponent(
          "Google Sign-In is not configured on this server."
        )}`,
        303
      );
    }
    return c.redirect("bkcal://auth/google?error=google_not_configured", 302);
  }

  const state = await signShortToken(
    {
      client,
      device_id: deviceId,
      nonce: crypto.randomUUID(),
    },
    c.env.JWT_SECRET,
    SHORT_TOKEN_TTL_SECONDS
  );

  const origin = new URL(c.req.url).origin;
  const redirectUri = `${origin}/api/auth/google/callback`;
  const authUrl = new URL("https://accounts.google.com/o/oauth2/v2/auth");
  authUrl.searchParams.set("client_id", c.env.GOOGLE_CLIENT_ID);
  authUrl.searchParams.set("redirect_uri", redirectUri);
  authUrl.searchParams.set("response_type", "code");
  authUrl.searchParams.set("scope", "openid email profile");
  authUrl.searchParams.set("prompt", "select_account");
  authUrl.searchParams.set("state", state);

  return c.redirect(authUrl.toString(), 302);
});

authRoutes.get("/google/callback", async (c) => {
  const errorParam = (c.req.query("error") || "").trim();
  const code = (c.req.query("code") || "").trim();
  const state = (c.req.query("state") || "").trim();

  let statePayload: {
    client?: string;
    device_id?: string | null;
    nonce?: string;
    exp: number;
  } | null = null;
  if (state) {
    try {
      statePayload = await verifyShortToken<{
        client?: string;
        device_id?: string | null;
        nonce?: string;
        exp: number;
      }>(state, c.env.JWT_SECRET);
    } catch {
      statePayload = null;
    }
  }

  const client = statePayload?.client === "web" ? "web" : "mobile";
  const failRedirect = (errCode: string, webMessage: string) => {
    if (client === "web") {
      return c.redirect(`/login?error=${encodeURIComponent(webMessage)}`, 303);
    }
    return c.redirect(
      `bkcal://auth/google?error=${encodeURIComponent(errCode)}`,
      302
    );
  };

  if (!statePayload) {
    return c.redirect(
      `/login?error=${encodeURIComponent("Invalid or expired Google OAuth state.")}`,
      303
    );
  }
  if (errorParam) {
    return failRedirect(errorParam, "Google Sign-In was cancelled or failed.");
  }
  if (!code) {
    return failRedirect("missing_code", "Missing authorization code from Google.");
  }
  if (!c.env.GOOGLE_CLIENT_ID || !c.env.GOOGLE_CLIENT_SECRET) {
    return failRedirect(
      "google_not_configured",
      "Google Sign-In is not configured on this server."
    );
  }

  const origin = new URL(c.req.url).origin;
  const redirectUri = `${origin}/api/auth/google/callback`;

  const tokenResp = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      code,
      client_id: c.env.GOOGLE_CLIENT_ID,
      client_secret: c.env.GOOGLE_CLIENT_SECRET,
      redirect_uri: redirectUri,
      grant_type: "authorization_code",
    }).toString(),
  });

  if (!tokenResp.ok) {
    return failRedirect(
      "token_exchange_failed",
      "Failed to exchange Google authorization code."
    );
  }

  const tokenData = (await tokenResp.json()) as { access_token?: string };
  if (!tokenData.access_token) {
    return failRedirect(
      "token_exchange_failed",
      "Google token response was incomplete."
    );
  }

  const userInfoResp = await fetch(
    "https://openidconnect.googleapis.com/v1/userinfo",
    {
      headers: { Authorization: `Bearer ${tokenData.access_token}` },
    }
  );
  if (!userInfoResp.ok) {
    return failRedirect(
      "userinfo_failed",
      "Failed to load profile from Google."
    );
  }

  const profile = (await userInfoResp.json()) as {
    sub?: string;
    email?: string;
    name?: string;
    picture?: string;
  };
  const sub = typeof profile.sub === "string" ? profile.sub.trim() : "";
  const email =
    typeof profile.email === "string" ? profile.email.trim().toLowerCase() : "";
  const name = typeof profile.name === "string" ? profile.name.trim() : "";
  const picture =
    typeof profile.picture === "string" ? profile.picture.trim() : "";

  if (!sub || !email) {
    return failRedirect(
      "incomplete_profile",
      "Google account did not return an email address."
    );
  }

  const existing = await c.env.DB.prepare(
    "SELECT * FROM users WHERE google_sub = ? OR LOWER(email) = ? LIMIT 1"
  )
    .bind(sub, email)
    .first<UserRow>();

  if (existing && existing.full_name.trim().length > 0) {
    let activeUser = existing;
    const nextSub = existing.google_sub || sub;
    const validatedPic = validateAvatarUrl(picture) ?? "";
    const nextAvatar = existing.avatar_url || validatedPic;

    if (nextSub !== existing.google_sub || nextAvatar !== existing.avatar_url) {
      const updated = await c.env.DB.prepare(
        `UPDATE users
         SET google_sub = ?, avatar_url = ?, updated_at = ?
         WHERE id = ?
         RETURNING *`
      )
        .bind(nextSub, nextAvatar, utcNowIso(), existing.id)
        .first<UserRow>();
      if (updated) {
        activeUser = updated;
      }
    }

    await recordUniqueLoginEmail(
      c.env.DB,
      activeUser.email,
      statePayload.device_id || (client === "web" ? "web-portal" : null)
    );
    const jwt = await createAccessToken(activeUser.id, activeUser.role, c.env);

    if (client === "web") {
      setCookie(c, ADMIN_COOKIE_NAME, jwt, {
        httpOnly: true,
        sameSite: "Lax",
        path: "/",
        secure: c.req.url.startsWith("https://"),
      });
      return c.redirect("/portal", 303);
    }
    return c.redirect(
      `bkcal://auth/google?mode=login&access_token=${encodeURIComponent(jwt)}`,
      302
    );
  }

  const pendingToken = await signShortToken(
    {
      sub,
      email,
      name,
      picture,
      device_id: statePayload.device_id ?? null,
    },
    c.env.JWT_SECRET,
    SHORT_TOKEN_TTL_SECONDS
  );

  if (client === "web") {
    return c.redirect(
      `/portal/google-onboarding?pending_token=${encodeURIComponent(pendingToken)}`,
      302
    );
  }

  return c.redirect(
    `bkcal://auth/google?mode=onboarding&pending_token=${encodeURIComponent(
      pendingToken
    )}&email=${encodeURIComponent(email)}&name=${encodeURIComponent(
      name
    )}&picture=${encodeURIComponent(picture)}`,
    302
  );
});

authRoutes.post("/google/complete", async (c) => {
  let body: Record<string, unknown>;
  try {
    body = (await c.req.json()) as Record<string, unknown>;
  } catch {
    return c.json({ detail: "Invalid JSON payload" }, 400);
  }

  const pendingToken =
    typeof body.pending_token === "string" ? body.pending_token.trim() : "";
  const fullName = typeof body.full_name === "string" ? body.full_name.trim() : "";

  if (!pendingToken) {
    return c.json({ detail: "pending_token is required" }, 422);
  }
  if (!fullName || fullName.length > 120) {
    return c.json({ detail: "full_name must be between 1 and 120 characters" }, 422);
  }

  let pending: GooglePendingPayload;
  try {
    pending = await verifyShortToken<GooglePendingPayload>(
      pendingToken,
      c.env.JWT_SECRET
    );
  } catch {
    return c.json(
      { detail: "Google onboarding token is invalid or expired." },
      401
    );
  }

  const user = await completeGoogleUserUpsert(c.env.DB, pending, fullName);
  if (!user) {
    return c.json({ detail: "Failed to complete Google sign-in" }, 500);
  }

  const deviceId =
    typeof body.device_id === "string" && body.device_id.trim()
      ? body.device_id.trim().slice(0, 255)
      : pending.device_id ?? null;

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

authRoutes.patch("/profile", async (c) => {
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

  let nextFullName = user.full_name ?? "";
  let nextAvatarUrl = user.avatar_url ?? "";

  if ("full_name" in body) {
    const rawName = typeof body.full_name === "string" ? body.full_name.trim() : "";
    if (!rawName || rawName.length > 120) {
      return c.json(
        { detail: "full_name must be between 1 and 120 characters" },
        422
      );
    }
    nextFullName = rawName;
  }

  if ("avatar_url" in body) {
    const validatedAvatar = validateAvatarUrl(body.avatar_url);
    if (validatedAvatar === null) {
      return c.json(
        {
          detail:
            "avatar_url must be empty, an https:// URL (<=2048 chars), or a base64 jpeg/png/webp data URI (<=140000 chars)",
        },
        422
      );
    }
    nextAvatarUrl = validatedAvatar;
  }

  const now = utcNowIso();
  const updated = await c.env.DB.prepare(
    `UPDATE users
     SET full_name = ?, avatar_url = ?, updated_at = ?
     WHERE id = ?
     RETURNING *`
  )
    .bind(nextFullName, nextAvatarUrl, now, user.id)
    .first<UserRow>();

  if (!updated) {
    return c.json({ detail: "User not found" }, 404);
  }

  return c.json(serializeUser(updated), 200);
});

authRoutes.post("/refresh", async (c) => {
  const user = await getCurrentUser(c);
  if (!user) {
    return unauthorizedResponse(c);
  }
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

authRoutes.post("/web-code", async (c) => {
  const user = await getCurrentUser(c);
  if (!user) {
    return unauthorizedResponse(c);
  }

  await c.env.DB.prepare(
    "DELETE FROM web_login_codes WHERE user_id = ? AND used_at IS NULL"
  )
    .bind(user.id)
    .run();

  const nowMs = Date.now();
  const expiresAt = new Date(nowMs + WEB_CODE_TTL_SECONDS * 1000).toISOString();
  const createdAt = new Date(nowMs).toISOString();

  let issuedCode: string | null = null;
  for (let attempt = 0; attempt < 6; attempt++) {
    const candidate = generateSixDigitCode();
    try {
      await c.env.DB.prepare(
        `INSERT INTO web_login_codes (code, user_id, expires_at, created_at)
         VALUES (?, ?, ?, ?)`
      )
        .bind(candidate, user.id, expiresAt, createdAt)
        .run();
      issuedCode = candidate;
      break;
    } catch {
      // Retry on primary-key collision
    }
  }

  if (!issuedCode) {
    return c.json({ detail: "Failed to generate web login code" }, 500);
  }

  return c.json(
    {
      code: issuedCode,
      expires_in_seconds: WEB_CODE_TTL_SECONDS,
      expires_at: expiresAt,
    },
    200
  );
});

authRoutes.post("/web-code/exchange", async (c) => {
  let body: Record<string, unknown>;
  try {
    body = (await c.req.json()) as Record<string, unknown>;
  } catch {
    return c.json({ detail: "Invalid JSON payload" }, 400);
  }

  const code = typeof body.code === "string" ? body.code.trim() : "";
  if (!/^\d{6}$/.test(code)) {
    return c.json({ detail: "A 6-digit login code is required" }, 422);
  }

  const user = await redeemWebLoginCode(c.env.DB, code);
  if (!user) {
    return c.json({ detail: "Invalid or expired login code" }, 401);
  }

  await recordUniqueLoginEmail(c.env.DB, user.email, "web-portal");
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

// --- WebAuthn / Passkey Endpoints ---

authRoutes.post("/passkey/register/options", async (c) => {
  const user = await getAuthenticatedUserAny(c);
  if (!user) {
    return unauthorizedResponse(c);
  }

  const { rpName, rpID } = getWebAuthnConfig(c);
  const { results: existingPasskeys } = await c.env.DB.prepare(
    "SELECT credential_id, transports FROM user_passkeys WHERE user_id = ?"
  )
    .bind(user.id)
    .all<{ credential_id: string; transports: string }>();

  const excludeCredentials = (existingPasskeys ?? []).map((pk) => {
    const transports = parseTransportsJson(pk.transports);
    return transports.length > 0
      ? { id: pk.credential_id, transports }
      : { id: pk.credential_id };
  });

  const options = await generateRegistrationOptions({
    rpName,
    rpID,
    userName: user.email,
    userDisplayName: user.full_name || user.username,
    userID: new TextEncoder().encode("user:" + user.id),
    attestationType: "none",
    excludeCredentials,
    authenticatorSelection: {
      residentKey: "required",
      userVerification: "preferred",
    },
    supportedAlgorithmIDs: [-7, -257],
  });

  const now = utcNowIso();
  const expiresAt = new Date(Date.now() + WEBAUTHN_CHALLENGE_TTL_MS).toISOString();
  const challengeId = crypto.randomUUID();

  await c.env.DB.batch([
    c.env.DB.prepare("DELETE FROM webauthn_challenges WHERE expires_at < ?").bind(now),
    c.env.DB.prepare(
      `INSERT INTO webauthn_challenges (id, challenge, user_id, purpose, expires_at, created_at)
       VALUES (?, ?, ?, 'register', ?, ?)`
    ).bind(challengeId, options.challenge, user.id, expiresAt, now),
  ]);

  return c.json({ challenge_id: challengeId, options }, 200);
});

authRoutes.post("/passkey/register/verify", async (c) => {
  const user = await getAuthenticatedUserAny(c);
  if (!user) {
    return unauthorizedResponse(c);
  }

  let body: Record<string, unknown>;
  try {
    body = (await c.req.json()) as Record<string, unknown>;
  } catch {
    return c.json({ detail: "Invalid JSON payload" }, 400);
  }

  const challengeId =
    typeof body.challenge_id === "string" ? body.challenge_id.trim() : "";
  const credential = body.credential;
  const deviceName =
    typeof body.device_name === "string"
      ? body.device_name.trim().slice(0, 120)
      : "";

  if (
    !challengeId ||
    !credential ||
    typeof credential !== "object" ||
    typeof (credential as { id?: unknown }).id !== "string"
  ) {
    return c.json({ detail: "challenge_id and credential are required" }, 400);
  }

  const now = utcNowIso();
  const ch = await c.env.DB.prepare(
    `DELETE FROM webauthn_challenges
     WHERE id = ? AND purpose = 'register' AND user_id = ? AND expires_at > ?
     RETURNING *`
  )
    .bind(challengeId, user.id, now)
    .first<WebauthnChallengeRow>();

  if (!ch) {
    return c.json({ detail: "Invalid or expired WebAuthn challenge" }, 400);
  }

  const { rpID, allowedOrigins } = getWebAuthnConfig(c);
  let verification;
  try {
    verification = await verifyRegistrationResponse({
      response: credential as RegistrationResponseJSON,
      expectedChallenge: ch.challenge,
      expectedOrigin: allowedOrigins,
      expectedRPID: rpID,
      requireUserVerification: false,
    });
  } catch (err) {
    const detail =
      err instanceof Error ? err.message : "Passkey registration verification failed";
    return c.json({ detail }, 400);
  }

  if (!verification.verified || !verification.registrationInfo) {
    return c.json({ detail: "Passkey registration could not be verified" }, 400);
  }

  const regInfo = verification.registrationInfo;
  const rawTransports = (
    credential as { response?: { transports?: unknown } }
  ).response?.transports;
  const transportsList = Array.isArray(rawTransports)
    ? rawTransports.filter((t): t is string => typeof t === "string" && t.length > 0)
    : regInfo.credential.transports ?? [];

  const passkeyId = crypto.randomUUID();
  const publicKeyB64 = bytesToBase64Url(regInfo.credential.publicKey);
  const backedUpInt = regInfo.credentialBackedUp ? 1 : 0;

  let inserted: UserPasskeyRow | null = null;
  try {
    inserted = await c.env.DB.prepare(
      `INSERT INTO user_passkeys (
         id, user_id, credential_id, public_key, counter,
         transports, device_type, backed_up, device_name, created_at, last_used_at
       ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL)
       RETURNING *`
    )
      .bind(
        passkeyId,
        user.id,
        regInfo.credential.id,
        publicKeyB64,
        regInfo.credential.counter,
        JSON.stringify(transportsList),
        regInfo.credentialDeviceType,
        backedUpInt,
        deviceName,
        now
      )
      .first<UserPasskeyRow>();
  } catch (err) {
    const msg = err instanceof Error ? err.message : "";
    if (msg.toLowerCase().includes("unique")) {
      return c.json({ detail: "This passkey is already registered" }, 409);
    }
    throw err;
  }

  if (!inserted) {
    return c.json({ detail: "Failed to save passkey" }, 500);
  }

  return c.json({ passkey: serializePasskey(inserted) }, 201);
});

authRoutes.post("/passkey/login/options", async (c) => {
  let body: Record<string, unknown> = {};
  const rawText = await c.req.text();
  if (rawText.trim().length > 0) {
    try {
      const parsed = JSON.parse(rawText);
      if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
        return c.json({ detail: "Invalid JSON payload" }, 400);
      }
      body = parsed as Record<string, unknown>;
    } catch {
      return c.json({ detail: "Invalid JSON payload" }, 400);
    }
  }

  const identifier =
    typeof body.identifier === "string" ? body.identifier.trim() : "";

  let allowCredentials: { id: string; transports?: string[] }[] = [];
  if (identifier) {
    const targetUser = await c.env.DB.prepare(
      "SELECT id FROM users WHERE LOWER(email) = ? OR username = ? LIMIT 1"
    )
      .bind(identifier.toLowerCase(), identifier)
      .first<{ id: number }>();

    if (targetUser) {
      const { results: userPasskeys } = await c.env.DB.prepare(
        "SELECT credential_id, transports FROM user_passkeys WHERE user_id = ?"
      )
        .bind(targetUser.id)
        .all<{ credential_id: string; transports: string }>();

      allowCredentials = (userPasskeys ?? []).map((pk) => {
        const transports = parseTransportsJson(pk.transports);
        return transports.length > 0
          ? { id: pk.credential_id, transports }
          : { id: pk.credential_id };
      });
    }
  }

  const { rpID } = getWebAuthnConfig(c);
  const options = await generateAuthenticationOptions({
    rpID,
    allowCredentials,
    userVerification: "preferred",
  });

  const now = utcNowIso();
  const expiresAt = new Date(Date.now() + WEBAUTHN_CHALLENGE_TTL_MS).toISOString();
  const challengeId = crypto.randomUUID();

  await c.env.DB.batch([
    c.env.DB.prepare("DELETE FROM webauthn_challenges WHERE expires_at < ?").bind(now),
    c.env.DB.prepare(
      `INSERT INTO webauthn_challenges (id, challenge, user_id, purpose, expires_at, created_at)
       VALUES (?, ?, NULL, 'login', ?, ?)`
    ).bind(challengeId, options.challenge, expiresAt, now),
  ]);

  return c.json({ challenge_id: challengeId, options }, 200);
});

authRoutes.post("/passkey/login/verify", async (c) => {
  let body: Record<string, unknown>;
  try {
    body = (await c.req.json()) as Record<string, unknown>;
  } catch {
    return c.json({ detail: "Invalid JSON payload" }, 400);
  }

  const challengeId =
    typeof body.challenge_id === "string" ? body.challenge_id.trim() : "";
  const credential = body.credential;
  const deviceId =
    typeof body.device_id === "string" && body.device_id.trim()
      ? body.device_id.trim().slice(0, 255)
      : null;
  const shouldSetCookie = body.set_cookie === true;

  if (
    !challengeId ||
    !credential ||
    typeof credential !== "object" ||
    typeof (credential as { id?: unknown }).id !== "string" ||
    !(credential as { id: string }).id.trim()
  ) {
    return c.json({ detail: "challenge_id and credential are required" }, 400);
  }

  const now = utcNowIso();
  const ch = await c.env.DB.prepare(
    `DELETE FROM webauthn_challenges
     WHERE id = ? AND purpose = 'login' AND expires_at > ?
     RETURNING *`
  )
    .bind(challengeId, now)
    .first<WebauthnChallengeRow>();

  if (!ch) {
    return c.json({ detail: "Invalid or expired WebAuthn challenge" }, 400);
  }

  const credentialId = (credential as { id: string }).id.trim();
  const pk = await c.env.DB.prepare(
    "SELECT * FROM user_passkeys WHERE credential_id = ? LIMIT 1"
  )
    .bind(credentialId)
    .first<UserPasskeyRow>();

  if (!pk) {
    return c.json({ detail: "Passkey not recognized" }, 401);
  }

  const user = await c.env.DB.prepare("SELECT * FROM users WHERE id = ? LIMIT 1")
    .bind(pk.user_id)
    .first<UserRow>();

  if (!user) {
    return c.json({ detail: "User account not found" }, 401);
  }

  const { rpID, allowedOrigins } = getWebAuthnConfig(c);
  const transports = parseTransportsJson(pk.transports);

  let verification;
  try {
    verification = await verifyAuthenticationResponse({
      response: credential as AuthenticationResponseJSON,
      expectedChallenge: ch.challenge,
      expectedOrigin: allowedOrigins,
      expectedRPID: rpID,
      requireUserVerification: false,
      credential: {
        id: pk.credential_id,
        publicKey: base64UrlToBytes(pk.public_key),
        counter: Number(pk.counter),
        transports: transports.length > 0 ? transports : undefined,
      },
    });
  } catch (err) {
    const detail =
      err instanceof Error ? err.message : "Passkey authentication failed";
    return c.json({ detail }, 401);
  }

  if (!verification.verified) {
    return c.json({ detail: "Invalid passkey signature" }, 401);
  }

  await c.env.DB.prepare(
    "UPDATE user_passkeys SET counter = ?, last_used_at = ? WHERE id = ?"
  )
    .bind(verification.authenticationInfo.newCounter, now, pk.id)
    .run();

  await recordUniqueLoginEmail(
    c.env.DB,
    user.email,
    deviceId || (shouldSetCookie ? "web-portal" : null)
  );
  const token = await createAccessToken(user.id, user.role, c.env);

  if (shouldSetCookie) {
    setCookie(c, ADMIN_COOKIE_NAME, token, {
      httpOnly: true,
      sameSite: "Lax",
      path: "/",
      secure: c.req.url.startsWith("https://"),
    });
  }

  return c.json(
    {
      access_token: token,
      token_type: "bearer",
      user: serializeUser(user),
      redirect: user.role === "admin" ? "/admin" : "/portal",
    },
    200
  );
});

authRoutes.get("/passkeys", async (c) => {
  const user = await getAuthenticatedUserAny(c);
  if (!user) {
    return unauthorizedResponse(c);
  }

  const { results } = await c.env.DB.prepare(
    `SELECT * FROM user_passkeys
     WHERE user_id = ?
     ORDER BY created_at DESC`
  )
    .bind(user.id)
    .all<UserPasskeyRow>();

  return c.json(
    {
      passkeys: (results ?? []).map(serializePasskey),
    },
    200
  );
});

authRoutes.delete("/passkeys/:id", async (c) => {
  const user = await getAuthenticatedUserAny(c);
  if (!user) {
    return unauthorizedResponse(c);
  }

  const passkeyId = (c.req.param("id") || "").trim();
  if (!passkeyId) {
    return c.json({ detail: "Passkey not found" }, 404);
  }

  const deleted = await c.env.DB.prepare(
    "DELETE FROM user_passkeys WHERE id = ? AND user_id = ? RETURNING id"
  )
    .bind(passkeyId, user.id)
    .first<{ id: string }>();

  if (!deleted) {
    return c.json({ detail: "Passkey not found" }, 404);
  }

  return c.json({ deleted: true, id: deleted.id }, 200);
});
