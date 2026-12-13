import { ChildProcess, spawn } from "node:child_process";
import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { pathToFileURL } from "node:url";

import { WorkerConfig } from "./config";
import {
  SupportedOfficeExtension,
  validateOfficeBuffer,
  WorkerValidationError,
} from "./validator";

export interface ConvertJobRequest {
  buffer: Buffer;
  originalFileName: string;
  userId: string;
  orientation?: "landscape" | "portrait";
  fitToPage?: boolean;
}

export interface ConvertJobResult {
  pdfBuffer: Buffer;
  pageCount: number;
  durationMs: number;
  engine: "libreoffice-headless";
  sourceExtension: SupportedOfficeExtension;
}

export interface SubprocessInvocation {
  command: string;
  args: string[];
  env: Record<string, string>;
  cwd: string;
  jobDir: string;
  profileDir: string;
  inputPath: string;
  outputPath: string;
  timeoutMs: number;
}

export interface SubprocessOutcome {
  exitCode: number | null;
  signal: NodeJS.Signals | null;
  timedOut: boolean;
  stderr: string;
}

export type CommandExecutor = (
  invocation: SubprocessInvocation,
  onPid?: (pid: number) => void
) => Promise<SubprocessOutcome>;

const JOB_PREFIX = "vertex-lo-job-";
const PROFILE_PREFIX = "vertex-lo-profile-";

/**
 * Counts PDF pages in a generated PDF buffer without third-party dependencies.
 */
export function countPdfPagesHeuristic(pdfBuffer: Buffer): number {
  if (pdfBuffer.length < 5 || pdfBuffer.subarray(0, 5).toString("ascii") !== "%PDF-") {
    return 0;
  }
  const text = pdfBuffer.toString("latin1");
  const matches = text.match(/\/Type\s*\/Page(?![sA-Za-z0-9_])/g);
  return matches && matches.length > 0 ? matches.length : 1;
}

/**
 * Builds hardened per-job LibreOffice profile configuration disabling macros
 * execution and blocking external link fetching.
 */
function buildHardenedRegistryXml(): string {
  return `<?xml version="1.0" encoding="UTF-8"?>
<oor:items xmlns:oor="http://openoffice.org/2001/registry" xmlns:xs="http://www.w3.org/2001/XMLSchema" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
  <item oor:path="/org.openoffice.Office.Common/Security/Scripting">
    <prop oor:name="MacroSecurityLevel" oor:op="fuse"><value>3</value></prop>
    <prop oor:name="DisableMacrosExecution" oor:op="fuse"><value>true</value></prop>
  </item>
  <item oor:path="/org.openoffice.Office.Calc/Content/Update">
    <prop oor:name="Link" oor:op="fuse"><value>2</value></prop>
  </item>
  <item oor:path="/org.openoffice.Office.Writer/Content/Update">
    <prop oor:name="Link" oor:op="fuse"><value>2</value></prop>
  </item>
</oor:items>
`;
}

/**
 * Terminates a spawned process and its entire child process tree safely.
 */
export function terminateProcessTree(child: ChildProcess): void {
  const pid = child.pid;
  if (!pid) return;

  if (process.platform === "win32") {
    try {
      const killer = spawn("taskkill", ["/PID", String(pid), "/T", "/F"], {
        stdio: "ignore",
        windowsHide: true,
      });
      killer.unref();
    } catch {
      try {
        child.kill("SIGKILL");
      } catch {
        // ignore
      }
    }
    return;
  }

  try {
    // Kill entire detached process group so forked soffice.bin / oosplash die immediately
    process.kill(-pid, "SIGKILL");
  } catch {
    try {
      child.kill("SIGKILL");
    } catch {
      // ignore
    }
  }
}

/**
 * Default OS subprocess executor using `spawn` with `shell: false`.
 */
export function defaultCommandExecutor(
  invocation: SubprocessInvocation,
  onPid?: (pid: number) => void
): Promise<SubprocessOutcome> {
  return new Promise((resolve, reject) => {
    let timedOut = false;
    let settled = false;
    let stderr = "";

    const child = spawn(invocation.command, invocation.args, {
      cwd: invocation.cwd,
      env: invocation.env,
      shell: false,
      windowsHide: true,
      detached: process.platform !== "win32",
      stdio: ["ignore", "ignore", "pipe"],
    });

    if (child.pid && onPid) {
      onPid(child.pid);
    }

    child.stderr?.on("data", (chunk: Buffer) => {
      if (stderr.length < 4096) {
        stderr += chunk.toString("utf8");
      }
    });

    const timer = setTimeout(() => {
      timedOut = true;
      terminateProcessTree(child);
    }, invocation.timeoutMs);

    child.once("error", (err) => {
      clearTimeout(timer);
      if (settled) return;
      settled = true;
      reject(err);
    });

    child.once("close", (exitCode, signal) => {
      clearTimeout(timer);
      if (settled) return;
      settled = true;
      resolve({
        exitCode,
        signal,
        timedOut,
        stderr: stderr.trim(),
      });
    });
  });
}

