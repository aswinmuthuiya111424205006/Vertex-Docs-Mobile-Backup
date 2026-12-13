import assert from "node:assert/strict";
import http from "node:http";
import zlib from "node:zlib";
import express from "express";
import compression from "compression";

function createTestServer() {
  const testApp = express();
  testApp.use(
    compression({
      threshold: 1024,
      filter: (req, res) => {
        if (req.headers["x-no-compression"]) return false;
        const accept = String(req.headers.accept || "");
        const contentType = String(res.getHeader("Content-Type") || "");
        const path = req.path || "";
        if (
          accept.includes("text/event-stream") ||
          contentType.includes("text/event-stream") ||
          path.startsWith("/api/admin/events") ||
          path.startsWith("/api/wopi/")
        ) {
          return false;
        }
        return compression.filter(req, res);
      },
    })
  );

  testApp.get("/small", (_req, res) => {
    res.json({ ok: true });
  });

  testApp.get("/large", (_req, res) => {
    res.json({
      items: Array.from({ length: 40 }, (_, i) => ({
        id: `doc-${i}`,
        title: `Vertex Docs Sample Document ${i}`,
      })),
    });
  });

  testApp.get("/api/admin/events", (_req, res) => {
    res.setHeader("Content-Type", "text/event-stream");
    res.send(`data: ${"x".repeat(2048)}\n\n`);
  });

  testApp.get("/api/wopi/files/1/contents", (_req, res) => {
    res.setHeader("Content-Type", "application/json");
    res.send(JSON.stringify({ payload: "y".repeat(2048) }));
  });

  return testApp;
}

async function requestRaw(
  baseUrl: string,
  path: string,
  headers: Record<string, string> = {}
): Promise<{ status: number; headers: http.IncomingHttpHeaders; body: Buffer }> {
  return new Promise((resolve, reject) => {
    const req = http.request(`${baseUrl}${path}`, { method: "GET", headers }, (res) => {
      const chunks: Buffer[] = [];
      res.on("data", (chunk) => chunks.push(Buffer.from(chunk)));
      res.on("end", () =>
        resolve({
          status: res.statusCode ?? 0,
          headers: res.headers,
          body: Buffer.concat(chunks),
        })
      );
    });
    req.on("error", reject);
    req.end();
  });
}

async function main() {
  const server = http.createServer(createTestServer());
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  const addr = server.address() as { port: number };
  const baseUrl = `http://127.0.0.1:${addr.port}`;

  try {
    // 1. Small payload (< 1024 bytes) should NOT be compressed
    const small = await requestRaw(baseUrl, "/small", { "Accept-Encoding": "gzip" });
    assert.equal(small.status, 200);
    assert.equal(small.headers["content-encoding"], undefined);

    // 2. Large JSON payload (>= 1024 bytes) MUST be gzip-compressed and decompress cleanly
    const large = await requestRaw(baseUrl, "/large", { "Accept-Encoding": "gzip" });
    assert.equal(large.status, 200);
    assert.equal(large.headers["content-encoding"], "gzip");
    const decompressed = zlib.gunzipSync(large.body).toString("utf8");
    const parsed = JSON.parse(decompressed);
    assert.equal(parsed.items.length, 40);
    assert.ok(large.body.length < Buffer.byteLength(decompressed));

    // 3. SSE endpoint must NOT be compressed
    const sse = await requestRaw(baseUrl, "/api/admin/events", {
      "Accept-Encoding": "gzip",
      Accept: "text/event-stream",
    });
    assert.equal(sse.status, 200);
    assert.equal(sse.headers["content-encoding"], undefined);

    // 4. WOPI endpoint must NOT be compressed
    const wopi = await requestRaw(baseUrl, "/api/wopi/files/1/contents", {
      "Accept-Encoding": "gzip",
    });
    assert.equal(wopi.status, 200);
    assert.equal(wopi.headers["content-encoding"], undefined);

    // 5. x-no-compression header skips compression
    const optedOut = await requestRaw(baseUrl, "/large", {
      "Accept-Encoding": "gzip",
      "x-no-compression": "1",
    });
    assert.equal(optedOut.status, 200);
    assert.equal(optedOut.headers["content-encoding"], undefined);

    console.log("ALL_PHASE7B_COMPRESSION_TESTS_PASSED");
  } finally {
    await new Promise<void>((resolve) => server.close(() => resolve()));
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
