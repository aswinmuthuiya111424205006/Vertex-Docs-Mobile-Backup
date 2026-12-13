import crypto from "node:crypto";
import http, { IncomingMessage, ServerResponse } from "node:http";

import { loadWorkerConfig, WorkerConfig } from "./config";
import {
  cleanupOrphanTempDirs,
  LibreOfficeRunner,
} from "./libreoffice-runner";
import { WorkerValidationError } from "./validator";

interface ParsedConvertRequest {
  fileBuffer: Buffer;
  fileName: string;
  orientation?: "landscape" | "portrait";
  fitToPage?: boolean;
}

function constantTimeSecretMatches(provided: string, expected: string): boolean {
  if (!expected || !provided) return false;
  const a = Buffer.from(provided, "utf8");
  const b = Buffer.from(expected, "utf8");
  if (a.length !== b.length) return false;
  return crypto.timingSafeEqual(a, b);
}

function sendJson(
  res: ServerResponse,
  statusCode: number,
  payload: Record<string, unknown>
): void {
  if (res.headersSent) return;
  const body = Buffer.from(JSON.stringify(payload), "utf8");
  res.writeHead(statusCode, {
    "Content-Type": "application/json; charset=utf-8",
    "Content-Length": String(body.length),
    "X-Content-Type-Options": "nosniff",
  });
  res.end(body);
}

async function readBoundedBody(
  req: IncomingMessage,
  maxBodyBytes: number
): Promise<Buffer> {
  return await new Promise<Buffer>((resolve, reject) => {
    const chunks: Buffer[] = [];
    let totalBytes = 0;
    let settled = false;

    const declaredLen = Number(req.headers["content-length"] || "0");
    if (Number.isFinite(declaredLen) && declaredLen > maxBodyBytes) {
      settled = true;
      reject(
        new WorkerValidationError(
          413,
          "PayloadTooLarge",
          "Request payload exceeds worker maximum size."
        )
      );
      req.resume();
      return;
    }

    req.on("data", (chunk: Buffer) => {
      if (settled) return;
      totalBytes += chunk.length;
      if (totalBytes > maxBodyBytes) {
        settled = true;
        reject(
          new WorkerValidationError(
            413,
            "PayloadTooLarge",
            "Request payload exceeds worker maximum size."
          )
        );
        req.destroy();
        return;
      }
      chunks.push(chunk);
    });

    req.once("end", () => {
      if (settled) return;
      settled = true;
      resolve(Buffer.concat(chunks));
    });

    req.once("error", (err) => {
      if (settled) return;
      settled = true;
      reject(err);
    });
  });
}

/**
 * Lightweight RFC-7578 multipart/form-data parser with zero third-party deps.
 * Never logs or echoes field/file payloads.
 */
function parseMultipartConvertPayload(
  body: Buffer,
  contentTypeHeader: string
): ParsedConvertRequest {
  const boundaryMatch = /boundary=(?:"([^"]+)"|([^;\s]+))/i.exec(
    contentTypeHeader
  );
  if (!boundaryMatch) {
    throw new WorkerValidationError(
      400,
      "BadRequest",
      "Missing multipart boundary in Content-Type header."
    );
  }
  const boundary = boundaryMatch[1] || boundaryMatch[2];
  const boundaryBytes = Buffer.from(`--${boundary}`, "latin1");
  const headerDelimiter = Buffer.from("\r\n\r\n", "latin1");

  let cursor = body.indexOf(boundaryBytes);
  if (cursor === -1) {
    throw new WorkerValidationError(
      400,
      "BadRequest",
      "Malformed multipart body."
    );
  }

  let fileBuffer: Buffer | null = null;
  let fileName = "";
  let orientation: "landscape" | "portrait" | undefined;
  let fitToPage: boolean | undefined;

  while (cursor !== -1) {
    cursor += boundaryBytes.length;
    // End of multipart stream `--\r\n`
    if (
      body.subarray(cursor, cursor + 2).toString("latin1") === "--" ||
      cursor >= body.length
    ) {
      break;
    }
    if (body.subarray(cursor, cursor + 2).toString("latin1") === "\r\n") {
      cursor += 2;
    }

    const headerEnd = body.indexOf(headerDelimiter, cursor);
    if (headerEnd === -1) break;

    const rawHeaders = body.subarray(cursor, headerEnd).toString("utf8");
    const contentStart = headerEnd + headerDelimiter.length;
    const nextBoundary = body.indexOf(boundaryBytes, contentStart);
    if (nextBoundary === -1) break;

    // Strip trailing CRLF before next boundary
    let contentEnd = nextBoundary;
    if (
      contentEnd >= contentStart + 2 &&
      body[contentEnd - 2] === 0x0d &&
      body[contentEnd - 1] === 0x0a
    ) {
      contentEnd -= 2;
    }

    const partData = body.subarray(contentStart, contentEnd);
    const nameMatch = /name="([^"]+)"/i.exec(rawHeaders);
    const filenameMatch = /filename="([^"]*)"/i.exec(rawHeaders);
    const fieldName = nameMatch ? nameMatch[1] : "";

    if (fieldName === "file" || filenameMatch) {
      fileBuffer = Buffer.from(partData);
      fileName = filenameMatch ? filenameMatch[1] : fileName || "document.docx";
    } else if (fieldName === "filename") {
      const val = partData.toString("utf8").trim();
      if (val) fileName = val;
    } else if (fieldName === "orientation") {
      const val = partData.toString("utf8").trim().toLowerCase();
      if (val === "landscape" || val === "portrait") {
        orientation = val;
      }
    } else if (fieldName === "fitToPage") {
      const val = partData.toString("utf8").trim().toLowerCase();
      if (val === "true") fitToPage = true;
      if (val === "false") fitToPage = false;
    }

    cursor = nextBoundary;
  }

  if (!fileBuffer) {
    throw new WorkerValidationError(
      400,
      "BadRequest",
      "Missing 'file' field in conversion upload."
    );
  }

  return {
    fileBuffer,
    fileName: fileName || "document.docx",
    orientation,
    fitToPage,
  };
}

