import { Router, Request, Response } from "express";
import { prisma } from "../lib/prisma";
import { S3Service } from "../services/s3.service";

export const healthRouter = Router();

healthRouter.get("/", async (_req: Request, res: Response) => {
  let dbStatus = "unknown";
  try {
    // Quick probe to ensure the database connection is alive
    await prisma.$queryRaw`SELECT 1`;
    dbStatus = "connected";
  } catch (error) {
    dbStatus = "disconnected";
  }

  res.status(dbStatus === "connected" ? 200 : 503).json({
    status: dbStatus === "connected" ? "healthy" : "degraded",
    service: "vertex-docs-backend",
    timestamp: new Date().toISOString(),
    uptimeSeconds: Math.floor(process.uptime()),
    database: dbStatus,
    cloudStorage: S3Service.getStatus(),
  });
});
