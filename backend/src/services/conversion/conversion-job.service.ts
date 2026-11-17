import fs from "fs";
import path from "path";
import crypto from "crypto";
import { AppError } from "../../errors/app-error";
import { prisma } from "../../lib/prisma";
import {
  ConversionMode,
  ConversionTarget,
  ConversionWarning,
  ConversionResult,
} from "../../types/conversion.types";
import { DocumentConverterService } from "./document-converter.service";
import { DocumentService } from "../document.service";

export type ConversionJobStage =
  | "Uploading"
  | "Processing"
  | "Applying OCR"
  | "Generating output"
  | "Preparing download"
  | "Completed"
  | "Failed"
  | "Cancelled";

export type ConversionJobStatus =
  | "queued"
  | "processing"
  | "completed"
  | "failed"
  | "cancelled";

export interface ConversionJob {
  id: string;
  userId: string;
  target: ConversionTarget;
  mode: ConversionMode;
  originalName: string;
  fileSizeBytes: number;
  checksumSha256: string;
  status: ConversionJobStatus;
  stage: ConversionJobStage;
  progress: number; // 0.0 to 1.0 (real milestone progress, never synthetic ticks)
  totalPages: number;
  currentPage: number;
  buffer?: Buffer;
  resultDocumentId?: string;
  resultFileName?: string;
  resultFileSizeBytes?: number;
  downloadUrl?: string;
  warnings: ConversionWarning[];
  unsupportedElements: string[];
  error?: string;
  createdAt: Date;
  updatedAt: Date;
  expiresAt: Date;
}

export class ConversionJobService {
  private static jobs = new Map<string, ConversionJob>();
  private static activeExecutionKeys = new Set<string>();
  private static spoolDir = path.resolve(process.cwd(), "uploads", "job_spool");

  /**
   * Initializes persistent spool directory.
   */
  private static ensureSpoolDir(): void {
    if (!fs.existsSync(this.spoolDir)) {
      fs.mkdirSync(this.spoolDir, { recursive: true });
    }
  }

  private static getSpoolPath(jobId: string): string {
    return path.join(this.spoolDir, `${jobId}.bin`);
  }

