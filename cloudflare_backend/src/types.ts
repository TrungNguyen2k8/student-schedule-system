export interface Env {
  DB: D1Database;
  JWT_SECRET: string;
  HCMUT_ENCRYPTION_KEY?: string;
  ADMIN_EMAIL: string;
  ADMIN_PASSWORD?: string;
  ACCESS_TOKEN_EXPIRE_MINUTES: string;
  GOOGLE_CLIENT_ID?: string;
  GOOGLE_CLIENT_SECRET?: string;
  ANDROID_CERT_SHA256?: string;
}

export interface UserRow {
  id: number;
  email: string;
  username: string;
  password_hash: string;
  role: string;
  full_name: string;
  avatar_url: string;
  auth_provider: string;
  google_sub: string | null;
  hcmut_username: string | null;
  hcmut_password_enc: string | null;
  hcmut_semester: string | null;
  demo_enabled: number;
  demo_show_badge: number;
  demo_semester: string | null;
  demo_filename: string | null;
  schedule_version: number;
  last_sync_at: string | null;
  created_at: string;
  updated_at: string;
}

export interface WebLoginCodeRow {
  code: string;
  user_id: number;
  expires_at: string;
  used_at: string | null;
  created_at: string;
}

export interface UniqueLoginEmailRow {
  id: number;
  email: string;
  first_login_at: string;
  last_login_at: string;
  login_count: number;
  last_device_id: string | null;
}

export interface ScheduleRow {
  id: string;
  user_id: number;
  source: string;
  event_type: string;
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
  specific_weeks_json: string;
  color_hex: string;
  reminder_enabled: number;
  reminder_lead_minutes: number;
  reminder_escalation_minutes: number;
  is_deleted: number;
  updated_at: string;
}

export interface DemoScheduleRow {
  id: string;
  user_id: number;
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
  specific_weeks_json: string;
  color_hex: string;
  updated_at: string;
}

export interface SyncLogRow {
  id: number;
  user_id: number;
  snapshot_hash: string;
  changed: number;
  courses_count: number;
  status: string;
  message: string | null;
  synced_at: string;
}

export interface UserOut {
  id: number;
  email: string;
  username: string;
  full_name: string;
  avatar_url: string;
  auth_provider: string;
  role: string;
  has_hcmut_linked: boolean;
  hcmut_username: string | null;
  hcmut_semester: string | null;
  schedule_version: number;
  last_sync_at: string | null;
}

export interface ScheduleOut {
  id: string;
  source: string;
  event_type: string;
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
  reminder_enabled: boolean;
  reminder_lead_minutes: number;
  reminder_escalation_minutes: number;
  is_deleted: boolean;
  updated_at: string;
}

export interface JwtPayload {
  sub: string;
  role: string;
  iat: number;
  exp: number;
}

export interface AppVariables {
  currentUser?: UserRow;
}

export interface AppEnv {
  Bindings: Env;
  Variables: AppVariables;
}

export interface UserPasskeyRow {
  id: string;
  user_id: number;
  credential_id: string;
  public_key: string;
  counter: number;
  transports: string;
  device_type: string;
  backed_up: number;
  device_name: string;
  created_at: string;
  last_used_at: string | null;
}

export interface UserPasskeyOut {
  id: string;
  credential_id: string;
  device_name: string;
  device_type: string;
  backed_up: boolean;
  created_at: string;
  last_used_at: string | null;
}

export interface WebauthnChallengeRow {
  id: string;
  challenge: string;
  user_id: number | null;
  purpose: string;
  expires_at: string;
  created_at: string;
}
