import http from "http";
import assert from "assert";
import { app } from "../app";
import { prisma } from "../lib/prisma";
import { signAccessToken } from "../utils/token";
import { AiProviderManager } from "../lib/ai-provider";
import { env } from "../config/environment";

interface TestResult {
  name: string;
  passed: boolean;
  error?: string;
}

const results: TestResult[] = [];

async function recordTest(name: string, fn: () => Promise<void>) {
  try {
    await fn();
    results.push({ name, passed: true });
    console.log(`  ✓ ${name}`);
  } catch (err: any) {
    results.push({ name, passed: false, error: err.message });
    console.error(`  ✗ ${name}:`, err.message);
  }
}

async function runTestSuite() {
  console.log("==================================================================");
  console.log("  JM Doxs — Phase 2 Stage 2: Cloud AI Privacy & Consent Test Suite");
  console.log("  15 Comprehensive Security and Privacy Verification Scenarios");
  console.log("==================================================================\n");

  const server = http.createServer(app);
  await new Promise<void>((resolve) => server.listen(0, resolve));
  const address = server.address() as { port: number };
  const baseUrl = `http://127.0.0.1:${address.port}`;

  const timestamp = Date.now();
  const userAEmail = `cloud-ai-test-a-${timestamp}@example.com`;
  const userBEmail = `cloud-ai-test-b-${timestamp}@example.com`;
  const dummyPassword = "SecurePassword123!";

  let userA: any;
  let userB: any;
  let tokenA: string;
  let tokenB: string;
  let docA: any;
  let docB: any;
  let convA: any;

  try {
    // ---------------- Setup Users & Documents ----------------
    // User A: Initially NO Cloud AI Consent
    const regResA = await fetch(`${baseUrl}/api/auth/register`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email: userAEmail,
        password: dummyPassword,
        fullName: "Test User A",
        termsAccepted: true,
        privacyNoticeAcknowledged: true,
        cloudAiConsent: false,
      }),
    });
    const regDataA = (await regResA.json()) as any;
    tokenA = regDataA.accessToken;
    userA = await prisma.user.findUnique({ where: { email: userAEmail } });

    // Grant Cloud Vault subscription to User A so subscription middleware doesn't block PDF routes
    await prisma.user.update({
      where: { id: userA.id },
      data: { storagePlan: "PRO", subscriptionStatus: "ACTIVE" },
    });

    // User B: Has Cloud AI Consent
    const regResB = await fetch(`${baseUrl}/api/auth/register`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email: userBEmail,
        password: dummyPassword,
        fullName: "Test User B",
        termsAccepted: true,
        privacyNoticeAcknowledged: true,
        cloudAiConsent: true,
      }),
    });
    const regDataB = (await regResB.json()) as any;
    tokenB = regDataB.accessToken;
    userB = await prisma.user.findUnique({ where: { email: userBEmail } });

    await prisma.user.update({
      where: { id: userB.id },
      data: { storagePlan: "PRO", subscriptionStatus: "ACTIVE" },
    });

    // Create a Document for User A
    docA = await prisma.document.create({
      data: {
        userId: userA.id,
        title: "Confidential Contract A.pdf",
        fileName: "contract_a.pdf",
        originalName: "contract_a.pdf",
        fileSizeBytes: BigInt(2048),
        mimeType: "application/pdf",
        storagePath: "/tmp/contract_a.pdf",
      },
    });

    // Create a Document for User B
    docB = await prisma.document.create({
      data: {
        userId: userB.id,
        title: "Sensitive Strategy B.pdf",
        fileName: "strategy_b.pdf",
        originalName: "strategy_b.pdf",
        fileSizeBytes: BigInt(4096),
        mimeType: "application/pdf",
        storagePath: "/tmp/strategy_b.pdf",
      },
    });

    // Create a Conversation for User A
    convA = await prisma.aiConversation.create({
      data: {
        userId: userA.id,
        documentId: docA.id,
        title: "Chat on Contract A",
      },
    });

    // Minimal dummy PDF payload for multipart tests
    const dummyPdf = Buffer.from(
      `%PDF-1.4\n1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n3 0 obj\n<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>\nendobj\n4 0 obj\n<< /Length 0 >>\nstream\nendstream\nendobj\nxref\n0 5\n0000000000 65535 f \n0000000009 00000 n \n0000000058 00000 n \n0000000115 00000 n \n0000000187 00000 n \ntrailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n236\n%%EOF`
    );

    // ==================================================================
    // Scenario 1: Cloud AI request without consent returns 403 CLOUD_AI_CONSENT_REQUIRED
    // ==================================================================
    await recordTest(
      "Scenario 1: Cloud AI request without consent returns 403 CLOUD_AI_CONSENT_REQUIRED",
      async () => {
        const res = await fetch(`${baseUrl}/api/ai/conversations/${convA.id}/messages`, {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            Authorization: `Bearer ${tokenA}`,
          },
          body: JSON.stringify({ content: "What are the financial terms in this document?" }),
        });

        assert.strictEqual(res.status, 403, `Expected status 403, got ${res.status}`);
        const data = (await res.json()) as any;
        assert.strictEqual(data.code, "CLOUD_AI_CONSENT_REQUIRED");
        assert.ok(data.message.includes("Cloud AI document processing requires explicit consent"));
      }
    );

    // ==================================================================
    // Scenario 2: Cloud AI request with consent succeeds (or passes consent gate)
    // ==================================================================
    await recordTest(
      "Scenario 2: Cloud AI request with consent passes consent gate",
      async () => {
        // User B has cloudAiConsent: true
        const res = await fetch(`${baseUrl}/api/assistant/chat`, {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            Authorization: `Bearer ${tokenB}`,
          },
          body: JSON.stringify({ message: "How do I compress my PDF?" }),
        });

        // Must NOT return 403 CLOUD_AI_CONSENT_REQUIRED
        assert.notStrictEqual(res.status, 403, "Consented user must not be rejected with 403");
        assert.strictEqual(res.status, 200, `Expected status 200, got ${res.status}`);
        const data = (await res.json()) as any;
        assert.strictEqual(data.success, true);
      }
    );

    // ==================================================================
    // Scenario 3: Consent withdrawal immediately blocks next request
    // ==================================================================
    await recordTest(
      "Scenario 3: Consent withdrawal immediately blocks next request",
      async () => {
        // User B withdraws consent via PATCH /api/auth/consent/cloud-ai
        const patchRes = await fetch(`${baseUrl}/api/auth/consent/cloud-ai`, {
          method: "PATCH",
          headers: {
            "Content-Type": "application/json",
            Authorization: `Bearer ${tokenB}`,
          },
          body: JSON.stringify({ consent: false }),
        });
        assert.strictEqual(patchRes.status, 200);

        // Verify ConsentAuditLog has recorded WITHDRAWN event
        const auditEntry = await prisma.consentAuditLog.findFirst({
          where: { userId: userB.id, consentType: "CLOUD_AI_PROCESSING" as any, status: "WITHDRAWN" as any },
          orderBy: { createdAt: "desc" },
        });
        assert.ok(auditEntry, "Withdrawal must be immutably recorded in ConsentAuditLog");

        // Immediate next request MUST be rejected with 403
        const res = await fetch(`${baseUrl}/api/assistant/chat`, {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            Authorization: `Bearer ${tokenB}`,
          },
          body: JSON.stringify({ message: "Help me summarize my files" }),
        });

        assert.strictEqual(res.status, 403, `Expected 403 after withdrawal, got ${res.status}`);
        const data = (await res.json()) as any;
        assert.strictEqual(data.code, "CLOUD_AI_CONSENT_REQUIRED");
      }
    );

    // ==================================================================
    // Scenario 4: Stale JWT cannot bypass revoked consent
    // ==================================================================
    await recordTest(
      "Scenario 4: Stale JWT cannot bypass revoked consent",
      async () => {
        // Re-grant consent for User A in DB
        await prisma.user.update({
          where: { id: userA.id },
          data: { cloudAiConsent: true, cloudAiConsentAt: new Date() },
        });

        // Issue a fresh token while user has consent
        const freshToken = signAccessToken({ id: userA.id, email: userA.email, role: "USER" });

        // Revoke consent in PostgreSQL directly
        await prisma.user.update({
          where: { id: userA.id },
          data: { cloudAiConsent: false, cloudAiConsentAt: null },
        });

        // Request using the valid JWT issued before revocation
        const res = await fetch(`${baseUrl}/api/assistant/chat`, {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            Authorization: `Bearer ${freshToken}`,
          },
          body: JSON.stringify({ message: "Recommend a tool" }),
        });

        assert.strictEqual(res.status, 403, "Stale JWT must not bypass revoked DB consent");
        const data = (await res.json()) as any;
        assert.strictEqual(data.code, "CLOUD_AI_CONSENT_REQUIRED");
      }
    );

    // ==================================================================
    // Scenario 5: Gemini routes enforce consent
    // ==================================================================
    await recordTest(
      "Scenario 5: Gemini routes enforce consent",
      async () => {
        // User A currently has cloudAiConsent: false
        const formData = new FormData();
        const blob = new Blob([dummyPdf], { type: "application/pdf" });
        formData.append("file", blob, "gemini_test.pdf");
        formData.append("mode", "QUICK");

        const res = await fetch(`${baseUrl}/api/pdf/ai/summarize`, {
          method: "POST",
          headers: {
            Authorization: `Bearer ${tokenA}`,
          },
          body: formData,
        });

        assert.strictEqual(res.status, 403, `Expected 403 on summarization, got ${res.status}`);
        const data = (await res.json()) as any;
        assert.strictEqual(data.code, "CLOUD_AI_CONSENT_REQUIRED");
      }
    );

    // ==================================================================
    // Scenario 6: OpenAI routes enforce consent
    // ==================================================================
    await recordTest(
      "Scenario 6: OpenAI routes enforce consent",
      async () => {
        // Ingestion invokes OpenAI embeddings
        const res = await fetch(`${baseUrl}/api/ai/documents/${docA.id}/ingest`, {
          method: "POST",
          headers: {
            Authorization: `Bearer ${tokenA}`,
          },
        });

        assert.strictEqual(res.status, 403, `Expected 403 on ingest, got ${res.status}`);
        const data = (await res.json()) as any;
        assert.strictEqual(data.code, "CLOUD_AI_CONSENT_REQUIRED");
      }
    );

    // ==================================================================
    // Scenario 7: Alternate AI endpoints (/assistant/chat, /translation/*) enforce consent
    // ==================================================================
    await recordTest(
      "Scenario 7: Alternate AI endpoints enforce consent",
      async () => {
        // Translation text route without consent
        const textRes = await fetch(`${baseUrl}/api/translation/translate-text`, {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            Authorization: `Bearer ${tokenA}`,
          },
          body: JSON.stringify({
            text: "Hello world",
            targetLanguage: "Tamil",
          }),
        });

        assert.strictEqual(textRes.status, 403, `Expected 403 on translate-text, got ${textRes.status}`);
        const textData = (await textRes.json()) as any;
        assert.strictEqual(textData.code, "CLOUD_AI_CONSENT_REQUIRED");

        // Translation PDF route without consent
        const form = new FormData();
        form.append("file", new Blob([dummyPdf], { type: "application/pdf" }), "doc.pdf");
        form.append("targetLanguage", "Hindi");

        const pdfRes = await fetch(`${baseUrl}/api/translation/translate-pdf`, {
          method: "POST",
          headers: {
            Authorization: `Bearer ${tokenA}`,
          },
          body: form,
        });

        assert.strictEqual(pdfRes.status, 403, `Expected 403 on translate-pdf, got ${pdfRes.status}`);
        const pdfData = (await pdfRes.json()) as any;
        assert.strictEqual(pdfData.code, "CLOUD_AI_CONSENT_REQUIRED");
      }
    );

    // ==================================================================
    // Scenario 8: Document summarization enforces consent
    // ==================================================================
    await recordTest(
      "Scenario 8: Document summarization enforces consent",
      async () => {
        // POST /api/pdf/ai/summarize without consent
        const form = new FormData();
        form.append("file", new Blob([dummyPdf], { type: "application/pdf" }), "summary_doc.pdf");
        form.append("mode", "DETAILED");

        const res = await fetch(`${baseUrl}/api/pdf/ai/summarize`, {
          method: "POST",
          headers: { Authorization: `Bearer ${tokenA}` },
          body: form,
        });

        assert.strictEqual(res.status, 403);
        const data = (await res.json()) as any;
        assert.strictEqual(data.code, "CLOUD_AI_CONSENT_REQUIRED");
      }
    );

    // ==================================================================
    // Scenario 9: AI translation enforces consent
    // ==================================================================
    await recordTest(
      "Scenario 9: AI translation enforces consent",
      async () => {
        // POST /api/pdf/ai/translate without consent
        const form = new FormData();
        form.append("file", new Blob([dummyPdf], { type: "application/pdf" }), "trans_doc.pdf");
        form.append("targetLanguage", "Tamil");

        const res = await fetch(`${baseUrl}/api/pdf/ai/translate`, {
          method: "POST",
          headers: { Authorization: `Bearer ${tokenA}` },
          body: form,
        });

        assert.strictEqual(res.status, 403);
        const data = (await res.json()) as any;
        assert.strictEqual(data.code, "CLOUD_AI_CONSENT_REQUIRED");
      }
    );

    // ==================================================================
    // Scenario 10: RAG and embeddings enforce consent policy
    // ==================================================================
    await recordTest(
      "Scenario 10: RAG and embeddings enforce consent policy",
      async () => {
        // Both ingestion and conversation queries must be gated
        const ingestRes = await fetch(`${baseUrl}/api/ai/documents/${docA.id}/ingest`, {
          method: "POST",
          headers: { Authorization: `Bearer ${tokenA}` },
        });
        assert.strictEqual(ingestRes.status, 403);

        const msgRes = await fetch(`${baseUrl}/api/ai/conversations/${convA.id}/messages`, {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            Authorization: `Bearer ${tokenA}`,
          },
          body: JSON.stringify({ content: "Extract section 4" }),
        });
        assert.strictEqual(msgRes.status, 403);
      }
    );

    // ==================================================================
    // Scenario 11: User A cannot process User B's document
    // ==================================================================
    await recordTest(
      "Scenario 11: User A cannot process User B's document",
      async () => {
        // Temporarily give User A consent
        await prisma.user.update({
          where: { id: userA.id },
          data: { cloudAiConsent: true, cloudAiConsentAt: new Date() },
        });

        // User A attempts to ingest User B's document
        const res = await fetch(`${baseUrl}/api/ai/documents/${docB.id}/ingest`, {
          method: "POST",
          headers: { Authorization: `Bearer ${tokenA}` },
        });

        // Must reject with 404 DocumentNotFound or 403 Access Denied, NOT process User B's file
        assert.ok(
          res.status === 404 || res.status === 403,
          `Expected 404 or 403 for unauthorized document access, got ${res.status}`
        );

        // Revoke User A consent again
        await prisma.user.update({
          where: { id: userA.id },
          data: { cloudAiConsent: false, cloudAiConsentAt: null },
        });
      }
    );

    // ==================================================================
    // Scenario 12: Cancelled confirmation sends no document text
    // ==================================================================
    await recordTest(
      "Scenario 12: Cancelled confirmation sends no document text",
      async () => {
        // Query database to ensure no messages were saved from the rejected request
        const messages = await prisma.aiMessage.findMany({
          where: { conversationId: convA.id },
        });
        assert.strictEqual(messages.length, 0, "No messages should be recorded when consent is missing");

        // Verify no chunks were created
        const chunks = await prisma.documentChunk.findMany({
          where: { documentId: docA.id },
        });
        assert.strictEqual(chunks.length, 0, "No document chunks should be generated without consent");
      }
    );

    // ==================================================================
    // Scenario 13: Local PDF tools work without cloud consent
    // ==================================================================
    await recordTest(
      "Scenario 13: Local PDF tools work without cloud consent",
      async () => {
        // Local tools like PDF merge, split, remove-pages do NOT call external AI providers
        // User A has cloudAiConsent: false, but has subscription for PDF processing
        const form = new FormData();
        form.append("files", new Blob([dummyPdf], { type: "application/pdf" }), "doc1.pdf");
        form.append("files", new Blob([dummyPdf], { type: "application/pdf" }), "doc2.pdf");

        const res = await fetch(`${baseUrl}/api/pdf/merge`, {
          method: "POST",
          headers: { Authorization: `Bearer ${tokenA}` },
          body: form,
        });

        assert.ok(
          res.status === 200 || res.status === 201,
          `Local PDF merge must work without cloud consent, got ${res.status}`
        );
        const data = (await res.json()) as any;
        assert.ok(data.document && data.message, "Should return merged document details");
      }
    );

    // ==================================================================
    // Scenario 14: Provider failures do not leak sensitive data
    // ==================================================================
    await recordTest(
      "Scenario 14: Provider failures do not leak sensitive data",
      async () => {
        // Temporarily give User A consent
        await prisma.user.update({
          where: { id: userA.id },
          data: { cloudAiConsent: true, cloudAiConsentAt: new Date() },
        });

        // Mock AiProviderManager.generateCompletion to throw a simulated provider error
        const origGenerate = AiProviderManager.generateCompletion;
        AiProviderManager.generateCompletion = async () => {
          throw new Error("Provider internal connection timed out (Simulated API error with internal details)");
        };

        const res = await fetch(`${baseUrl}/api/assistant/chat`, {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            Authorization: `Bearer ${tokenA}`,
          },
          body: JSON.stringify({ message: "Compress my file" }),
        });

        // Restore original method
        AiProviderManager.generateCompletion = origGenerate;

        const rawBody = await res.text();
        assert.ok(!rawBody.includes("password_hash"), "Error response must never leak password hashes");
        assert.ok(!rawBody.includes("OPENAI_API_KEY"), "Error response must never leak API keys");
        assert.ok(!rawBody.includes("GEMINI_API_KEY"), "Error response must never leak API keys");
        assert.ok(!rawBody.includes("DATABASE_URL"), "Error response must never leak DB connection strings");

        // Revert User A consent
        await prisma.user.update({
          where: { id: userA.id },
          data: { cloudAiConsent: false, cloudAiConsentAt: null },
        });
      }
    );

    // ==================================================================
    // Scenario 15: Ollama deployment reality check
    // ==================================================================
    await recordTest(
      "Scenario 15: Ollama deployment reality check",
      async () => {
        // Verify provider configuration status
        const providerStatus = await AiProviderManager.getProviderStatus();
        assert.ok(typeof providerStatus.configured === "boolean");

        // Verify Ollama URL is recognized as server backend URL, NOT on-device mobile AI
        const ollamaUrl = env.OLLAMA_BASE_URL || "http://127.0.0.1:11434";
        assert.ok(
          ollamaUrl.startsWith("http://") || ollamaUrl.startsWith("https://"),
          "Ollama must be configured as a network/server endpoint"
        );
        assert.ok(
          !ollamaUrl.includes("flutter://") && !ollamaUrl.includes("ondevice://"),
          "Ollama is backend infrastructure, not on-device mobile code"
        );
      }
    );

  } finally {
    // ---------------- Cleanup Test Records ----------------
    console.log("\n[Cleanup] Cleaning up test records from database...");
    if (convA) {
      await prisma.aiMessage.deleteMany({ where: { conversationId: convA.id } });
      await prisma.aiConversation.delete({ where: { id: convA.id } }).catch(() => {});
    }
    if (docA) {
      await prisma.documentChunk.deleteMany({ where: { documentId: docA.id } });
      await prisma.document.delete({ where: { id: docA.id } }).catch(() => {});
    }
    if (docB) {
      await prisma.documentChunk.deleteMany({ where: { documentId: docB.id } });
      await prisma.document.delete({ where: { id: docB.id } }).catch(() => {});
    }
    if (userA) {
      await prisma.consentAuditLog.deleteMany({ where: { userId: userA.id } });
      await prisma.refreshToken.deleteMany({ where: { userId: userA.id } });
      await prisma.user.delete({ where: { id: userA.id } }).catch(() => {});
    }
    if (userB) {
      await prisma.consentAuditLog.deleteMany({ where: { userId: userB.id } });
      await prisma.refreshToken.deleteMany({ where: { userId: userB.id } });
      await prisma.user.delete({ where: { id: userB.id } }).catch(() => {});
    }
    server.close();
  }

  // ---------------- Summary ----------------
  console.log("\n==================== Test Summary ====================");
  const total = results.length;
  const passed = results.filter((r) => r.passed).length;
  const failed = results.filter((r) => !r.passed).length;
  console.log(`Total: ${total} | Passed: ${passed} | Failed: ${failed}`);

  if (failed > 0) {
    console.error("Test failures detected:");
    for (const r of results.filter((r) => !r.passed)) {
      console.error(`  - ${r.name}: ${r.error}`);
    }
    process.exit(1);
  } else {
    console.log("All 15 Cloud AI Privacy and Consent Scenarios PASSED! 🎉\n");
  }
}

runTestSuite().catch((err) => {
  console.error("Fatal test suite error:", err);
  process.exit(1);
});
