import { Hono } from "hono";
import { EXAM_COLOR_HEX } from "../colors";
import {
  getCurrentUser,
  parseWeeksJson,
  serializeDemoSchedule,
  serializeSchedule,
  utcNowIso,
} from "../security";
import type {
  AppEnv,
  DemoScheduleRow,
  ScheduleOut,
  ScheduleRow,
  UserRow,
} from "../types";

export const scheduleRoutes = new Hono<AppEnv>();

const TIME_RE = /^(\d{1,2}):(\d{2})$/;

function normalizeHhmm(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const match = TIME_RE.exec(value.trim());
  if (!match) return null;
  const hour = Number.parseInt(match[1], 10);
  const minute = Number.parseInt(match[2], 10);
  if (hour < 0 || hour > 23 || minute < 0 || minute > 59) {
    return null;
  }
  return `${String(hour).padStart(2, "0")}:${String(minute).padStart(2, "0")}`;
}

function validateWeeks(value: unknown): number[] | null {
  if (!Array.isArray(value)) return null;
  const result: number[] = [];
  for (const item of value) {
    if (typeof item === "boolean" || item === null || item === "") continue;
    const n = Number(item);
    if (Number.isInteger(n) && n >= 1 && n <= 53) {
      result.push(n);
    }
  }
  return result;
}

function unauthorizedResponse(c: {
  json: (body: unknown, status?: number, headers?: Record<string, string>) => Response;
}) {
  return c.json({ detail: "Not authenticated" }, 401, {
    "WWW-Authenticate": "Bearer",
  });
}

async function listActiveSchedules(db: D1Database, user: UserRow): Promise<ScheduleOut[]> {
  const demoEnabledFlag = user.demo_enabled ? 1 : 0;
  const rows = await db
    .prepare(
      `SELECT * FROM schedules
       WHERE user_id = ? AND is_deleted = 0 AND (source != 'web_import' OR ? = 1)
       ORDER BY iso_weekday, start_time, subject_name`
    )
    .bind(user.id, demoEnabledFlag)
    .all<ScheduleRow>();

  const items: ScheduleOut[] = (rows.results ?? []).map(serializeSchedule);

  if (Boolean(user.demo_enabled)) {
    const demoRows = await db
      .prepare(
        `SELECT * FROM demo_schedules
         WHERE user_id = ?
         ORDER BY iso_weekday, start_time, subject_name`
      )
      .bind(user.id)
      .all<DemoScheduleRow>();

    for (const demo of demoRows.results ?? []) {
      items.push(serializeDemoSchedule(demo));
    }
  }

  return items;
}

async function getUserActiveSchedule(
  db: D1Database,
  userId: number,
  scheduleId: string
): Promise<ScheduleRow | null> {
  const row = await db
    .prepare(
      "SELECT * FROM schedules WHERE id = ? AND user_id = ? AND is_deleted = 0 LIMIT 1"
    )
    .bind(scheduleId, userId)
    .first<ScheduleRow>();
  return row ?? null;
}

interface ParsedScheduleCreate {
  id: string;
  source: string;
  event_type: "class" | "exam";
  exam_type: string | null;
  exact_date: string | null;
  semester: string;
  course_code: string;
  subject_name: string;
  room: string;
  campus: string;
  group_section: string;
  instructor: string;
  instructor_email: string;
  credits: number;
  iso_weekday: number;
  period_range: string;
  start_time: string;
  end_time: string;
  specific_weeks: number[];
  color_hex: string;
  reminder_enabled: number;
  reminder_lead_minutes: number;
  reminder_escalation_minutes: number;
}