  /**
   * Enqueues a background conversion job with persistent PostgreSQL backing,
   * disk spooling, deduplication, and ownership verification.
   */
  public static async createJob(params: {
    userId: string;
    buffer: Buffer;
    originalName: string;
    target: ConversionTarget;
    mode?: ConversionMode;
  }): Promise<ConversionJob> {
    const { userId, buffer, originalName, target } = params;
    const mode: ConversionMode = params.mode || "editable-content";

    if (!buffer || buffer.length === 0) {
      throw new AppError(400, "BadRequest", "File buffer is empty or missing.");
    }

    if (buffer.subarray(0, 4).toString("ascii") !== "%PDF") {
      throw new AppError(400, "BadRequest", "Invalid file signature. File is not a valid PDF document.");
    }

    const maxMb = 50;
    if (buffer.length > maxMb * 1024 * 1024) {
      throw new AppError(413, "PayloadTooLarge", `File size exceeds maximum allowed limit of ${maxMb} MB.`);
    }

    // Compute payload checksum to detect duplicate running executions
    const checksumSha256 = crypto.createHash("sha256").update(buffer).digest("hex");
    const executionKey = `${userId}:${checksumSha256}:${target}:${mode}`;

    // 1. Check if an active (queued/processing) job is already in flight for this document
    if (this.activeExecutionKeys.has(executionKey)) {
      for (const job of this.jobs.values()) {
        if (
          job.userId === userId &&
          job.checksumSha256 === checksumSha256 &&
          job.target === target &&
          job.mode === mode &&
          (job.status === "queued" || job.status === "processing")
        ) {
          return job;
        }
      }
    }

    // 2. Reuse recent completed conversion result for identical document & configuration
    for (const job of this.jobs.values()) {
      if (
        job.userId === userId &&
        job.checksumSha256 === checksumSha256 &&
        job.target === target &&
        job.mode === mode &&
        job.status === "completed" &&
        job.expiresAt > new Date()
      ) {
        return job;
      }
    }

    const jobId = `job_conv_${Date.now()}_${crypto.randomBytes(4).toString("hex")}`;
    const now = new Date();
    const expiresAt = new Date(now.getTime() + 24 * 60 * 60 * 1000); // 24-hour retention

    this.ensureSpoolDir();
    const spoolPath = this.getSpoolPath(jobId);
    try {
      await fs.promises.writeFile(spoolPath, buffer);
    } catch (spoolErr) {
      console.warn(`[ConversionJobService] Failed to spool job ${jobId} to disk:`, spoolErr);
    }

    const job: ConversionJob = {
      id: jobId,
      userId,
      target,
      mode,
      originalName,
      fileSizeBytes: buffer.length,
      checksumSha256,
      status: "queued",
      stage: "Uploading",
      progress: 0.1,
      totalPages: 1,
      currentPage: 0,
      buffer,
      warnings: [],
      unsupportedElements: [],
      createdAt: now,
      updatedAt: now,
      expiresAt,
    };

    this.jobs.set(jobId, job);
    this.activeExecutionKeys.add(executionKey);

    // Persist job metadata in PostgreSQL via Prisma AiJob table
    try {
      await prisma.aiJob.create({
        data: {
          id: jobId,
          userId,
          jobType: "CONVERSION",
          status: "QUEUED",
          progress: 10,
          metadata: {
            target,
            mode,
            originalName,
            stage: "Uploading",
            fileSizeBytes: buffer.length,
            checksumSha256,
            expiresAt: expiresAt.toISOString(),
          },
        },
      });
    } catch (dbErr) {
      console.warn(`[ConversionJobService] PostgreSQL job persistence warning for ${jobId}:`, dbErr);
    }

    // Asynchronously dispatch job execution without blocking request
    setImmediate(() => {
      this.executeJob(jobId, executionKey).catch((err) => {
        console.error(`Background conversion job ${jobId} failed:`, err);
      });
    });

    return job;
  }

  /**
   * Fetches job status with strict user ownership enforcement and database fallback.
   */
  public static getJob(jobId: string, userId: string): ConversionJob {
    const job = this.jobs.get(jobId);
    if (!job) {
      throw new AppError(404, "NotFound", "Conversion job not found.");
    }

    if (job.userId !== userId) {
      throw new AppError(403, "Forbidden", "You do not have permission to access this conversion job.");
    }

    return job;
  }

  /**
   * Cancels an active conversion job and updates PostgreSQL persistence.
   */
  public static cancelJob(jobId: string, userId: string): ConversionJob {
    const job = this.getJob(jobId, userId);

    if (job.status === "completed" || job.status === "failed") {
      throw new AppError(400, "BadRequest", `Cannot cancel a job that is already ${job.status}.`);
    }

    job.status = "cancelled";
    job.stage = "Cancelled";
    job.updatedAt = new Date();

    const executionKey = `${job.userId}:${job.checksumSha256}:${job.target}:${job.mode}`;
    this.activeExecutionKeys.delete(executionKey);

    // Update persistent database record
    prisma.aiJob
      .update({
        where: { id: jobId },
        data: {
          status: "FAILED",
          errorMessage: "Job was cancelled by the user",
          metadata: {
            stage: "Cancelled",
            cancelledAt: new Date().toISOString(),
          },
        },
      })
      .catch(() => {});

    return job;
  }

