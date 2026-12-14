import { Hono, type Context } from "hono";
import { deleteCookie, getCookie, setCookie } from "hono/cookie";
import { EXAM_COLOR_HEX, subjectColorHex } from "../colors";
import { cellToStr, parseDemoRows, parseWeekdayToIso } from "../demo_parser";
import {
  createAccessToken,
  getUserFromToken,
  parseWeeksJson,
  recordUniqueLoginEmail,
  seedInitialAdmin,
  serializeDemoSchedule,
  utcNowIso,
  verifyPassword,
} from "../security";
import type {
  AppEnv,
  DemoScheduleRow,
  UniqueLoginEmailRow,
  UserRow,
} from "../types";
import {
  renderDashboardPage,
  type DashboardUserRow,
  type DashboardViewData,
} from "../views/dashboard";
import { renderLoginPage } from "../views/login";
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

async function serializeDemoState(db: D1Database, adminUser: UserRow) {
  const { results } = await db
    .prepare(
      `SELECT * FROM demo_schedules
       WHERE user_id = ?
       ORDER BY iso_weekday ASC, start_time ASC, subject_name ASC`
    )
    .bind(adminUser.id)
    .all<DemoScheduleRow>();

  const rows = results ?? [];
  const entries = rows.map(serializeDemoSchedule);
  const weekSet = new Set<number>();
  for (const row of rows) {
    for (const w of parseWeeksJson(row.specific_weeks_json)) {
      weekSet.add(w);
    }
  }
  const weeks = Array.from(weekSet).sort((a, b) => a - b);

  return {
    demo_enabled: Boolean(adminUser.demo_enabled),
    semester: adminUser.demo_semester ?? null,
    filename: adminUser.demo_filename ?? null,
    schedule_version: Number(adminUser.schedule_version ?? 1),
    entries_count: entries.length,
    weeks,
    entries,
  };
}

async function buildDashboardContext(
  db: D1Database,
  adminUser: UserRow,
  importedCount: number | null = null,
  importErrors: string[] = []
): Promise<DashboardViewData> {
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
        `SELECT id, username, email, role, hcmut_username
         FROM users
         ORDER BY id ASC`
      )
      .all<{
        id: number;
        username: string;
        email: string;
        role: string;
        hcmut_username: string | null;
      }>(),
    db
      .prepare("SELECT COUNT(id) AS cnt FROM demo_schedules WHERE user_id = ?")
      .bind(adminUser.id)
      .first<{ cnt: number }>(),
  ]);

  const countByUser = new Map<number, number>();
  for (const row of countsRes.results ?? []) {
    countByUser.set(Number(row.user_id), Number(row.cnt));
  }

  const uniqueEmails = uniqueRes.results ?? [];
  const allUsers = usersRes.results ?? [];
  const users: DashboardUserRow[] = allUsers.map((u) => ({
    username: u.username,
    email: u.email,
    role: u.role,
    hcmut_username: u.hcmut_username,
    schedule_count: countByUser.get(Number(u.id)) ?? 0,
  }));

  const defaultDemoSem = defaultDemoSemester();
  return {
    adminEmail: adminUser.email,
    uniqueEmails,
    users,
    totalUsers: allUsers.length,
    uniqueEmailsCount: uniqueEmails.length,
    demoEnabled: Boolean(adminUser.demo_enabled),
    demoSemester: adminUser.demo_semester || defaultDemoSem,
    demoFilename: adminUser.demo_filename ?? null,
    demoEntriesCount: Number(demoCountRow?.cnt ?? 0),
    defaultDemoSemester: defaultDemoSem,
    importedCount,
    importErrors,
  };
}

// --- Auth & Dashboard HTML routes ---

adminRoutes.get("/admin/login", async (c) => {
  await seedInitialAdmin(c.env);
  const user = await resolveAuthenticatedUser(c);
  if (user && user.role === "admin") {
    return c.redirect("/admin", 303);
  }
  return c.html(renderLoginPage());
});

