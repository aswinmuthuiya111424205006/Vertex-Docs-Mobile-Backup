import { app } from "./app";
import { env } from "./config/environment";
import { prisma } from "./lib/prisma";
import { ConversionJobService } from "./services/conversion/conversion-job.service";

// Recover any interrupted jobs from previous sessions on server startup
ConversionJobService.recoverStaleJobs().catch((err) => {
  console.warn("[Vertex Docs Backend] Stale job recovery warning:", err);
});

const server = app.listen(env.PORT, "0.0.0.0", () => {
  console.log(`[Vertex Docs Backend] Server listening on http://0.0.0.0:${env.PORT}`);
  console.log(`[Vertex Docs Backend] Health check: http://localhost:${env.PORT}/api/health`);
  console.log(`[Vertex Docs Backend] Environment: ${env.NODE_ENV}`);
});

let isShuttingDown = false;

const gracefulShutdown = async (signal: string) => {
  if (isShuttingDown) return;
  isShuttingDown = true;

  console.log(`\n[Vertex Docs Backend] Received ${signal}. Closing server gracefully...`);

  // Stop accepting new connections
  server.close(async () => {
    console.log("[Vertex Docs Backend] HTTP server closed.");
    try {
      await prisma.$disconnect();
      console.log("[Vertex Docs Backend] Database connection pool closed.");
    } catch (e) {
      console.error("[Vertex Docs Backend] Error disconnecting Prisma:", e);
    }
    process.exit(0);
  });

  // Force termination if graceful drain exceeds 10 seconds
  setTimeout(() => {
    console.error("[Vertex Docs Backend] Could not close connections in time, forcefully shutting down");
    process.exit(1);
  }, 10000).unref();
};

process.on("SIGINT", () => gracefulShutdown("SIGINT"));
process.on("SIGTERM", () => gracefulShutdown("SIGTERM"));