/**
 * Removes leftover worker temp/profile directories older than [maxAgeMs].
 */
export async function cleanupOrphanTempDirs(
  tempRoot: string = os.tmpdir(),
  maxAgeMs: number = 10 * 60 * 1000
): Promise<number> {
  let removed = 0;
  try {
    const entries = await fs.promises.readdir(tempRoot, {
      withFileTypes: true,
    });
    const now = Date.now();
    for (const entry of entries) {
      if (!entry.isDirectory()) continue;
      if (
        !entry.name.startsWith(JOB_PREFIX) &&
        !entry.name.startsWith(PROFILE_PREFIX)
      ) {
        continue;
      }
      const fullPath = path.join(tempRoot, entry.name);
      try {
        const stat = await fs.promises.stat(fullPath);
        if (maxAgeMs === 0 || now - stat.mtimeMs >= maxAgeMs) {
          await fs.promises.rm(fullPath, { recursive: true, force: true });
          removed++;
        }
      } catch {
        // best-effort cleanup
      }
    }
  } catch {
    // ignore missing temp root
  }
  return removed;
}

/**
 * Isolated single-concurrency runner for native LibreOffice headless conversions.
 */
export class LibreOfficeRunner {
  private readonly config: WorkerConfig;
  private readonly executor: CommandExecutor;
  private activeCount = 0;
  private readonly waitQueue: Array<{
    resolve: () => void;
    reject: (err: Error) => void;
  }> = [];

  constructor(config: WorkerConfig, executor?: CommandExecutor) {
    this.config = config;
    this.executor = executor ?? defaultCommandExecutor;
  }

  public getStats(): {
    activeJobs: number;
    queueDepth: number;
    busy: boolean;
    maxConcurrentJobs: number;
    libreOfficeAvailable: boolean;
  } {
    return {
      activeJobs: this.activeCount,
      queueDepth: this.waitQueue.length,
      busy: this.activeCount > 0 || this.waitQueue.length > 0,
      maxConcurrentJobs: this.config.maxConcurrentJobs,
      libreOfficeAvailable: this.config.libreOfficeBin !== null,
    };
  }

  private async acquireSlot(): Promise<void> {
    if (this.activeCount < this.config.maxConcurrentJobs) {
      this.activeCount++;
      return;
    }

    if (this.waitQueue.length >= this.config.maxQueueDepth) {
      throw new WorkerValidationError(
        503,
        "WorkerBusy",
        "Conversion worker is busy. Please retry shortly.",
        true
      );
    }

    await new Promise<void>((resolve, reject) => {
      this.waitQueue.push({ resolve, reject });
    });
  }

  private releaseSlot(): void {
    const next = this.waitQueue.shift();
    if (next) {
      next.resolve();
    } else {
      this.activeCount = Math.max(0, this.activeCount - 1);
    }
  }

