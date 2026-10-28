import express, { Application, Request, Response, NextFunction } from "express";
import cors from "cors";
import helmet from "helmet";
import { healthRouter } from "./routes/health.routes";

export const app: Application = express();

// Security middlewares
app.use(helmet());
app.use(
  cors({
    origin: "*", // Adjust to specific origins in production
    methods: ["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
    allowedHeaders: ["Content-Type", "Authorization"],
  })
);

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

// Health check route
app.use("/api/health", healthRouter);

// 404 handler
app.use((_req: Request, res: Response) => {
  res.status(404).json({
    error: "NotFound",
    message: "The requested route does not exist",
  });
});

// Centralized error handler
app.use((err: Error, _req: Request, res: Response, _next: NextFunction) => {
  console.error("Unhandled Error:", err);
  res.status(500).json({
    error: "InternalServerError",
    message: process.env.NODE_ENV === "development" ? err.message : "An unexpected error occurred",
  });
});
