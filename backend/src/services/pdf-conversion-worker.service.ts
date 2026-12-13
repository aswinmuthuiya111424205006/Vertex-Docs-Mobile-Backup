import path from "path";
import { env } from "../config/environment";
import { AppError } from "../errors/app-error";

export type OfficeConversionFetchFn = (
  input: string,
  init?: RequestInit
) => Promise<Response>;

export interface OfficeWorkerConversionRequest {
  buffer: Buffer;
  originalName: string;
  userId: string;
  orientation?: "landscape" | "portrait";
  fitToPage?: boolean;
}

export interface OfficeWorkerConversionResult {
  pdfBuffer: Buffer;
  pageCount: number;
  engine: string;
  durationMs: number;
}

const ALLOWED_OFFICE_EXTENSIONS = new Set([
  ".doc",
  ".docx",
  ".xls",
  ".xlsx",
  ".ppt",
  ".pptx",
]);

/**
 * Authenticated, privacy-preserving HTTP client for the isolated native
 * LibreOffice headless worker. Streams binary PDF output directly with
 * response-size caps, timeouts, and zero credential/content logging.
 */
export class PdfConversionWorkerService {
  private static fetchOverride: OfficeConversionFetchFn | null = null;
  private static workerUrlOverride: string | null = null;
  private static workerSecretOverride: string | null = null;

  public static setTestOverrides(overrides: {
    fetchFn?: OfficeConversionFetchFn | null;
    workerUrl?: string | null;
    workerSecret?: string | null;
  }): void {
    this.fetchOverride =
      overrides.fetchFn !== undefined ? overrides.fetchFn : this.fetchOverride;
    this.workerUrlOverride =
      overrides.workerUrl !== undefined
        ? overrides.workerUrl
        : this.workerUrlOverride;
    this.workerSecretOverride =
      overrides.workerSecret !== undefined
        ? overrides.workerSecret
        : this.workerSecretOverride;
  }

  public static resetTestOverrides(): void {
    this.fetchOverride = null;
    this.workerUrlOverride = null;
    this.workerSecretOverride = null;
  }

  public static getResolvedWorkerUrl(): string {
    const raw =
      this.workerUrlOverride !== null
        ? this.workerUrlOverride
        : env.OFFICE_CONVERTER_URL || "";
    return raw.trim().replace(/\/+$/, "");
  }

  private static getResolvedWorkerSecret(): string {
    if (this.workerSecretOverride !== null) {
      return this.workerSecretOverride.trim();
    }
    const dedicated = (env.OFFICE_CONVERTER_SECRET || "").trim();
    if (dedicated.length > 0) return dedicated;
    return (env.INTERNAL_SERVICE_SECRET || "").trim();
  }

  /**
   * Validates that the uploaded/sourced file matches an Office document format.
   */
  public static validateOfficeExtension(originalName: string): string {
    const cleanName = path.basename((originalName || "document.docx").trim());
    const ext = path.extname(cleanName).toLowerCase();
    if (!ALLOWED_OFFICE_EXTENSIONS.has(ext)) {
      throw new AppError(
        400,
        "BadRequest",
        `Unsupported file format "${ext || "unknown"}". Supported formats: DOC, DOCX, XLS, XLSX, PPT, PPTX.`
      );
    }
    return ext;
  }

  /**
   * Sends a validated Office document to the isolated LibreOffice worker and
   * returns the resulting PDF bytes within strict size and timeout ceilings.
   */
  public static async convertOfficeToPdf(
    req: OfficeWorkerConversionRequest
  ): Promise<OfficeWorkerConversionResult> {
    if (!req.buffer || req.buffer.length === 0) {
      throw new AppError(
        400,
        "BadRequest",
        "Source Office document buffer is empty."
      );
    }

    if (req.buffer.length > env.MAX_FILE_SIZE_BYTES) {
      throw new AppError(
        413,
        "PayloadTooLarge",
        `File exceeds maximum size limit (${Math.round(
          env.MAX_FILE_SIZE_BYTES / (1024 * 1024)
        )} MB).`
      );
    }

    const ext = this.validateOfficeExtension(req.originalName);
    const workerBaseUrl = this.getResolvedWorkerUrl();
    if (!workerBaseUrl) {
      throw new AppError(
        503,
        "OfficeWorkerNotConfigured",
        "High-fidelity Office-to-PDF conversion worker is not configured on this server. Use Offline Quick Text Export or configure OFFICE_CONVERTER_URL."
      );
    }

    const internalSecret = this.getResolvedWorkerSecret();
    if (internalSecret.length < 32) {
      throw new AppError(
        503,
        "WorkerAuthNotConfigured",
        "Office worker authentication secret is not properly configured."
      );
    }

    const timeoutMs = env.OFFICE_CONVERTER_TIMEOUT_MS;
    const maxResponseBytes = env.OFFICE_CONVERTER_MAX_RESPONSE_BYTES;
    const fetchFn = this.fetchOverride ?? fetch;

    const formData = new FormData();
    // Sanitize filename sent to worker to avoid leaking local client path segments
    const safeUploadName = `document${ext}`;
    formData.append(
      "file",
      new Blob([new Uint8Array(req.buffer)], {
        type: "application/octet-stream",
      }),
      safeUploadName
    );
    if (req.orientation) {
      formData.append("orientation", req.orientation);
    }
    if (typeof req.fitToPage === "boolean") {
      formData.append("fitToPage", req.fitToPage ? "true" : "false");
    }

    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);