function parseCreatePayload(
  body: Record<string, unknown>,
  overrideId?: string
): { ok: true; data: ParsedScheduleCreate } | { ok: false; detail: string } {
  const subjectName =
    typeof body.subject_name === "string" ? body.subject_name.trim() : "";
  if (!subjectName || subjectName.length > 255) {
    return { ok: false, detail: "subject_name is required (1..255 chars)" };
  }

  const isoWeekday = Number(body.iso_weekday);
  if (!Number.isInteger(isoWeekday) || isoWeekday < 1 || isoWeekday > 7) {
    return { ok: false, detail: "iso_weekday must be an integer between 1 and 7" };
  }

  const startTime = normalizeHhmm(body.start_time);
  const endTime = normalizeHhmm(body.end_time);
  if (!startTime || !endTime) {
    return { ok: false, detail: "start_time and end_time must be in HH:MM format" };
  }

  const rawEventType = body.event_type === undefined ? "class" : body.event_type;
  if (rawEventType !== "class" && rawEventType !== "exam") {
    return { ok: false, detail: "event_type must be 'class' or 'exam'" };
  }
  const eventType: "class" | "exam" = rawEventType;

  let weeks: number[] = [];
  if (body.specific_weeks !== undefined) {
    const parsedWeeks = validateWeeks(body.specific_weeks);
    if (parsedWeeks === null) {
      return { ok: false, detail: "specific_weeks must be an array of integers" };
    }
    weeks = parsedWeeks;
  }

  const reminderLead =
    body.reminder_lead_minutes === undefined ? 60 : Number(body.reminder_lead_minutes);
  if (!Number.isInteger(reminderLead) || reminderLead < 0 || reminderLead > 1440) {
    return { ok: false, detail: "reminder_lead_minutes must be 0..1440" };
  }

  const reminderEscalation =
    body.reminder_escalation_minutes === undefined
      ? 10
      : Number(body.reminder_escalation_minutes);
  if (
    !Number.isInteger(reminderEscalation) ||
    reminderEscalation < 1 ||
    reminderEscalation > 120
  ) {
    return { ok: false, detail: "reminder_escalation_minutes must be 1..120" };
  }

  const rawId =
    overrideId ??
    (typeof body.id === "string" && body.id.trim()
      ? body.id.trim().slice(0, 36)
      : crypto.randomUUID());

  const rawColor =
    typeof body.color_hex === "string" && body.color_hex.trim()
      ? body.color_hex.trim()
      : "#3B82F6";

  const creditsVal = Number(body.credits ?? 0);

  return {
    ok: true,
    data: {
      id: rawId,
      source: typeof body.source === "string" && body.source.trim() ? body.source.trim() : "manual",
      event_type: eventType,
      exam_type:
        typeof body.exam_type === "string" && body.exam_type.trim()
          ? body.exam_type.trim().slice(0, 20)
          : null,
      exact_date:
        typeof body.exact_date === "string" && body.exact_date.trim()
          ? body.exact_date.trim().slice(0, 10)
          : null,
      semester: typeof body.semester === "string" ? body.semester : "",
      course_code: typeof body.course_code === "string" ? body.course_code : "",
      subject_name: subjectName,
      room: typeof body.room === "string" ? body.room : "",
      campus: typeof body.campus === "string" ? body.campus : "",
      group_section: typeof body.group_section === "string" ? body.group_section : "",
      instructor: typeof body.instructor === "string" ? body.instructor : "",
      instructor_email:
        typeof body.instructor_email === "string" ? body.instructor_email : "",
      credits: Number.isFinite(creditsVal) ? creditsVal : 0,
      iso_weekday: isoWeekday,
      period_range: typeof body.period_range === "string" ? body.period_range : "",
      start_time: startTime,
      end_time: endTime,
      specific_weeks: weeks,
      color_hex: eventType === "exam" ? EXAM_COLOR_HEX : rawColor,
      reminder_enabled: body.reminder_enabled === undefined ? 1 : body.reminder_enabled ? 1 : 0,
      reminder_lead_minutes: reminderLead,
      reminder_escalation_minutes: reminderEscalation,
    },
  };
}

