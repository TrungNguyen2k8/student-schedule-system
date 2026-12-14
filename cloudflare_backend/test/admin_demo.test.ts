/// <reference types="@cloudflare/vitest-pool-workers" />
import { applyD1Migrations, env, SELF, type D1Migration } from "cloudflare:test";
import { beforeEach, describe, expect, it } from "vitest";
import { EXAM_COLOR_HEX, SUBJECT_COLOR_PALETTE } from "../src/colors";
import type {
  DemoScheduleRow,
  Env,
  ScheduleOut,
  ScheduleRow,
  UniqueLoginEmailRow,
  UserRow,
} from "../src/types";

type TestEnv = Env & { TEST_MIGRATIONS: D1Migration[] };
const testEnv = env as unknown as TestEnv;

function extractAdminCookie(resp: Response): string {
  const setCookie = resp.headers.get("set-cookie") || "";
  const match = /admin_token=([^;]+)/.exec(setCookie);
  if (!match) {
    throw new Error(`Missing admin_token in Set-Cookie: ${setCookie}`);
  }
  return `admin_token=${match[1]}`;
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
  expect(resp.headers.get("location")).toBe("/admin");
  return extractAdminCookie(resp);
}

async function registerStudent(email: string, username: string) {
  const resp = await SELF.fetch("http://example.com/api/auth/register", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      email,
      username,
      password: "Password@123",
      device_id: "pixel-9",
    }),
  });
  expect(resp.status).toBe(201);
  return (await resp.json()) as {
    access_token: string;
    user: { id: number; email: string; schedule_version: number };
  };
}

