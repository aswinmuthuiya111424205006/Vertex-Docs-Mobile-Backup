import http from "node:http";
import crypto from "node:crypto";
import { URL } from "node:url";

const DEFAULT_HOST = "127.0.0.1";
const DEFAULT_PORT = 8787;
const DEFAULT_UPSTREAM_URL = "http://127.0.0.1:11434";
const DEFAULT_MAX_BODY_BYTES = 1024 * 1024; // 1 MB
const DEFAULT_TIMEOUT_MS = 65_000;
const DEFAULT_RATE_LIMIT_WINDOW_MS = 60_000;
const DEFAULT_RATE_LIMIT_MAX = 30;
const MIN_TOKEN_LENGTH = 32;

const ALLOWED_ROUTES = new Map([
  ["GET /api/tags", true],
  ["POST /api/chat", true],
  ["POST /api/generate", true],
]);

const ADMIN_PATH_PREFIXES = [
  "/api/pull",
  "/api/push",
  "/api/delete",
  "/api/create",
  "/api/copy",
  "/api/blobs",
  "/api/show",
];

function sendJsonError(res, statusCode, error, message, extraHeaders = {}) {
  if (res.headersSent) return;
  const payload = JSON.stringify({ error, message });
  res.writeHead(statusCode, {
    "Content-Type": "application/json; charset=utf-8",
    "Cache-Control": "no-store",
    ...extraHeaders,
  });
  res.end(payload);
}

/**
 * Constant-time Bearer token validation using SHA-256 digests so token length is never leaked.
 */
export function verifyBearerToken(authHeader, expectedToken) {
  if (typeof authHeader !== "string" || !expectedToken) return false;
  const match = /^Bearer\s+(.+)$/i.exec(authHeader.trim());
  if (!match) return false;
  const provided = match[1].trim();
  if (!provided) return false;

  const expectedDigest = crypto.createHash("sha256").update(expectedToken, "utf8").digest();
  const providedDigest = crypto.createHash("sha256").update(provided, "utf8").digest();
  return crypto.timingSafeEqual(expectedDigest, providedDigest);
}

export function validateProxyToken(token) {
  if (typeof token !== "string" || token.trim().length < MIN_TOKEN_LENGTH) {
    throw new Error(
      `OLLAMA_PROXY_TOKEN is required and must be at least ${MIN_TOKEN_LENGTH} characters long.`
    );
  }
  return token.trim();
}