function buildUpdateFields(
  existing: ScheduleRow,
  updates: Record<string, unknown>,
  now: string
): { ok: true; values: ScheduleRow } | { ok: false; detail: string } {
  const next: ScheduleRow = { ...existing, updated_at: now };

  if ("source" in updates && updates.source !== null && updates.source !== undefined) {
    next.source = String(updates.source);
  }
  if ("event_type" in updates && updates.event_type !== null && updates.event_type !== undefined) {
    if (updates.event_type !== "class" && updates.event_type !== "exam") {
      return { ok: false, detail: "event_type must be 'class' or 'exam'" };
    }
    next.event_type = updates.event_type;
  }
  if ("exam_type" in updates) {
    next.exam_type =
      typeof updates.exam_type === "string" && updates.exam_type.trim()
        ? updates.exam_type.trim().slice(0, 20)
        : null;
  }
  if ("exact_date" in updates) {
    next.exact_date =
      typeof updates.exact_date === "string" && updates.exact_date.trim()
        ? updates.exact_date.trim().slice(0, 10)
        : null;
  }
  if ("semester" in updates && typeof updates.semester === "string") {
    next.semester = updates.semester;
  }
  if ("course_code" in updates && typeof updates.course_code === "string") {
    next.course_code = updates.course_code;
  }
  if ("subject_name" in updates && updates.subject_name !== null && updates.subject_name !== undefined) {
    const name = typeof updates.subject_name === "string" ? updates.subject_name.trim() : "";
    if (!name || name.length > 255) {
      return { ok: false, detail: "subject_name must be 1..255 chars" };
    }
    next.subject_name = name;
  }
  if ("room" in updates && typeof updates.room === "string") {
    next.room = updates.room;
  }
  if ("campus" in updates && typeof updates.campus === "string") {
    next.campus = updates.campus;
  }
  if ("group_section" in updates && typeof updates.group_section === "string") {
    next.group_section = updates.group_section;
  }
  if ("instructor" in updates && typeof updates.instructor === "string") {
    next.instructor = updates.instructor;
  }
  if ("instructor_email" in updates && typeof updates.instructor_email === "string") {
    next.instructor_email = updates.instructor_email;
  }
  if ("credits" in updates && updates.credits !== null && updates.credits !== undefined) {
    const c = Number(updates.credits);
    if (!Number.isFinite(c)) {
      return { ok: false, detail: "credits must be a number" };
    }
    next.credits = c;
  }
  if ("iso_weekday" in updates && updates.iso_weekday !== null && updates.iso_weekday !== undefined) {
    const wd = Number(updates.iso_weekday);
    if (!Number.isInteger(wd) || wd < 1 || wd > 7) {
      return { ok: false, detail: "iso_weekday must be 1..7" };
    }
    next.iso_weekday = wd;
  }
  if ("period_range" in updates && typeof updates.period_range === "string") {
    next.period_range = updates.period_range;
  }
  if ("start_time" in updates && updates.start_time !== null && updates.start_time !== undefined) {
    const t = normalizeHhmm(updates.start_time);
    if (!t) return { ok: false, detail: "start_time must be in HH:MM format" };
    next.start_time = t;
  }
  if ("end_time" in updates && updates.end_time !== null && updates.end_time !== undefined) {
    const t = normalizeHhmm(updates.end_time);
    if (!t) return { ok: false, detail: "end_time must be in HH:MM format" };
    next.end_time = t;
  }
  if ("specific_weeks" in updates) {
    if (updates.specific_weeks === null || updates.specific_weeks === undefined) {
      next.specific_weeks_json = "[]";
    } else {
      const weeks = validateWeeks(updates.specific_weeks);
      if (weeks === null) {
        return { ok: false, detail: "specific_weeks must be an array of integers" };
      }
      next.specific_weeks_json = JSON.stringify(weeks);
    }
  }
  if ("color_hex" in updates && typeof updates.color_hex === "string" && updates.color_hex.trim()) {
    next.color_hex = updates.color_hex.trim();
  }
  if ("reminder_enabled" in updates && updates.reminder_enabled !== null && updates.reminder_enabled !== undefined) {
    next.reminder_enabled = updates.reminder_enabled ? 1 : 0;
  }
  if (
    "reminder_lead_minutes" in updates &&
    updates.reminder_lead_minutes !== null &&
    updates.reminder_lead_minutes !== undefined
  ) {
    const lead = Number(updates.reminder_lead_minutes);
    if (!Number.isInteger(lead) || lead < 0 || lead > 1440) {
      return { ok: false, detail: "reminder_lead_minutes must be 0..1440" };
    }
    next.reminder_lead_minutes = lead;
  }
  if (
    "reminder_escalation_minutes" in updates &&
    updates.reminder_escalation_minutes !== null &&
    updates.reminder_escalation_minutes !== undefined
  ) {
    const esc = Number(updates.reminder_escalation_minutes);
    if (!Number.isInteger(esc) || esc < 1 || esc > 120) {
      return { ok: false, detail: "reminder_escalation_minutes must be 1..120" };
    }
    next.reminder_escalation_minutes = esc;
  }
  if ("is_deleted" in updates && updates.is_deleted !== null && updates.is_deleted !== undefined) {
    next.is_deleted = updates.is_deleted ? 1 : 0;
  }

  if (next.event_type === "exam") {
    next.color_hex = EXAM_COLOR_HEX;
  }

  return { ok: true, values: next };
}

