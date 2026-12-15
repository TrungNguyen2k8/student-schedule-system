import { Hono } from "hono";
import { cors } from "hono/cors";
import { HTTPException } from "hono/http-exception";
import { adminRoutes } from "./routes/admin";
import { authRoutes } from "./routes/auth";
import { scheduleRoutes } from "./routes/schedules";
import { getAndroidCertFingerprints, seedInitialAdmin } from "./security";
import { ADMIN_CSS, ADMIN_DEMO_JS, PORTAL_UI_JS } from "./static_assets";
import type { AppEnv } from "./types";

const app = new Hono<AppEnv>();

app.use(
  "*",
  cors({
    origin: "*",
    allowMethods: ["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
    allowHeaders: ["Authorization", "Content-Type", "ngrok-skip-browser-warning"],
    credentials: true,
  })
);

app.use("*", async (c, next) => {
  const path = new URL(c.req.url).pathname;
  if (path !== "/health" && !path.startsWith("/static/") && path !== "/.well-known/assetlinks.json") {
    await seedInitialAdmin(c.env);
  }
  await next();
});

app.get("/health", (c) => c.json({ status: "ok" }, 200));

app.get("/.well-known/assetlinks.json", (c) => {
  const fingerprints = getAndroidCertFingerprints(c.env);
  return c.json(
    [
      {
        relation: [
          "delegate_permission/common.handle_all_urls",
          "delegate_permission/common.get_login_creds",
        ],
        target: {
          namespace: "android_app",
          package_name: "com.student.schedule",
          sha256_cert_fingerprints: fingerprints,
        },
      },
    ],
    200,
    {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "public, max-age=3600",
    }
  );
});

app.get("/static/admin.css", (c) =>
  c.text(ADMIN_CSS, 200, {
    "Content-Type": "text/css; charset=utf-8",
    "Cache-Control": "public, max-age=3600",
  })
);

app.get("/static/portal_ui.js", (c) =>
  c.text(PORTAL_UI_JS, 200, {
    "Content-Type": "application/javascript; charset=utf-8",
    "Cache-Control": "public, max-age=3600",
  })
);

app.get("/static/admin_demo.js", (c) =>
  c.text(ADMIN_DEMO_JS, 200, {
    "Content-Type": "application/javascript; charset=utf-8",
    "Cache-Control": "public, max-age=3600",
  })
);

app.route("/api/auth", authRoutes);
app.route("/api/schedules", scheduleRoutes);
app.route("/", adminRoutes);

app.notFound((c) => c.json({ detail: "Not found" }, 404));

app.onError((err, c) => {
  if (err instanceof HTTPException) {
    return c.json({ detail: err.message || "Request error" }, err.status);
  }
  console.error("Unhandled worker error:", err);
  return c.json({ detail: "Internal server error" }, 500);
});

export default app;