export function createWorkerServer(
  config: WorkerConfig,
  runner: LibreOfficeRunner
): http.Server {
  return http.createServer(
    async (req: IncomingMessage, res: ServerResponse) => {
      try {
        const urlPath = (req.url || "/").split("?")[0];

        if (req.method === "GET" && urlPath === "/health") {
          const stats = runner.getStats();
          sendJson(res, 200, {
            status: stats.libreOfficeAvailable ? "ok" : "degraded",
            engine: "libreoffice-headless",
            sofficeAvailable: stats.libreOfficeAvailable,
            busy: stats.busy,
            activeJobs: stats.activeJobs,
            queueDepth: stats.queueDepth,
            maxConcurrentJobs: stats.maxConcurrentJobs,
            maxFileSizeBytes: config.maxFileSizeBytes,
          });
          return;
        }

        if (req.method === "POST" && urlPath === "/convert") {
          // 1. Authenticate internal gateway secret using constant-time comparison
          const rawSecret = String(req.headers["x-internal-secret"] || "").trim();
          if (!constantTimeSecretMatches(rawSecret, config.internalSecret)) {
            sendJson(res, 401, {
              error: "Unauthorized",
              code: "Unauthorized",
              message: "Invalid or missing internal worker secret.",
              retryable: false,
            });
            return;
          }

          // 2. Require authenticated user scope header (never log user docs)
          const rawUserId = String(req.headers["x-user-id"] || "").trim();
          if (!rawUserId) {
            sendJson(res, 400, {
              error: "BadRequest",
              code: "BadRequest",
              message: "X-User-Id header is required.",
              retryable: false,
            });
            return;
          }

          // Allow small multipart framing overhead (512 KB) above maxFileSizeBytes
          const maxBody = config.maxFileSizeBytes + 524_288;
          const rawBody = await readBoundedBody(req, maxBody);
          const contentType = String(req.headers["content-type"] || "");

          let parsed: ParsedConvertRequest;
          if (contentType.toLowerCase().includes("multipart/form-data")) {
            parsed = parseMultipartConvertPayload(rawBody, contentType);
          } else {
            const headerName = String(
              req.headers["x-file-name"] || "document.docx"
            ).trim();
            const rawOrient = String(
              req.headers["x-orientation"] || ""
            ).toLowerCase();
            const rawFit = String(
              req.headers["x-fit-to-page"] || ""
            ).toLowerCase();
            parsed = {
              fileBuffer: rawBody,
              fileName: headerName,
              orientation:
                rawOrient === "landscape" || rawOrient === "portrait"
                  ? rawOrient
                  : undefined,
              fitToPage:
                rawFit === "true"
                  ? true
                  : rawFit === "false"
                  ? false
                  : undefined,
            };
          }

          const result = await runner.convertToPdf({
            buffer: parsed.fileBuffer,
            originalFileName: parsed.fileName,
            userId: rawUserId,
            orientation: parsed.orientation,
            fitToPage: parsed.fitToPage,
          });

          if (!res.headersSent) {
            res.writeHead(200, {
              "Content-Type": "application/pdf",
              "Content-Length": String(result.pdfBuffer.length),
              "Content-Disposition": 'attachment; filename="converted.pdf"',
              "X-Vertex-Page-Count": String(result.pageCount),
              "X-Vertex-Engine": result.engine,
              "X-Vertex-Duration-Ms": String(result.durationMs),
              "X-Content-Type-Options": "nosniff",
            });
            res.end(result.pdfBuffer);
          }
          return;
        }

        sendJson(res, 404, {
          error: "NotFound",
          code: "NotFound",
          message: "Endpoint not found.",
          retryable: false,
        });
      } catch (err: unknown) {
        if (err instanceof WorkerValidationError) {
          sendJson(res, err.statusCode, {
            error: err.code,
            code: err.code,
            message: err.message,
            retryable: err.retryable,
          });
          return;
        }
        sendJson(res, 500, {
          error: "InternalServerError",
          code: "InternalServerError",
          message: "Office conversion worker encountered an internal error.",
          retryable: true,
        });
      }
    }
  );
}

async function startWorker(): Promise<void> {
  const config = loadWorkerConfig();
  await cleanupOrphanTempDirs(config.tempRootDir);

  const runner = new LibreOfficeRunner(config);
  const server = createWorkerServer(config, runner);

  const reaperInterval = setInterval(() => {
    void cleanupOrphanTempDirs(config.tempRootDir);
  }, 5 * 60 * 1000);
  reaperInterval.unref();

  const shutdown = () => {
    clearInterval(reaperInterval);
    server.close(() => {
      void cleanupOrphanTempDirs(config.tempRootDir, 0).finally(() => {
        process.exit(0);
      });
    });
  };
  process.on("SIGTERM", shutdown);
  process.on("SIGINT", shutdown);

  server.listen(config.port, config.host, () => {
    // Log operational status only — never log secrets, user IDs, or document names/bytes
    console.log(
      `[vertex-office-converter] Listening on ${config.host}:${config.port} (soffice=${
        config.libreOfficeBin ? "available" : "missing"
      }, maxConcurrency=${config.maxConcurrentJobs})`
    );
  });
}

if (require.main === module) {
  void startWorker();
}
