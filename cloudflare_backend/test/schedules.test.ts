/// <reference types="@cloudflare/vitest-pool-workers" />
import { applyD1Migrations, env, SELF, type D1Migration } from "cloudflare:test";
import { beforeEach, describe, expect, it } from "vitest";
import { EXAM_COLOR_HEX } from "../src/colors";
import type { Env, ScheduleOut, ScheduleRow } from "../src/types";

type TestEnv = Env & { TEST_MIGRATIONS: D1Migration[] };
const testEnv = env as unknown as TestEnv;

async function registerUser(email: string, username: string) {
  const resp = await SELF.fetch("http://example.com/api/auth/register", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      email,
      username,
      password: "Password@123",
    }),
  });
  expect(resp.status).toBe(201);
  const body = (await resp.json()) as {
    access_token: string;
    user: { id: number; email: string; schedule_version: number };
  };
  return body;
}

async function loginAdmin() {
  const resp = await SELF.fetch("http://example.com/api/auth/login", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      identifier: testEnv.ADMIN_EMAIL,
      password: testEnv.ADMIN_PASSWORD,
    }),
  });
  expect(resp.status).toBe(200);
  const body = (await resp.json()) as {
    access_token: string;
    user: { id: number; email: string; role: string; schedule_version: number };
  };
  return body;
}