  /**
   * Validates and converts an Office document buffer using an isolated
   * per-job LibreOffice profile and working directory.
   */
  public async convertToPdf(
    request: ConvertJobRequest
  ): Promise<ConvertJobResult> {
    const startedAt = Date.now();

    // Pre-validate BEFORE acquiring conversion slot or touching disk
    const validated = validateOfficeBuffer(
      request.buffer,
      request.originalFileName,
      {
        maxFileSizeBytes: this.config.maxFileSizeBytes,
        maxUnpackedSizeBytes: this.config.maxUnpackedSizeBytes,
        maxCompressionRatio: this.config.maxCompressionRatio,
        maxZipEntries: this.config.maxZipEntries,
      }
    );

    const sofficeBin = this.config.libreOfficeBin;
    if (!sofficeBin) {
      throw new WorkerValidationError(
        503,
        "LibreOfficeUnavailable",
        "Native LibreOffice binary is not available on this worker host.",
        true
      );
    }

    await this.acquireSlot();

    const tempRoot = this.config.tempRootDir || os.tmpdir();
    await fs.promises.mkdir(tempRoot, { recursive: true });

    const jobId = crypto.randomUUID();
    const jobDir = path.join(tempRoot, `${JOB_PREFIX}${jobId}`);
    const profileDir = path.join(tempRoot, `${PROFILE_PREFIX}${jobId}`);
    const inputPath = path.join(jobDir, `input.${validated.extension}`);
    const outputPath = path.join(jobDir, "input.pdf");

    try {
      await fs.promises.mkdir(jobDir, { recursive: true, mode: 0o700 });
      await fs.promises.mkdir(path.join(profileDir, "user"), {
        recursive: true,
        mode: 0o700,
      });

      // Disable macros and external resource updates inside isolated LO user profile
      await fs.promises.writeFile(
        path.join(profileDir, "user", "registrymodifications.xcu"),
        buildHardenedRegistryXml(),
        "utf8"
      );

      await fs.promises.writeFile(inputPath, request.buffer);

      let convertTarget = "pdf";
      if (
        (validated.extension === "xls" || validated.extension === "xlsx") &&
        this.config.calcFilterOptions.length > 0
      ) {
        convertTarget = `pdf:${this.config.calcFilterOptions}`;
      }

      const profileUri = pathToFileURL(profileDir).href;
      const args = [
        "--headless",
        "--norestore",
        "--nofirststartwizard",
        "--nodefault",
        "--nolockcheck",
        "--nologo",
        `-env:UserInstallation=${profileUri}`,
        "--convert-to",
        convertTarget,
        "--outdir",
        jobDir,
        inputPath,
      ];

      // Construct clean isolated environment without propagating host/API secrets
      const sanitizedEnv: Record<string, string> = {
        PATH: process.env.PATH || "/usr/local/bin:/usr/bin:/bin",
        HOME: profileDir,
        TMPDIR: jobDir,
        TMP: jobDir,
        TEMP: jobDir,
        XDG_CONFIG_HOME: profileDir,
        XDG_CACHE_HOME: profileDir,
        LANG: "en_US.UTF-8",
        LC_ALL: "en_US.UTF-8",
        SAL_USE_VCLPLUGIN: "svp",
      };
      if (process.env.SystemRoot) {
        sanitizedEnv.SystemRoot = process.env.SystemRoot;
      }
      if (process.env.USERPROFILE) {
        sanitizedEnv.USERPROFILE = profileDir;
      }

      const outcome = await this.executor({
        command: sofficeBin,
        args,
        env: sanitizedEnv,
        cwd: jobDir,
        jobDir,
        profileDir,
        inputPath,
        outputPath,
        timeoutMs: this.config.conversionTimeoutMs,
      });

      if (outcome.timedOut) {
        throw new WorkerValidationError(
          504,
          "ConversionTimeout",
          `Office-to-PDF conversion exceeded ${Math.round(
            this.config.conversionTimeoutMs / 1000
          )}s limit and was terminated.`,
          true
        );
      }

      if (outcome.exitCode !== 0) {
        if (/password|encrypt/i.test(outcome.stderr)) {
          throw new WorkerValidationError(
            422,
            "PasswordProtectedDocument",
            "Password-protected Office documents cannot be converted."
          );
        }
        throw new WorkerValidationError(
          422,
          "ConversionFailed",
          "LibreOffice failed to render this Office document."
        );
      }

      if (!fs.existsSync(outputPath)) {
        throw new WorkerValidationError(
          500,
          "OutputMissing",
          "Conversion completed without generating a PDF output file."
        );
      }

      const stat = await fs.promises.stat(outputPath);
      if (stat.size === 0) {
        throw new WorkerValidationError(
          422,
          "ConversionFailed",
          "Generated PDF file is empty."
        );
      }
      if (stat.size > this.config.maxPdfOutputBytes) {
        throw new WorkerValidationError(
          413,
          "OutputTooLarge",
          "Generated PDF exceeds worker maximum output size."
        );
      }

      const pdfBuffer = await fs.promises.readFile(outputPath);
      const pageCount = countPdfPagesHeuristic(pdfBuffer);
      if (pageCount === 0) {
        throw new WorkerValidationError(
          422,
          "CorruptOutput",
          "Generated file is not a valid PDF document."
        );
      }

      return {
        pdfBuffer,
        pageCount,
        durationMs: Date.now() - startedAt,
        engine: "libreoffice-headless",
        sourceExtension: validated.extension,
      };
    } finally {
      // Guarantee removal of per-job temp input/output & isolated LO profile
      await Promise.all([
        fs.promises.rm(jobDir, { recursive: true, force: true }).catch(() => {}),
        fs.promises
          .rm(profileDir, { recursive: true, force: true })
          .catch(() => {}),
      ]);
      this.releaseSlot();
    }
  }
}