function insertScheduleStatement(
  db: D1Database,
  userId: number,
  data: ParsedScheduleCreate,
  now: string
) {
  return db
    .prepare(
      `INSERT INTO schedules (
         id, user_id, source, event_type, exam_type, exact_date,
         semester, course_code, subject_name, room, campus, group_section,
         instructor, instructor_email, credits, iso_weekday, period_range,
         start_time, end_time, specific_weeks_json, color_hex,
         reminder_enabled, reminder_lead_minutes, reminder_escalation_minutes,
         is_deleted, updated_at
       ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?)
       RETURNING *`
    )
    .bind(
      data.id,
      userId,
      data.source,
      data.event_type,
      data.exam_type,
      data.exact_date,
      data.semester,
      data.course_code,
      data.subject_name,
      data.room,
      data.campus,
      data.group_section,
      data.instructor,
      data.instructor_email,
      data.credits,
      data.iso_weekday,
      data.period_range,
      data.start_time,
      data.end_time,
      JSON.stringify(data.specific_weeks),
      data.color_hex,
      data.reminder_enabled,
      data.reminder_lead_minutes,
      data.reminder_escalation_minutes,
      now
    );
}

function updateScheduleStatement(db: D1Database, next: ScheduleRow) {
  return db
    .prepare(
      `UPDATE schedules SET
         source = ?, event_type = ?, exam_type = ?, exact_date = ?,
         semester = ?, course_code = ?, subject_name = ?, room = ?,
         campus = ?, group_section = ?, instructor = ?, instructor_email = ?,
         credits = ?, iso_weekday = ?, period_range = ?, start_time = ?,
         end_time = ?, specific_weeks_json = ?, color_hex = ?,
         reminder_enabled = ?, reminder_lead_minutes = ?,
         reminder_escalation_minutes = ?, is_deleted = ?, updated_at = ?
       WHERE id = ? AND user_id = ?
       RETURNING *`
    )
    .bind(
      next.source,
      next.event_type,
      next.exam_type,
      next.exact_date,
      next.semester,
      next.course_code,
      next.subject_name,
      next.room,
      next.campus,
      next.group_section,
      next.instructor,
      next.instructor_email,
      next.credits,
      next.iso_weekday,
      next.period_range,
      next.start_time,
      next.end_time,
      next.specific_weeks_json,
      next.color_hex,
      next.reminder_enabled,
      next.reminder_lead_minutes,
      next.reminder_escalation_minutes,
      next.is_deleted,
      next.updated_at,
      next.id,
      next.user_id
    );
}

scheduleRoutes.get("/", async (c) => {
  const user = await getCurrentUser(c);
  if (!user) return unauthorizedResponse(c);

  const schedules = await listActiveSchedules(c.env.DB, user);
  return c.json(
    {
      schedule_version: Number(user.schedule_version ?? 1),
      schedules,
    },
    200
  );
});

scheduleRoutes.post("/", async (c) => {
  const user = await getCurrentUser(c);
  if (!user) return unauthorizedResponse(c);

  let body: Record<string, unknown>;
  try {
    body = (await c.req.json()) as Record<string, unknown>;
  } catch {
    return c.json({ detail: "Invalid JSON payload" }, 400);
  }

  const parsed = parseCreatePayload(body);
  if (!parsed.ok) {
    return c.json({ detail: parsed.detail }, 422);
  }

  if (typeof body.id === "string" && body.id.trim()) {
    const dup = await c.env.DB.prepare("SELECT 1 AS found FROM schedules WHERE id = ? LIMIT 1")
      .bind(parsed.data.id)
      .first<{ found: number }>();
    if (dup) {
      return c.json({ detail: "Schedule ID already exists" }, 409);
    }
  }

  const now = utcNowIso();
  const [insertRes] = await c.env.DB.batch<ScheduleRow>([
    insertScheduleStatement(c.env.DB, user.id, parsed.data, now),
    c.env.DB.prepare(
      "UPDATE users SET schedule_version = schedule_version + 1, updated_at = ? WHERE id = ?"
    ).bind(now, user.id),
  ]);

  const created = insertRes.results?.[0];
  if (!created) {
    return c.json({ detail: "Failed to create schedule" }, 500);
  }
  return c.json(serializeSchedule(created), 201);
});