    let response: Response;
    try {
      response = await fetchFn(`${workerBaseUrl}/convert`, {
        method: "POST",
        headers: {
          "X-Internal-Secret": internalSecret,
          "X-User-Id": req.userId,
        },
        body: formData,
        signal: controller.signal,
      });
    } catch (err: any) {
      clearTimeout(timer);
      if (err?.name === "AbortError") {
        throw new AppError(
          504,
          "ConversionTimeout",
          "Office-to-PDF conversion timed out waiting for the LibreOffice worker."
        );
      }
      throw new AppError(
        503,
        "WorkerUnavailable",
        "Office-to-PDF conversion worker is currently unreachable. Please try again later or use offline mode."
      );
    }

    try {
      if (!response.ok) {
        let errorCode = "ConversionFailed";
        let errorMessage = "Office-to-PDF worker could not convert the file.";
        try {
          const payload = (await response.json()) as any;
          if (payload?.code) errorCode = String(payload.code);
          if (payload?.message) errorMessage = String(payload.message);
        } catch {
          // ignore non-JSON worker error body
        }

        if (response.status === 401 || response.status === 403) {
          throw new AppError(
            502,
            "WorkerAuthenticationFailed",
            "Office conversion worker rejected internal service credentials."
          );
        }
        if (response.status === 413) {
          throw new AppError(413, "PayloadTooLarge", errorMessage);
        }
        if (response.status === 422 || response.status === 400) {
          throw new AppError(response.status, errorCode, errorMessage);
        }
        if (response.status === 504) {
          throw new AppError(504, errorCode, errorMessage);
        }
        throw new AppError(503, errorCode || "WorkerUnavailable", errorMessage);
      }

      // Enforce response size limit strictly before/during buffering
      const declaredSize = Number(response.headers.get("content-length") || "0");
      if (Number.isFinite(declaredSize) && declaredSize > maxResponseBytes) {
        throw new AppError(
          502,
          "ResponseTooLarge",
          "Converted PDF exceeds backend response size ceiling."
        );
      }

      let pdfBuffer: Buffer;
      if (response.body) {
        const reader = response.body.getReader();
        const chunks: Buffer[] = [];
        let total = 0;
        while (true) {
          const { done, value } = await reader.read();
          if (done) break;
          if (value) {
            total += value.byteLength;
            if (total > maxResponseBytes) {
              await reader.cancel().catch(() => {});
              throw new AppError(
                502,
                "ResponseTooLarge",
                "Converted PDF stream exceeded backend maximum response size."
              );
            }
            chunks.push(Buffer.from(value));
          }
        }
        pdfBuffer = Buffer.concat(chunks);
      } else {
        const ab = await response.arrayBuffer();
        if (ab.byteLength > maxResponseBytes) {
          throw new AppError(
            502,
            "ResponseTooLarge",
            "Converted PDF exceeds backend maximum response size."
          );
        }
        pdfBuffer = Buffer.from(ab);
      }

      if (
        pdfBuffer.length < 5 ||
        pdfBuffer.subarray(0, 5).toString("ascii") !== "%PDF-"
      ) {
        throw new AppError(
          502,
          "CorruptWorkerOutput",
          "Conversion worker returned invalid PDF output."
        );
      }

      const headerPages = Number(
        response.headers.get("x-vertex-page-count") || "1"
      );
      const pageCount =
        Number.isFinite(headerPages) && headerPages >= 1
          ? Math.floor(headerPages)
          : 1;
      const engine =
        response.headers.get("x-vertex-engine") || "libreoffice-headless";
      const headerDuration = Number(
        response.headers.get("x-vertex-duration-ms") || "0"
      );

      return {
        pdfBuffer,
        pageCount,
        engine,
        durationMs: Number.isFinite(headerDuration) ? headerDuration : 0,
      };
    } finally {
      clearTimeout(timer);
    }
  }
}