adminRoutes.post("/admin/login", async (c) => {
  await seedInitialAdmin(c.env);
  const body = await c.req.parseBody();
  const rawIdentifier = body.identifier ?? body.email ?? body.username ?? "";
  const loginId = (typeof rawIdentifier === "string" ? rawIdentifier : "").trim();
  const password = typeof body.password === "string" ? body.password : "";

  const user = await c.env.DB.prepare(
    "SELECT * FROM users WHERE email = ? OR username = ? LIMIT 1"
  )
    .bind(loginId.toLowerCase(), loginId)
    .first<UserRow>();

  const valid = user ? await verifyPassword(password, user.password_hash) : false;
  if (!user || !valid) {
    return c.html(
      renderLoginPage({ error: "Invalid email/username or password." }),
      401
    );
  }

  if (user.role !== "admin") {
    return c.html(
      renderLoginPage({ error: "Administrator privileges required." }),
      403
    );
  }

  await recordUniqueLoginEmail(c.env.DB, user.email, "admin-web");
  const token = await createAccessToken(user.id, user.role, c.env);

  setCookie(c, ADMIN_COOKIE_NAME, token, {
    httpOnly: true,
    sameSite: "Lax",
    path: "/",
    secure: c.req.url.startsWith("https://"),
  });

  return c.redirect("/admin", 303);
});

adminRoutes.post("/admin/logout", (c) => {
  deleteCookie(c, ADMIN_COOKIE_NAME, { path: "/" });
  return c.redirect("/admin/login", 303);
});

async function handleDashboard(c: Context<AppEnv>): Promise<Response> {
  const user = await resolveAuthenticatedUser(c);
  if (!user) {
    return c.redirect("/admin/login", 303);
  }
  if (user.role !== "admin") {
    return c.json({ detail: "Administrator privileges required" }, 403);
  }
  const ctx = await buildDashboardContext(c.env.DB, user);
  return c.html(renderDashboardPage(ctx));
}

adminRoutes.get("/admin", handleDashboard);
adminRoutes.get("/admin/", handleDashboard);

// --- Template downloads ---

adminRoutes.get("/admin/demo/template.xlsx", async (c) => {
  const auth = await requireAdminApi(c);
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

// --- Demo timetable JSON API ---

adminRoutes.get("/admin/demo/state", async (c) => {
  const auth = await requireAdminApi(c);
  if (auth instanceof Response) return auth;

  return c.json(await serializeDemoState(c.env.DB, auth));
});

adminRoutes.post("/admin/demo/preview", async (c) => {
  const auth = await requireAdminApi(c);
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
  const auth = await requireAdminApi(c);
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
  };
  if (!Array.isArray(payload.entries) || payload.entries.length === 0) {
    return c.json({ detail: "Cannot save an empty demo timetable." }, 400);
  }

  let validatedEntries: ValidatedDemoEntry[];
  try {
    validatedEntries = payload.entries.map(validateDemoConfirmEntry);
  } catch (err) {
    const message = err instanceof Error ? err.message : "Invalid demo entry.";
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
  ];

  for (const entry of validatedEntries) {
    const rawColor = entry.color_hex;
    const colorHex =
      !rawColor || rawColor.toUpperCase() === EXAM_COLOR_HEX
        ? subjectColorHex(entry.course_code, entry.subject_name, assignedColors)
        : rawColor;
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
  }

  statements.push(
    c.env.DB.prepare(
      `UPDATE users
       SET demo_enabled = 1,
           demo_semester = ?,
           demo_filename = ?,
           schedule_version = schedule_version + 1,
           updated_at = ?
       WHERE id = ?`
    ).bind(effectiveSemester, effectiveFilename, now, auth.id)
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
  const auth = await requireAdminApi(c);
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
    const countRow = await c.env.DB.prepare(
      "SELECT COUNT(id) AS cnt FROM demo_schedules WHERE user_id = ?"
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

adminRoutes.delete("/admin/demo", async (c) => {
  const auth = await requireAdminApi(c);
  if (auth instanceof Response) return auth;

  const now = utcNowIso();
  await c.env.DB.batch([
    c.env.DB.prepare("DELETE FROM demo_schedules WHERE user_id = ?").bind(auth.id),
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
        (await c.env.DB.prepare("SELECT * FROM users WHERE email = ? LIMIT 1")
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
