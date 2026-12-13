import fs from "node:fs";
import path from "node:path";

export interface WorkerConfig {
  port: number;
  host: string;
  internalSecret: string;
  libreOfficeBin: string | null;
  maxFileSizeBytes: number;
  maxUnpackedSizeBytes: number;
  maxCompressionRatio: number;
  maxZipEntries: number;
  maxConcurrentJobs: number;
  maxQueueDepth: number;
  conversionTimeoutMs: number;
  maxPdfOutputBytes: number;
  calcFilterOptions: string;
  tempRootDir?: string;
}

const DEFAULT_LIBREOFFICE_CANDIDATES: readonly string[] =
  process.platform === "win32"
    ? [
        "C:\\Program Files\\LibreOffice\\program\\soffice.exe",
        "C:\\Program Files (x86)\\LibreOffice\\program\\soffice.exe",
      ]
    : [
        "/usr/bin/soffice",
        "/usr/bin/libreoffice",
        "/usr/local/bin/soffice",
        "/Applications/LibreOffice.app/Contents/MacOS/soffice",
      ];

/**
 * Resolves a native LibreOffice (`soffice`) binary path without invoking a shell.
 */
export function resolveLibreOfficeBinary(explicitPath?: string): string | null {
  const configured = (explicitPath ?? process.env.LIBREOFFICE_BIN ?? "").trim();
  if (configured.length > 0) {
    return fs.existsSync(configured) ? configured : null;
  }

  for (const candidate of DEFAULT_LIBREOFFICE_CANDIDATES) {
    if (fs.existsSync(candidate)) {
      return candidate;
    }
  }

  const pathEnv = process.env.PATH || "";
  const binName = process.platform === "win32" ? "soffice.exe" : "soffice";
  for (const dir of pathEnv.split(path.delimiter)) {
    if (!dir) continue;
    const probe = path.join(dir, binName);
    if (fs.existsSync(probe)) {
      return probe;
    }
  }

  return null;
}

function parsePositiveInt(
  raw: string | undefined,
  fallback: number,
  min = 1
): number {
  const parsed = Number(raw);
  if (!Number.isFinite(parsed) || parsed < min) {
    return fallback;
  }
  return Math.floor(parsed);
}

/**
 * Loads runtime worker settings from environment variables.
 * Enforces a strong `INTERNAL_SERVICE_SECRET` in production.
 */
export function loadWorkerConfig(): WorkerConfig {
  const nodeEnv = (process.env.NODE_ENV || "development").toLowerCase();
  const rawSecret = (process.env.INTERNAL_SERVICE_SECRET || "").trim();

  if (nodeEnv === "production" && rawSecret.length < 32) {
    throw new Error(
      "INTERNAL_SERVICE_SECRET must be configured (>= 32 characters) in production."
    );
  }

  return {
    port: parsePositiveInt(process.env.PORT, 8001),
    host: (process.env.HOST || "127.0.0.1").trim() || "127.0.0.1",
    internalSecret: rawSecret,
    libreOfficeBin: resolveLibreOfficeBinary(),
    maxFileSizeBytes: parsePositiveInt(
      process.env.MAX_FILE_SIZE_BYTES,
      26_214_400
    ),
    maxUnpackedSizeBytes: parsePositiveInt(
      process.env.MAX_UNPACKED_SIZE_BYTES,
      157_286_400
    ),
    maxCompressionRatio: parsePositiveInt(
      process.env.MAX_COMPRESSION_RATIO,
      100
    ),
    maxZipEntries: parsePositiveInt(process.env.MAX_ZIP_ENTRIES, 10_000),
    // Start with maximum 1 concurrent conversion job for predictable RAM usage
    maxConcurrentJobs: parsePositiveInt(process.env.MAX_CONCURRENT_JOBS, 1),
    maxQueueDepth: parsePositiveInt(process.env.MAX_QUEUE_DEPTH, 4, 0),
    conversionTimeoutMs: parsePositiveInt(
      process.env.CONVERSION_TIMEOUT_MS,
      45_000,
      100
    ),
    maxPdfOutputBytes: parsePositiveInt(
      process.env.MAX_PDF_OUTPUT_BYTES,
      52_428_800
    ),
    calcFilterOptions: (
      process.env.LIBREOFFICE_CALC_FILTER_OPTIONS || ""
    ).trim(),
    tempRootDir: process.env.WORKER_TEMP_DIR
      ? path.resolve(process.env.WORKER_TEMP_DIR)
      : undefined,
  };
}