describe("Schedules CRUD, Sync, Demo Merge & Isolation", () => {
  beforeEach(async () => {
    await applyD1Migrations(testEnv.DB, testEnv.TEST_MIGRATIONS);
  });

  it("supports full CRUD, week removal with soft-delete on last week, and forces #D32F2F for exams", async () => {
    const { access_token: token } = await registerUser(
      "crud@hcmut.edu.vn",
      "crud_user"
    );
    const headers = {
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
    };

    // POST class schedule
    const createClassResp = await SELF.fetch("http://example.com/api/schedules", {
      method: "POST",
      headers,
      body: JSON.stringify({
        semester: "20261",
        course_code: "CO2003",
        subject_name: "Data Structures",
        room: "H6-301",
        campus: "BK-CS2",
        group_section: "L01",
        instructor: "Dr. Nguyen",
        instructor_email: "nguyen@hcmut.edu.vn",
        credits: 4,
        iso_weekday: 1,
        period_range: "2 - 3",
        start_time: "07:00",
        end_time: "08:50",
        specific_weeks: [35, 36],
        color_hex: "#2563EB",
        reminder_lead_minutes: 30,
        reminder_escalation_minutes: 15,
      }),
    });
    expect(createClassResp.status).toBe(201);
    const createdClass = (await createClassResp.json()) as ScheduleOut;
    expect(createdClass.course_code).toBe("CO2003");
    expect(createdClass.color_hex).toBe("#2563EB");
    expect(createdClass.specific_weeks).toEqual([35, 36]);
    expect(createdClass.instructor_email).toBe("nguyen@hcmut.edu.vn");
    expect(createdClass.reminder_escalation_minutes).toBe(15);
    expect(createdClass.reminder_enabled).toBe(true);
    expect(createdClass.is_deleted).toBe(false);

    // POST exam schedule -> color forced to #D32F2F even if another color passed
    const createExamResp = await SELF.fetch("http://example.com/api/schedules", {
      method: "POST",
      headers,
      body: JSON.stringify({
        event_type: "exam",
        exam_type: "GK",
        exact_date: "2026-10-12",
        semester: "20261",
        course_code: "CO2003",
        subject_name: "Data Structures",
        room: "H6-302",
        iso_weekday: 1,
        start_time: "09:00",
        end_time: "10:00",
        specific_weeks: [41],
        color_hex: "#16A34A",
      }),
    });
    expect(createExamResp.status).toBe(201);
    const createdExam = (await createExamResp.json()) as ScheduleOut;
    expect(createdExam.event_type).toBe("exam");
    expect(createdExam.color_hex).toBe(EXAM_COLOR_HEX);
    expect(createdExam.color_hex).toBe("#D32F2F");

    // GET /api/schedules returns both active schedules + bumped version (1 -> 3)
    const listResp = await SELF.fetch("http://example.com/api/schedules", {
      headers: { Authorization: `Bearer ${token}` },
    });
    expect(listResp.status).toBe(200);
    const listBody = (await listResp.json()) as {
      schedule_version: number;
      schedules: ScheduleOut[];
    };
    expect(listBody.schedule_version).toBe(3);
    expect(listBody.schedules).toHaveLength(2);

    // PATCH class schedule
    const patchResp = await SELF.fetch(
      `http://example.com/api/schedules/${createdClass.id}`,
      {
        method: "PATCH",
        headers,
        body: JSON.stringify({
          room: "H6-405",
          instructor_email: "prof.nguyen@hcmut.edu.vn",
          reminder_escalation_minutes: 25,
        }),
      }
    );
    expect(patchResp.status).toBe(200);
    const patched = (await patchResp.json()) as ScheduleOut;
    expect(patched.room).toBe("H6-405");
    expect(patched.instructor_email).toBe("prof.nguyen@hcmut.edu.vn");
    expect(patched.reminder_escalation_minutes).toBe(25);

    // PATCH exam color attempt -> still forced to #D32F2F
    const patchExamResp = await SELF.fetch(
      `http://example.com/api/schedules/${createdExam.id}`,
      {
        method: "PATCH",
        headers,
        body: JSON.stringify({ color_hex: "#0284C7" }),
      }
    );
    expect(patchExamResp.status).toBe(200);
    expect(((await patchExamResp.json()) as ScheduleOut).color_hex).toBe("#D32F2F");

    // DELETE /:id/weeks/:week removes week 35, keeps week 36 (is_deleted stays false)
    const delWeek1Resp = await SELF.fetch(
      `http://example.com/api/schedules/${createdClass.id}/weeks/35`,
      {
        method: "DELETE",
        headers: { Authorization: `Bearer ${token}` },
      }
    );
    expect(delWeek1Resp.status).toBe(200);
    const afterWeek1 = (await delWeek1Resp.json()) as ScheduleOut;
    expect(afterWeek1.specific_weeks).toEqual([36]);
    expect(afterWeek1.is_deleted).toBe(false);

    // DELETE /:id/weeks/:week on last week (36) soft-deletes the schedule
    const delLastWeekResp = await SELF.fetch(
      `http://example.com/api/schedules/${createdClass.id}/weeks/36`,
      {
        method: "DELETE",
        headers: { Authorization: `Bearer ${token}` },
      }
    );
    expect(delLastWeekResp.status).toBe(200);
    const afterLastWeek = (await delLastWeekResp.json()) as ScheduleOut;
    expect(afterLastWeek.specific_weeks).toEqual([]);
    expect(afterLastWeek.is_deleted).toBe(true);

    // DELETE /:id soft-deletes the remaining exam
    const delExamResp = await SELF.fetch(
      `http://example.com/api/schedules/${createdExam.id}`,
      {
        method: "DELETE",
        headers: { Authorization: `Bearer ${token}` },
      }
    );
    expect(delExamResp.status).toBe(200);
    const delExamBody = (await delExamResp.json()) as {
      deleted: boolean;
      schedule_version: number;
    };
    expect(delExamBody.deleted).toBe(true);
    expect(delExamBody.schedule_version).toBe(8);

    // Active list is now empty
    const finalList = await SELF.fetch("http://example.com/api/schedules", {
      headers: { Authorization: `Bearer ${token}` },
    });
    expect(finalList.status).toBe(200);
    expect(((await finalList.json()) as { schedules: ScheduleOut[] }).schedules).toEqual([]);
  });

  it("handles offline /api/schedules/sync dirty upsert/delete and schedule_version delta", async () => {
    const reg = await registerUser("sync@hcmut.edu.vn", "sync_user");
    const headers = {
      Authorization: `Bearer ${reg.access_token}`,
      "Content-Type": "application/json",
    };
    const initialVersion = reg.user.schedule_version;

    // 1. Clean sync at current version -> changed: false, schedules: null
    const cleanResp = await SELF.fetch("http://example.com/api/schedules/sync", {
      method: "POST",
      headers,
      body: JSON.stringify({
        client_schedule_version: initialVersion,
        run_mybk_scrape: false,
        dirty_changes: [],
      }),
    });
    expect(cleanResp.status).toBe(200);
    const cleanBody = (await cleanResp.json()) as {
      changed: boolean;
      schedules: ScheduleOut[] | null;
      schedule_version: number;
    };
    expect(cleanBody.changed).toBe(false);
    expect(cleanBody.schedules).toBeNull();
    expect(cleanBody.schedule_version).toBe(initialVersion);

    // 2. Dirty upsert -> creates schedule, bumps version, returns schedules
    const courseId = "11111111-1111-4111-8111-111111111111";
    const upsertResp = await SELF.fetch("http://example.com/api/schedules/sync", {
      method: "POST",
      headers,
      body: JSON.stringify({
        client_schedule_version: initialVersion,
        run_mybk_scrape: false,
        dirty_changes: [
          {
            id: courseId,
            action: "upsert",
            data: {
              source: "manual",
              semester: "20261",
              course_code: "CS101",
              subject_name: "Intro CS",
              room: "H1-102",
              iso_weekday: 2,
              start_time: "07:00",
              end_time: "08:50",
              specific_weeks: [35, 36, 37],
              reminder_lead_minutes: 45,
              reminder_escalation_minutes: 20,
            },
          },
        ],
      }),
    });
    expect(upsertResp.status).toBe(200);
    const upsertBody = (await upsertResp.json()) as {
      changed: boolean;
      schedule_version: number;
      schedules: ScheduleOut[];
    };
    expect(upsertBody.changed).toBe(true);
    expect(upsertBody.schedule_version).toBe(initialVersion + 1);
    expect(upsertBody.schedules).toHaveLength(1);
    expect(upsertBody.schedules[0].id).toBe(courseId);
    expect(upsertBody.schedules[0].reminder_lead_minutes).toBe(45);
    expect(upsertBody.schedules[0].reminder_escalation_minutes).toBe(20);

    const v2 = upsertBody.schedule_version;

    // 3. Stale client_schedule_version -> changed: true returns full schedules
    const staleResp = await SELF.fetch("http://example.com/api/schedules/sync", {
      method: "POST",
      headers,
      body: JSON.stringify({
        client_schedule_version: initialVersion,
        run_mybk_scrape: false,
        dirty_changes: [],
      }),
    });
    expect(staleResp.status).toBe(200);
    const staleBody = (await staleResp.json()) as {
      changed: boolean;
      schedules: ScheduleOut[];
    };
    expect(staleBody.changed).toBe(true);
    expect(staleBody.schedules).toHaveLength(1);

    // 4. Dirty delete -> soft-deletes row, bumps version, returns empty schedules
    const delResp = await SELF.fetch("http://example.com/api/schedules/sync", {
      method: "POST",
      headers,
      body: JSON.stringify({
        client_schedule_version: v2,
        run_mybk_scrape: false,
        dirty_changes: [{ id: courseId, action: "delete" }],
      }),
    });
    expect(delResp.status).toBe(200);
    const delBody = (await delResp.json()) as {
      changed: boolean;
      schedule_version: number;
      schedules: ScheduleOut[];
    };
    expect(delBody.changed).toBe(true);
    expect(delBody.schedule_version).toBe(v2 + 1);
    expect(delBody.schedules).toEqual([]);
  });

  it("merges demo_schedules and web_import per user when demo_enabled=1, isolates users, and ignores demo-* in dirty_changes", async () => {
    const admin = await loginAdmin();
    const student = await registerUser("iso_student@hcmut.edu.vn", "iso_student");

    const adminHeaders = {
      Authorization: `Bearer ${admin.access_token}`,
      "Content-Type": "application/json",
    };
    const studentHeaders = {
      Authorization: `Bearer ${student.access_token}`,
      "Content-Type": "application/json",
    };

    // Seed 1 real admin schedule + 1 demo_schedules row + enable demo for admin
    const realResp = await SELF.fetch("http://example.com/api/schedules", {
      method: "POST",
      headers: adminHeaders,
      body: JSON.stringify({
        semester: "20262",
        course_code: "ADM101",
        subject_name: "Real Admin Course",
        iso_weekday: 1,
        start_time: "07:00",
        end_time: "08:50",
        specific_weeks: [1, 2],
      }),
    });
    expect(realResp.status).toBe(201);

    const confirmResp = await SELF.fetch(
      "http://example.com/admin/demo/confirm",
      {
        method: "POST",
        headers: adminHeaders,
        body: JSON.stringify({
          semester: "20262",
          filename: "demo.xlsx",
          entries: [
            {
              semester: "20262",
              course_code: "MT1003",
              subject_name: "Giai tich 1",
              room: "H6-301",
              iso_weekday: 2,
              start_time: "07:00",
              end_time: "08:50",
              specific_weeks: [1, 2, 3],
              color_hex: "#2563EB",
            },
          ],
        }),
      }
    );
    expect(confirmResp.status).toBe(200);
    const confirmBody = (await confirmResp.json()) as {
      demo_enabled: boolean;
      schedule_version: number;
    };
    expect(confirmBody.demo_enabled).toBe(true);
    const versionAfterConfirm = confirmBody.schedule_version;

    // Admin GET /api/schedules returns real + demo
    const adminListResp = await SELF.fetch("http://example.com/api/schedules", {
      headers: { Authorization: `Bearer ${admin.access_token}` },
    });
    expect(adminListResp.status).toBe(200);
    const adminItems = (
      (await adminListResp.json()) as { schedules: ScheduleOut[] }
    ).schedules;
    expect(adminItems).toHaveLength(2);
    const demoItem = adminItems.find((s) => s.source === "demo");
    expect(demoItem).toBeDefined();
    expect(demoItem!.id.startsWith("demo-")).toBe(true);
    expect(demoItem!.reminder_enabled).toBe(false);

    // User isolation: student does NOT see admin's demo_schedules even if demo_enabled=1
    await testEnv.DB.prepare("UPDATE users SET demo_enabled = 1 WHERE id = ?")
      .bind(student.user.id)
      .run();
    const studentListResp = await SELF.fetch("http://example.com/api/schedules", {
      headers: { Authorization: `Bearer ${student.access_token}` },
    });
    expect(studentListResp.status).toBe(200);
    const studentItems = (
      (await studentListResp.json()) as { schedules: ScheduleOut[] }
    ).schedules;
    expect(studentItems).toEqual([]);

    // Student saves their OWN web_import schedule (show_demo_badge: false) -> visible when demo_enabled=1, hidden when 0
    const studentConfirmResp = await SELF.fetch(
      "http://example.com/admin/demo/confirm",
      {
        method: "POST",
        headers: studentHeaders,
        body: JSON.stringify({
          semester: "20262",
          filename: "student.xlsx",
          show_demo_badge: false,
          entries: [
            {
              semester: "20262",
              course_code: "CO2013",
              subject_name: "Database Systems",
              room: "H6-201",
              iso_weekday: 3,
              start_time: "09:00",
              end_time: "10:50",
              specific_weeks: [1, 2],
              color_hex: "#16A34A",
            },
          ],
        }),
      }
    );
    expect(studentConfirmResp.status).toBe(200);

    const studentWithImportResp = await SELF.fetch(
      "http://example.com/api/schedules",
      { headers: { Authorization: `Bearer ${student.access_token}` } }
    );
    const studentWithImport = (
      (await studentWithImportResp.json()) as { schedules: ScheduleOut[] }
    ).schedules;
    expect(studentWithImport).toHaveLength(1);
    expect(studentWithImport[0].source).toBe("web_import");
    expect(studentWithImport[0].reminder_enabled).toBe(true);

    // Toggle student demo OFF -> web_import hidden from /api/schedules
    await SELF.fetch("http://example.com/admin/demo/toggle", {
      method: "POST",
      headers: studentHeaders,
      body: JSON.stringify({ enabled: false }),
    });
    const studentAfterOffResp = await SELF.fetch(
      "http://example.com/api/schedules",
      { headers: { Authorization: `Bearer ${student.access_token}` } }
    );
    expect(
      ((await studentAfterOffResp.json()) as { schedules: ScheduleOut[] }).schedules
    ).toEqual([]);

    const studentSyncResp = await SELF.fetch(
      "http://example.com/api/schedules/sync",
      {
        method: "POST",
        headers: studentHeaders,
        body: JSON.stringify({
          client_schedule_version: 0,
          run_mybk_scrape: false,
          dirty_changes: [],
        }),
      }
    );
    expect(studentSyncResp.status).toBe(200);
    expect(
      ((await studentSyncResp.json()) as { schedules: ScheduleOut[] }).schedules
    ).toEqual([]);

    // /api/schedules/sync ignores dirty_changes with demo-* id or source="demo"
    const dirtyDemoSync = await SELF.fetch(
      "http://example.com/api/schedules/sync",
      {
        method: "POST",
        headers: adminHeaders,
        body: JSON.stringify({
          client_schedule_version: versionAfterConfirm,
          run_mybk_scrape: false,
          dirty_changes: [
            { id: demoItem!.id, action: "delete" },
            {
              id: "injected-demo-id",
              action: "upsert",
              data: {
                source: "demo",
                semester: "20262",
                course_code: "FAKE101",
                subject_name: "Injected Demo",
                iso_weekday: 1,
                start_time: "07:00",
                end_time: "08:50",
                specific_weeks: [1],
              },
            },
          ],
        }),
      }
    );
    expect(dirtyDemoSync.status).toBe(200);
    const dirtyDemoBody = (await dirtyDemoSync.json()) as {
      changed: boolean;
      schedule_version: number;
    };
    expect(dirtyDemoBody.changed).toBe(false);
    expect(dirtyDemoBody.schedule_version).toBe(versionAfterConfirm);

    const injectedRow = await testEnv.DB.prepare(
      "SELECT * FROM schedules WHERE id = ?"
    )
      .bind("injected-demo-id")
      .first<ScheduleRow>();
    expect(injectedRow).toBeNull();
  });
});
