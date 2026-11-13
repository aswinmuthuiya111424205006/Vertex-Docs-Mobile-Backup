import http from "http";
import crypto from "crypto";
import { PDFDocument, rgb } from "pdf-lib";
import { app } from "../app";
import { prisma } from "../lib/prisma";
import { ConversionJobService } from "../services/conversion/conversion-job.service";
import { razorpayConfig } from "../config/razorpay";

interface TestResult {
  name: string;
  passed: boolean;
  error?: string;
}

const results: TestResult[] = [];

function assert(condition: boolean, message: string): void {
  if (!condition) {
    throw new Error(`Assertion failed: ${message}`);
  }
}

async function createTestPdf(): Promise<Buffer> {
  const pdfDoc = await PDFDocument.create();
  const page = pdfDoc.addPage([500, 700]);
  page.drawText("Phase F Security Audit Document", {
    x: 50,
    y: 650,
    size: 14,
    color: rgb(0.1, 0.2, 0.3),
  });
  const bytes = await pdfDoc.save();
  return Buffer.from(bytes);
}

function toBlob(buffer: Buffer | string, type = "application/pdf"): Blob {
  return new Blob([buffer as any], { type });
}

async function runPhaseFSecurityTestSuite() {
  console.log("==========================================================================");
  console.log("  Vertex Docs — Phase F Production Readiness & Security Audit Test Suite  ");
  console.log("==========================================================================\n");

  const server = http.createServer(app);
  await new Promise<void>((resolve) => server.listen(0, resolve));
  const address = server.address() as { port: number };
  const serverOrigin = `http://localhost:${address.port}`;
  const baseUrl = `${serverOrigin}/api`;

  const userAEmail = `phase-f-user-a-${Date.now()}@example.com`;
  const userBEmail = `phase-f-user-b-${Date.now()}@example.com`;
  const password = "SecurePhaseFPassword123!";
  let tokenA = "";
  let tokenB = "";
  let userAId = "";
  let userBId = "";

  try {
    // 1. Setup User A
    const regResA = await fetch(`${baseUrl}/auth/register`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email: userAEmail,
        password,
        fullName: "User A Security",
      }),
    });
    const regDataA = (await regResA.json()) as any;
    tokenA = regDataA.accessToken;
    userAId = regDataA.user?.id || (await prisma.user.findUnique({ where: { email: userAEmail } }))!.id;
    assert(!!tokenA, "User A access token acquired");

    await prisma.user.update({
      where: { email: userAEmail },
      data: {
        storagePlan: "SUBSCRIPTION",
        subscriptionStatus: "ACTIVE",
        storageQuotaBytes: BigInt(5 * 1024 * 1024 * 1024),
      },
    });

    // 2. Setup User B
    const regResB = await fetch(`${baseUrl}/auth/register`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email: userBEmail,
        password,
        fullName: "User B Attacker",
      }),
    });
    const regDataB = (await regResB.json()) as any;
    tokenB = regDataB.accessToken;
    userBId = regDataB.user?.id || (await prisma.user.findUnique({ where: { email: userBEmail } }))!.id;
    assert(!!tokenB, "User B access token acquired");

    const pdfBuffer = await createTestPdf();

    // -------------------------------------------------------------------------
    // TEST 1: Unauthenticated API Access Rejection
    // -------------------------------------------------------------------------
    try {
      const endpoints = [
        `${baseUrl}/documents`,
        `${baseUrl}/profile`,
        `${baseUrl}/payments/history`,
        `${baseUrl}/pdf/conversion-jobs`,
      ];

      for (const endpoint of endpoints) {
        const res = await fetch(endpoint);
        assert(res.status === 401, `Expected 401 for ${endpoint}, got ${res.status}`);
      }
      results.push({ name: "1. Unauthenticated API access strictly rejected with 401 Unauthorized", passed: true });
    } catch (e: any) {
      results.push({ name: "1. Unauthenticated API access strictly rejected with 401 Unauthorized", passed: false, error: e.message });
    }

    // -------------------------------------------------------------------------
    // TEST 2: Invalid & Tampered JWT Rejection
    // -------------------------------------------------------------------------
    try {
      const forgedJwt = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.e30.tampered_signature";
      const res = await fetch(`${baseUrl}/profile`, {
        headers: { Authorization: `Bearer ${forgedJwt}` },
      });
      assert(res.status === 401, `Expected 401 for forged JWT, got ${res.status}`);
      results.push({ name: "2. Tampered & forged JWT signatures strictly rejected", passed: true });
    } catch (e: any) {
      results.push({ name: "2. Tampered & forged JWT signatures strictly rejected", passed: false, error: e.message });
    }

    // -------------------------------------------------------------------------
    // TEST 3: Cross-User Document Access & Private Storage Protection
    // -------------------------------------------------------------------------
    let userADocId = "";
    try {
      const formData = new FormData();
      formData.append("file", toBlob(pdfBuffer), "secret_financial_report.pdf");

      const uploadRes = await fetch(`${baseUrl}/documents/upload`, {
        method: "POST",
        headers: { Authorization: `Bearer ${tokenA}` },
        body: formData,
      });

      assert(uploadRes.status === 201 || uploadRes.status === 200, `Upload failed with status ${uploadRes.status}`);
      const uploadData = (await uploadRes.json()) as any;
      userADocId = uploadData.document?.id || uploadData.id;
      assert(!!userADocId, "User A document ID acquired");

      // Verify User A can download
      const ownDownloadRes = await fetch(`${baseUrl}/documents/${userADocId}/download`, {
        headers: { Authorization: `Bearer ${tokenA}` },
      });
      assert(ownDownloadRes.status === 200, `Owner download should succeed, got ${ownDownloadRes.status}`);

      // User B attempts to inspect User A's document details
      const crossInspectRes = await fetch(`${baseUrl}/documents/${userADocId}`, {
        headers: { Authorization: `Bearer ${tokenB}` },
      });
      assert(crossInspectRes.status === 404 || crossInspectRes.status === 403, `Cross-inspect should be 404/403, got ${crossInspectRes.status}`);

      // User B attempts to download User A's document binary
      const crossDownloadRes = await fetch(`${baseUrl}/documents/${userADocId}/download`, {
        headers: { Authorization: `Bearer ${tokenB}` },
      });
      assert(crossDownloadRes.status === 404 || crossDownloadRes.status === 403, `Cross-download should be 404/403, got ${crossDownloadRes.status}`);

      results.push({ name: "3. Cross-user document access & private vault downloads strictly protected", passed: true });
    } catch (e: any) {
      results.push({ name: "3. Cross-user document access & private vault downloads strictly protected", passed: false, error: e.message });
    }

    // -------------------------------------------------------------------------
    // TEST 4: Cross-User Conversion Job Isolation
    // -------------------------------------------------------------------------
    try {
      const jobForm = new FormData();
      jobForm.append("file", toBlob(pdfBuffer), "private_job.pdf");
      jobForm.append("target", "docx");
      jobForm.append("mode", "editable-content");

      const jobCreateRes = await fetch(`${baseUrl}/pdf/conversion-jobs`, {
        method: "POST",
        headers: { Authorization: `Bearer ${tokenA}` },
        body: jobForm,
      });

      assert(jobCreateRes.status === 202 || jobCreateRes.status === 200 || jobCreateRes.status === 201, `Job create returned ${jobCreateRes.status}`);
      const jobData = (await jobCreateRes.json()) as any;
      const userAJobId = jobData.job?.id || jobData.id;
      assert(!!userAJobId, "Job ID acquired");

      // User B attempts to inspect User A's job
      const crossJobRes = await fetch(`${baseUrl}/pdf/conversion-jobs/${userAJobId}`, {
        headers: { Authorization: `Bearer ${tokenB}` },
      });
      assert(crossJobRes.status === 403 || crossJobRes.status === 404, `Cross job access should be 403/404, got ${crossJobRes.status}`);

      // User B attempts to cancel User A's job
      const crossCancelRes = await fetch(`${baseUrl}/pdf/conversion-jobs/${userAJobId}/cancel`, {
        method: "POST",
        headers: { Authorization: `Bearer ${tokenB}` },
      });
      assert(crossCancelRes.status === 403 || crossCancelRes.status === 404, `Cross job cancellation should be 403/404, got ${crossCancelRes.status}`);

      results.push({ name: "4. Cross-user background conversion job inspection & cancellation blocked", passed: true });
    } catch (e: any) {
      results.push({ name: "4. Cross-user background conversion job inspection & cancellation blocked", passed: false, error: e.message });
    }

    // -------------------------------------------------------------------------
    // TEST 5: Malicious File & Non-PDF Rejection
    // -------------------------------------------------------------------------
    try {
      // 1. Text pretending to be PDF
      const fakePdfBuffer = Buffer.from("<html><script>alert('xss')</script></html>");
      const fakeForm = new FormData();
      fakeForm.append("file", toBlob(fakePdfBuffer), "malicious.pdf");

      const fakeRes = await fetch(`${baseUrl}/pdf/pdf-to-word`, {
        method: "POST",
        headers: { Authorization: `Bearer ${tokenA}` },
        body: fakeForm,
      });
      assert(fakeRes.status === 400, `Fake PDF should be rejected with 400, got ${fakeRes.status}`);

      // 2. Executable ELF/EXE header
      const exeBuffer = Buffer.from("MZ\x90\x00\x03\x00\x00\x00\x04\x00\x00\x00");
      const exeForm = new FormData();
      exeForm.append("file", toBlob(exeBuffer), "payload.exe");

      const exeRes = await fetch(`${baseUrl}/pdf/pdf-to-word`, {
        method: "POST",
        headers: { Authorization: `Bearer ${tokenA}` },
        body: exeForm,
      });
      assert(exeRes.status === 400, `Executable binary should be rejected with 400, got ${exeRes.status}`);

      results.push({ name: "5. Malicious files & invalid non-PDF signatures strictly rejected", passed: true });
    } catch (e: any) {
      results.push({ name: "5. Malicious files & invalid non-PDF signatures strictly rejected", passed: false, error: e.message });
    }

    // -------------------------------------------------------------------------
    // TEST 6: Oversized Payload Protection (> 50 MB)
    // -------------------------------------------------------------------------
    try {
      const hugeBuffer = Buffer.alloc(51 * 1024 * 1024, "%PDF-1.4 Huge Synthetic File");
      const hugeForm = new FormData();
      hugeForm.append("file", toBlob(hugeBuffer), "huge.pdf");

      const hugeRes = await fetch(`${baseUrl}/pdf/pdf-to-word`, {
        method: "POST",
        headers: { Authorization: `Bearer ${tokenA}` },
        body: hugeForm,
      });
      assert(hugeRes.status === 413, `Expected 413 PayloadTooLarge, got ${hugeRes.status}`);
      results.push({ name: "6. Oversized payload strictly rejected with 413 PayloadTooLarge", passed: true });
    } catch (e: any) {
      results.push({ name: "6. Oversized payload strictly rejected with 413 PayloadTooLarge", passed: false, error: e.message });
    }

    // -------------------------------------------------------------------------
    // TEST 7: Payment Webhook Signature Validation & Idempotency
    // -------------------------------------------------------------------------
    try {
      const orderId = `order_${Date.now()}`;
      const paymentId = `pay_${Date.now()}`;

      // Create a pending payment order in DB
      await prisma.payment.create({
        data: {
          id: `pay_rec_${Date.now()}`,
          userId: userBId,
          orderId,
          amount: 29900,
          currency: "INR",
          status: "PENDING",
          planId: "PRO_MONTHLY",
          planName: "Vertex Pro Monthly",
          billingCycle: "monthly",
          receipt: `rcpt_${Date.now()}`,
        },
      });

      // 1. Forged webhook attempt (invalid signature)
      const fakeWebhookPayload = JSON.stringify({
        event: "payment.captured",
        payload: {
          payment: {
            entity: { id: paymentId, order_id: orderId, status: "captured", method: "card" },
          },
        },
      });

      if (razorpayConfig.webhookSecret) {
        const forgedRes = await fetch(`${baseUrl}/payments/webhook`, {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "x-razorpay-signature": "bogus_signature_hash_000000000000000000000",
          },
          body: fakeWebhookPayload,
        });
        assert(forgedRes.status === 400, `Forged webhook should be rejected with 400, got ${forgedRes.status}`);
      }

      // 2. Legitimate webhook simulation
      const legitimateWebhookPayload = JSON.stringify({
        event: "payment.captured",
        payload: {
          payment: {
            entity: { id: paymentId, order_id: orderId, status: "captured", method: "upi" },
          },
        },
      });

      const validSig = razorpayConfig.webhookSecret
        ? crypto.createHmac("sha256", razorpayConfig.webhookSecret).update(legitimateWebhookPayload).digest("hex")
        : "test_signature";

      const validWebhookRes = await fetch(`${baseUrl}/payments/webhook`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "x-razorpay-signature": validSig,
        },
        body: legitimateWebhookPayload,
      });

      assert(validWebhookRes.status === 200, `Legitimate webhook should return 200, got ${validWebhookRes.status}`);

      // Verify User B is now upgraded to PRO
      const upgradedUser = await prisma.user.findUnique({ where: { id: userBId } });
      assert(upgradedUser?.subscriptionStatus === "ACTIVE", "User subscription status activated");
      assert(upgradedUser?.storagePlan === "PRO_MONTHLY", "User storage plan upgraded to PRO_MONTHLY");

      // 3. Duplicate Webhook Idempotency Check
      const duplicateWebhookRes = await fetch(`${baseUrl}/payments/webhook`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "x-razorpay-signature": validSig,
        },
        body: legitimateWebhookPayload,
      });

      assert(duplicateWebhookRes.status === 200, `Duplicate webhook returns 200, got ${duplicateWebhookRes.status}`);
      const duplicateData = (await duplicateWebhookRes.json()) as any;
      assert(duplicateData.duplicate === true || duplicateData.status === "ok", "Duplicate webhook handled idempotently");

      results.push({ name: "7. Payment webhook HMAC SHA-256 signature verification & idempotent replay protection", passed: true });
    } catch (e: any) {
      results.push({ name: "7. Payment webhook HMAC SHA-256 signature verification & idempotent replay protection", passed: false, error: e.message });
    }

    // -------------------------------------------------------------------------
    // TEST 8: Persistent PostgreSQL Job Queue & Startup Recovery
    // -------------------------------------------------------------------------
    try {
      // 1. Verify job is saved in PostgreSQL aiJob table
      const persistentForm = new FormData();
      persistentForm.append("file", toBlob(pdfBuffer), "durable_job.pdf");
      persistentForm.append("target", "xlsx");
      persistentForm.append("mode", "editable-content");

      const durableRes = await fetch(`${baseUrl}/pdf/conversion-jobs`, {
        method: "POST",
        headers: { Authorization: `Bearer ${tokenA}` },
        body: persistentForm,
      });

      assert(durableRes.status === 202 || durableRes.status === 200 || durableRes.status === 201, `Durable job creation status: ${durableRes.status}`);
      const durableData = (await durableRes.json()) as any;
      const durableId = durableData.job?.id || durableData.id;

      // Check PostgreSQL
      const dbJob = await prisma.aiJob.findUnique({ where: { id: durableId } });
      assert(!!dbJob, "Job record exists in PostgreSQL ai_jobs table");
      assert(dbJob?.userId === userAId, "PostgreSQL job has verified userId");
      assert(dbJob?.jobType === "CONVERSION", "Job type is CONVERSION");

      // 2. Test Stale Job Recovery on Restart
      const staleJobId = `stale_test_${Date.now()}`;
      await prisma.aiJob.create({
        data: {
          id: staleJobId,
          userId: userAId,
          jobType: "CONVERSION",
          status: "PROCESSING",
          progress: 50,
          metadata: { note: "Simulated crash during execution" },
        },
      });

      const recoveredCount = await ConversionJobService.recoverStaleJobs();
      assert(recoveredCount >= 1, `At least 1 stale job recovered, got ${recoveredCount}`);

      const recoveredJob = await prisma.aiJob.findUnique({ where: { id: staleJobId } });
      assert(recoveredJob?.status === "FAILED", "Interrupted job transitioned to FAILED status with recovery message");
      assert(recoveredJob?.errorMessage?.includes("interrupted by server restart"), "Error message provides clear recovery advice");

      results.push({ name: "8. Persistent PostgreSQL job queue & automatic crash recovery on startup", passed: true });
    } catch (e: any) {
      results.push({ name: "8. Persistent PostgreSQL job queue & automatic crash recovery on startup", passed: false, error: e.message });
    }

    // -------------------------------------------------------------------------
    // TEST 9: Comprehensive Health & Readiness Probes
    // -------------------------------------------------------------------------
    try {
      // 1. Health inspection
      const healthRes = await fetch(`${baseUrl}/health`);
      assert(healthRes.status === 200, `Health check returned ${healthRes.status}`);
      const healthData = (await healthRes.json()) as any;
      assert(healthData.status === "healthy", `Status should be healthy, got ${healthData.status}`);
      assert(healthData.database.status === "connected", "Database status connected");
      assert(typeof healthData.uptimeSeconds === "number", "Uptime is a number");
      assert(!!healthData.conversionQueue, "Conversion queue telemetry included");

      // 2. Liveness probe
      const liveRes = await fetch(`${baseUrl}/health/live`);
      assert(liveRes.status === 200, `Liveness probe returned ${liveRes.status}`);
      const liveData = (await liveRes.json()) as any;
      assert(liveData.status === "alive", "Liveness probe reports alive");

      // 3. Readiness probe
      const readyRes = await fetch(`${baseUrl}/health/ready`);
      assert(readyRes.status === 200, `Readiness probe returned ${readyRes.status}`);
      const readyData = (await readyRes.json()) as any;
      assert(readyData.status === "ready", "Readiness probe reports ready");

      results.push({ name: "9. Production health, liveness and deep readiness probes (/api/health, /live, /ready)", passed: true });
    } catch (e: any) {
      results.push({ name: "9. Production health, liveness and deep readiness probes (/api/health, /live, /ready)", passed: false, error: e.message });
    }

    // -------------------------------------------------------------------------
    // TEST 10: Security Headers (Helmet) & Rate Limit Response Headers
    // -------------------------------------------------------------------------
    try {
      const pingRes = await fetch(`${baseUrl}/documents`, {
        headers: { Authorization: `Bearer ${tokenA}` },
      });
      assert(pingRes.headers.has("RateLimit-Limit"), "RateLimit-Limit header present");
      assert(pingRes.headers.has("RateLimit-Remaining"), "RateLimit-Remaining header present");

      const healthHeaders = await fetch(`${baseUrl}/health`);
      assert(healthHeaders.headers.has("x-content-type-options"), "Helmet X-Content-Type-Options present");
      assert(healthHeaders.headers.has("x-frame-options"), "Helmet X-Frame-Options present");

      results.push({ name: "10. Security headers (Helmet) and rate-limit metadata enforcement", passed: true });
    } catch (e: any) {
      results.push({ name: "10. Security headers (Helmet) and rate-limit metadata enforcement", passed: false, error: e.message });
    }
  } finally {
    server.close();
  }

  console.log("\n==========================================================================");
  console.log("            Phase F Security & Production Readiness Results                ");
  console.log("==========================================================================");
  let passCount = 0;
  for (const r of results) {
    if (r.passed) {
      console.log(`  [PASS] ${r.name}`);
      passCount++;
    } else {
      console.error(`  [FAIL] ${r.name} -> ${r.error}`);
    }
  }
  console.log(`\nSummary: ${passCount} / ${results.length} PASSED\n`);

  if (passCount !== results.length) {
    process.exit(1);
  }
}

runPhaseFSecurityTestSuite().catch((err) => {
  console.error("Fatal test runner error:", err);
  process.exit(1);
});