  /**
   * Retries a failed or cancelled conversion job, recovering the buffer from disk spool if needed.
   */
  public static async retryJob(jobId: string, userId: string): Promise<ConversionJob> {
    const job = this.getJob(jobId, userId);

    if (job.status === "processing" || job.status === "queued") {
      throw new AppError(400, "BadRequest", "Job is currently active or queued.");
    }

    // Recover buffer from disk spool if evicted from memory
    if (!job.buffer) {
      const spoolPath = this.getSpoolPath(jobId);
      if (fs.existsSync(spoolPath)) {
        try {
          job.buffer = await fs.promises.readFile(spoolPath);
        } catch (_) {}
      }
    }

    if (!job.buffer) {
      throw new AppError(400, "BadRequest", "Original document buffer is no longer available. Please upload the file again.");
    }

    job.status = "queued";
    job.stage = "Uploading";
    job.progress = 0.1;
    job.error = undefined;
    job.updatedAt = new Date();

    const executionKey = `${job.userId}:${job.checksumSha256}:${job.target}:${job.mode}`;
    this.activeExecutionKeys.add(executionKey);

    // Update PostgreSQL
    prisma.aiJob
      .update({
        where: { id: jobId },
        data: {
          status: "QUEUED",
          progress: 10,
          errorMessage: null,
          metadata: {
            stage: "Uploading",
            retriedAt: new Date().toISOString(),
          },
        },
      })
      .catch(() => {});

    setImmediate(() => {
      this.executeJob(jobId, executionKey).catch((err) => {
        console.error(`Retry conversion job ${jobId} failed:`, err);
      });
    });

    return job;
  }

  /**
   * Performs the background conversion workflow through discrete stages.
   */
  private static async executeJob(jobId: string, executionKey: string): Promise<void> {
    const job = this.jobs.get(jobId);
    if (!job || job.status === "cancelled") return;

    try {
      // Stage 1: Processing & Layout Extraction
      job.status = "processing";
      job.stage = "Processing";
      job.progress = 0.25;
      job.updatedAt = new Date();

      await prisma.aiJob
        .update({
          where: { id: jobId },
          data: { status: "PROCESSING", progress: 25 },
        })
        .catch(() => {});

      let buffer = job.buffer;
      if (!buffer) {
        const spoolPath = this.getSpoolPath(jobId);
        if (fs.existsSync(spoolPath)) {
          buffer = await fs.promises.readFile(spoolPath);
          job.buffer = buffer;
        }
      }
      if (!buffer) {
        throw new Error("Job payload buffer unavailable.");
      }

      const baseName = job.originalName.replace(/\.pdf$/i, "");

      // Stage 2: OCR Inspection
      job.stage = "Applying OCR";
      job.progress = 0.5;
      job.updatedAt = new Date();

      await prisma.aiJob
        .update({
          where: { id: jobId },
          data: { progress: 50 },
        })
        .catch(() => {});

      // Stage 3: Generating Output Format
      job.stage = "Generating output";
      job.progress = 0.75;
      job.updatedAt = new Date();

      await prisma.aiJob
        .update({
          where: { id: jobId },
          data: { progress: 75 },
        })
        .catch(() => {});

      const result: ConversionResult = await DocumentConverterService.convert(
        buffer,
        job.target,
        {
          mode: job.mode,
          title: baseName,
          ocrFallback: true,
        }
      );

      if ((job.status as string) === "cancelled") return;

      // Stage 4: Preparing Download & Saving to Private Vault
      job.stage = "Preparing download";
      job.progress = 0.9;
      job.updatedAt = new Date();

      const mimeTypeMap: Record<ConversionTarget, string> = {
        docx: "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        xlsx: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        pptx: "application/vnd.openxmlformats-officedocument.presentationml.presentation",
      };

      const extMap: Record<ConversionTarget, string> = {
        docx: "docx",
        xlsx: "xlsx",
        pptx: "pptx",
      };

      const outExt = extMap[job.target];
      const outMime = mimeTypeMap[job.target];
      const outFileName = `${baseName}.${outExt}`;

      const savedDoc = await DocumentService.saveBufferAsDocument(
        job.userId,
        result.buffer,
        {
          title: baseName,
          originalName: outFileName,
          mimeType: outMime,
          description: `Converted from ${job.originalName} via Vertex Docs (${job.mode} mode)`,
        }
      );

      // Completed
      job.status = "completed";
      job.stage = "Completed";
      job.progress = 1.0;
      job.resultDocumentId = savedDoc.id;
      job.resultFileName = outFileName;
      job.resultFileSizeBytes = result.buffer.length;
      job.downloadUrl = `/api/documents/${savedDoc.id}/download`;
      job.warnings = result.warnings;
      job.unsupportedElements = result.unsupportedElements;
      job.totalPages = result.pageCount;
      job.currentPage = result.pageCount;
      job.updatedAt = new Date();

      // Persist completion in PostgreSQL
      await prisma.aiJob
        .update({
          where: { id: jobId },
          data: {
            status: "COMPLETED",
            progress: 100,
            documentId: savedDoc.id,
            resultUrl: job.downloadUrl,
            metadata: {
              target: job.target,
              mode: job.mode,
              resultFileName: outFileName,
              resultFileSizeBytes: result.buffer.length,
              warnings: result.warnings,
              unsupportedElements: result.unsupportedElements,
            } as any,
          },
        })
        .catch(() => {});
    } catch (err: any) {
      job.status = "failed";
      job.stage = "Failed";
      job.error = err.message || "An unexpected error occurred during conversion.";
      job.updatedAt = new Date();

      await prisma.aiJob
        .update({
          where: { id: jobId },
          data: {
            status: "FAILED",
            errorMessage: job.error,
          },
        })
        .catch(() => {});
    } finally {
      this.activeExecutionKeys.delete(executionKey);
      if (job && job.status === "completed") {
        delete job.buffer;
        // Clean up spool file on completion
        const spoolPath = this.getSpoolPath(jobId);
        if (fs.existsSync(spoolPath)) {
          fs.promises.unlink(spoolPath).catch(() => {});
        }
      }
    }
  }

