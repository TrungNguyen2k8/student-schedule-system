import type { Context } from "hono";
import { EXAM_COLOR_HEX } from "./colors";
import type {
  AppEnv,
  DemoScheduleRow,
  Env,
  JwtPayload,
  ScheduleOut,
  ScheduleRow,
  UserOut,
  UserRow,
} from "./types";

const PBKDF2_ITERATIONS = 100_000;
const PBKDF2_SALT_BYTES = 16;
const PBKDF2_DK_BYTES = 32;
const encoder = new TextEncoder();
const decoder = new TextDecoder();

export function utcNowIso(): string {
  return new Date().toISOString();
}

function bytesToBase64Url(bytes: Uint8Array): string {
  let binary = "";
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

function base64UrlToBytes(input: string): Uint8Array {
  let b64 = input.replace(/-/g, "+").replace(/_/g, "/");
  const mod = b64.length % 4;
  if (mod === 2) b64 += "==";
  else if (mod === 3) b64 += "=";
  else if (mod === 1) throw new Error("Invalid base64url string");
  const binary = atob(b64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

function utf8ToBase64Url(text: string): string {
  return bytesToBase64Url(encoder.encode(text));
}

function base64UrlToUtf8(b64url: string): string {
  return decoder.decode(base64UrlToBytes(b64url));
}

function timingSafeBytesEqual(a: Uint8Array, b: Uint8Array): boolean {
  if (a.byteLength !== b.byteLength) {
    return false;
  }
  const subtle = crypto.subtle as SubtleCrypto & {
    timingSafeEqual?: (a: ArrayBufferView | ArrayBuffer, b: ArrayBufferView | ArrayBuffer) => boolean;
  };
  if (typeof subtle.timingSafeEqual === "function") {
    return subtle.timingSafeEqual(a, b);
  }
  let diff = 0;
  for (let i = 0; i < a.byteLength; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff === 0;
}

async function derivePbkdf2Bits(
  password: string,
  salt: Uint8Array,
  iterations: number
): Promise<Uint8Array> {
  const keyMaterial = await crypto.subtle.importKey(
    "raw",
    encoder.encode(password),
    "PBKDF2",
    false,
    ["deriveBits"]
  );
  const derived = await crypto.subtle.deriveBits(
    {
      name: "PBKDF2",
      salt: salt as BufferSource,
      iterations,
      hash: "SHA-256",
    },
    keyMaterial,
    PBKDF2_DK_BYTES * 8
  );
  return new Uint8Array(derived);
}

/**
 * Hash a plaintext password using Web Crypto PBKDF2-HMAC-SHA256 (100,000 iterations).
 * Stored format: pbkdf2_sha256$100000$<b64url_no_pad_16b_salt>$<b64url_no_pad_32b_dk>
 */
export async function hashPassword(password: string): Promise<string> {
  const salt = crypto.getRandomValues(new Uint8Array(PBKDF2_SALT_BYTES));
  const dk = await derivePbkdf2Bits(password, salt, PBKDF2_ITERATIONS);
  return `pbkdf2_sha256$${PBKDF2_ITERATIONS}$${bytesToBase64Url(salt)}$${bytesToBase64Url(dk)}`;
}

/**
 * Verify a plaintext password against a stored PBKDF2-HMAC-SHA256 hash using constant-time comparison.
 */
export async function verifyPassword(
  plainPassword: string,
  hashedPassword: string
): Promise<boolean> {
  if (!plainPassword || !hashedPassword) {
    return false;
  }
  const parts = hashedPassword.split("$");
  if (parts.length !== 4 || parts[0] !== "pbkdf2_sha256") {
    return false;
  }
  const iterations = Number.parseInt(parts[1], 10);
  if (!Number.isFinite(iterations) || iterations < 1 || iterations > 100_000) {
    return false;
  }
  try {
    const salt = base64UrlToBytes(parts[2]);
    const expectedDk = base64UrlToBytes(parts[3]);
    if (salt.byteLength === 0 || expectedDk.byteLength !== PBKDF2_DK_BYTES) {
      return false;
    }
    const actualDk = await derivePbkdf2Bits(plainPassword, salt, iterations);
    return timingSafeBytesEqual(actualDk, expectedDk);
  } catch {
    return false;
  }
}

async function importHmacKey(
  secret: string,
  usages: ("sign" | "verify")[]
): Promise<CryptoKey> {
  if (!secret) {
    throw new Error("JWT_SECRET is not configured");
  }
  return crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    usages
  );
}

/**
 * Create a signed HS256 JWT access token with { sub, role, iat, exp }.
 */
export async function createAccessToken(
  subject: number | string,
  role: string,
  env: Pick<Env, "JWT_SECRET" | "ACCESS_TOKEN_EXPIRE_MINUTES">,
  expiresMinutesOverride?: number
): Promise<string> {
  const expireMinutes =
    expiresMinutesOverride ??
    (Number.parseInt(env.ACCESS_TOKEN_EXPIRE_MINUTES || "43200", 10) || 43200);
  const nowSec = Math.floor(Date.now() / 1000);
  const payload: JwtPayload = {
    sub: String(subject),
    role,
    iat: nowSec,
    exp: nowSec + expireMinutes * 60,
  };
  const headerB64 = utf8ToBase64Url(JSON.stringify({ alg: "HS256", typ: "JWT" }));
  const payloadB64 = utf8ToBase64Url(JSON.stringify(payload));
  const signingInput = `${headerB64}.${payloadB64}`;
  const key = await importHmacKey(env.JWT_SECRET, ["sign"]);
  const sig = await crypto.subtle.sign("HMAC", key, encoder.encode(signingInput));
  return `${signingInput}.${bytesToBase64Url(new Uint8Array(sig))}`;
}

/**
 * Decode and validate an HS256 JWT access token. Throws if invalid or expired.
 */
export async function decodeAccessToken(
  token: string,
  jwtSecret: string
): Promise<JwtPayload> {
  const parts = token.split(".");
  if (parts.length !== 3) {
    throw new Error("Invalid JWT format");
  }
  const [headerB64, payloadB64, sigB64] = parts;
  const header = JSON.parse(base64UrlToUtf8(headerB64)) as { alg?: string };
  if (header.alg !== "HS256") {
    throw new Error("Unsupported JWT algorithm");
  }
  const key = await importHmacKey(jwtSecret, ["verify"]);
  const sigBytes = base64UrlToBytes(sigB64);
  const valid = await crypto.subtle.verify(
    "HMAC",
    key,
    sigBytes as BufferSource,
    encoder.encode(`${headerB64}.${payloadB64}`)
  );
  if (!valid) {
    throw new Error("Invalid JWT signature");
  }
  const payload = JSON.parse(base64UrlToUtf8(payloadB64)) as JwtPayload;
  const nowSec = Math.floor(Date.now() / 1000);
  if (typeof payload.exp !== "number" || nowSec >= payload.exp) {
    throw new Error("JWT expired");
  }
  if (!payload.sub) {
    throw new Error("JWT missing sub");
  }
  return payload;
}

async function importAesGcmKey(env: Pick<Env, "HCMUT_ENCRYPTION_KEY" | "JWT_SECRET">): Promise<CryptoKey> {
  const material = env.HCMUT_ENCRYPTION_KEY || env.JWT_SECRET;
  if (!material) {
    throw new Error("Encryption key material is not configured");
  }
  const digest = await crypto.subtle.digest("SHA-256", encoder.encode(material));
  return crypto.subtle.importKey("raw", digest, { name: "AES-GCM" }, false, [
    "encrypt",
    "decrypt",
  ]);
}

/**
 * Encrypt a sensitive string using Web Crypto AES-256-GCM with SHA-256(HCMUT_ENCRYPTION_KEY || JWT_SECRET).
 */
export async function encryptSecret(
  plaintext: string,
  env: Pick<Env, "HCMUT_ENCRYPTION_KEY" | "JWT_SECRET">
): Promise<string> {
  const key = await importAesGcmKey(env);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const encrypted = await crypto.subtle.encrypt(
    { name: "AES-GCM", iv: iv as BufferSource },
    key,
    encoder.encode(plaintext)
  );
  return `aes256gcm$${bytesToBase64Url(iv)}$${bytesToBase64Url(new Uint8Array(encrypted))}`;
}

/**
 * Decrypt an AES-256-GCM encrypted secret string.
 */
export async function decryptSecret(
  ciphertext: string,
  env: Pick<Env, "HCMUT_ENCRYPTION_KEY" | "JWT_SECRET">
): Promise<string> {
  const parts = ciphertext.split("$");
  if (parts.length !== 3 || parts[0] !== "aes256gcm") {
    throw new Error("Invalid encrypted secret token");
  }
  const key = await importAesGcmKey(env);
  const iv = base64UrlToBytes(parts[1]);
  const data = base64UrlToBytes(parts[2]);
  const decrypted = await crypto.subtle.decrypt(
    { name: "AES-GCM", iv: iv as BufferSource },
    key,
    data as BufferSource
  );
  return decoder.decode(decrypted);
}

/**
 * Record or update a unique login email using SQLite UPSERT.
 */
export async function recordUniqueLoginEmail(
  db: D1Database,
  email: string,
  deviceId: string | null = null
): Promise<void> {
  const normalizedEmail = email.trim().toLowerCase();
  if (!normalizedEmail) {
    return;
  }
  const now = utcNowIso();
  await db
    .prepare(
      `INSERT INTO unique_login_emails (email, first_login_at, last_login_at, login_count, last_device_id)
       VALUES (?, ?, ?, 1, ?)
       ON CONFLICT(email) DO UPDATE SET
         last_login_at = excluded.last_login_at,
         login_count = unique_login_emails.login_count + 1,
         last_device_id = COALESCE(excluded.last_device_id, unique_login_emails.last_device_id)`
    )
    .bind(normalizedEmail, now, now, deviceId)
    .run();
}

/**
 * Seed the initial administrator account idempotently if no admin exists yet.
 */
export async function seedInitialAdmin(env: Env): Promise<void> {
  const existing = await env.DB.prepare(
    "SELECT 1 AS found FROM users WHERE role = 'admin' LIMIT 1"
  ).first<{ found: number }>();
  if (existing) {
    return;
  }
  const adminEmail = (env.ADMIN_EMAIL || "").trim().toLowerCase();
  const adminPassword = env.ADMIN_PASSWORD || "";
  if (!adminEmail || !adminPassword) {
    return;
  }
  const passwordHash = await hashPassword(adminPassword);
  const now = utcNowIso();
  await env.DB.prepare(
    `INSERT OR IGNORE INTO users (
       email, username, password_hash, role,
       demo_enabled, schedule_version, created_at, updated_at
     ) VALUES (?, 'admin', ?, 'admin', 0, 1, ?, ?)`
  )
    .bind(adminEmail, passwordHash, now, now)
    .run();
}

/**
 * Resolve an authenticated UserRow from a raw JWT token, or return null if invalid.
 */
export async function getUserFromToken(
  db: D1Database,
  token: string,
  jwtSecret: string
): Promise<UserRow | null> {
  try {
    const payload = await decodeAccessToken(token, jwtSecret);
    const userId = Number.parseInt(payload.sub, 10);
    if (!Number.isFinite(userId)) {
      return null;
    }
    const user = await db
      .prepare("SELECT * FROM users WHERE id = ? LIMIT 1")
      .bind(userId)
      .first<UserRow>();
    return user ?? null;
  } catch {
    return null;
  }
}

/**
 * Extract the authenticated UserRow from the Authorization: Bearer header.
 */
export async function getCurrentUser(c: Context<AppEnv>): Promise<UserRow | null> {
  const cached = c.get("currentUser");
  if (cached) {
    return cached;
  }
  const authHeader = c.req.header("Authorization") || "";
  if (!authHeader.toLowerCase().startsWith("bearer ")) {
    return null;
  }
  const token = authHeader.slice(7).trim();
  if (!token) {
    return null;
  }
  const user = await getUserFromToken(c.env.DB, token, c.env.JWT_SECRET);
  if (user) {
    c.set("currentUser", user);
  }
  return user;
}

export function parseWeeksJson(raw: string | null | undefined): number[] {
  if (!raw) {
    return [];
  }
  try {
    const parsed = JSON.parse(raw);
    if (!Array.isArray(parsed)) {
      return [];
    }
    const result: number[] = [];
    for (const item of parsed) {
      const n = Number(item);
      if (Number.isInteger(n)) {
        result.push(n);
      }
    }
    return result;
  } catch {
    return [];
  }
}

export function serializeUser(row: UserRow): UserOut {
  return {
    id: Number(row.id),
    email: row.email,
    username: row.username,
    role: row.role,
    has_hcmut_linked: Boolean(row.hcmut_username && row.hcmut_password_enc),
    hcmut_username: row.hcmut_username ?? null,
    hcmut_semester: row.hcmut_semester ?? null,
    schedule_version: Number(row.schedule_version ?? 1),
    last_sync_at: row.last_sync_at ?? null,
  };
}

export function serializeSchedule(row: ScheduleRow): ScheduleOut {
  return {
    id: row.id,
    source: row.source,
    event_type: row.event_type,
    exam_type: row.exam_type ?? null,
    exact_date: row.exact_date ?? null,
    semester: row.semester,
    course_code: row.course_code,
    subject_name: row.subject_name,
    room: row.room,
    campus: row.campus,
    group_section: row.group_section,
    instructor: row.instructor,
    instructor_email: row.instructor_email ?? "",
    credits: Number(row.credits ?? 0),
    iso_weekday: Number(row.iso_weekday),
    period_range: row.period_range,
    start_time: row.start_time,
    end_time: row.end_time,
    specific_weeks: parseWeeksJson(row.specific_weeks_json),
    color_hex: row.event_type === "exam" ? EXAM_COLOR_HEX : row.color_hex,
    reminder_enabled: Boolean(row.reminder_enabled),
    reminder_lead_minutes: Number(row.reminder_lead_minutes ?? 60),
    reminder_escalation_minutes: Number(row.reminder_escalation_minutes ?? 10),
    is_deleted: Boolean(row.is_deleted),
    updated_at: row.updated_at,
  };
}

export function serializeDemoSchedule(row: DemoScheduleRow): ScheduleOut {
  return {
    id: row.id,
    source: "demo",
    event_type: "class",
    exam_type: null,
    exact_date: null,
    semester: row.semester,
    course_code: row.course_code,
    subject_name: row.subject_name,
    room: row.room,
    campus: row.campus,
    group_section: row.group_section,
    instructor: row.instructor,
    instructor_email: "",
    credits: Number(row.credits ?? 0),
    iso_weekday: Number(row.iso_weekday),
    period_range: row.period_range,
    start_time: row.start_time,
    end_time: row.end_time,
    specific_weeks: parseWeeksJson(row.specific_weeks_json),
    color_hex: row.color_hex,
    reminder_enabled: false,
    reminder_lead_minutes: 60,
    reminder_escalation_minutes: 10,
    is_deleted: false,
    updated_at: row.updated_at,
  };
}
