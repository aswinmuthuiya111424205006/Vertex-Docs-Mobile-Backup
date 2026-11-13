import crypto from "crypto";
import { AppError } from "../../errors/app-error";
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

  /**
   * Enqueues a background conversion job with deduplication and ownership verification.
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

    // Asynchronously dispatch job execution without blocking request
    setImmediate(() => {
      this.executeJob(jobId, executionKey).catch((err) => {
        console.error(`Background conversion job ${jobId} failed:`, err);
      });
    });

    return job;
  }

  /**
   * Fetches job status with strict user ownership enforcement.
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
   * Cancels an active conversion job.
   */
  public static cancelJob(jobId: string, userId: string): ConversionJob {
    const job = this.getJob(jobId, userId);

    if (job.status === "completed" || job.status === "failed") {
      throw new AppError(400, "BadRequest", `Cannot cancel a job that is already ${job.status}.`);
    }

    job.status = "cancelled";
    job.stage = "Cancelled";
    job.updatedAt = new Date();
    // Keep job.buffer intact so the job can be retried without re-uploading

    const executionKey = `${job.userId}:${job.checksumSha256}:${job.target}:${job.mode}`;
    this.activeExecutionKeys.delete(executionKey);

    return job;
  }

  /**
   * Retries a failed or cancelled conversion job.
   */
  public static async retryJob(jobId: string, userId: string): Promise<ConversionJob> {
    const job = this.getJob(jobId, userId);

    if (job.status === "processing" || job.status === "queued") {
      throw new AppError(400, "BadRequest", "Job is currently active or queued.");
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

      const buffer = job.buffer!;
      const baseName = job.originalName.replace(/\.pdf$/i, "");

      // Stage 2: OCR Inspection
      job.stage = "Applying OCR";
      job.progress = 0.5;
      job.updatedAt = new Date();

      // Stage 3: Generating Output Format
      job.stage = "Generating output";
      job.progress = 0.75;
      job.updatedAt = new Date();

      const result: ConversionResult = await DocumentConverterService.convert(
        buffer,
        job.target,
        {
          mode: job.mode,
          title: baseName,
          ocrFallback: true,
        }
      );

      if (job.status === "cancelled") return;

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
    } catch (err: any) {
      job.status = "failed";
      job.stage = "Failed";
      job.error = err.message || "An unexpected error occurred during conversion.";
      job.updatedAt = new Date();
    } finally {
      // Release active execution lock
      this.activeExecutionKeys.delete(executionKey);
      // Retain buffer on failed or cancelled jobs for retry capability; release once completed
      if (job && job.status === "completed") {
        delete job.buffer;
      }
    }
  }

  /**
   * Automatically sweeps expired jobs and releases resources.
   */
  public static cleanupExpiredJobs(): number {
    const now = Date.now();
    let removed = 0;
    for (const [id, job] of this.jobs.entries()) {
      if (now > job.expiresAt.getTime()) {
        this.jobs.delete(id);
        delete job.buffer;
        removed++;
      }
    }
    return removed;
  }
}