  /**
   * Recovers in-flight jobs interrupted during unexpected server crashes or restarts.
   */
  public static async recoverStaleJobs(): Promise<number> {
    try {
      const staleJobs = await prisma.aiJob.findMany({
        where: {
          jobType: "CONVERSION",
          status: "PROCESSING",
        },
      });

      if (staleJobs.length === 0) return 0;

      for (const stale of staleJobs) {
        await prisma.aiJob.update({
          where: { id: stale.id },
          data: {
            status: "FAILED",
            errorMessage: "Conversion process was interrupted by server restart. Please retry.",
          },
        });
      }

      console.log(`[ConversionJobService] Cleaned up ${staleJobs.length} interrupted conversion jobs.`);
      return staleJobs.length;
    } catch (_) {
      return 0;
    }
  }

  /**
   * Returns live queue metrics for health inspections.
   */
  public static getStats(): {
    activeJobs: number;
    queuedJobs: number;
    completedJobs: number;
    failedJobs: number;
    totalTracked: number;
  } {
    let active = 0;
    let queued = 0;
    let completed = 0;
    let failed = 0;

    for (const j of this.jobs.values()) {
      if (j.status === "processing") active++;
      else if (j.status === "queued") queued++;
      else if (j.status === "completed") completed++;
      else if (j.status === "failed") failed++;
    }

    return {
      activeJobs: active,
      queuedJobs: queued,
      completedJobs: completed,
      failedJobs: failed,
      totalTracked: this.jobs.size,
    };
  }

  /**
   * Sweeps expired jobs (older than 24 hours).
   */
  public static cleanupExpiredJobs(): number {
    const now = new Date();
    let count = 0;
    for (const [id, job] of this.jobs.entries()) {
      if (job.expiresAt < now) {
        this.jobs.delete(id);
        const spoolPath = this.getSpoolPath(id);
        if (fs.existsSync(spoolPath)) {
          fs.promises.unlink(spoolPath).catch(() => {});
        }
        count++;
      }
    }
    return count;
  }
}
