import { fileURLToPath } from "node:url";
import {
  defineWorkersConfig,
  readD1Migrations,
} from "@cloudflare/vitest-pool-workers/config";

export default defineWorkersConfig(async () => {
  const migrationsPath = fileURLToPath(new URL("./migrations", import.meta.url));
  const migrations = await readD1Migrations(migrationsPath);

  return {
    resolve: {
      alias: {
        tslib: fileURLToPath(
          new URL("./node_modules/tslib/tslib.es6.mjs", import.meta.url)
        ),
      },
    },
    test: {
      poolOptions: {
        workers: {
          wrangler: { configPath: "./wrangler.jsonc" },
          miniflare: {
            bindings: {
              TEST_MIGRATIONS: migrations,
              JWT_SECRET: "test-jwt-secret-for-vitest-1234567890",
              HCMUT_ENCRYPTION_KEY: "test-hcmut-enc-key-1234567890",
              ADMIN_EMAIL: "admin@schedule.local",
              ADMIN_PASSWORD: "AdminTestPassword@123",
              ACCESS_TOKEN_EXPIRE_MINUTES: "43200",
            },
          },
        },
      },
    },
  };
});