export function createOllamaProxyServer(options = {}) {
  const token = validateProxyToken(options.token ?? process.env.OLLAMA_PROXY_TOKEN);
  const upstreamUrl = new URL(options.upstreamUrl ?? process.env.OLLAMA_UPSTREAM_URL ?? DEFAULT_UPSTREAM_URL);
  const maxBodyBytes = Number(options.maxBodyBytes ?? process.env.OLLAMA_PROXY_MAX_BODY_BYTES ?? DEFAULT_MAX_BODY_BYTES);
  const timeoutMs = Number(options.timeoutMs ?? process.env.OLLAMA_PROXY_TIMEOUT_MS ?? DEFAULT_TIMEOUT_MS);
  const rateLimitWindowMs = Number(
    options.rateLimitWindowMs ?? process.env.OLLAMA_PROXY_RATE_WINDOW_MS ?? DEFAULT_RATE_LIMIT_WINDOW_MS
  );
  const rateLimitMax = Number(
    options.rateLimitMax ?? process.env.OLLAMA_PROXY_RATE_MAX ?? DEFAULT_RATE_LIMIT_MAX
  );

  const rateHits = new Map();
  const cleanupTimer = setInterval(() => {
    const now = Date.now();
    for (const [key, entry] of rateHits.entries()) {
      if (entry.resetAt <= now) rateHits.delete(key);
    }
  }, rateLimitWindowMs);
  cleanupTimer.unref();

  function checkRateLimit(clientKey) {
    const now = Date.now();
    let entry = rateHits.get(clientKey);
    if (!entry || entry.resetAt <= now) {
      entry = { count: 1, resetAt: now + rateLimitWindowMs };
      rateHits.set(clientKey, entry);
      return { allowed: true, retryAfterSec: 0 };
    }
    entry.count += 1;
    if (entry.count > rateLimitMax) {
      const retryAfterSec = Math.max(1, Math.ceil((entry.resetAt - now) / 1000));
      return { allowed: false, retryAfterSec };
    }
    return { allowed: true, retryAfterSec: 0 };
  }

  const server = http.createServer((req, res) => {
    const startedAt = Date.now();
    const method = (req.method || "GET").toUpperCase();
    let pathname = "/";
    try {
      const parsed = new URL(req.url || "/", "http://127.0.0.1");
      pathname = parsed.pathname;
    } catch {
      return sendJsonError(res, 400, "BadRequest", "Malformed request URL.");
    }

    // 1. Constant-time Bearer token check (never log Authorization header)
    if (!verifyBearerToken(req.headers.authorization, token)) {
      console.warn(`[OllamaProxy] ${method} ${pathname} -> 401 Unauthorized`);
      return sendJsonError(res, 401, "Unauthorized", "Valid Bearer token is required.");
    }

    // 2. Rate limiting
    const clientKey = req.socket.remoteAddress || "127.0.0.1";
    const rate = checkRateLimit(clientKey);
    if (!rate.allowed) {
      console.warn(`[OllamaProxy] ${method} ${pathname} -> 429 RateLimited`);
      return sendJsonError(
        res,
        429,
        "TooManyRequests",
        "Rate limit exceeded for local Ollama proxy.",
        { "Retry-After": String(rate.retryAfterSec) }
      );
    }

    // 3. Reject administrative endpoints explicitly
    if (ADMIN_PATH_PREFIXES.some((prefix) => pathname === prefix || pathname.startsWith(`${prefix}/`))) {
      console.warn(`[OllamaProxy] ${method} ${pathname} -> 403 Forbidden (Admin endpoint blocked)`);
      return sendJsonError(res, 403, "Forbidden", "Administrative Ollama endpoints are disabled.");
    }

    // 4. Allowlist check for HTTP method + path
    const routeKey = `${method} ${pathname}`;
    if (!ALLOWED_ROUTES.has(routeKey)) {
      const samePathOtherMethod = Array.from(ALLOWED_ROUTES.keys()).some((k) => k.endsWith(` ${pathname}`));
      const status = samePathOtherMethod ? 405 : 404;
      console.warn(`[OllamaProxy] ${method} ${pathname} -> ${status}`);
      return sendJsonError(
        res,
        status,
        samePathOtherMethod ? "MethodNotAllowed" : "NotFound",
        samePathOtherMethod ? `Method ${method} is not allowed on ${pathname}.` : `Endpoint ${pathname} is not allowed.`
      );
    }

    // 5. Enforce 1 MB body limit on POST requests before forwarding
    const contentLengthHeader = req.headers["content-length"];
    if (contentLengthHeader && Number(contentLengthHeader) > maxBodyBytes) {
      console.warn(`[OllamaProxy] ${method} ${pathname} -> 413 PayloadTooLarge`);
      return sendJsonError(res, 413, "PayloadTooLarge", `Request body exceeds ${maxBodyBytes} byte limit.`);
    }

    const chunks = [];
    let receivedBytes = 0;
    let aborted = false;

    req.on("data", (chunk) => {
      if (aborted) return;
      receivedBytes += chunk.length;
      if (receivedBytes > maxBodyBytes) {
        aborted = true;
        console.warn(`[OllamaProxy] ${method} ${pathname} -> 413 PayloadTooLarge`);
        sendJsonError(res, 413, "PayloadTooLarge", `Request body exceeds ${maxBodyBytes} byte limit.`);
        req.destroy();
        return;
      }
      chunks.push(chunk);
    });

    req.on("end", () => {
      if (aborted) return;
      const bodyBuffer = chunks.length > 0 ? Buffer.concat(chunks) : undefined;

      const forwardHeaders = {
        Accept: req.headers.accept || "application/json",
      };
      if (bodyBuffer) {
        forwardHeaders["Content-Type"] = req.headers["content-type"] || "application/json";
        forwardHeaders["Content-Length"] = String(bodyBuffer.length);
      }

      const upstreamReq = http.request(
        {
          protocol: upstreamUrl.protocol,
          hostname: upstreamUrl.hostname,
          port: upstreamUrl.port || 11434,
          path: pathname,
          method,
          headers: forwardHeaders,
        },
        (upstreamRes) => {
          const statusCode = upstreamRes.statusCode || 502;
          const responseHeaders = {
            "Content-Type": upstreamRes.headers["content-type"] || "application/json",
            "Cache-Control": "no-store",
          };
          if (upstreamRes.headers["transfer-encoding"]) {
            responseHeaders["Transfer-Encoding"] = upstreamRes.headers["transfer-encoding"];
          }

          res.writeHead(statusCode, responseHeaders);
          // Stream chunks directly without buffering full response
          upstreamRes.pipe(res);

          upstreamRes.on("end", () => {
            clearTimeout(timer);
            const elapsed = Date.now() - startedAt;
            console.log(`[OllamaProxy] ${method} ${pathname} -> ${statusCode} (${elapsed}ms)`);
          });
        }
      );

      const timer = setTimeout(() => {
        upstreamReq.destroy(new Error("Upstream timeout"));
        if (!res.headersSent) {
          console.warn(`[OllamaProxy] ${method} ${pathname} -> 504 GatewayTimeout`);
          sendJsonError(res, 504, "GatewayTimeout", `Ollama upstream timed out after ${timeoutMs}ms.`);
        } else {
          res.end();
        }
      }, timeoutMs);

      upstreamReq.on("error", (err) => {
        clearTimeout(timer);
        if (!res.headersSent) {
          console.warn(`[OllamaProxy] ${method} ${pathname} -> 502 BadGateway (${err.message})`);
          sendJsonError(res, 502, "BadGateway", "Local Ollama upstream is unreachable.");
        } else {
          res.end();
        }
      });

      res.on("close", () => {
        clearTimeout(timer);
        if (!upstreamReq.destroyed) {
          upstreamReq.destroy();
        }
      });

      if (bodyBuffer) {
        upstreamReq.write(bodyBuffer);
      }
      upstreamReq.end();
    });

    req.on("error", () => {
      if (!aborted && !res.headersSent) {
        sendJsonError(res, 400, "BadRequest", "Error reading request stream.");
      }
    });
  });

  server.on("close", () => clearInterval(cleanupTimer));
  return server;
}

// Run directly when executed as CLI entrypoint
const isMain =
  typeof process !== "undefined" &&
  process.argv[1] &&
  import.meta.url === `file:///${process.argv[1].replace(/\\/g, "/")}`;

if (isMain) {
  let server;
  try {
    server = createOllamaProxyServer();
  } catch (err) {
    console.error(`[OllamaProxy] Startup failed: ${err.message}`);
    process.exit(1);
  }

  const port = Number(process.env.OLLAMA_PROXY_PORT || DEFAULT_PORT);
  server.listen(port, DEFAULT_HOST, () => {
    console.log(`[OllamaProxy] Listening exclusively on http://${DEFAULT_HOST}:${port}`);
    console.log(`[OllamaProxy] Forwarding allowed routes to ${process.env.OLLAMA_UPSTREAM_URL || DEFAULT_UPSTREAM_URL}`);
  });
}
