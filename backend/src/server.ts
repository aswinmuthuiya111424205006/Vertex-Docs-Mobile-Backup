import { app } from "./app";
import { env } from "./config/environment";
import { prisma } from "./lib/prisma";

const server = app.listen(env.PORT, "0.0.0.0", () => {
  console.log(`[Vertex Docs Backend] Server listening on http://0.0.0.0:${env.PORT}`);
  console.log(`[Vertex Docs Backend] Health check: http://localhost:${env.PORT}/api/health`);
  console.log(`[Vertex Docs Backend] Environment: ${env.NODE_ENV}`);
});

const gracefulShutdown = async (signal: string) => {
  console.log(`\n[Vertex Docs Backend] Received ${signal}. Closing server...`);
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
};

process.on("SIGINT", () => gracefulShutdown("SIGINT"));
process.on("SIGTERM", () => gracefulShutdown("SIGTERM"));
