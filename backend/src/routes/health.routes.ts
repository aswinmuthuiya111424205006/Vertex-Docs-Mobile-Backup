import { Router, Request, Response } from "express";
import { prisma } from "../lib/prisma";
import { S3Service } from "../services/s3.service";
import { ConversionJobService } from "../services/conversion/conversion-job.service";

export const healthRouter = Router();

/**
 * 1. GET /api/health
 * Comprehensive production health and telemetry inspection.
 */
healthRouter.get("/", async (_req: Request, res: Response) => {
  let dbStatus = "unknown";
  let dbLatencyMs = -1;
  const startDb = Date.now();
  try {
    await prisma.$queryRaw`SELECT 1`;
    dbStatus = "connected";
    dbLatencyMs = Date.now() - startDb;
  } catch (error) {
    dbStatus = "disconnected";
  }

  const memoryUsage = process.memoryUsage();
  const queueStats = ConversionJobService.getStats();

  const isHealthy = dbStatus === "connected";

  res.status(isHealthy ? 200 : 503).json({
    status: isHealthy ? "healthy" : "degraded",
    service: "vertex-docs-backend",
    version: "1.0.0",
    environment: process.env.NODE_ENV || "development",
    timestamp: new Date().toISOString(),
    uptimeSeconds: Math.floor(process.uptime()),
    database: {
      status: dbStatus,
      latencyMs: dbLatencyMs,
    },
    cloudStorage: S3Service.getStatus(),
    conversionQueue: queueStats,
    system: {
      nodeVersion: process.version,
      platform: process.platform,
      memory: {
        rssMb: Math.round((memoryUsage.rss / 1024 / 1024) * 100) / 100,
        heapUsedMb: Math.round((memoryUsage.heapUsed / 1024 / 1024) * 100) / 100,
        heapTotalMb: Math.round((memoryUsage.heapTotal / 1024 / 1024) * 100) / 100,
      },
    },
  });
});

/**
 * 2. GET /api/health/live
 * Shallow liveness probe for Kubernetes / Container orchestrators.
 */
healthRouter.get("/live", (_req: Request, res: Response) => {
  res.status(200).json({ status: "alive", timestamp: new Date().toISOString() });
});

/**
 * 3. GET /api/health/ready
 * Deep readiness probe confirming external dependencies (database) are ready for traffic.
 */
healthRouter.get("/ready", async (_req: Request, res: Response) => {
  try {
    await prisma.$queryRaw`SELECT 1`;
    res.status(200).json({
      status: "ready",
      database: "connected",
      timestamp: new Date().toISOString(),
    });
  } catch (error) {
    res.status(503).json({
      status: "unready",
      database: "disconnected",
      timestamp: new Date().toISOString(),
    });
  }
});
