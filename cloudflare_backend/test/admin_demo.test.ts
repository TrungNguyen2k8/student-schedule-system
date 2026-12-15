/// <reference types="@cloudflare/vitest-pool-workers" />
import { applyD1Migrations, env, SELF, type D1Migration } from "cloudflare:test";
import { beforeEach, describe, expect, it } from "vitest";
import { EXAM_COLOR_HEX, SUBJECT_COLOR_PALETTE } from "../src/colors";
import { parseDemoRows } from "../src/demo_parser";
import { signShortToken } from "../src/security";
import type {
  DemoScheduleRow,
  Env,
  ScheduleOut,
  ScheduleRow,
  UniqueLoginEmailRow,
  UserOut,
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

describe("Web Portal, Admin Console, Demo Timetable & Bulk Import", () => {
  beforeEach(async () => {
    await applyD1Migrations(testEnv.DB, testEnv.TEST_MIGRATIONS);
  });

  it("enforces multi-user portal access and admin-only guards (403 on admin endpoints for students/contributors)", async () => {
    // 1. Unauthenticated redirects & 401s
    const unauthRoot = await SELF.fetch("http://example.com/", {
      redirect: "manual",
    });
    expect(unauthRoot.status).toBe(303);
    expect(unauthRoot.headers.get("location")).toBe("/login");

    const unauthPortal = await SELF.fetch("http://example.com/portal", {
      redirect: "manual",
    });
    expect(unauthPortal.status).toBe(303);
    expect(unauthPortal.headers.get("location")).toBe("/login");

    const unauthDash = await SELF.fetch("http://example.com/admin", {
      redirect: "manual",
    });
    expect(unauthDash.status).toBe(303);
    expect(unauthDash.headers.get("location")).toBe("/admin/login");

    expect((await SELF.fetch("http://example.com/admin/demo/state")).status).toBe(401);
    expect(
      (await SELF.fetch("http://example.com/admin/demo/template.xlsx")).status
    ).toBe(401);
    expect((await SELF.fetch("http://example.com/admin/template.csv")).status).toBe(
      401
    );
    expect(
      (
        await SELF.fetch("http://example.com/admin/contributors", {
          method: "POST",
        })
      ).status
    ).toBe(401);

    // 2. Student can access /portal & /admin/demo/* (scoped to self, NO admin UI), but gets 403 on SSO & admin-only APIs
    const student = await registerStudent("stu_guard@hcmut.edu.vn", "stu_guard");
    const studentCookie = `admin_token=${student.access_token}`;

    const studentPortal = await SELF.fetch("http://example.com/portal", {
      headers: { Cookie: studentCookie },
    });
    expect(studentPortal.status).toBe(200);
    const studentPortalHtml = await studentPortal.text();
    expect(studentPortalHtml).toContain("demo-manager");
    expect(studentPortalHtml).toContain("demo-show-badge-input");
    expect(studentPortalHtml).toContain("portal-sidebar");
    expect(studentPortalHtml).toContain('data-nav-tab="schedule"');
    expect(studentPortalHtml).toContain('data-theme-value="system"');
    expect(studentPortalHtml).toContain('data-lang-value="vi"');
    expect(studentPortalHtml).toContain("bkcal_theme");
    expect(studentPortalHtml).toContain("bkcal_lang");
    expect(studentPortalHtml).not.toContain("panel-analytics");
    expect(studentPortalHtml).not.toContain("kpi-total-users");
    expect(studentPortalHtml).not.toContain("Total Registered Accounts");
    expect(studentPortalHtml).not.toContain("contributor-manager");
    expect(studentPortalHtml).not.toContain("unique-emails-table");
    expect(studentPortalHtml).not.toContain("registered-users-table");

    const studentState = await SELF.fetch("http://example.com/admin/demo/state", {
      headers: { Cookie: studentCookie },
    });
    expect(studentState.status).toBe(200);
    const studentStateData = (await studentState.json()) as {
      show_demo_badge: boolean;
      entries_count: number;
    };
    expect(studentStateData.show_demo_badge).toBe(true);
    expect(studentStateData.entries_count).toBe(0);

    // Admin-only routes -> 403 for student
    expect(
      (
        await SELF.fetch("http://example.com/admin/template.csv", {
          headers: { Cookie: studentCookie },
        })
      ).status
    ).toBe(403);
    expect(
      (
        await SELF.fetch("http://example.com/admin/contributors", {
          method: "POST",
          headers: { Cookie: studentCookie, "Content-Type": "application/json" },
          body: JSON.stringify({
            email: "c@hcmut.edu.vn",
            full_name: "C",
            password: "Password1",
          }),
        })
      ).status
    ).toBe(403);
    expect(
      (
        await SELF.fetch(
          `http://example.com/admin/users/${student.user.id}/role`,
          {
            method: "POST",
            headers: { Cookie: studentCookie, "Content-Type": "application/json" },
            body: JSON.stringify({ role: "contributor" }),
          }
        )
      ).status
    ).toBe(403);
    expect(
      (
        await SELF.fetch(`http://example.com/admin/users/${student.user.id}`, {
          method: "DELETE",
          headers: { Cookie: studentCookie },
        })
      ).status
    ).toBe(403);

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

    // 4. GET /admin renders full Admin Console with SheetJS CDN before admin_demo.js
    const dashResp = await SELF.fetch("http://example.com/admin", {
      headers: { Cookie: adminCookie },
    });
    expect(dashResp.status).toBe(200);
    const html = await dashResp.text();
    expect(html).toContain("BK Cal");
    expect(html).toContain("Total Registered Accounts");
    expect(html).toContain("Quản lý Contributor SSO");
    expect(html).toContain("stu_guard@hcmut.edu.vn");
    const sheetJsPos = html.indexOf("xlsx.full.min.js");
    const adminDemoJsPos = html.indexOf("/static/admin_demo.js");
    expect(sheetJsPos).toBeGreaterThan(-1);
    expect(adminDemoJsPos).toBeGreaterThan(sheetJsPos);
  });

  it("previews 2D rows with MI1003 Excel date coercion, confirms, switches show_demo_badge, merges to /api/schedules, toggles, and deletes", async () => {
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

    // 1. /admin/demo/preview must parse without mutating DB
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
    expect(previewBody.entries_count).toBe(9);
    expect(previewBody.entries).toHaveLength(9);

    const ch1015 = previewBody.entries.find((e) => e.course_code === "CH1015 (TN)");
    expect(ch1015).toBeDefined();
    expect(ch1015!.iso_weekday).toBe(1);
    expect(ch1015!.start_time).toBe("12:00");
    expect(ch1015!.end_time).toBe("14:50");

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

    for (const entry of previewBody.entries) {
      expect(SUBJECT_COLOR_PALETTE).toContain(entry.color_hex);
      expect(entry.color_hex).not.toBe(EXAM_COLOR_HEX);
      expect(entry.source).toBe("demo");
      expect(entry.event_type).toBe("class");
    }

    const adminAfterPreview = await testEnv.DB.prepare(
      "SELECT * FROM users WHERE id = ?"
    )
      .bind(adminUserBefore!.id)
      .first<UserRow>();
    expect(adminAfterPreview!.schedule_version).toBe(initialVersion);
    expect(adminAfterPreview!.demo_enabled).toBe(0);

    // 2. /admin/demo/confirm saves rows with show_demo_badge=true, sets demo_enabled=1, bumps version
    const confirmResp = await SELF.fetch("http://example.com/admin/demo/confirm", {
      method: "POST",
      headers: {
        Cookie: adminCookie,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        semester: previewBody.semester,
        filename: previewBody.filename,
        show_demo_badge: true,
        entries: previewBody.entries,
      }),
    });
    expect(confirmResp.status).toBe(200);
    const confirmData = (await confirmResp.json()) as {
      demo_enabled: boolean;
      show_demo_badge: boolean;
      semester: string | null;
      filename: string | null;
      entries_count: number;
      schedule_version: number;
    };
    expect(confirmData.demo_enabled).toBe(true);
    expect(confirmData.show_demo_badge).toBe(true);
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

    // 3b. POST /admin/demo/badge { show_demo_badge: false } moves rows to schedules (source='web_import')
    const badgeOffResp = await SELF.fetch("http://example.com/admin/demo/badge", {
      method: "POST",
      headers: { Cookie: adminCookie, "Content-Type": "application/json" },
      body: JSON.stringify({ show_demo_badge: false }),
    });
    expect(badgeOffResp.status).toBe(200);
    const badgeOffBody = (await badgeOffResp.json()) as {
      show_demo_badge: boolean;
      entries_count: number;
      schedule_version: number;
    };
    expect(badgeOffBody.show_demo_badge).toBe(false);
    expect(badgeOffBody.entries_count).toBe(9);
    expect(badgeOffBody.schedule_version).toBe(initialVersion + 2);

    const apiAfterBadgeOff = await SELF.fetch("http://example.com/api/schedules", {
      headers: adminApiHeaders,
    });
    const badgeOffSchedules = (
      (await apiAfterBadgeOff.json()) as { schedules: ScheduleOut[] }
    ).schedules;
    expect(badgeOffSchedules).toHaveLength(9);
    expect(badgeOffSchedules.every((s) => s.source === "web_import")).toBe(true);
    expect(badgeOffSchedules.every((s) => s.reminder_enabled === true)).toBe(true);

    // Move back to show_demo_badge: true
    const badgeOnResp = await SELF.fetch("http://example.com/admin/demo/badge", {
      method: "POST",
      headers: { Cookie: adminCookie, "Content-Type": "application/json" },
      body: JSON.stringify({ show_demo_badge: true }),
    });
    expect(badgeOnResp.status).toBe(200);
    const badgeOnBody = (await badgeOnResp.json()) as {
      show_demo_badge: boolean;
      schedule_version: number;
    };
    expect(badgeOnBody.show_demo_badge).toBe(true);
    expect(badgeOnBody.schedule_version).toBe(initialVersion + 3);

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
    expect(toggleOffBody.schedule_version).toBe(initialVersion + 4);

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
    expect(delBody.schedule_version).toBe(initialVersion + 6);

    const remainingDemo = await testEnv.DB.prepare(
      "SELECT * FROM demo_schedules WHERE user_id = ?"
    )
      .bind(adminUserBefore!.id)
      .all<DemoScheduleRow>();
    expect(remainingDemo.results?.length ?? 0).toBe(0);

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

    const cssResp = await SELF.fetch("http://example.com/static/admin.css");
    expect(cssResp.status).toBe(200);
    expect(cssResp.headers.get("content-type")).toContain("text/css");
    const cssText = await cssResp.text();
    expect(cssText.length).toBeGreaterThan(100);
    expect(cssText).toContain(':root[data-theme="dark"]');
    expect(cssText).toContain(".portal-shell");
    expect(cssText).toContain(".portal-sidebar");
    expect(cssText).toContain(".segmented-control");

    const portalUiResp = await SELF.fetch("http://example.com/static/portal_ui.js");
    expect(portalUiResp.status).toBe(200);
    expect(portalUiResp.headers.get("content-type")).toContain("javascript");
    const portalUiText = await portalUiResp.text();
    expect(portalUiText).toContain("BKCalI18n");
    expect(portalUiText).toContain("bkcal_theme");
    expect(portalUiText).toContain("bkcal_lang");
    expect(portalUiText).toContain("bkcal:langchange");

    const jsResp = await SELF.fetch("http://example.com/static/admin_demo.js");
    expect(jsResp.status).toBe(200);
    expect(jsResp.headers.get("content-type")).toContain("javascript");
    const jsText = await jsResp.text();
    expect(jsText).toContain("/admin/demo/preview");
    expect(jsText).toContain("/admin/demo/badge");
    expect(jsText).toContain("__excelDate");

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
    expect(xlsxBytes[0]).toBe(0x50);
    expect(xlsxBytes[1]).toBe(0x4b);

    const csvTplResp = await SELF.fetch("http://example.com/admin/template.csv", {
      headers: { Cookie: adminCookie },
    });
    expect(csvTplResp.status).toBe(200);
    expect(csvTplResp.headers.get("content-type")).toContain("text/csv");
    const csvText = await csvTplResp.text();
    expect(csvText.split(/\r?\n/)[0]).toBe(
      "user_email,semester,course_code,subject_name,room,group_section,instructor,credits,day_of_week,periods,start_time,end_time,specific_weeks"
    );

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

  it("supports /login/code, /portal/google-onboarding, and admin Contributor & role management", async () => {
    const adminCookie = await loginAdminWeb();

    // 1. Create Contributor via POST /admin/contributors
    const createContribResp = await SELF.fetch(
      "http://example.com/admin/contributors",
      {
        method: "POST",
        headers: {
          Cookie: adminCookie,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          email: "Contrib.One@hcmut.edu.vn",
          full_name: "Contributor One",
          password: "ContribPassword@1",
        }),
      }
    );
    expect(createContribResp.status).toBe(201);
    const contribData = (await createContribResp.json()) as { user: UserOut };
    expect(contribData.user.email).toBe("contrib.one@hcmut.edu.vn");
    expect(contribData.user.username).toBe("contrib.one");
    expect(contribData.user.role).toBe("contributor");
    expect(contribData.user.auth_provider).toBe("sso");

    // Contributor logs in via /admin/login -> redirects to /portal
    const contribForm = new URLSearchParams();
    contribForm.set("identifier", "contrib.one@hcmut.edu.vn");
    contribForm.set("password", "ContribPassword@1");
    const contribWebLogin = await SELF.fetch("http://example.com/admin/login", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: contribForm.toString(),
      redirect: "manual",
    });
    expect(contribWebLogin.status).toBe(303);
    expect(contribWebLogin.headers.get("location")).toBe("/portal");
    const contribCookie = extractAdminCookie(contribWebLogin);

    // Contributor sees read-only analytics in /portal (no contributor-manager, no Actions column)
    const contribPortalResp = await SELF.fetch("http://example.com/portal", {
      headers: { Cookie: contribCookie },
    });
    expect(contribPortalResp.status).toBe(200);
    const contribPortalHtml = await contribPortalResp.text();
    expect(contribPortalHtml).toContain("portal-sidebar");
    expect(contribPortalHtml).toContain("panel-analytics");
    expect(contribPortalHtml).toContain("Total Registered Accounts");
    expect(contribPortalHtml).toContain("kpi-total-users");
    expect(contribPortalHtml).toContain("unique-emails-table");
    expect(contribPortalHtml).toContain("registered-users-table");
    expect(contribPortalHtml).toContain("contrib.one@hcmut.edu.vn");
    expect(contribPortalHtml).not.toContain("contributor-manager");
    expect(contribPortalHtml).not.toContain("btn-delete-user");
    expect(contribPortalHtml).not.toContain("btn-toggle-role");
    expect(contribPortalHtml).not.toContain('data-i18n="users.colActions"');

    // Contributor cannot hit admin-only endpoints (403)
    expect(
      (
        await SELF.fetch("http://example.com/admin/contributors", {
          method: "POST",
          headers: { Cookie: contribCookie, "Content-Type": "application/json" },
          body: JSON.stringify({
            email: "x@hcmut.edu.vn",
            full_name: "X",
            password: "Password1",
          }),
        })
      ).status
    ).toBe(403);
    expect(
      (
        await SELF.fetch(
          `http://example.com/admin/users/${contribData.user.id}/role`,
          {
            method: "POST",
            headers: { Cookie: contribCookie, "Content-Type": "application/json" },
            body: JSON.stringify({ role: "student" }),
          }
        )
      ).status
    ).toBe(403);
    expect(
      (
        await SELF.fetch(
          `http://example.com/admin/users/${contribData.user.id}`,
          {
            method: "DELETE",
            headers: { Cookie: contribCookie },
          }
        )
      ).status
    ).toBe(403);

    // 2. Admin promotes & demotes a student via POST /admin/users/:id/role, cannot modify admin
    const student = await registerStudent("promote_me@hcmut.edu.vn", "promote_me");
    const promoteResp = await SELF.fetch(
      `http://example.com/admin/users/${student.user.id}/role`,
      {
        method: "POST",
        headers: { Cookie: adminCookie, "Content-Type": "application/json" },
        body: JSON.stringify({
          role: "contributor",
          password: "PromotedPassword@1",
        }),
      }
    );
    expect(promoteResp.status).toBe(200);
    expect(((await promoteResp.json()) as { user: UserOut }).user.role).toBe(
      "contributor"
    );

    const demoteResp = await SELF.fetch(
      `http://example.com/admin/users/${student.user.id}/role`,
      {
        method: "POST",
        headers: { Cookie: adminCookie, "Content-Type": "application/json" },
        body: JSON.stringify({ role: "student" }),
      }
    );
    expect(demoteResp.status).toBe(200);
    expect(((await demoteResp.json()) as { user: UserOut }).user.role).toBe(
      "student"
    );

    const adminUser = await testEnv.DB.prepare(
      "SELECT id FROM users WHERE role = 'admin' LIMIT 1"
    ).first<{ id: number }>();
    const modifyAdminResp = await SELF.fetch(
      `http://example.com/admin/users/${adminUser!.id}/role`,
      {
        method: "POST",
        headers: { Cookie: adminCookie, "Content-Type": "application/json" },
        body: JSON.stringify({ role: "student" }),
      }
    );
    expect(modifyAdminResp.status).toBe(403);

    // 3. Web 6-digit login code form (/login/code)
    const codeIssueResp = await SELF.fetch(
      "http://example.com/api/auth/web-code",
      {
        method: "POST",
        headers: { Authorization: `Bearer ${student.access_token}` },
      }
    );
    expect(codeIssueResp.status).toBe(200);
    const { code } = (await codeIssueResp.json()) as { code: string };

    const codeForm = new URLSearchParams();
    codeForm.set("code", code);
    const webCodeLogin = await SELF.fetch("http://example.com/login/code", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: codeForm.toString(),
      redirect: "manual",
    });
    expect(webCodeLogin.status).toBe(303);
    expect(webCodeLogin.headers.get("location")).toBe("/portal");
    expect(extractAdminCookie(webCodeLogin).startsWith("admin_token=")).toBe(true);

    // 4. Web Google onboarding GET & POST (/portal/google-onboarding)
    const pendingToken = await signShortToken(
      {
        sub: "web-google-sub-99",
        email: "webgoogle@gmail.com",
        name: "Web Google",
        picture: "https://example.com/avatar.png",
      },
      testEnv.JWT_SECRET,
      600
    );
    const getOnboard = await SELF.fetch(
      `http://example.com/portal/google-onboarding?pending_token=${encodeURIComponent(
        pendingToken
      )}`
    );
    expect(getOnboard.status).toBe(200);
    expect(await getOnboard.text()).toContain("webgoogle@gmail.com");

    const onboardForm = new URLSearchParams();
    onboardForm.set("pending_token", pendingToken);
    onboardForm.set("full_name", "Web Google User");
    const postOnboard = await SELF.fetch(
      "http://example.com/portal/google-onboarding",
      {
        method: "POST",
        headers: { "Content-Type": "application/x-www-form-urlencoded" },
        body: onboardForm.toString(),
        redirect: "manual",
      }
    );
    expect(postOnboard.status).toBe(303);
    expect(postOnboard.headers.get("location")).toBe("/portal");
    expect(extractAdminCookie(postOnboard).startsWith("admin_token=")).toBe(true);
  });

  it("supports admin DELETE /admin/users/:id removing users, related records, and unique_login_emails with self/admin guards, plus /login theme & i18n", async () => {
    // 1. /login renders compact theme/lang switchers and no sidebar
    const loginPageResp = await SELF.fetch("http://example.com/login");
    expect(loginPageResp.status).toBe(200);
    const loginHtml = await loginPageResp.text();
    expect(loginHtml).toContain("/static/portal_ui.js");
    expect(loginHtml).toContain("bkcal_theme");
    expect(loginHtml).toContain("bkcal_lang");
    expect(loginHtml).toContain('data-theme-value="system"');
    expect(loginHtml).toContain('data-lang-value="en"');
    expect(loginHtml).toContain('data-i18n="login.title"');
    expect(loginHtml).not.toContain('id="portal-sidebar"');

    // 2. Unauthenticated DELETE /admin/users/:id -> 401
    expect(
      (
        await SELF.fetch("http://example.com/admin/users/1", {
          method: "DELETE",
        })
      ).status
    ).toBe(401);

    const adminCookie = await loginAdminWeb();

    // 3. Invalid IDs -> 422, missing ID -> 404
    expect(
      (
        await SELF.fetch("http://example.com/admin/users/abc", {
          method: "DELETE",
          headers: { Cookie: adminCookie },
        })
      ).status
    ).toBe(422);
    expect(
      (
        await SELF.fetch("http://example.com/admin/users/12abc", {
          method: "DELETE",
          headers: { Cookie: adminCookie },
        })
      ).status
    ).toBe(422);
    expect(
      (
        await SELF.fetch("http://example.com/admin/users/999999", {
          method: "DELETE",
          headers: { Cookie: adminCookie },
        })
      ).status
    ).toBe(404);

    // 4. Cannot delete own account (400) or another admin account (403)
    const selfAdmin = await testEnv.DB.prepare(
      "SELECT id FROM users WHERE role = 'admin' LIMIT 1"
    ).first<{ id: number }>();
    const selfDelResp = await SELF.fetch(
      `http://example.com/admin/users/${selfAdmin!.id}`,
      {
        method: "DELETE",
        headers: { Cookie: adminCookie },
      }
    );
    expect(selfDelResp.status).toBe(400);
    expect(((await selfDelResp.json()) as { detail: string }).detail).toContain(
      "own account"
    );

    const secondAdminInsert = await testEnv.DB.prepare(
      `INSERT INTO users (email, username, password_hash, role)
       VALUES ('second_admin@schedule.local', 'second_admin', 'x', 'admin')
       RETURNING id`
    ).first<{ id: number }>();
    const otherAdminDelResp = await SELF.fetch(
      `http://example.com/admin/users/${secondAdminInsert!.id}`,
      {
        method: "DELETE",
        headers: { Cookie: adminCookie },
      }
    );
    expect(otherAdminDelResp.status).toBe(403);
    expect(
      ((await otherAdminDelResp.json()) as { detail: string }).detail
    ).toContain("administrator");

    // 5. Register student -> creates user, unique_login_emails, plus schedules/demo_schedules/sync_logs/web_login_codes
    const target = await registerStudent(
      "DeleteMe@hcmut.edu.vn",
      "delete_me_user"
    );
    await testEnv.DB.batch([
      testEnv.DB.prepare(
        `INSERT INTO schedules (id, user_id, source, subject_name, iso_weekday, start_time, end_time)
         VALUES ('sched-del-1', ?, 'manual', 'Physics', 1, '07:00', '08:50')`
      ).bind(target.user.id),
      testEnv.DB.prepare(
        `INSERT INTO demo_schedules (id, user_id, subject_name, iso_weekday, start_time, end_time)
         VALUES ('demo-del-1', ?, 'Math', 2, '09:00', '10:50')`
      ).bind(target.user.id),
      testEnv.DB.prepare(
        `INSERT INTO sync_logs (user_id, snapshot_hash, changed, courses_count, status)
         VALUES (?, 'abc', 1, 1, 'ok')`
      ).bind(target.user.id),
      testEnv.DB.prepare(
        `INSERT INTO web_login_codes (code, user_id, expires_at)
         VALUES ('123456', ?, '2099-01-01T00:00:00.000Z')`
      ).bind(target.user.id),
    ]);

    // Verify admin dashboard includes delete button for target user
    const adminDash = await SELF.fetch("http://example.com/admin", {
      headers: { Cookie: adminCookie },
    });
    expect(adminDash.status).toBe(200);
    const adminDashHtml = await adminDash.text();
    expect(adminDashHtml).toContain("btn-delete-user");
    expect(adminDashHtml).toContain(`data-user-id="${target.user.id}"`);

    // Delete target user
    const delResp = await SELF.fetch(
      `http://example.com/admin/users/${target.user.id}`,
      {
        method: "DELETE",
        headers: { Cookie: adminCookie },
      }
    );
    expect(delResp.status).toBe(200);
    const delBody = (await delResp.json()) as {
      deleted: boolean;
      user_id: number;
      email: string;
    };
    expect(delBody).toEqual({
      deleted: true,
      user_id: target.user.id,
      email: "deleteme@hcmut.edu.vn",
    });

    // Verify ALL tables cleaned up including BOTH users and unique_login_emails
    expect(
      await testEnv.DB.prepare("SELECT id FROM users WHERE id = ?")
        .bind(target.user.id)
        .first()
    ).toBeNull();
    expect(
      await testEnv.DB.prepare(
        "SELECT id FROM unique_login_emails WHERE LOWER(email) = ?"
      )
        .bind("deleteme@hcmut.edu.vn")
        .first()
    ).toBeNull();
    expect(
      await testEnv.DB.prepare("SELECT id FROM schedules WHERE user_id = ?")
        .bind(target.user.id)
        .first()
    ).toBeNull();
    expect(
      await testEnv.DB.prepare("SELECT id FROM demo_schedules WHERE user_id = ?")
        .bind(target.user.id)
        .first()
    ).toBeNull();
    expect(
      await testEnv.DB.prepare("SELECT id FROM sync_logs WHERE user_id = ?")
        .bind(target.user.id)
        .first()
    ).toBeNull();
    expect(
      await testEnv.DB.prepare(
        "SELECT code FROM web_login_codes WHERE user_id = ?"
      )
        .bind(target.user.id)
        .first()
    ).toBeNull();
  });

  it("supports new 8-column demo format, credits, uncorrupted PH1013 name, Excel date-coerced Tiết recovery, legacy compatibility, and updated template/UI", async () => {
    const adminCookie = await loginAdminWeb();

    // 1. Parse the 11 rows from the new 8-column template via /admin/demo/preview
    const newFormatRows: unknown[][] = [
      ["Thứ", "Tiết", "Mã môn", "Môn học", "Số tín chỉ", "Nhóm", "Phòng", "Tuần học"],
      [2, "2 - 3", "MT1003", "Giải tích 1", 4, "L01", "H6-301", "1, 2, 3, 5, 6, 7, 8"],
      ["", "1 - 13", "MI1003", "Tự học / Sinh hoạt", 0, "TN01", "Thư viện", "11, 12, 13, 14"],
      [3, "7 - 9", "PH1013", "Vật lý - nhiệt, lượng tử", 3, "L02", "B4-201", "1, 2, 3, 5, 6, 7, 9"],
      ["", "1 - 13", "MI1003", "Tự học / Sinh hoạt", 0, "TN01", "Thư viện", "11, 12, 13, 15"],
      [4, "13 - 14", "MI1003", "Tự học / Sinh hoạt", 0, "TN01", "Thư viện", "1, 2, 3, 5, 6, 7, 10"],
      ["", "1 - 13", "MI1003", "Tự học / Sinh hoạt", 0, "TN01", "Thư viện", "11, 12, 13, 16"],
      [5, "2 - 3", "MT1003", "Giải tích 1", 4, "L01", "H6-301", "1, 2, 3, 5, 6, 7, 11"],
      ["", "1 - 13", "MI1003", "Tự học / Sinh hoạt", 0, "TN01", "Thư viện", "11, 12, 13, 17"],
      [6, "7 - 9", "PH1013", "Vật lý - nhiệt, lượng tử", 3, "L02", "B4-201", "1, 2, 3, 5, 6, 7, 12"],
      ["", "1 - 13", "MI1003", "Tự học / Sinh hoạt", 0, "TN01", "Thư viện", "11, 12, 13, 17"],
      [7, "1 - 13", "MI1003", "Tự học / Sinh hoạt", 0, "TN01", "Thư viện", "11, 12, 13, 17"],
    ];

    const previewResp = await SELF.fetch("http://example.com/admin/demo/preview", {
      method: "POST",
      headers: {
        Cookie: adminCookie,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        filename: "new_8col.xlsx",
        semester: "20262",
        rows: newFormatRows,
      }),
    });
    expect(previewResp.status).toBe(200);
    const previewBody = (await previewResp.json()) as {
      entries_count: number;
      raw_row_count: number;
      warnings: string[];
      entries: Array<{
        course_code: string;
        subject_name: string;
        credits: number;
        iso_weekday: number;
        period_range: string;
        start_time: string;
        end_time: string;
        specific_weeks: number[];
      }>;
    };

    expect(previewBody.raw_row_count).toBe(11);
    expect(previewBody.entries_count).toBe(11);
    expect(previewBody.warnings).toEqual([]);

    const mt1003 = previewBody.entries.filter((e) => e.course_code === "MT1003");
    expect(mt1003).toHaveLength(2);
    expect(mt1003[0].subject_name).toBe("Giải tích 1");
    expect(mt1003[0].credits).toBe(4);
    expect(mt1003[0].iso_weekday).toBe(1);
    expect(mt1003[0].start_time).toBe("07:00");
    expect(mt1003[0].end_time).toBe("08:50");

    const ph1013 = previewBody.entries.filter((e) => e.course_code === "PH1013");
    expect(ph1013).toHaveLength(2);
    expect(ph1013[0].subject_name).toBe("Vật lý - nhiệt, lượng tử");
    expect(ph1013[0].credits).toBe(3);
    expect(ph1013[0].iso_weekday).toBe(2);
    expect(ph1013[0].start_time).toBe("12:00");
    expect(ph1013[0].end_time).toBe("14:50");

    const mi1003FullDay = previewBody.entries.find(
      (e) => e.course_code === "MI1003" && e.period_range === "1 - 13"
    );
    expect(mi1003FullDay).toBeDefined();
    expect(mi1003FullDay!.credits).toBe(0);
    expect(mi1003FullDay!.start_time).toBe("06:00");
    expect(mi1003FullDay!.end_time).toBe("18:50");

    const mi1003Evening = previewBody.entries.find(
      (e) => e.course_code === "MI1003" && e.period_range === "13 - 14"
    );
    expect(mi1003Evening).toBeDefined();
    expect(mi1003Evening!.iso_weekday).toBe(3);
    expect(mi1003Evening!.start_time).toBe("18:00");
    expect(mi1003Evening!.end_time).toBe("19:50");

    // 2. Excel date-coerced Tiết recovery, decimal-comma credits, and invalid credits warning
    const coercedResult = parseDemoRows(
      [
        ["Thứ", "Tiết", "Mã môn", "Môn học", "Số tín chỉ", "Nhóm", "Phòng", "Tuần học"],
        [2, { __excelDate: "2026-02-03" }, "MT1003", "Giải tích 1", "3,5", "L01", "H6-301", "1, 2"],
        [3, { __excelDate: "2026-01-13" }, "MI1003", "Tự học / Sinh hoạt", "abc", "TN01", "Thư viện", "11"],
        [4, new Date(2026, 8, 7), "", "PH1013 - Vật lý - nhiệt, lượng tử", 3, "L02", "B4-201", "5"],
      ],
      "20262"
    );
    expect(coercedResult.entries).toHaveLength(3);
    expect(coercedResult.entries[0].period_range).toBe("2 - 3");
    expect(coercedResult.entries[0].start_time).toBe("07:00");
    expect(coercedResult.entries[0].end_time).toBe("08:50");
    expect(coercedResult.entries[0].credits).toBe(3.5);

    expect(coercedResult.entries[1].period_range).toBe("1 - 13");
    expect(coercedResult.entries[1].start_time).toBe("06:00");
    expect(coercedResult.entries[1].end_time).toBe("18:50");
    expect(coercedResult.entries[1].credits).toBe(0);

    expect(coercedResult.entries[2].period_range).toBe("7 - 9");
    expect(coercedResult.entries[2].start_time).toBe("12:00");
    expect(coercedResult.entries[2].end_time).toBe("14:50");
    expect(coercedResult.entries[2].course_code).toBe("PH1013");
    expect(coercedResult.entries[2].subject_name).toBe("Vật lý - nhiệt, lượng tử");

    expect(
      coercedResult.warnings.filter((w) => w.includes("auto-converted Excel date cell"))
    ).toHaveLength(3);
    expect(coercedResult.warnings.some((w) => w.includes("invalid credits 'abc'"))).toBe(
      true
    );

    // 3. Legacy template compatibility (no Mã môn, no Số tín chỉ)
    const legacyResult = parseDemoRows(
      [
        ["Thứ", "Buổi", "Tiết", "Khung giờ", "Môn học", "Nhóm", "Phòng", "Tuần học"],
        ["Thứ 2", "Sáng", "2 - 3", "07:00 - 08:50", "MT1003 - Giải tích 1", "L01", "H6-301", "1-3"],
      ],
      "20261"
    );
    expect(legacyResult.entries).toHaveLength(1);
    expect(legacyResult.entries[0].course_code).toBe("MT1003");
    expect(legacyResult.entries[0].subject_name).toBe("Giải tích 1");
    expect(legacyResult.entries[0].credits).toBe(0);
    expect(legacyResult.warnings).toEqual([]);

    // 4. GET /admin/demo/template.xlsx & updated preview UI assets
    const tplResp = await SELF.fetch("http://example.com/admin/demo/template.xlsx", {
      headers: { Cookie: adminCookie },
    });
    expect(tplResp.status).toBe(200);
    expect(tplResp.headers.get("content-type")).toContain("spreadsheetml.sheet");
    const tplBytes = new Uint8Array(await tplResp.arrayBuffer());
    expect(tplBytes.byteLength).toBeGreaterThan(2000);
    expect(tplBytes[0]).toBe(0x50);
    expect(tplBytes[1]).toBe(0x4b);
    const tplAscii = new TextDecoder("latin1").decode(tplBytes);
    expect(tplAscii).toContain("xl/worksheets/sheet1.xml");

    const dashHtml = await (
      await SELF.fetch("http://example.com/admin", { headers: { Cookie: adminCookie } })
    ).text();
    expect(dashHtml).toContain('data-i18n="demo.colCredits"');

    const portalUiJs = await (
      await SELF.fetch("http://example.com/static/portal_ui.js")
    ).text();
    expect(portalUiJs).toContain('"demo.colCredits"');
    expect(portalUiJs).toContain('"demo.popoverCredits"');

    const adminDemoJs = await (
      await SELF.fetch("http://example.com/static/admin_demo.js")
    ).text();
    expect(adminDemoJs).toContain("const HOUR_END = 22;");
    expect(adminDemoJs).toContain("demo.popoverCredits");
    expect(adminDemoJs).toContain('colspan="9"');
  });
});