describe("Admin Console, Demo Timetable & Bulk Import", () => {
  beforeEach(async () => {
    await applyD1Migrations(testEnv.DB, testEnv.TEST_MIGRATIONS);
  });

  it("enforces /admin auth guards (303 redirect unauth, 403 for student) and /admin/login cookie + admin-web email", async () => {
    // 1. Unauthenticated /admin -> 303 redirect to /admin/login
    const unauthDash = await SELF.fetch("http://example.com/admin", {
      redirect: "manual",
    });
    expect(unauthDash.status).toBe(303);
    expect(unauthDash.headers.get("location")).toBe("/admin/login");

    // Unauthenticated API endpoints -> 401
    expect((await SELF.fetch("http://example.com/admin/demo/state")).status).toBe(401);
    expect(
      (await SELF.fetch("http://example.com/admin/demo/template.xlsx")).status
    ).toBe(401);
    expect((await SELF.fetch("http://example.com/admin/template.csv")).status).toBe(
      401
    );

    // 2. Register student -> 403 on /admin, /admin/login, and /admin/demo/*
    const student = await registerStudent("stu_guard@hcmut.edu.vn", "stu_guard");
    const studentCookie = `admin_token=${student.access_token}`;

    const studentDash = await SELF.fetch("http://example.com/admin", {
      headers: { Cookie: studentCookie },
      redirect: "manual",
    });
    expect(studentDash.status).toBe(403);

    const studentState = await SELF.fetch("http://example.com/admin/demo/state", {
      headers: { Cookie: studentCookie },
    });
    expect(studentState.status).toBe(403);

    const stuForm = new URLSearchParams();
    stuForm.set("identifier", "stu_guard@hcmut.edu.vn");
    stuForm.set("password", "Password@123");
    const studentLogin = await SELF.fetch("http://example.com/admin/login", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: stuForm.toString(),
    });
    expect(studentLogin.status).toBe(403);

    // 3. Admin login sets HttpOnly admin_token cookie & records admin-web in unique_login_emails
    const badAdminForm = new URLSearchParams();
    badAdminForm.set("identifier", testEnv.ADMIN_EMAIL);
    badAdminForm.set("password", "WrongAdminPassword");
    const badAdminLogin = await SELF.fetch("http://example.com/admin/login", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: badAdminForm.toString(),
    });
    expect(badAdminLogin.status).toBe(401);

    const adminCookie = await loginAdminWeb();
    expect(adminCookie.startsWith("admin_token=")).toBe(true);

    const adminEmailRow = await testEnv.DB.prepare(
      "SELECT * FROM unique_login_emails WHERE email = ?"
    )
      .bind(testEnv.ADMIN_EMAIL.toLowerCase())
      .first<UniqueLoginEmailRow>();
    expect(adminEmailRow).not.toBeNull();
    expect(adminEmailRow!.last_device_id).toBe("admin-web");
    expect(adminEmailRow!.login_count).toBe(1);

    // 4. GET /admin renders BK Cal dashboard with SheetJS CDN before admin_demo.js
    const dashResp = await SELF.fetch("http://example.com/admin", {
      headers: { Cookie: adminCookie },
    });
    expect(dashResp.status).toBe(200);
    const html = await dashResp.text();
    expect(html).toContain("BK Cal");
    expect(html).toContain("stu_guard@hcmut.edu.vn");
    const sheetJsPos = html.indexOf("xlsx.full.min.js");
    const adminDemoJsPos = html.indexOf("/static/admin_demo.js");
    expect(sheetJsPos).toBeGreaterThan(-1);
    expect(adminDemoJsPos).toBeGreaterThan(sheetJsPos);
  });

  it("previews 2D rows with MI1003 Excel date coercion, confirms, merges to /api/schedules, toggles, and deletes", async () => {
    const adminCookie = await loginAdminWeb();
    const adminToken = adminCookie.replace(/^admin_token=/, "");
    const adminApiHeaders = {
      Authorization: `Bearer ${adminToken}`,
      "Content-Type": "application/json",
    };

    const adminUserBefore = await testEnv.DB.prepare(
      "SELECT * FROM users WHERE role = 'admin' LIMIT 1"
    ).first<UserRow>();
    expect(adminUserBefore).not.toBeNull();
    const initialVersion = adminUserBefore!.schedule_version;

    // 2D rows including Class_Schedule title row, blank weekday carry-forward, Tiết fallback, T2-CN, and MI1003 Excel date coercion
    const rows: unknown[][] = [
      ["Class_Schedule"],
      [
        "Thứ",
        "Buổi",
        "Tiết",
        "Khung giờ",
        "Môn học",
        "Nhóm",
        "Phòng",
        "Tuần học",
      ],
      [
        "Thứ 2",
        "Sáng",
        "2 - 3",
        "07:00 - 08:50",
        "MT1003 - Giải tích 1",
        "L01",
        "H6-301",
        "1-3, 6-8",
      ],
      [
        "",
        "Chiều",
        "7 - 9",
        "",
        "CH1015 (TN) - Thực hành Hóa đại cương",
        "TN01",
        "B2-304",
        "2, 4, 6",
      ],
      [
        "T2 – CN",
        "Tối",
        "13 - 14",
        "18:00 - 19:50",
        "MI1003 - Giáo dục Quốc phòng",
        "QS01",
        "CS Dĩ An",
        { __excelDate: "2011-09-10" },
      ],
    ];

    // 1. /admin/demo/preview must parse without mutating DB or bumping schedule_version
    const previewResp = await SELF.fetch("http://example.com/admin/demo/preview", {
      method: "POST",
      headers: {
        Cookie: adminCookie,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        filename: "tkb_demo.xlsx",
        semester: "20262",
        rows,
      }),
    });
    expect(previewResp.status).toBe(200);
    const previewBody = (await previewResp.json()) as {
      filename: string;
      semester: string;
      entries_count: number;
      raw_row_count: number;
      warnings: string[];
      entries: Array<{
        course_code: string;
        subject_name: string;
        iso_weekday: number;
        start_time: string;
        end_time: string;
        specific_weeks: number[];
        color_hex: string;
        source: string;
        event_type: string;
      }>;
    };

    expect(previewBody.filename).toBe("tkb_demo.xlsx");
    expect(previewBody.semester).toBe("20262");
    expect(previewBody.raw_row_count).toBe(3);
    // 1 (MT1003) + 1 (CH1015) + 7 (MI1003 T2-CN) = 9 entries
    expect(previewBody.entries_count).toBe(9);
    expect(previewBody.entries).toHaveLength(9);

    // Blank weekday carry-forward + Tiết fallback
    const ch1015 = previewBody.entries.find((e) => e.course_code === "CH1015 (TN)");
    expect(ch1015).toBeDefined();
    expect(ch1015!.iso_weekday).toBe(1);
    expect(ch1015!.start_time).toBe("12:00");
    expect(ch1015!.end_time).toBe("14:50");

    // MI1003 Excel date coercion: { __excelDate: "2011-09-10" } -> [9, 10, 11] across weekdays 1..7
    const mi1003Entries = previewBody.entries.filter(
      (e) => e.course_code === "MI1003"
    );
    expect(mi1003Entries).toHaveLength(7);
    expect(mi1003Entries.map((e) => e.iso_weekday)).toEqual([1, 2, 3, 4, 5, 6, 7]);
    for (const entry of mi1003Entries) {
      expect(entry.specific_weeks).toEqual([9, 10, 11]);
    }
    expect(
      previewBody.warnings.some((w) => w.includes("auto-converted Excel date cell"))
    ).toBe(true);

    // Palette check: all colors in 20-color palette and never EXAM_COLOR_HEX
    for (const entry of previewBody.entries) {
      expect(SUBJECT_COLOR_PALETTE).toContain(entry.color_hex);
      expect(entry.color_hex).not.toBe(EXAM_COLOR_HEX);
      expect(entry.source).toBe("demo");
      expect(entry.event_type).toBe("class");
    }

    // DB unchanged after preview
    const adminAfterPreview = await testEnv.DB.prepare(
      "SELECT * FROM users WHERE id = ?"
    )
      .bind(adminUserBefore!.id)
      .first<UserRow>();
    expect(adminAfterPreview!.schedule_version).toBe(initialVersion);
    expect(adminAfterPreview!.demo_enabled).toBe(0);

    // 2. /admin/demo/confirm saves rows, sets demo_enabled=1, bumps version
    const confirmResp = await SELF.fetch("http://example.com/admin/demo/confirm", {
      method: "POST",
      headers: {
        Cookie: adminCookie,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        semester: previewBody.semester,
        filename: previewBody.filename,
        entries: previewBody.entries,
      }),
    });
    expect(confirmResp.status).toBe(200);
    const confirmData = (await confirmResp.json()) as {
      demo_enabled: boolean;
      semester: string | null;
      filename: string | null;
      entries_count: number;
      schedule_version: number;
    };
    expect(confirmData.demo_enabled).toBe(true);
    expect(confirmData.semester).toBe("20262");
    expect(confirmData.filename).toBe("tkb_demo.xlsx");
    expect(confirmData.entries_count).toBe(9);
    expect(confirmData.schedule_version).toBe(initialVersion + 1);

    // 3. /api/schedules returns the 9 confirmed demo entries
    const apiListResp = await SELF.fetch("http://example.com/api/schedules", {
      headers: adminApiHeaders,
    });
    expect(apiListResp.status).toBe(200);
    const apiListBody = (await apiListResp.json()) as { schedules: ScheduleOut[] };
    expect(apiListBody.schedules).toHaveLength(9);
    expect(apiListBody.schedules.every((s) => s.source === "demo")).toBe(true);

    // 4. /admin/demo/toggle OFF preserves DB rows and hides from /api/schedules
    const toggleOffResp = await SELF.fetch(
      "http://example.com/admin/demo/toggle",
      {
        method: "POST",
        headers: {
          Cookie: adminCookie,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ enabled: false }),
      }
    );
    expect(toggleOffResp.status).toBe(200);
    const toggleOffBody = (await toggleOffResp.json()) as {
      demo_enabled: boolean;
      entries_count: number;
      schedule_version: number;
    };
    expect(toggleOffBody.demo_enabled).toBe(false);
    expect(toggleOffBody.entries_count).toBe(9);
    expect(toggleOffBody.schedule_version).toBe(initialVersion + 2);

    const apiOffResp = await SELF.fetch("http://example.com/api/schedules", {
      headers: adminApiHeaders,
    });
    expect(((await apiOffResp.json()) as { schedules: ScheduleOut[] }).schedules).toEqual([]);

    // Toggle ON restores
    const toggleOnResp = await SELF.fetch(
      "http://example.com/admin/demo/toggle",
      {
        method: "POST",
        headers: {
          Cookie: adminCookie,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ enabled: true }),
      }
    );
    expect(toggleOnResp.status).toBe(200);
    expect(
      ((await toggleOnResp.json()) as { demo_enabled: boolean }).demo_enabled
    ).toBe(true);

    // 5. DELETE /admin/demo clears rows & disables demo
    const delResp = await SELF.fetch("http://example.com/admin/demo", {
      method: "DELETE",
      headers: { Cookie: adminCookie },
    });
    expect(delResp.status).toBe(200);
    const delBody = (await delResp.json()) as {
      demo_enabled: boolean;
      semester: string | null;
      filename: string | null;
      entries_count: number;
      entries: unknown[];
      schedule_version: number;
    };
    expect(delBody.demo_enabled).toBe(false);
    expect(delBody.semester).toBeNull();
    expect(delBody.filename).toBeNull();
    expect(delBody.entries_count).toBe(0);
    expect(delBody.entries).toEqual([]);
    expect(delBody.schedule_version).toBe(initialVersion + 4);

    const remainingDemo = await testEnv.DB.prepare(
      "SELECT * FROM demo_schedules WHERE user_id = ?"
    )
      .bind(adminUserBefore!.id)
      .all<DemoScheduleRow>();
    expect(remainingDemo.results?.length ?? 0).toBe(0);

    // Enabling toggle when 0 rows exist -> 400
    const emptyToggle = await SELF.fetch("http://example.com/admin/demo/toggle", {
      method: "POST",
      headers: {
        Cookie: adminCookie,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ enabled: true }),
    });
    expect(emptyToggle.status).toBe(400);
  });

  it("serves templates and static assets, and handles /admin/import CSV & JSON bulk import", async () => {
    const adminCookie = await loginAdminWeb();
    const targetStudent = await registerStudent(
      "import_target@hcmut.edu.vn",
      "import_target"
    );

    // 1. Static assets (/static/admin.css & /static/admin_demo.js)
    const cssResp = await SELF.fetch("http://example.com/static/admin.css");
    expect(cssResp.status).toBe(200);
    expect(cssResp.headers.get("content-type")).toContain("text/css");
    expect((await cssResp.text()).length).toBeGreaterThan(100);

    const jsResp = await SELF.fetch("http://example.com/static/admin_demo.js");
    expect(jsResp.status).toBe(200);
    expect(jsResp.headers.get("content-type")).toContain("javascript");
    const jsText = await jsResp.text();
    expect(jsText).toContain("/admin/demo/preview");
    expect(jsText).toContain("__excelDate");

    // 2. /admin/demo/template.xlsx (valid PK zip magic bytes) & /admin/template.csv
    const xlsxTplResp = await SELF.fetch(
      "http://example.com/admin/demo/template.xlsx",
      { headers: { Cookie: adminCookie } }
    );
    expect(xlsxTplResp.status).toBe(200);
    expect(xlsxTplResp.headers.get("content-type")).toContain(
      "spreadsheetml.sheet"
    );
    const xlsxBytes = new Uint8Array(await xlsxTplResp.arrayBuffer());
    expect(xlsxBytes.byteLength).toBeGreaterThan(1000);
    expect(xlsxBytes[0]).toBe(0x50); // 'P'
    expect(xlsxBytes[1]).toBe(0x4b); // 'K'

    const csvTplResp = await SELF.fetch("http://example.com/admin/template.csv", {
      headers: { Cookie: adminCookie },
    });
    expect(csvTplResp.status).toBe(200);
    expect(csvTplResp.headers.get("content-type")).toContain("text/csv");
    const csvText = await csvTplResp.text();
    expect(csvText.split(/\r?\n/)[0]).toBe(
      "user_email,semester,course_code,subject_name,room,group_section,instructor,credits,day_of_week,periods,start_time,end_time,specific_weeks"
    );

    // 3. /admin/import multipart CSV upload
    const csvPayload = [
      "user_email,semester,course_code,subject_name,room,group_section,instructor,credits,day_of_week,periods,start_time,end_time,specific_weeks",
      'import_target@hcmut.edu.vn,20261,CO3001,Software Engineering,H6-401,L01,Prof. Tran,3.0,2,"4 - 5",09:00,10:50,35|36|37',
    ].join("\n");
    const formData = new FormData();
    formData.append(
      "file",
      new File([csvPayload], "import.csv", { type: "text/csv" })
    );

    const csvImportResp = await SELF.fetch("http://example.com/admin/import", {
      method: "POST",
      headers: { Cookie: adminCookie },
      body: formData,
    });
    expect(csvImportResp.status).toBe(200);

    // 4. /admin/import SheetJS JSON upload (Sunday 'CN' -> iso_weekday 7)
    const jsonImportResp = await SELF.fetch("http://example.com/admin/import", {
      method: "POST",
      headers: {
        Cookie: adminCookie,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        filename: "import.xlsx",
        rows: [
          [
            "user_email",
            "semester",
            "course_code",
            "subject_name",
            "room",
            "group_section",
            "instructor",
            "credits",
            "day_of_week",
            "periods",
            "start_time",
            "end_time",
            "specific_weeks",
          ],
          [
            "import_target@hcmut.edu.vn",
            "20261",
            "CO3099",
            "Capstone Seminar",
            "H1-105",
            "L02",
            "Dr. Le",
            2.0,
            "CN",
            "7 - 8",
            "13:00",
            "14:50",
            "38,39",
          ],
        ],
      }),
    });
    expect(jsonImportResp.status).toBe(200);

    // Verify both rows inserted and user's schedule_version bumped twice (1 -> 3)
    const updatedTarget = await testEnv.DB.prepare(
      "SELECT * FROM users WHERE id = ?"
    )
      .bind(targetStudent.user.id)
      .first<UserRow>();
    expect(updatedTarget!.schedule_version).toBe(3);

    const importedRows = await testEnv.DB.prepare(
      "SELECT * FROM schedules WHERE user_id = ? AND source = 'admin_import' ORDER BY course_code ASC"
    )
      .bind(targetStudent.user.id)
      .all<ScheduleRow>();
    expect(importedRows.results).toHaveLength(2);
    const co3001 = importedRows.results![0];
    const co3099 = importedRows.results![1];
    expect(co3001.course_code).toBe("CO3001");
    expect(co3001.iso_weekday).toBe(1);
    expect(JSON.parse(co3001.specific_weeks_json)).toEqual([35, 36, 37]);
    expect(co3099.course_code).toBe("CO3099");
    expect(co3099.iso_weekday).toBe(7);
    expect(JSON.parse(co3099.specific_weeks_json)).toEqual([38, 39]);
  });
});
