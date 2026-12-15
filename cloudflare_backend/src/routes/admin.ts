import { Hono, type Context } from "hono";
import { deleteCookie, getCookie, setCookie } from "hono/cookie";
import { EXAM_COLOR_HEX, subjectColorHex } from "../colors";
import { cellToStr, parseDemoRows, parseWeekdayToIso } from "../demo_parser";
import {
  completeGoogleUserUpsert,
  createAccessToken,
  deriveUniqueUsername,
  getUserFromToken,
  hashPassword,
  parseWeeksJson,
  recordUniqueLoginEmail,
  redeemWebLoginCode,
  seedInitialAdmin,
  serializeDemoSchedule,
  serializeSchedule,
  serializeUser,
  utcNowIso,
  verifyPassword,
  verifyShortToken,
  type GooglePendingPayload,
} from "../security";
import type {
  AppEnv,
  DemoScheduleRow,
  ScheduleOut,
  ScheduleRow,
  UniqueLoginEmailRow,
  UserRow,
} from "../types";
import {
  renderDashboardPage,
  type DashboardUserRow,
  type DashboardViewData,
} from "../views/dashboard";
import { renderGoogleOnboardingPage, renderLoginPage } from "../views/login";
import { DEMO_TEMPLATE_XLSX_B64, LEGACY_TEMPLATE_CSV } from "../static_assets";

export const adminRoutes = new Hono<AppEnv>();

const ADMIN_COOKIE_NAME = "admin_token";
const TIME_RE = /^\s*(\d{1,2}):(\d{2})(?::\d{2})?\s*$/;

function extractToken(c: Context<AppEnv>): string | null {
  const cookieToken = getCookie(c, ADMIN_COOKIE_NAME);
  if (cookieToken) {
    return cookieToken;
  }
  const authHeader = c.req.header("Authorization") || "";
  if (authHeader.toLowerCase().startsWith("bearer ")) {
    return authHeader.slice(7).trim() || null;
  }
  return null;
}

async function resolveAuthenticatedUser(
  c: Context<AppEnv>
): Promise<UserRow | null> {
  const token = extractToken(c);
  if (!token) {
    return null;
  }
  return getUserFromToken(c.env.DB, token, c.env.JWT_SECRET);
}

async function requirePortalApi(
  c: Context<AppEnv>
): Promise<UserRow | Response> {
  const user = await resolveAuthenticatedUser(c);
  if (!user) {
    return c.json({ detail: "Authentication required" }, 401);
  }
  return user;
}

async function requireAdminApi(
  c: Context<AppEnv>
): Promise<UserRow | Response> {
  const user = await resolveAuthenticatedUser(c);
  if (!user) {
    return c.json({ detail: "Admin authentication required" }, 401);
  }
  if (user.role !== "admin") {
    return c.json({ detail: "Administrator privileges required" }, 403);
  }
  return user;
}

function setAuthCookie(c: Context<AppEnv>, token: string): void {
  setCookie(c, ADMIN_COOKIE_NAME, token, {
    httpOnly: true,
    sameSite: "Lax",
    path: "/",
    secure: c.req.url.startsWith("https://"),
  });
}

function defaultDemoSemester(): string {
  const today = new Date();
  const year = today.getUTCFullYear();
  const month = today.getUTCMonth() + 1;
  if (month >= 11) {
    return `${year}2`;
  }
  if (month >= 1 && month <= 5) {
    return `${year - 1}2`;
  }
  if (month >= 6 && month <= 7) {
    return `${year - 1}3`;
  }
  return `${year}1`;
}

function normalizeHhmm(value: unknown): string | null {
  if (typeof value === "number" && Number.isFinite(value) && value >= 0 && value < 1) {
    const totalMinutes = Math.round(value * 24 * 60);
    if (totalMinutes >= 0 && totalMinutes < 24 * 60) {
      const hour = Math.floor(totalMinutes / 60);
      const minute = totalMinutes % 60;
      return `${String(hour).padStart(2, "0")}:${String(minute).padStart(2, "0")}`;
    }
  }
  const text = cellToStr(value);
  const match = TIME_RE.exec(text);
  if (!match) {
    return null;
  }
  const hour = parseInt(match[1], 10);
  const minute = parseInt(match[2], 10);
  if (hour < 0 || hour > 23 || minute < 0 || minute > 59) {
    return null;
  }
  return `${String(hour).padStart(2, "0")}:${String(minute).padStart(2, "0")}`;
}

function parseSpecificWeeks(value: unknown): number[] | null {
  const text = cellToStr(value);
  if (!text) {
    return null;
  }
  const tokens = text
    .split(/[|,]/)
    .map((tok) => tok.trim())
    .filter(Boolean);
  if (tokens.length === 0) {
    return null;
  }
  const weeks: number[] = [];
  const seen = new Set<number>();
  for (const tok of tokens) {
    if (!/^\d+$/.test(tok)) {
      return null;
    }
    const week = parseInt(tok, 10);
    if (week < 1 || week > 53) {
      return null;
    }
    if (!seen.has(week)) {
      seen.add(week);
      weeks.push(week);
    }
  }
  return weeks.length > 0 ? weeks : null;
}

function parseCsvRecords(csvText: string): string[][] {
  const clean = csvText.replace(/^\uFEFF/, "");
  const rows: string[][] = [];
  let row: string[] = [];
  let field = "";
  let inQuotes = false;

  for (let i = 0; i < clean.length; i++) {
    const ch = clean[i];
    if (inQuotes) {
      if (ch === '"') {
        if (i + 1 < clean.length && clean[i + 1] === '"') {
          field += '"';
          i += 1;
        } else {
          inQuotes = false;
        }
      } else {
        field += ch;
      }
      continue;
    }

    if (ch === '"') {
      inQuotes = true;
    } else if (ch === ",") {
      row.push(field);
      field = "";
    } else if (ch === "\r") {
      if (i + 1 < clean.length && clean[i + 1] === "\n") {
        i += 1;
      }
      row.push(field);
      rows.push(row);
      row = [];
      field = "";
    } else if (ch === "\n") {
      row.push(field);
      rows.push(row);
      row = [];
      field = "";
    } else {
      field += ch;
    }
  }

  if (field.length > 0 || row.length > 0) {
    row.push(field);
    rows.push(row);
  }

  return rows;
}

