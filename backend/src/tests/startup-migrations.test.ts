import { spawnSync } from "child_process";
import fs from "fs";
import http from "http";
import path from "path";
import { app } from "../app";
import { prisma } from "../lib/prisma";
import { runDatabaseMigrations, startServer, StartupLogger } from "../startup";

function assert(condition: boolean, message: string): void {
  if (!condition) {
    throw new Error(`Assertion failed: ${message}`);
  }
}

function createCapturingLogger(): {
  logger: StartupLogger;
  infoLogs: string[];
  errorLogs: string[];
} {
  const infoLogs: string[] = [];
  const errorLogs: string[] = [];
  return {
    logger: {
      info: (msg) => infoLogs.push(msg),
      error: (msg) => errorLogs.push(msg),
    },
    infoLogs,
    errorLogs,
  };
}

async function runStartupMigrationTests() {
  console.log("=================================================");
  console.log("  JM Vertex Docs — Startup & Migration Tests");
  console.log("=================================================\n");

  let passed = 0;
  let failed = 0;

  async function runCase(name: string, fn: () => Promise<void> | void) {
    try {
      await fn();
      passed++;
      console.log(`  [PASS] ${name}`);
    } catch (err: any) {
      failed++;
      console.error(`  [FAIL] ${name}: ${err?.message || err}`);
    }
  }

  try {
    await runCase("1. runDatabaseMigrations executes prisma migrate deploy once with expected args", () => {
      const { logger, infoLogs } = createCapturingLogger();
      const calls: Array<{ cmd: string; args: string[]; cwd: string }> = [];

      const result = runDatabaseMigrations({
        cwd: "/tmp/backend",
        resolvePrismaCli: () => "/tmp/prisma/build/index.js",
        execFn: (cmd, args, opts) => {
          calls.push({ cmd, args, cwd: opts.cwd });
          return "19 migrations found in prisma/migrations\nNo pending migrations to apply.\n";
        },
        logger,
      });

      assert(calls.length === 1, `Expected 1 migration execution, got ${calls.length}`);
      assert(calls[0].cmd === process.execPath, `Expected node executable, got ${calls[0].cmd}`);
      assert(
        calls[0].args.join(" ") === "/tmp/prisma/build/index.js migrate deploy",
        `Unexpected prisma CLI args: ${calls[0].args.join(" ")}`
      );
      assert(calls[0].cwd === "/tmp/backend", `Unexpected cwd: ${calls[0].cwd}`);
      assert(result.includes("No pending migrations"), "Expected trimmed migration output");
      assert(infoLogs.some((m) => m.includes("Database migrations result")), "Expected info log output");
    });

    await runCase("2. runDatabaseMigrations logs stdout/stderr and rethrows on migration failure", () => {
      const { logger, errorLogs } = createCapturingLogger();
      let threw = false;

      try {
        runDatabaseMigrations({
          resolvePrismaCli: () => "/tmp/prisma/build/index.js",
          execFn: () => {
            const err: any = new Error("Command failed with exit code 1");
            err.stdout = "Migration script failed stdout";
            err.stderr = "P1001: Can't reach database server";
            throw err;
          },
          logger,
        });
      } catch (err: any) {
        threw = err.message.includes("exit code 1");
      }

      assert(threw, "Expected migration failure error to be rethrown");
      assert(
        errorLogs.some((m) => m.includes("Database migration failed")),
        "Expected migration failure error log"
      );
      assert(
        errorLogs.some((m) => m.includes("Migration stdout:")),
        "Expected captured migration stdout error log"
      );
      assert(
        errorLogs.some((m) => m.includes("P1001: Can't reach database server")),
        "Expected captured migration stderr error log"
      );
    });

    await runCase("3. startServer refuses to bind HTTP port when migration fails", () => {
      const { logger } = createCapturingLogger();
      let listenCalls = 0;
      let threw = false;

      const fakeApp = {
        listen: () => {
          listenCalls++;
          return {} as http.Server;
        },
      };

      try {
        startServer({
          app: fakeApp,
          port: 0,
          nodeEnv: "test",
          prismaClient: { $disconnect: async () => {} },
          runMigrations: () => {
            throw new Error("Simulated migration error");
          },
          registerSignals: false,
          logger,
        });
      } catch (err: any) {
        threw = err.message === "Simulated migration error";
      }

      assert(threw, "Expected startServer to throw when migration fails");
      assert(listenCalls === 0, `Expected app.listen not to be called, got ${listenCalls} calls`);
    });

    await runCase("4. startServer runs migration strictly before listen and handles graceful shutdown", async () => {
      const { logger } = createCapturingLogger();
      const events: string[] = [];
      let exitCode: number | null = null;
      let closed = false;
      let disconnected = false;

      const fakeServer = {
        close: (cb?: () => void) => {
          closed = true;
          if (cb) cb();
          return fakeServer;
        },
      } as unknown as http.Server;

      const { shutdown } = startServer({
        app: {
          listen: (_port, _host, cb) => {
            events.push("listen");
            if (cb) cb();
            return fakeServer;
          },
        },
        port: 0,
        nodeEnv: "test",
        prismaClient: {
          $disconnect: async () => {
            disconnected = true;
            events.push("disconnect");
          },
        },
        runMigrations: () => {
          events.push("migrate");
        },
        exit: (code) => {
          exitCode = code;
          events.push(`exit:${code}`);
        },
        registerSignals: false,
        logger,
      });

      assert(events[0] === "migrate" && events[1] === "listen", `Unexpected startup order: ${events.join(",")}`);
      await shutdown("SIGTERM");
      assert(closed, "Expected HTTP server close to be called on shutdown");
      assert(disconnected, "Expected Prisma disconnect on shutdown");
      assert(exitCode === 0, `Expected exit code 0 after graceful shutdown, got ${exitCode}`);
    });

    await runCase("5. Package scripts and Dockerfile converge on single dist/server.js entry path", () => {
      const backendRoot = path.resolve(__dirname, "../..");
      const pkg = JSON.parse(fs.readFileSync(path.join(backendRoot, "package.json"), "utf8"));
      const dockerfile = fs.readFileSync(path.join(backendRoot, "Dockerfile"), "utf8");

      assert(
        pkg.scripts?.start === "node dist/server.js",
        `Expected scripts.start === "node dist/server.js", got "${pkg.scripts?.start}"`
      );
      assert(
        dockerfile.includes('CMD ["node", "dist/server.js"]'),
        "Expected Dockerfile to run node dist/server.js"
      );
    });

    await runCase("6. Compiled/runtime server.ts subprocess aborts before listening on unreachable DB", () => {
      const backendRoot = path.resolve(__dirname, "../..");
      const distServer = path.join(backendRoot, "dist", "server.js");
      const entryArgs = fs.existsSync(distServer)
        ? [distServer]
        : [require.resolve("tsx/cli"), path.join(backendRoot, "src", "server.ts")];

      const result = spawnSync(process.execPath, entryArgs, {
        cwd: backendRoot,
        encoding: "utf8",
        timeout: 20_000,
        env: {
          ...process.env,
          PORT: "59998",
          DATABASE_URL: "postgresql://invalid:invalid@127.0.0.1:59999/vertex_docs_unreachable",
          DIRECT_URL: "postgresql://invalid:invalid@127.0.0.1:59999/vertex_docs_unreachable",
        },
      });

      assert(result.status !== 0, `Expected non-zero exit code on migration failure, got ${result.status}`);
      const combinedOutput = `${result.stdout || ""}\n${result.stderr || ""}`;
      assert(
        combinedOutput.includes("Fatal startup error during database migration"),
        `Expected fatal startup error message, got:\n${combinedOutput}`
      );
      assert(
        !combinedOutput.includes("Server listening on"),
        "Server must not bind HTTP listener after migration failure"
      );
    });

    await runCase("7. Successful startup runs real local migration once and preserves health endpoints", async () => {
      const { logger } = createCapturingLogger();
      let migrationInvocations = 0;

      const { server } = startServer({
        app,
        port: 0,
        nodeEnv: "test",
        prismaClient: prisma,
        runMigrations: () => {
          migrationInvocations++;
          return runDatabaseMigrations({ logger });
        },
        registerSignals: false,
        logger,
      });

      try {
        await new Promise<void>((resolve) => {
          if (server.listening) return resolve();
          server.once("listening", resolve);
        });

        const address = server.address() as { port: number };
        const baseUrl = `http://127.0.0.1:${address.port}/api`;

        assert(migrationInvocations === 1, `Expected 1 migration run, got ${migrationInvocations}`);

        const [healthRes, liveRes, readyRes] = await Promise.all([
          fetch(`${baseUrl}/health`),
          fetch(`${baseUrl}/health/live`),
          fetch(`${baseUrl}/health/ready`),
        ]);

        assert(healthRes.status === 200, `GET /api/health expected 200, got ${healthRes.status}`);
        const healthBody = (await healthRes.json()) as {
          status?: string;
          database?: string;
          databaseReady?: boolean;
          migrationsApplied?: number;
        };
        assert(healthBody.status === "healthy", `Unexpected health status: ${healthBody.status}`);
        assert(healthBody.database === "connected", `Unexpected database status: ${healthBody.database}`);
        assert(healthBody.databaseReady === true, "Expected databaseReady === true");
        assert((healthBody.migrationsApplied ?? 0) >= 19, `Expected >= 19 migrations applied, got ${healthBody.migrationsApplied}`);

        assert(liveRes.status === 200, `GET /api/health/live expected 200, got ${liveRes.status}`);
        const liveBody = (await liveRes.json()) as { status?: string };
        assert(liveBody.status === "alive", `Unexpected live status: ${liveBody.status}`);

        assert(readyRes.status === 200, `GET /api/health/ready expected 200, got ${readyRes.status}`);
        const readyBody = (await readyRes.json()) as { ready?: boolean };
        assert(readyBody.ready === true, "Expected ready === true");
      } finally {
        await new Promise<void>((resolve) => server.close(() => resolve()));
      }
    });
  } finally {
    await prisma.$disconnect();
  }

  console.log(`\nSummary: ${passed} passed, ${failed} failed`);
  if (failed > 0) process.exit(1);
}

runStartupMigrationTests();
