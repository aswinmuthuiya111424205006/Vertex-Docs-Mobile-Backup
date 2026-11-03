import express, { Application, Request, Response, NextFunction } from "express";
import cors from "cors";
import helmet from "helmet";
import multer from "multer";
import { healthRouter } from "./routes/health.routes";
import { authRouter } from "./routes/auth.routes";
import { documentRouter } from "./routes/document.routes";
import { storageRouter } from "./routes/storage.routes";
import { subscriptionRouter } from "./routes/subscription.routes";
import { env } from "./config/environment";
import { AppError } from "./errors/app-error";

export const app: Application = express();

// Security middlewares
app.use(helmet());

const corsOrigin =
  env.CORS_ORIGIN === "*"
    ? "*"
    : env.CORS_ORIGIN.split(",").map((o) => o.trim());

app.use(
  cors({
    origin: corsOrigin,
    methods: ["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
    allowedHeaders: ["Content-Type", "Authorization"],
  })
);

// Structured request logging (suppressing health checks to avoid log pollution)
app.use((req: Request, res: Response, next: NextFunction) => {
  const start = Date.now();
  res.on("finish", () => {
    const duration = Date.now() - start;
    if (req.path !== "/api/health" && process.env.NODE_ENV !== "test") {
      console.log(
        `[${new Date().toISOString()}] ${req.method} ${req.originalUrl || req.path} -> ${res.statusCode} (${duration}ms)`
      );
    }
  });
  next();
});

// Body parsing
app.use(express.json({ limit: "10mb" }));
app.use(express.urlencoded({ extended: true, limit: "10mb" }));

// Root welcome route
app.get("/", (_req: Request, res: Response) => {
  res.json({
    message: "Vertex Docs Mobile Backend API",
    version: "1.0.0",
    docs: "/api/health",
  });
});

// API Routes
app.use("/api/health", healthRouter);
app.use("/api/auth", authRouter);
app.use("/api/documents", documentRouter);
app.use("/api/storage", storageRouter);
app.use("/api/subscription", subscriptionRouter);

// 404 handler
app.use((_req: Request, res: Response) => {
  res.status(404).json({
    error: "NotFound",
    message: "The requested route does not exist",
  });
});

// Centralized error handler
app.use((err: Error, _req: Request, res: Response, _next: NextFunction) => {
  if (err instanceof AppError) {
    res.status(err.statusCode).json({
      error: err.errorType,
      message: err.message,
    });
    return;
  }

  if (err instanceof multer.MulterError) {
    if (err.code === "LIMIT_FILE_SIZE") {
      res.status(400).json({
        error: "BadRequest",
        message: "File size exceeds the 25MB limit",
      });
      return;
    }
    if (err.code === "LIMIT_FILE_COUNT") {
      res.status(400).json({
        error: "BadRequest",
        message: "Maximum 20 files allowed per merge request",
      });
      return;
    }
    res.status(400).json({
      error: "BadRequest",
      message: err.message || "File upload error",
    });
    return;
  }

  console.error("Unhandled Error:", err);
  res.status(500).json({
    error: "InternalServerError",
    message: process.env.NODE_ENV === "development" ? err.message : "An unexpected error occurred",
  });
});