function parseLegacyCsvRows(csvText: string): Record<string, string>[] {
  const records = parseCsvRecords(csvText);
  if (records.length === 0 || records[0].every((c) => !c.trim())) {
    throw new Error("CSV file is missing a header row.");
  }
  const headers = records[0].map((h) => h.trim());
  const parsed: Record<string, string>[] = [];
  for (let i = 1; i < records.length; i++) {
    const values = records[i];
    if (values.length === 1 && values[0] === "") {
      continue;
    }
    const rowObj: Record<string, string> = {};
    for (let col = 0; col < headers.length; col++) {
      const header = headers[col];
      if (!header) continue;
      rowObj[header] = col < values.length ? values[col].trim() : "";
    }
    parsed.push(rowObj);
  }
  return parsed;
}

function parseLegacyGridRows(rawRows: unknown[][]): Record<string, string>[] {
  if (!Array.isArray(rawRows) || rawRows.length === 0) {
    throw new Error("XLSX workbook is missing a header row.");
  }
  const headerRow = Array.isArray(rawRows[0]) ? rawRows[0] : [];
  const headers = headerRow.map((col) => cellToStr(col));
  if (headers.length === 0 || headers.every((h) => !h)) {
    throw new Error("XLSX workbook is missing a header row.");
  }
  const parsed: Record<string, string>[] = [];
  for (let i = 1; i < rawRows.length; i++) {
    const values = Array.isArray(rawRows[i]) ? rawRows[i] : [];
    const rowObj: Record<string, string> = {};
    for (let col = 0; col < headers.length; col++) {
      const header = headers[col];
      if (!header) continue;
      rowObj[header] = col < values.length ? cellToStr(values[col]) : "";
    }
    parsed.push(rowObj);
  }
  return parsed;
}

