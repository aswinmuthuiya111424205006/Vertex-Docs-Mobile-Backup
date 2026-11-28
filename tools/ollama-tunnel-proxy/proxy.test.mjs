import assert from "node:assert/strict";
import http from "node:http";
import crypto from "node:crypto";
import { createOllamaProxyServer, validateProxyToken } from "./proxy.mjs";

const TEST_TOKEN = crypto.randomBytes(32).toString("hex");

async function startMockOllamaUpstream() {
  let lastAuthHeader = null;
  const server = http.createServer((req, res) => {
    lastAuthHeader = req.headers.authorization || null;
    if (req.method === "GET" && req.url === "/api/tags") {
      res.writeHead(200, { "Content-Type": "application/json" });
      res.end(JSON.stringify({ models: [{ name: "qwen3:1.7b", model: "qwen3:1.7b" }] }));
      return;
    }

    if (req.method === "POST" && req.url === "/api/chat") {
      const chunks = [];
      req.on("data", (c) => chunks.push(c));
      req.on("end", () => {
        const body = JSON.parse(Buffer.concat(chunks).toString("utf8"));
        if (body.stream) {
          res.writeHead(200, { "Content-Type": "application/x-ndjson" });
          res.write(JSON.stringify({ message: { role: "assistant", thinking: "pondering", content: "" }, done: false }) + "\n");
          setTimeout(() => {
            res.write(JSON.stringify({ message: { role: "assistant", content: "Hello" }, done: false }) + "\n");
            res.end(JSON.stringify({ message: { role: "assistant", content: " world" }, done: true, eval_count: 12 }) + "\n");
          }, 25);
          return;
        }
        if (body.simulateTimeout) {
          return; // Intentionally hang to test proxy timeout
        }
        res.writeHead(200, { "Content-Type": "application/json" });
        res.end(
          JSON.stringify({
            model: body.model || "qwen3:1.7b",
            message: { role: "assistant", content: "Mock reply", thinking: "step 1" },
            eval_count: 10,
            prompt_eval_count: 5,
          })
        );
      });
      return;
    }

    if (req.method === "POST" && req.url === "/api/generate") {
      res.writeHead(200, { "Content-Type": "application/json" });
      res.end(JSON.stringify({ response: "Generated text", eval_count: 8 }));
      return;
    }

    res.writeHead(404);
    res.end("Not found");
  });

  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  const addr = server.address();
  return {
    server,
    url: `http://127.0.0.1:${addr.port}`,
    getLastAuthHeader: () => lastAuthHeader,
  };
}

