import { execFileSync } from "child_process";
import type { Server } from "http";
import path from "path";

const DEFAULT_MIGRATION_TIMEOUT_MS = 120_000;
const DEFAULT_SHUTDOWN_TIMEOUT_MS = 10_000;

export type ExecMigrationFn = (
  command: string,
  args: string[],
  options: {
    cwd: string;
    encoding: BufferEncoding;
    stdio: ["pipe", "pipe", "pipe"];
    timeout: number;
    env?: NodeJS.ProcessEnv;
  }
) => string;

export interface StartupLogger {
  info: (message: string) => void;
  error: (message: string) => void;
}

const defaultLogger: StartupLogger = {
  info: (msg) => console.log(msg),
  error: (msg) => console.error(msg),
};

export interface RunMigrationsOptions {
  cwd?: string;
  timeoutMs?: number;
  execFn?: ExecMigrationFn;
  resolvePrismaCli?: () => string;
  logger?: StartupLogger;
}

export interface ListenableApp {
  listen(port: number, hostname: string, callback?: () => void): Server;
}

export interface StartServerOptions {
  app: ListenableApp;
  port: number;
  nodeEnv: string;
  prismaClient: { $disconnect: () => Promise<void> };
  runMigrations?: () => string | void;
  logger?: StartupLogger;
  exit?: (code: number) => void;
  registerSignals?: boolean;
  shutdownTimeoutMs?: number;
}

/**
 * Executes `prisma migrate deploy` synchronously against the configured database.
 * Rethrows any migration error so startup aborts before accepting HTTP traffic.
 */
export function runDatabaseMigrations(options: RunMigrationsOptions = {}): string {
  const cwd = options.cwd ?? path.resolve(__dirname, "..");
  const timeoutMs = options.timeoutMs ?? DEFAULT_MIGRATION_TIMEOUT_MS;
  const logger = options.logger ?? defaultLogger;
  const resolveCli = options.resolvePrismaCli ?? (() => require.resolve("prisma/build/index.js"));
  const execFn: ExecMigrationFn =
    options.execFn ??
    ((cmd, args, execOpts) => execFileSync(cmd, args, execOpts));

  logger.info("[Vertex Docs Backend] Running database migrations (prisma migrate deploy)...");
  try {
    const prismaCliPath = resolveCli();
    const migrationEnv: NodeJS.ProcessEnv = {
      ...process.env,
      // Ensure Prisma directUrl has a fallback if DIRECT_URL is not separately set.
      DIRECT_URL: process.env.DIRECT_URL || process.env.DATABASE_URL,
    };
    const output = execFn(process.execPath, [prismaCliPath, "migrate", "deploy"], {
      cwd,
      encoding: "utf8",
      stdio: ["pipe", "pipe", "pipe"],
      timeout: timeoutMs,
      env: migrationEnv,
    });
    const trimmed = (output || "").trim();
    if (trimmed) {
      logger.info(`[Vertex Docs Backend] Database migrations result:\n${trimmed}`);
    }
    return trimmed;
  } catch (error: any) {
    logger.error(`[Vertex Docs Backend] Database migration failed: ${error?.message || error}`);
    if (error?.stdout) {
      const out = error.stdout.toString().trim();
      if (out) logger.error(`[Vertex Docs Backend] Migration stdout: ${out}`);
    }
    if (error?.stderr) {
      const errOut = error.stderr.toString().trim();
      if (errOut) logger.error(`[Vertex Docs Backend] Migration stderr: ${errOut}`);
    }
    throw error;
  }
}

/**
 * Authoritative backend startup gate: applies pending Prisma migrations once,
 * prevents binding the HTTP listener if migrations fail, and wires graceful shutdown.
 */
export function startServer(options: StartServerOptions): {
  server: Server;
  shutdown: (signal: string) => Promise<void>;
} {
  const logger = options.logger ?? defaultLogger;
  const exit = options.exit ?? ((code: number) => process.exit(code));
  const runMigrations = options.runMigrations ?? (() => runDatabaseMigrations({ logger }));
  const shutdownTimeoutMs = options.shutdownTimeoutMs ?? DEFAULT_SHUTDOWN_TIMEOUT_MS;

  // Fail closed: run migrations before opening the HTTP listener.
  runMigrations();

  const server = options.app.listen(options.port, "0.0.0.0", () => {
    logger.info(`[Vertex Docs Backend] Server listening on http://0.0.0.0:${options.port}`);
    logger.info(`[Vertex Docs Backend] Health check: http://localhost:${options.port}/api/health`);
    logger.info(`[Vertex Docs Backend] Environment: ${options.nodeEnv}`);
  });

  let isShuttingDown = false;
  const shutdown = async (signal: string): Promise<void> => {
    if (isShuttingDown) return;
    isShuttingDown = true;

    logger.info(`\n[Vertex Docs Backend] Received ${signal}. Closing server gracefully...`);

    const forceTimer = setTimeout(() => {
      logger.error("[Vertex Docs Backend] Could not close connections in time, forcefully shutting down");
      exit(1);
    }, shutdownTimeoutMs);
    forceTimer.unref();

    await new Promise<void>((resolve) => {
      server.close(async () => {
        clearTimeout(forceTimer);
        logger.info("[Vertex Docs Backend] HTTP server closed.");
        try {
          await options.prismaClient.$disconnect();
          logger.info("[Vertex Docs Backend] Database connection pool closed.");
        } catch (e) {
          logger.error(`[Vertex Docs Backend] Error disconnecting Prisma: ${e}`);
        }
        exit(0);
        resolve();
      });
    });
  };

  if (options.registerSignals !== false) {
    process.on("SIGINT", () => void shutdown("SIGINT"));
    process.on("SIGTERM", () => void shutdown("SIGTERM"));
  }

  return { server, shutdown };
}