function decodeBase64ToBytes(b64: string): Uint8Array {
  const binary = atob(b64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

async function serializeDemoState(db: D1Database, user: UserRow) {
  const showDemoBadge = Boolean(user.demo_show_badge ?? 1);
  let entries: ScheduleOut[];
  const weekSet = new Set<number>();

  if (showDemoBadge) {
    const { results } = await db
      .prepare(
        `SELECT * FROM demo_schedules
         WHERE user_id = ?
         ORDER BY iso_weekday ASC, start_time ASC, subject_name ASC`
      )
      .bind(user.id)
      .all<DemoScheduleRow>();

    const rows = results ?? [];
    entries = rows.map(serializeDemoSchedule);
    for (const row of rows) {
      for (const w of parseWeeksJson(row.specific_weeks_json)) {
        weekSet.add(w);
      }
    }
  } else {
    const { results } = await db
      .prepare(
        `SELECT * FROM schedules
         WHERE user_id = ? AND source = 'web_import' AND is_deleted = 0
         ORDER BY iso_weekday ASC, start_time ASC, subject_name ASC`
      )
      .bind(user.id)
      .all<ScheduleRow>();

    const rows = results ?? [];
    entries = rows.map(serializeSchedule);
    for (const row of rows) {
      for (const w of parseWeeksJson(row.specific_weeks_json)) {
        weekSet.add(w);
      }
    }
  }

  const weeks = Array.from(weekSet).sort((a, b) => a - b);

  return {
    demo_enabled: Boolean(user.demo_enabled),
    show_demo_badge: showDemoBadge,
    semester: user.demo_semester ?? null,
    filename: user.demo_filename ?? null,
    schedule_version: Number(user.schedule_version ?? 1),
    entries_count: entries.length,
    weeks,
    entries,
  };
}

async function buildDashboardContext(
  db: D1Database,
  user: UserRow,
  importedCount: number | null = null,
  importErrors: string[] = []
): Promise<DashboardViewData> {
  const isAdmin = user.role === "admin";
  const canViewStats = user.role === "admin" || user.role === "contributor";
  const showDemoBadge = Boolean(user.demo_show_badge ?? 1);
  const demoCountQuery = showDemoBadge
    ? db
        .prepare("SELECT COUNT(id) AS cnt FROM demo_schedules WHERE user_id = ?")
        .bind(user.id)
        .first<{ cnt: number }>()
    : db
        .prepare(
          "SELECT COUNT(id) AS cnt FROM schedules WHERE user_id = ? AND source = 'web_import' AND is_deleted = 0"
        )
        .bind(user.id)
        .first<{ cnt: number }>();

  let uniqueEmails: UniqueLoginEmailRow[] = [];
  let users: DashboardUserRow[] = [];
  let totalUsers = 0;
  let uniqueEmailsCount = 0;

  if (canViewStats) {
    const [uniqueRes, countsRes, usersRes, demoCountRow] = await Promise.all([
      db
        .prepare(
          `SELECT id, email, first_login_at, last_login_at, login_count, last_device_id
           FROM unique_login_emails
           ORDER BY last_login_at DESC`
        )
        .all<UniqueLoginEmailRow>(),
      db
        .prepare(
          `SELECT user_id, COUNT(id) AS cnt
           FROM schedules
           WHERE is_deleted = 0
           GROUP BY user_id`
        )
        .all<{ user_id: number; cnt: number }>(),
      db
        .prepare(
          `SELECT id, username, full_name, email, role, auth_provider, hcmut_username
           FROM users
           ORDER BY id ASC`
        )
        .all<{
          id: number;
          username: string;
          full_name: string;
          email: string;
          role: string;
          auth_provider: string;
          hcmut_username: string | null;
        }>(),
      demoCountQuery,
    ]);

    const countByUser = new Map<number, number>();
    for (const row of countsRes.results ?? []) {
      countByUser.set(Number(row.user_id), Number(row.cnt));
    }

    uniqueEmails = uniqueRes.results ?? [];
    const allUsers = usersRes.results ?? [];
    users = allUsers.map((u) => ({
      id: Number(u.id),
      username: u.username,
      full_name: u.full_name ?? "",
      email: u.email,
      role: u.role,
      auth_provider: u.auth_provider ?? "sso",
      hcmut_username: u.hcmut_username,
      schedule_count: countByUser.get(Number(u.id)) ?? 0,
    }));
    totalUsers = allUsers.length;
    uniqueEmailsCount = uniqueEmails.length;

    const defaultDemoSem = defaultDemoSemester();
    return {
      adminEmail: user.email,
      isAdmin,
      canViewStats: true,
      currentUser: {
        id: Number(user.id),
        email: user.email,
        username: user.username,
        full_name: user.full_name ?? "",
        role: user.role,
        auth_provider: user.auth_provider ?? "sso",
        avatar_url: user.avatar_url ?? "",
      },
      uniqueEmails,
      users,
      totalUsers,
      uniqueEmailsCount,
      demoEnabled: Boolean(user.demo_enabled),
      demoShowBadge: showDemoBadge,
      demoSemester: user.demo_semester || defaultDemoSem,
      demoFilename: user.demo_filename ?? null,
      demoEntriesCount: Number(demoCountRow?.cnt ?? 0),
      defaultDemoSemester: defaultDemoSem,
      importedCount: isAdmin ? importedCount : null,
      importErrors: isAdmin ? importErrors : [],
    };
  }

  const demoCountRow = await demoCountQuery;
  const defaultDemoSem = defaultDemoSemester();
  return {
    adminEmail: user.email,
    isAdmin: false,
    canViewStats: false,
    currentUser: {
      id: Number(user.id),
      email: user.email,
      username: user.username,
      full_name: user.full_name ?? "",
      role: user.role,
      auth_provider: user.auth_provider ?? "sso",
      avatar_url: user.avatar_url ?? "",
    },
    uniqueEmails,
    users,
    totalUsers: 0,
    uniqueEmailsCount: 0,
    demoEnabled: Boolean(user.demo_enabled),
    demoShowBadge: showDemoBadge,
    demoSemester: user.demo_semester || defaultDemoSem,
    demoFilename: user.demo_filename ?? null,
    demoEntriesCount: Number(demoCountRow?.cnt ?? 0),
    defaultDemoSemester: defaultDemoSem,
    importedCount: null,
    importErrors: [],
  };
}

function googleEnabled(c: Context<AppEnv>): boolean {
  return Boolean(c.env.GOOGLE_CLIENT_ID && c.env.GOOGLE_CLIENT_SECRET);
}

// --- Auth & Portal HTML routes ---

adminRoutes.get("/", async (c) => {
  await seedInitialAdmin(c.env);
  const user = await resolveAuthenticatedUser(c);
  return c.redirect(user ? "/portal" : "/login", 303);
});

adminRoutes.get("/login", async (c) => {
  await seedInitialAdmin(c.env);
  const user = await resolveAuthenticatedUser(c);
  if (user) {
    return c.redirect("/portal", 303);
  }
  return c.html(
    renderLoginPage({
      error: c.req.query("error") || null,
      googleEnabled: googleEnabled(c),
    })
  );
});

adminRoutes.get("/admin/login", async (c) => {
  await seedInitialAdmin(c.env);
  const user = await resolveAuthenticatedUser(c);
  if (user) {
    return c.redirect(user.role === "admin" ? "/admin" : "/portal", 303);
  }
  return c.html(
    renderLoginPage({
      error: c.req.query("error") || null,
      googleEnabled: googleEnabled(c),
    })
  );
});

adminRoutes.post("/admin/login", async (c) => {
  await seedInitialAdmin(c.env);
  const body = await c.req.parseBody();
  const rawIdentifier = body.identifier ?? body.email ?? body.username ?? "";
  const loginId = (typeof rawIdentifier === "string" ? rawIdentifier : "").trim();
  const password = typeof body.password === "string" ? body.password : "";

  const user = await c.env.DB.prepare(
    "SELECT * FROM users WHERE LOWER(email) = ? OR username = ? LIMIT 1"
  )
    .bind(loginId.toLowerCase(), loginId)
    .first<UserRow>();

  if (!user) {
    return c.html(
      renderLoginPage({
        error: "Invalid email/username or password.",
        googleEnabled: googleEnabled(c),
      }),
      401
    );
  }

  if (user.role !== "admin" && user.role !== "contributor") {
    return c.html(
      renderLoginPage({
        error: "SSO sign-in is restricted to Admin and Contributor accounts.",
        googleEnabled: googleEnabled(c),
      }),
      403
    );
  }

  const valid = user.password_hash
    ? await verifyPassword(password, user.password_hash)
    : false;
  if (!valid) {
    return c.html(
      renderLoginPage({
        error: "Invalid email/username or password.",
        googleEnabled: googleEnabled(c),
      }),
      401
    );
  }

  await recordUniqueLoginEmail(
    c.env.DB,
    user.email,
    user.role === "admin" ? "admin-web" : "web-portal"
  );
  const token = await createAccessToken(user.id, user.role, c.env);

  setAuthCookie(c, token);

  return c.redirect(user.role === "admin" ? "/admin" : "/portal", 303);
});

adminRoutes.post("/login/code", async (c) => {
  await seedInitialAdmin(c.env);
  const body = await c.req.parseBody();
  const rawCode = typeof body.code === "string" ? body.code.trim() : "";

  const user = await redeemWebLoginCode(c.env.DB, rawCode);
  if (!user) {
    return c.html(
      renderLoginPage({
        error: "Mã đăng nhập không hợp lệ hoặc đã hết hạn.",
        googleEnabled: googleEnabled(c),
      }),
      401
    );
  }

  await recordUniqueLoginEmail(c.env.DB, user.email, "web-portal");
  const token = await createAccessToken(user.id, user.role, c.env);
  setAuthCookie(c, token);

  return c.redirect("/portal", 303);
});

adminRoutes.get("/portal/google-onboarding", async (c) => {
  await seedInitialAdmin(c.env);
  const pendingToken = (c.req.query("pending_token") || "").trim();
  if (!pendingToken) {
    return c.redirect(
      `/login?error=${encodeURIComponent("Thiếu phiên xác thực Google.")}`,
      303
    );
  }

  let pending: GooglePendingPayload;
  try {
    pending = await verifyShortToken<GooglePendingPayload>(
      pendingToken,
      c.env.JWT_SECRET
    );
  } catch {
    return c.redirect(
      `/login?error=${encodeURIComponent(
        "Phiên đăng nhập Google đã hết hạn. Vui lòng thử lại."
      )}`,
      303
    );
  }

  return c.html(
    renderGoogleOnboardingPage({
      pendingToken,
      email: pending.email,
      suggestedName: pending.name || "",
      picture: pending.picture || "",
    })
  );
});

adminRoutes.post("/portal/google-onboarding", async (c) => {
  await seedInitialAdmin(c.env);
  const body = await c.req.parseBody();
  const pendingToken =
    typeof body.pending_token === "string" ? body.pending_token.trim() : "";
  const fullName =
    typeof body.full_name === "string" ? body.full_name.trim() : "";

  let pending: GooglePendingPayload;
  try {
    pending = await verifyShortToken<GooglePendingPayload>(
      pendingToken,
      c.env.JWT_SECRET
    );
  } catch {
    return c.html(
      renderLoginPage({
        error: "Phiên đăng nhập Google đã hết hạn. Vui lòng thử lại.",
        googleEnabled: googleEnabled(c),
      }),
      401
    );
  }

  if (!fullName || fullName.length > 120) {
    return c.html(
      renderGoogleOnboardingPage({
        pendingToken,
        email: pending.email,
        suggestedName: fullName,
        picture: pending.picture || "",
        error: "Vui lòng nhập họ và tên từ 1 đến 120 ký tự.",
      }),
      422
    );
  }

  const user = await completeGoogleUserUpsert(c.env.DB, pending, fullName);
  if (!user) {
    return c.html(
      renderLoginPage({
        error: "Không thể hoàn tất đăng nhập Google.",
        googleEnabled: googleEnabled(c),
      }),
      500
    );
  }

  await recordUniqueLoginEmail(c.env.DB, user.email, "web-portal");
  const token = await createAccessToken(user.id, user.role, c.env);
  setAuthCookie(c, token);

  return c.redirect("/portal", 303);
});

adminRoutes.post("/admin/logout", (c) => {
  deleteCookie(c, ADMIN_COOKIE_NAME, { path: "/" });
  return c.redirect("/admin/login", 303);
});

adminRoutes.post("/logout", (c) => {
  deleteCookie(c, ADMIN_COOKIE_NAME, { path: "/" });
  return c.redirect("/login", 303);
});

async function handlePortalDashboard(
  c: Context<AppEnv>,
  unauthRedirectPath: string
): Promise<Response> {
  const user = await resolveAuthenticatedUser(c);
  if (!user) {
    return c.redirect(unauthRedirectPath, 303);
  }
  const ctx = await buildDashboardContext(c.env.DB, user);
  return c.html(renderDashboardPage(ctx));
}

adminRoutes.get("/portal", (c) => handlePortalDashboard(c, "/login"));
adminRoutes.get("/admin", (c) => handlePortalDashboard(c, "/admin/login"));
adminRoutes.get("/admin/", (c) => handlePortalDashboard(c, "/admin/login"));

// --- Template downloads ---

adminRoutes.get("/admin/demo/template.xlsx", async (c) => {
  const auth = await requirePortalApi(c);
  if (auth instanceof Response) return auth;

  const bytes = decodeBase64ToBytes(DEMO_TEMPLATE_XLSX_B64);
  return new Response(bytes as unknown as BodyInit, {
    status: 200,
    headers: {
      "Content-Type":
        "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
      "Content-Disposition": 'attachment; filename="demo_schedule_template.xlsx"',
    },
  });
});

adminRoutes.get("/admin/template.csv", async (c) => {
  const auth = await requireAdminApi(c);
  if (auth instanceof Response) return auth;

  return new Response(LEGACY_TEMPLATE_CSV, {
    status: 200,
    headers: {
      "Content-Type": "text/csv; charset=utf-8",
      "Content-Disposition": 'attachment; filename="schedule_template.csv"',
    },
  });
});

// --- Multi-user Excel Timetable JSON API (scoped strictly to auth.id) ---

adminRoutes.get("/admin/demo/state", async (c) => {
  const auth = await requirePortalApi(c);
  if (auth instanceof Response) return auth;

  return c.json(await serializeDemoState(c.env.DB, auth));
});

adminRoutes.post("/admin/demo/preview", async (c) => {
  const auth = await requirePortalApi(c);
  if (auth instanceof Response) return auth;

  let body: unknown;
  try {
    body = await c.req.json();
  } catch {
    return c.json({ detail: "Invalid JSON request body." }, 400);
  }

  if (!body || typeof body !== "object") {
    return c.json({ detail: "Invalid request payload." }, 400);
  }

  const payload = body as {
    filename?: unknown;
    semester?: unknown;
    rows?: unknown;
  };
  const filename =
    typeof payload.filename === "string" ? payload.filename.trim() : "";
  if (!filename.toLowerCase().endsWith(".xlsx")) {
    return c.json({ detail: "Please upload an .xlsx Excel file." }, 400);
  }

  if (!Array.isArray(payload.rows) || payload.rows.length === 0) {
    return c.json({ detail: "Workbook has no rows." }, 400);
  }

  const requestedSemester =
    typeof payload.semester === "string" ? payload.semester.trim() : "";
  const effectiveSemester =
    requestedSemester || auth.demo_semester || defaultDemoSemester();

  let parsed;
  try {
    parsed = parseDemoRows(payload.rows as unknown[][], effectiveSemester);
  } catch (err) {
    const message = err instanceof Error ? err.message : "Failed to parse Excel rows.";
    return c.json({ detail: message }, 400);
  }

  if (parsed.entries.length === 0) {
    return c.json(
      { detail: "No valid schedule entries were found in the uploaded workbook." },
      400
    );
  }

  return c.json({
    filename,
    semester: parsed.semester,
    entries_count: parsed.entries.length,
    raw_row_count: parsed.raw_row_count,
    weeks: parsed.weeks,
    warnings: parsed.warnings,
    entries: parsed.entries,
  });
});

interface ValidatedDemoEntry {
  semester: string;
  course_code: string;
  subject_name: string;
  room: string;
  campus: string;
  group_section: string;
  instructor: string;
  credits: number;
  iso_weekday: number;
  period_range: string;
  start_time: string;
  end_time: string;
  specific_weeks: number[];
  color_hex: string;
}

function validateDemoConfirmEntry(raw: unknown): ValidatedDemoEntry {
  if (!raw || typeof raw !== "object") {
    throw new Error("Invalid demo entry object.");
  }
  const obj = raw as Record<string, unknown>;
  const subjectName = typeof obj.subject_name === "string" ? obj.subject_name.trim() : "";
  if (!subjectName || subjectName.length > 255) {
    throw new Error("Each entry requires a non-empty subject_name (max 255 chars).");
  }
  const isoWeekday = Number(obj.iso_weekday);
  if (!Number.isInteger(isoWeekday) || isoWeekday < 1 || isoWeekday > 7) {
    throw new Error("iso_weekday must be an integer between 1 and 7.");
  }
  const startTime = normalizeHhmm(obj.start_time);
  const endTime = normalizeHhmm(obj.end_time);
  if (!startTime || !endTime) {
    throw new Error("Time must be in HH:MM format.");
  }
  const rawWeeks = Array.isArray(obj.specific_weeks) ? obj.specific_weeks : [];
  const specificWeeks = Array.from(
    new Set(
      rawWeeks
        .map((w) => Number(w))
        .filter((w) => Number.isInteger(w) && w >= 1 && w <= 53)
    )
  ).sort((a, b) => a - b);

  const rawCredits = obj.credits === undefined || obj.credits === null ? 0 : Number(obj.credits);
  const credits = Number.isFinite(rawCredits) ? rawCredits : 0.0;

  return {
    semester: typeof obj.semester === "string" ? obj.semester.trim() : "",
    course_code: typeof obj.course_code === "string" ? obj.course_code.trim() : "",
    subject_name: subjectName,
    room: typeof obj.room === "string" ? obj.room.trim() : "",
    campus: typeof obj.campus === "string" ? obj.campus.trim() : "",
    group_section:
      typeof obj.group_section === "string" ? obj.group_section.trim() : "",
    instructor: typeof obj.instructor === "string" ? obj.instructor.trim() : "",
    credits,
    iso_weekday: isoWeekday,
    period_range:
      typeof obj.period_range === "string" ? obj.period_range.trim() : "",
    start_time: startTime,
    end_time: endTime,
    specific_weeks: specificWeeks,
    color_hex: typeof obj.color_hex === "string" ? obj.color_hex.trim() : "",
  };
}

adminRoutes.post("/admin/demo/confirm", async (c) => {
  const auth = await requirePortalApi(c);
  if (auth instanceof Response) return auth;

  let body: unknown;
  try {
    body = await c.req.json();
  } catch {
    return c.json({ detail: "Invalid JSON request body." }, 400);
  }

  if (!body || typeof body !== "object") {
    return c.json({ detail: "Invalid request payload." }, 400);
  }
  const payload = body as {
    semester?: unknown;
    filename?: unknown;
    entries?: unknown;
    show_demo_badge?: unknown;
  };
  if (!Array.isArray(payload.entries) || payload.entries.length === 0) {
    return c.json({ detail: "Cannot save an empty timetable." }, 400);
  }
  if (
    payload.show_demo_badge !== undefined &&
    typeof payload.show_demo_badge !== "boolean"
  ) {
    return c.json({ detail: "Field 'show_demo_badge' must be a boolean." }, 400);
  }
  const showDemoBadge =
    typeof payload.show_demo_badge === "boolean" ? payload.show_demo_badge : true;

  let validatedEntries: ValidatedDemoEntry[];
  try {
    validatedEntries = payload.entries.map(validateDemoConfirmEntry);
  } catch (err) {
    const message = err instanceof Error ? err.message : "Invalid timetable entry.";
    return c.json({ detail: message }, 400);
  }

  const reqSemester =
    typeof payload.semester === "string" ? payload.semester.trim() : "";
  const effectiveSemester =
    reqSemester || auth.demo_semester || defaultDemoSemester();
  const reqFilename =
    typeof payload.filename === "string" ? payload.filename.trim() : "";
  const effectiveFilename = reqFilename || "demo_schedule.xlsx";

  const now = utcNowIso();
  const assignedColors: Record<string, string> = {};
  const statements: D1PreparedStatement[] = [
    c.env.DB.prepare("DELETE FROM demo_schedules WHERE user_id = ?").bind(auth.id),
    c.env.DB.prepare(
      "DELETE FROM schedules WHERE user_id = ? AND source = 'web_import'"
    ).bind(auth.id),
  ];

  for (const entry of validatedEntries) {
    const rawColor = entry.color_hex;
    const colorHex =
      !rawColor || rawColor.toUpperCase() === EXAM_COLOR_HEX
        ? subjectColorHex(entry.course_code, entry.subject_name, assignedColors)
        : rawColor;

    if (showDemoBadge) {
      const id = `demo-${crypto.randomUUID().replace(/-/g, "").slice(0, 28)}`;
      statements.push(
        c.env.DB.prepare(
          `INSERT INTO demo_schedules (
            id, user_id, semester, course_code, subject_name,
            room, campus, group_section, instructor, credits,
            iso_weekday, period_range, start_time, end_time,
            specific_weeks_json, color_hex, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
        ).bind(
          id,
          auth.id,
          entry.semester || effectiveSemester,
          entry.course_code,
          entry.subject_name,
          entry.room,
          entry.campus,
          entry.group_section,
          entry.instructor,
          entry.credits,
          entry.iso_weekday,
          entry.period_range,
          entry.start_time,
          entry.end_time,
          JSON.stringify(entry.specific_weeks),
          colorHex,
          now
        )
      );
    } else {
      statements.push(
        c.env.DB.prepare(
          `INSERT INTO schedules (
            id, user_id, source, event_type, semester, course_code, subject_name,
            room, campus, group_section, instructor, instructor_email, credits,
            iso_weekday, period_range, start_time, end_time, specific_weeks_json,
            color_hex, reminder_enabled, reminder_lead_minutes,
            reminder_escalation_minutes, is_deleted, updated_at
          ) VALUES (?, ?, 'web_import', 'class', ?, ?, ?, ?, ?, ?, ?, '', ?, ?, ?, ?, ?, ?, ?, 1, 60, 10, 0, ?)`
        ).bind(
          crypto.randomUUID(),
          auth.id,
          entry.semester || effectiveSemester,
          entry.course_code,
          entry.subject_name,
          entry.room,
          entry.campus,
          entry.group_section,
          entry.instructor,
          entry.credits,
          entry.iso_weekday,
          entry.period_range,
          entry.start_time,
          entry.end_time,
          JSON.stringify(entry.specific_weeks),
          colorHex,
          now
        )
      );
    }
  }

  statements.push(
    c.env.DB.prepare(
      `UPDATE users
       SET demo_enabled = 1,
           demo_show_badge = ?,
           demo_semester = ?,
           demo_filename = ?,
           schedule_version = schedule_version + 1,
           updated_at = ?
       WHERE id = ?`
    ).bind(showDemoBadge ? 1 : 0, effectiveSemester, effectiveFilename, now, auth.id)
  );

  await c.env.DB.batch(statements);

  const refreshed = await c.env.DB.prepare(
    "SELECT * FROM users WHERE id = ? LIMIT 1"
  )
    .bind(auth.id)
    .first<UserRow>();

  return c.json(await serializeDemoState(c.env.DB, refreshed ?? auth));
});

adminRoutes.post("/admin/demo/toggle", async (c) => {
  const auth = await requirePortalApi(c);
  if (auth instanceof Response) return auth;

  let body: unknown;
  try {
    body = await c.req.json();
  } catch {
    return c.json({ detail: "Invalid JSON request body." }, 400);
  }
  if (!body || typeof body !== "object" || typeof (body as { enabled?: unknown }).enabled !== "boolean") {
    return c.json({ detail: "Field 'enabled' must be a boolean." }, 400);
  }
  const enabled = (body as { enabled: boolean }).enabled;

  if (enabled) {
    const showDemoBadge = Boolean(auth.demo_show_badge ?? 1);
    const countRow = showDemoBadge
      ? await c.env.DB.prepare(
          "SELECT COUNT(id) AS cnt FROM demo_schedules WHERE user_id = ?"
        )
          .bind(auth.id)
          .first<{ cnt: number }>()
      : await c.env.DB.prepare(
          "SELECT COUNT(id) AS cnt FROM schedules WHERE user_id = ? AND source = 'web_import' AND is_deleted = 0"
        )
          .bind(auth.id)
          .first<{ cnt: number }>();

    if (!countRow || Number(countRow.cnt) === 0) {
      return c.json(
        { detail: "Cannot enable demo timetable: no saved demo entries." },
        400
      );
    }
  }

  const now = utcNowIso();
  await c.env.DB.prepare(
    `UPDATE users
     SET demo_enabled = ?,
         schedule_version = schedule_version + 1,
         updated_at = ?
     WHERE id = ?`
  )
    .bind(enabled ? 1 : 0, now, auth.id)
    .run();

  const refreshed = await c.env.DB.prepare(
    "SELECT * FROM users WHERE id = ? LIMIT 1"
  )
    .bind(auth.id)
    .first<UserRow>();

  return c.json(await serializeDemoState(c.env.DB, refreshed ?? auth));
});

adminRoutes.post("/admin/demo/badge", async (c) => {
  const auth = await requirePortalApi(c);
  if (auth instanceof Response) return auth;

  let body: unknown;
  try {
    body = await c.req.json();
  } catch {
    return c.json({ detail: "Invalid JSON request body." }, 400);
  }
  if (
    !body ||
    typeof body !== "object" ||
    typeof (body as { show_demo_badge?: unknown }).show_demo_badge !== "boolean"
  ) {
    return c.json({ detail: "Field 'show_demo_badge' must be a boolean." }, 400);
  }

  const targetBadge = (body as { show_demo_badge: boolean }).show_demo_badge;
  const currentBadge = Boolean(auth.demo_show_badge ?? 1);

  if (targetBadge === currentBadge) {
    return c.json(await serializeDemoState(c.env.DB, auth));
  }

  const now = utcNowIso();
  const statements: D1PreparedStatement[] = [];

  if (!targetBadge) {
    // Move demo_schedules -> schedules(source='web_import')
    const { results } = await c.env.DB.prepare(
      `SELECT * FROM demo_schedules
       WHERE user_id = ?
       ORDER BY iso_weekday ASC, start_time ASC, subject_name ASC`
    )
      .bind(auth.id)
      .all<DemoScheduleRow>();

    for (const row of results ?? []) {
      statements.push(
        c.env.DB.prepare(
          `INSERT INTO schedules (
            id, user_id, source, event_type, semester, course_code, subject_name,
            room, campus, group_section, instructor, instructor_email, credits,
            iso_weekday, period_range, start_time, end_time, specific_weeks_json,
            color_hex, reminder_enabled, reminder_lead_minutes,
            reminder_escalation_minutes, is_deleted, updated_at
          ) VALUES (?, ?, 'web_import', 'class', ?, ?, ?, ?, ?, ?, ?, '', ?, ?, ?, ?, ?, ?, ?, 1, 60, 10, 0, ?)`
        ).bind(
          crypto.randomUUID(),
          auth.id,
          row.semester,
          row.course_code,
          row.subject_name,
          row.room,
          row.campus,
          row.group_section,
          row.instructor,
          row.credits,
          row.iso_weekday,
          row.period_range,
          row.start_time,
          row.end_time,
          row.specific_weeks_json,
          row.color_hex,
          now
        )
      );
    }
    statements.push(
      c.env.DB.prepare("DELETE FROM demo_schedules WHERE user_id = ?").bind(auth.id)
    );
  } else {
    // Move schedules(source='web_import', is_deleted=0) -> demo_schedules
    const { results } = await c.env.DB.prepare(
      `SELECT * FROM schedules
       WHERE user_id = ? AND source = 'web_import' AND is_deleted = 0
       ORDER BY iso_weekday ASC, start_time ASC, subject_name ASC`
    )
      .bind(auth.id)
      .all<ScheduleRow>();

    for (const row of results ?? []) {
      const id = `demo-${crypto.randomUUID().replace(/-/g, "").slice(0, 28)}`;
      statements.push(
        c.env.DB.prepare(
          `INSERT INTO demo_schedules (
            id, user_id, semester, course_code, subject_name,
            room, campus, group_section, instructor, credits,
            iso_weekday, period_range, start_time, end_time,
            specific_weeks_json, color_hex, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
        ).bind(
          id,
          auth.id,
          row.semester,
          row.course_code,
          row.subject_name,
          row.room,
          row.campus,
          row.group_section,
          row.instructor,
          row.credits,
          row.iso_weekday,
          row.period_range,
          row.start_time,
          row.end_time,
          row.specific_weeks_json,
          row.color_hex,
          now
        )
      );
    }
    statements.push(
      c.env.DB.prepare(
        "DELETE FROM schedules WHERE user_id = ? AND source = 'web_import'"
      ).bind(auth.id)
    );
  }

  statements.push(
    c.env.DB.prepare(
      `UPDATE users
       SET demo_show_badge = ?,
           schedule_version = schedule_version + 1,
           updated_at = ?
       WHERE id = ?`
    ).bind(targetBadge ? 1 : 0, now, auth.id)
  );

  await c.env.DB.batch(statements);

  const refreshed = await c.env.DB.prepare(
    "SELECT * FROM users WHERE id = ? LIMIT 1"
  )
    .bind(auth.id)
    .first<UserRow>();

  return c.json(await serializeDemoState(c.env.DB, refreshed ?? auth));
});

adminRoutes.delete("/admin/demo", async (c) => {
  const auth = await requirePortalApi(c);
  if (auth instanceof Response) return auth;

  const now = utcNowIso();
  await c.env.DB.batch([
    c.env.DB.prepare("DELETE FROM demo_schedules WHERE user_id = ?").bind(auth.id),
    c.env.DB.prepare(
      "DELETE FROM schedules WHERE user_id = ? AND source = 'web_import'"
    ).bind(auth.id),
    c.env.DB.prepare(
      `UPDATE users
       SET demo_enabled = 0,
           demo_semester = NULL,
           demo_filename = NULL,
           schedule_version = schedule_version + 1,
           updated_at = ?
       WHERE id = ?`
    ).bind(now, auth.id),
  ]);

  const refreshed = await c.env.DB.prepare(
    "SELECT * FROM users WHERE id = ? LIMIT 1"
  )
    .bind(auth.id)
    .first<UserRow>();

  return c.json(await serializeDemoState(c.env.DB, refreshed ?? auth));
});

// --- Admin-only Contributor & User Role Management ---

adminRoutes.post("/admin/contributors", async (c) => {
  const auth = await requireAdminApi(c);
  if (auth instanceof Response) return auth;

  let body: Record<string, unknown>;
  try {
    body = (await c.req.json()) as Record<string, unknown>;
  } catch {
    return c.json({ detail: "Invalid JSON request body." }, 400);
  }

  const email = typeof body.email === "string" ? body.email.trim().toLowerCase() : "";
  const fullName = typeof body.full_name === "string" ? body.full_name.trim() : "";
  const password = typeof body.password === "string" ? body.password : "";

  if (!email || email.length < 3 || email.length > 255 || !email.includes("@")) {
    return c.json({ detail: "Valid email (3..255 chars) is required." }, 422);
  }
  if (!fullName || fullName.length > 120) {
    return c.json({ detail: "full_name must be between 1 and 120 characters." }, 422);
  }
  if (password.length < 4 || password.length > 128) {
    return c.json({ detail: "password must be between 4 and 128 characters." }, 422);
  }

  const existing = await c.env.DB.prepare(
    "SELECT id FROM users WHERE LOWER(email) = ? LIMIT 1"
  )
    .bind(email)
    .first<{ id: number }>();

  if (existing) {
    return c.json({ detail: "Email already registered." }, 409);
  }

  const username = await deriveUniqueUsername(c.env.DB, email);
  const passwordHash = await hashPassword(password);
  const now = utcNowIso();

  const created = await c.env.DB.prepare(
    `INSERT INTO users (
       email, username, password_hash, role, full_name, avatar_url, auth_provider,
       demo_enabled, demo_show_badge, schedule_version, created_at, updated_at
     ) VALUES (?, ?, ?, 'contributor', ?, '', 'sso', 0, 1, 1, ?, ?)
     RETURNING *`
  )
    .bind(email, username, passwordHash, fullName, now, now)
    .first<UserRow>();

  if (!created) {
    return c.json({ detail: "Failed to create contributor account." }, 500);
  }

  return c.json({ user: serializeUser(created) }, 201);
});

adminRoutes.post("/admin/users/:id/role", async (c) => {
  const auth = await requireAdminApi(c);
  if (auth instanceof Response) return auth;

  const userId = Number.parseInt(c.req.param("id"), 10);
  if (!Number.isFinite(userId)) {
    return c.json({ detail: "Invalid user ID." }, 422);
  }

  let body: Record<string, unknown>;
  try {
    body = (await c.req.json()) as Record<string, unknown>;
  } catch {
    return c.json({ detail: "Invalid JSON request body." }, 400);
  }

  const nextRole = body.role;
  if (nextRole !== "student" && nextRole !== "contributor") {
    return c.json({ detail: "role must be 'student' or 'contributor'." }, 422);
  }

  const hasPassword =
    typeof body.password === "string" && body.password.length > 0;
  if (hasPassword && (body.password as string).length < 4) {
    return c.json({ detail: "password must be at least 4 characters." }, 422);
  }
  if (hasPassword && (body.password as string).length > 128) {
    return c.json({ detail: "password must be at most 128 characters." }, 422);
  }

  const targetUser = await c.env.DB.prepare(
    "SELECT * FROM users WHERE id = ? LIMIT 1"
  )
    .bind(userId)
    .first<UserRow>();

  if (!targetUser) {
    return c.json({ detail: "User not found." }, 404);
  }

  if (targetUser.role === "admin") {
    return c.json({ detail: "Cannot modify an administrator's role." }, 403);
  }

  const now = utcNowIso();
  const nextPasswordHash = hasPassword
    ? await hashPassword(body.password as string)
    : targetUser.password_hash;

  const updated = await c.env.DB.prepare(
    `UPDATE users
     SET role = ?, password_hash = ?, updated_at = ?
     WHERE id = ?
     RETURNING *`
  )
    .bind(nextRole, nextPasswordHash, now, targetUser.id)
    .first<UserRow>();

  if (!updated) {
    return c.json({ detail: "User not found." }, 404);
  }

  return c.json({ user: serializeUser(updated) }, 200);
});

adminRoutes.delete("/admin/users/:id", async (c) => {
  const auth = await requireAdminApi(c);
  if (auth instanceof Response) return auth;

  const rawId = (c.req.param("id") || "").trim();
  if (!/^\d+$/.test(rawId)) {
    return c.json({ detail: "Invalid user ID." }, 422);
  }
  const userId = Number(rawId);
  if (!Number.isSafeInteger(userId) || userId <= 0) {
    return c.json({ detail: "Invalid user ID." }, 422);
  }

  const targetUser = await c.env.DB.prepare(
    "SELECT * FROM users WHERE id = ? LIMIT 1"
  )
    .bind(userId)
    .first<UserRow>();

  if (!targetUser) {
    return c.json({ detail: "User not found." }, 404);
  }

  if (Number(targetUser.id) === Number(auth.id)) {
    return c.json({ detail: "Cannot delete your own account." }, 400);
  }

  if (targetUser.role === "admin") {
    return c.json({ detail: "Cannot delete an administrator account." }, 403);
  }

  const normalizedEmail = (targetUser.email || "").trim().toLowerCase();

  await c.env.DB.batch([
    c.env.DB.prepare("DELETE FROM schedules WHERE user_id = ?").bind(targetUser.id),
    c.env.DB.prepare("DELETE FROM demo_schedules WHERE user_id = ?").bind(
      targetUser.id
    ),
    c.env.DB.prepare("DELETE FROM sync_logs WHERE user_id = ?").bind(targetUser.id),
    c.env.DB.prepare("DELETE FROM web_login_codes WHERE user_id = ?").bind(
      targetUser.id
    ),
    c.env.DB.prepare("DELETE FROM user_passkeys WHERE user_id = ?").bind(
      targetUser.id
    ),
    c.env.DB.prepare("DELETE FROM webauthn_challenges WHERE user_id = ?").bind(
      targetUser.id
    ),
    c.env.DB.prepare("DELETE FROM users WHERE id = ?").bind(targetUser.id),
    c.env.DB.prepare(
      "DELETE FROM unique_login_emails WHERE LOWER(email) = ?"
    ).bind(normalizedEmail),
  ]);

  return c.json(
    {
      deleted: true,
      user_id: Number(targetUser.id),
      email: targetUser.email,
    },
    200
  );
});

// --- Legacy bulk schedule import (.csv multipart OR .xlsx JSON via SheetJS) ---

adminRoutes.post("/admin/import", async (c) => {
  const auth = await requireAdminApi(c);
  if (auth instanceof Response) return auth;

  const contentType = (c.req.header("content-type") || "").toLowerCase();
  let rows: Record<string, string>[] = [];

  try {
    if (contentType.includes("application/json")) {
      const payload = (await c.req.json()) as {
        filename?: unknown;
        rows?: unknown;
      };
      const filename =
        typeof payload?.filename === "string" ? payload.filename.trim() : "";
      if (!filename.toLowerCase().endsWith(".xlsx")) {
        throw new Error(
          "Unsupported file format. Please upload a .csv or .xlsx file."
        );
      }
      if (!Array.isArray(payload.rows)) {
        throw new Error("XLSX workbook is missing a header row.");
      }
      rows = parseLegacyGridRows(payload.rows as unknown[][]);
    } else {
      const form = await c.req.parseBody();
      const uploaded = form.file;
      if (!(uploaded instanceof File)) {
        throw new Error("Missing uploaded file.");
      }
      const filename = (uploaded.name || "").trim();
      const lowerName = filename.toLowerCase();
      if (lowerName.endsWith(".csv")) {
        const text = await uploaded.text();
        rows = parseLegacyCsvRows(text);
      } else if (lowerName.endsWith(".xlsx")) {
        throw new Error(
          "XLSX upload must be parsed in browser via SheetJS JSON payload."
        );
      } else {
        throw new Error(
          "Unsupported file format. Please upload a .csv or .xlsx file."
        );
      }
    }
  } catch (err) {
    const message = err instanceof Error ? err.message : "Failed to parse file.";
    const ctx = await buildDashboardContext(c.env.DB, auth, 0, [message]);
    return c.html(renderDashboardPage(ctx), 400);
  }

  const importErrors: string[] = [];
  let importedCount = 0;
  const touchedUserIds = new Set<number>();
  const userByEmailCache = new Map<string, UserRow | null>();
  const statements: D1PreparedStatement[] = [];
  const now = utcNowIso();

  for (let idx = 0; idx < rows.length; idx++) {
    const row = rows[idx];
    const rowIdx = idx + 2;
    const hasAnyValue = Object.values(row).some((v) => v !== "");
    if (!hasAnyValue) {
      continue;
    }

    const userEmail = (row.user_email || "").trim().toLowerCase();
    if (!userEmail) {
      importErrors.push(`Row ${rowIdx}: missing user_email.`);
      continue;
    }

    let targetUser = userByEmailCache.get(userEmail);
    if (targetUser === undefined) {
      targetUser =
        (await c.env.DB.prepare("SELECT * FROM users WHERE LOWER(email) = ? LIMIT 1")
          .bind(userEmail)
          .first<UserRow>()) ?? null;
      userByEmailCache.set(userEmail, targetUser);
    }
    if (!targetUser) {
      importErrors.push(`Row ${rowIdx}: user '${userEmail}' not found.`);
      continue;
    }

    const subjectName = (row.subject_name || "").trim();
    if (!subjectName) {
      importErrors.push(`Row ${rowIdx}: missing subject_name.`);
      continue;
    }

    const dayRaw = row.day_of_week || "";
    const isoWeekday = parseWeekdayToIso(dayRaw);
    if (isoWeekday === null) {
      importErrors.push(`Row ${rowIdx}: invalid day_of_week '${dayRaw}'.`);
      continue;
    }

    const startTime = normalizeHhmm(row.start_time || "");
    const endTime = normalizeHhmm(row.end_time || "");
    if (!startTime || !endTime) {
      importErrors.push(
        `Row ${rowIdx}: invalid start_time or end_time (expected HH:MM).`
      );
      continue;
    }

    const weeks = parseSpecificWeeks(row.specific_weeks || "");
    if (!weeks) {
      importErrors.push(
        `Row ${rowIdx}: invalid specific_weeks '${row.specific_weeks || ""}'.`
      );
      continue;
    }

    const creditsRaw = (row.credits || "").trim();
    let credits = 0.0;
    if (creditsRaw) {
      const parsedCredits = Number(creditsRaw);
      if (!Number.isFinite(parsedCredits)) {
        importErrors.push(`Row ${rowIdx}: invalid credits '${creditsRaw}'.`);
        continue;
      }
      credits = parsedCredits;
    }

    statements.push(
      c.env.DB.prepare(
        `INSERT INTO schedules (
          id, user_id, source, event_type, semester, course_code, subject_name,
          room, campus, group_section, instructor, instructor_email, credits,
          iso_weekday, period_range, start_time, end_time, specific_weeks_json,
          color_hex, reminder_enabled, reminder_lead_minutes,
          reminder_escalation_minutes, is_deleted, updated_at
        ) VALUES (?, ?, 'admin_import', 'class', ?, ?, ?, ?, '', ?, ?, '', ?, ?, ?, ?, ?, ?, '#3B82F6', 1, 60, 10, 0, ?)`
      ).bind(
        crypto.randomUUID(),
        targetUser.id,
        (row.semester || "").trim(),
        (row.course_code || "").trim(),
        subjectName,
        (row.room || "").trim(),
        (row.group_section || "").trim(),
        (row.instructor || "").trim(),
        credits,
        isoWeekday,
        (row.periods || "").trim(),
        startTime,
        endTime,
        JSON.stringify(weeks),
        now
      )
    );
    touchedUserIds.add(targetUser.id);
    importedCount += 1;
  }

  for (const uid of touchedUserIds) {
    statements.push(
      c.env.DB.prepare(
        `UPDATE users
         SET schedule_version = schedule_version + 1,
             updated_at = ?
         WHERE id = ?`
      ).bind(now, uid)
    );
  }

  if (statements.length > 0) {
    await c.env.DB.batch(statements);
  }

  const ctx = await buildDashboardContext(
    c.env.DB,
    auth,
    importedCount,
    importErrors
  );
  return c.html(renderDashboardPage(ctx), 200);
});