async function run() {
  console.log("Running Ollama Tunnel Proxy Security Tests...");

  // 0. Fail-closed token validation
  assert.throws(() => validateProxyToken(""), /OLLAMA_PROXY_TOKEN/);
  assert.throws(() => validateProxyToken("short-token"), /at least 32/);
  console.log("[PASS] 0. Startup rejects missing or short OLLAMA_PROXY_TOKEN");

  const upstream = await startMockOllamaUpstream();
  const proxy = createOllamaProxyServer({
    token: TEST_TOKEN,
    upstreamUrl: upstream.url,
    maxBodyBytes: 1024 * 1024,
    timeoutMs: 150,
    rateLimitWindowMs: 60_000,
    rateLimitMax: 8,
  });

  await new Promise((resolve) => proxy.listen(0, "127.0.0.1", resolve));
  const proxyAddr = proxy.address();
  const proxyUrl = `http://127.0.0.1:${proxyAddr.port}`;

  try {
    // 1. Missing token -> 401
    const noAuth = await fetch(`${proxyUrl}/api/tags`);
    assert.equal(noAuth.status, 401);
    console.log("[PASS] 1. Missing token rejected with 401");

    // 2. Invalid bearer token -> 401
    const badAuth = await fetch(`${proxyUrl}/api/tags`, {
      headers: { Authorization: "Bearer wrong-token-value" },
    });
    assert.equal(badAuth.status, 401);
    console.log("[PASS] 2. Invalid bearer token rejected with 401");

    // 3. Valid bearer token -> 200 & strips client auth header from upstream
    const okTags = await fetch(`${proxyUrl}/api/tags`, {
      headers: { Authorization: `Bearer ${TEST_TOKEN}` },
    });
    assert.equal(okTags.status, 200);
    const tagsJson = await okTags.json();
    assert.equal(tagsJson.models[0].name, "qwen3:1.7b");
    assert.equal(upstream.getLastAuthHeader(), null, "Proxy should not leak proxy token to local Ollama");
    console.log("[PASS] 3. Valid bearer token succeeds on GET /api/tags");

    // 4. Unsupported & admin endpoints rejected
    const adminPull = await fetch(`${proxyUrl}/api/pull`, {
      method: "POST",
      headers: { Authorization: `Bearer ${TEST_TOKEN}`, "Content-Type": "application/json" },
      body: JSON.stringify({ name: "llama3" }),
    });
    assert.equal(adminPull.status, 403);

    const adminDelete = await fetch(`${proxyUrl}/api/delete`, {
      method: "DELETE",
      headers: { Authorization: `Bearer ${TEST_TOKEN}` },
    });
    assert.equal(adminDelete.status, 403);

    const wrongMethod = await fetch(`${proxyUrl}/api/chat`, {
      method: "GET",
      headers: { Authorization: `Bearer ${TEST_TOKEN}` },
    });
    assert.equal(wrongMethod.status, 405);
    console.log("[PASS] 4. Admin endpoints (403) and disallowed methods (405) rejected");

    // 5. Oversized request (> 1 MB) -> 413
    const hugeBody = "a".repeat(1024 * 1024 + 128);
    const oversized = await fetch(`${proxyUrl}/api/generate`, {
      method: "POST",
      headers: { Authorization: `Bearer ${TEST_TOKEN}`, "Content-Type": "application/json" },
      body: hugeBody,
    });
    assert.equal(oversized.status, 413);
    console.log("[PASS] 5. Oversized request (>1MB) rejected with 413");

    // 6. Streaming response without buffering
    const streamRes = await fetch(`${proxyUrl}/api/chat`, {
      method: "POST",
      headers: { Authorization: `Bearer ${TEST_TOKEN}`, "Content-Type": "application/json" },
      body: JSON.stringify({ model: "qwen3:1.7b", messages: [{ role: "user", content: "Hi" }], stream: true }),
    });
    assert.equal(streamRes.status, 200);
    const streamText = await streamRes.text();
    assert.ok(streamText.includes('"thinking":"pondering"'));
    assert.ok(streamText.includes("Hello"));
    assert.ok(streamText.includes("world"));
    console.log("[PASS] 6. Streaming NDJSON response passes through cleanly");

    // 7. Timeout -> 504
    const timeoutRes = await fetch(`${proxyUrl}/api/chat`, {
      method: "POST",
      headers: { Authorization: `Bearer ${TEST_TOKEN}`, "Content-Type": "application/json" },
      body: JSON.stringify({ simulateTimeout: true, stream: false }),
    });
    assert.equal(timeoutRes.status, 504);
    console.log("[PASS] 7. Upstream timeout returns 504 GatewayTimeout");

    // 8. Rate limiting -> 429 (we already made 7 authorized requests; next few hit max=8)
    let hit429 = false;
    for (let i = 0; i < 4; i++) {
      const r = await fetch(`${proxyUrl}/api/tags`, {
        headers: { Authorization: `Bearer ${TEST_TOKEN}` },
      });
      if (r.status === 429) {
        hit429 = true;
        break;
      }
    }
    assert.equal(hit429, true, "Expected 429 TooManyRequests after exceeding rate limit");
    console.log("[PASS] 8. Rate limiter enforces 429 TooManyRequests");

    console.log("All 9 Ollama Tunnel Proxy tests passed!");
  } finally {
    proxy.close();
    upstream.server.close();
  }
}

run().catch((err) => {
  console.error("Proxy test failed:", err);
  process.exit(1);
});
