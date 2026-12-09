import { app } from "./app";
import { env } from "./config/environment";
import { prisma } from "./lib/prisma";
import { startServer } from "./startup";

try {
  startServer({
    app,
    port: env.PORT,
    nodeEnv: env.NODE_ENV,
    prismaClient: prisma,
  });
} catch (error: any) {
  console.error(
    "[Vertex Docs Backend] Fatal startup error during database migration. Refusing to accept traffic.",
    error?.message || error
  );
  process.exit(1);
}