scheduleRoutes.post("/sync", async (c) => {
  const user = await getCurrentUser(c);
  if (!user) return unauthorizedResponse(c);

  let body: Record<string, unknown>;
  try {
    body = (await c.req.json()) as Record<string, unknown>;
  } catch {
    return c.json({ detail: "Invalid JSON payload" }, 400);
  }

  const clientScheduleVersion = Number(body.client_schedule_version ?? 0) || 0;
  const runMybkScrape = Boolean(body.run_mybk_scrape);
  const dirtyChanges = Array.isArray(body.dirty_changes) ? body.dirty_changes : [];

  let dirtyApplied = false;
  const now = utcNowIso();

  for (const rawChange of dirtyChanges) {
    if (!rawChange || typeof rawChange !== "object") continue;
    const change = rawChange as {
      id?: unknown;
      action?: unknown;
      data?: Record<string, unknown> | null;
    };
    const changeId = typeof change.id === "string" ? change.id.trim() : "";
    if (!changeId) continue;

    if (
      changeId.startsWith("demo-") ||
      (change.data && change.data.source === "demo")
    ) {
      continue;
    }

    const existing = await c.env.DB.prepare(
      "SELECT * FROM schedules WHERE id = ? AND user_id = ? LIMIT 1"
    )
      .bind(changeId, user.id)
      .first<ScheduleRow>();

    if (change.action === "delete") {
      if (existing && !existing.is_deleted) {
        await c.env.DB.prepare(
          "UPDATE schedules SET is_deleted = 1, updated_at = ? WHERE id = ? AND user_id = ?"
        )
          .bind(now, existing.id, user.id)
          .run();
        dirtyApplied = true;
      }
    } else if (change.action === "upsert" && change.data && typeof change.data === "object") {
      if (existing) {
        const updates: Record<string, unknown> = { ...change.data };
        if (!("is_deleted" in updates)) {
          updates.is_deleted = false;
        }
        const updatedResult = buildUpdateFields(existing, updates, now);
        if (!updatedResult.ok) {
          return c.json({ detail: updatedResult.detail }, 422);
        }
        await updateScheduleStatement(c.env.DB, updatedResult.values).run();
        dirtyApplied = true;
      } else {
        const collision = await c.env.DB.prepare(
          "SELECT 1 AS found FROM schedules WHERE id = ? LIMIT 1"
        )
          .bind(changeId)
          .first<{ found: number }>();
        const targetId = collision ? crypto.randomUUID() : changeId;
        const parsed = parseCreatePayload(change.data, targetId);
        if (!parsed.ok) {
          return c.json({ detail: parsed.detail }, 422);
        }
        await insertScheduleStatement(c.env.DB, user.id, parsed.data, now).run();
        dirtyApplied = true;
      }
    }
  }

  let currentVersion = Number(user.schedule_version ?? 1);
  if (dirtyApplied) {
    const updatedUser = await c.env.DB.prepare(
      "UPDATE users SET schedule_version = schedule_version + 1, updated_at = ? WHERE id = ? RETURNING schedule_version"
    )
      .bind(now, user.id)
      .first<{ schedule_version: number }>();
    if (updatedUser) {
      currentVersion = Number(updatedUser.schedule_version);
    }
  }

  const mybkChanged = false;
  const hasHcmutLinked = Boolean(user.hcmut_username && user.hcmut_password_enc);
  const mybkError =
    runMybkScrape && hasHcmutLinked
      ? "Server-side MyBK scraping is unavailable on Cloudflare Workers; use mobile in-app MyBK sync."
      : null;

  const changed = Boolean(
    dirtyApplied || mybkChanged || clientScheduleVersion < currentVersion
  );
  const schedules = changed ? await listActiveSchedules(c.env.DB, user) : null;

  return c.json(
    {
      schedule_version: currentVersion,
      changed,
      schedules,
      mybk_changed: mybkChanged,
      mybk_error: mybkError,
      last_sync_at: user.last_sync_at ?? null,
    },
    200
  );
});

scheduleRoutes.patch("/:id", async (c) => {
  const user = await getCurrentUser(c);
  if (!user) return unauthorizedResponse(c);

  const scheduleId = c.req.param("id");
  const existing = await getUserActiveSchedule(c.env.DB, user.id, scheduleId);
  if (!existing) {
    return c.json({ detail: "Schedule entry not found" }, 404);
  }

  let updates: Record<string, unknown>;
  try {
    updates = (await c.req.json()) as Record<string, unknown>;
  } catch {
    return c.json({ detail: "Invalid JSON payload" }, 400);
  }

  const now = utcNowIso();
  const nextFields = buildUpdateFields(existing, updates, now);
  if (!nextFields.ok) {
    return c.json({ detail: nextFields.detail }, 422);
  }

  const [updateRes] = await c.env.DB.batch<ScheduleRow>([
    updateScheduleStatement(c.env.DB, nextFields.values),
    c.env.DB.prepare(
      "UPDATE users SET schedule_version = schedule_version + 1, updated_at = ? WHERE id = ?"
    ).bind(now, user.id),
  ]);

  const updated = updateRes.results?.[0];
  if (!updated) {
    return c.json({ detail: "Schedule entry not found" }, 404);
  }
  return c.json(serializeSchedule(updated), 200);
});

scheduleRoutes.delete("/:id/weeks/:week", async (c) => {
  const user = await getCurrentUser(c);
  if (!user) return unauthorizedResponse(c);

  const scheduleId = c.req.param("id");
  const weekNum = Number.parseInt(c.req.param("week"), 10);
  if (!Number.isFinite(weekNum)) {
    return c.json({ detail: "Invalid week number" }, 422);
  }

  const existing = await getUserActiveSchedule(c.env.DB, user.id, scheduleId);
  if (!existing) {
    return c.json({ detail: "Schedule entry not found" }, 404);
  }

  const remainingWeeks = parseWeeksJson(existing.specific_weeks_json).filter(
    (w) => w !== weekNum
  );
  const isDeleted = remainingWeeks.length === 0 ? 1 : 0;
  const now = utcNowIso();

  const [updateRes] = await c.env.DB.batch<ScheduleRow>([
    c.env.DB.prepare(
      `UPDATE schedules
       SET specific_weeks_json = ?, is_deleted = ?, updated_at = ?
       WHERE id = ? AND user_id = ?
       RETURNING *`
    ).bind(JSON.stringify(remainingWeeks), isDeleted, now, existing.id, user.id),
    c.env.DB.prepare(
      "UPDATE users SET schedule_version = schedule_version + 1, updated_at = ? WHERE id = ?"
    ).bind(now, user.id),
  ]);

  const updated = updateRes.results?.[0];
  if (!updated) {
    return c.json({ detail: "Schedule entry not found" }, 404);
  }
  return c.json(serializeSchedule(updated), 200);
});

scheduleRoutes.delete("/:id", async (c) => {
  const user = await getCurrentUser(c);
  if (!user) return unauthorizedResponse(c);

  const scheduleId = c.req.param("id");
  const existing = await getUserActiveSchedule(c.env.DB, user.id, scheduleId);
  if (!existing) {
    return c.json({ detail: "Schedule entry not found" }, 404);
  }

  const now = utcNowIso();
  const [, userRes] = await c.env.DB.batch<{ schedule_version: number }>([
    c.env.DB.prepare(
      "UPDATE schedules SET is_deleted = 1, updated_at = ? WHERE id = ? AND user_id = ?"
    ).bind(now, existing.id, user.id),
    c.env.DB.prepare(
      "UPDATE users SET schedule_version = schedule_version + 1, updated_at = ? WHERE id = ? RETURNING schedule_version"
    ).bind(now, user.id),
  ]);

  const nextVersion = userRes.results?.[0]?.schedule_version ?? user.schedule_version + 1;
  return c.json(
    {
      deleted: true,
      schedule_version: Number(nextVersion),
    },
    200
  );
});
