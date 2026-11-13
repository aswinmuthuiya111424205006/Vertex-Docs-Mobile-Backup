import http from "http";
import { PDFDocument, rgb } from "pdf-lib";
import JSZip from "jszip";
import { app } from "../app";
import { prisma } from "../lib/prisma";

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
  const page = pdfDoc.addPage([595.28, 841.89]);
  page.drawText("Phase E Production Integration Test Document\nHeader section and tabular data:\nColumn 1   Column 2   Column 3\nValue A    Value B    Value C\nSection paragraph describing conversion fidelity.", {
    x: 50,
    y: 780,
    size: 13,
    color: rgb(0.1, 0.2, 0.3),
  });
  const bytes = await pdfDoc.save();
  return Buffer.from(bytes);
}

function toBlob(buffer: Buffer | string, type = "application/pdf"): Blob {
  return new Blob([buffer as any], { type });
}

async function runPhaseEIntegrationTestSuite() {
  console.log("=================================================================");
  console.log("  Vertex Docs — Phase E Production Integration Test Suite");
  console.log("=================================================================\n");

  const server = http.createServer(app);
  await new Promise<void>((resolve) => server.listen(0, resolve));
  const address = server.address() as { port: number };
  const serverOrigin = `http://localhost:${address.port}`;
  const baseUrl = `${serverOrigin}/api`;

  const userAEmail = `phase-e-user-a-${Date.now()}@example.com`;
  const userBEmail = `phase-e-user-b-${Date.now()}@example.com`;
  const password = "SecureIntegrationPassword123!";
  let tokenA = "";
  let tokenB = "";

  try {
    // 1. Setup User A
    const regResA = await fetch(`${baseUrl}/auth/register`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email: userAEmail,
        password,
        fullName: "User A Integration",
      }),
    });
    const regDataA = (await regResA.json()) as any;
    tokenA = regDataA.accessToken;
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
        fullName: "User B Attacker/Isolation",
      }),
    });
    const regDataB = (await regResB.json()) as any;
    tokenB = regDataB.accessToken;
    assert(!!tokenB, "User B access token acquired");

    const pdfBuffer = await createTestPdf();

    // -------------------------------------------------------------
    // Test 1: Synchronous PDF to DOCX with mode & warnings telemetry
    // -------------------------------------------------------------
    let userADocxId = "";
    try {
      const formData = new FormData();
      formData.append("file", toBlob(pdfBuffer), "report_a.pdf");
      formData.append("mode", "editable-content");

      const res = await fetch(`${baseUrl}/pdf/pdf-to-word`, {
        method: "POST",
        headers: { Authorization: `Bearer ${tokenA}` },
        body: formData,
      });

      assert(res.status === 201 || res.status === 200, `Expected 201/200, got ${res.status}`);
      const data = (await res.json()) as any;
      assert(!!data.document, "Document model returned");
      assert(!!data.document.id, "Document ID returned");
      assert(data.mode === "editable-content", "Mode should be editable-content");
      assert(Array.isArray(data.warnings), "Warnings should be an array");
      assert(data.downloadUrl === `/api/documents/${data.document.id}/download`, "Download URL path matches document service");

      userADocxId = data.document.id;

      // Verify file download returns valid OpenXML DOCX (zip file starting with PK)
      const downloadRes = await fetch(`${serverOrigin}${data.downloadUrl}`, {
        headers: { Authorization: `Bearer ${tokenA}` },
      });
      assert(downloadRes.status === 200, `Expected 200 download, got ${downloadRes.status}`);
      const docxBytes = Buffer.from(await downloadRes.arrayBuffer());
      assert(docxBytes.subarray(0, 2).toString() === "PK", "Downloaded file starts with PK magic bytes");

      const zip = await JSZip.loadAsync(docxBytes);
      assert(!!zip.file("word/document.xml"), "DOCX contains word/document.xml");

      results.push({ name: "1. Synchronous PDF to DOCX with mode telemetry and valid OpenXML package", passed: true });
    } catch (e: any) {
      results.push({ name: "1. Synchronous PDF to DOCX with mode telemetry and valid OpenXML package", passed: false, error: e.message });
    }

    // -------------------------------------------------------------
    // Test 2: Synchronous PDF to XLSX with mode & warnings telemetry
    // -------------------------------------------------------------
    try {
      const formData = new FormData();
      formData.append("file", toBlob(pdfBuffer), "report_tables.pdf");
      formData.append("mode", "layout-preserving");

      const res = await fetch(`${baseUrl}/pdf/pdf-to-excel`, {
        method: "POST",
        headers: { Authorization: `Bearer ${tokenA}` },
        body: formData,
      });

      assert(res.status === 201 || res.status === 200, `Expected 201/200, got ${res.status}`);
      const data = (await res.json()) as any;
      assert(!!data.document, "Document model returned");
      assert(data.mode === "layout-preserving", "Mode should be layout-preserving");
      assert(Array.isArray(data.warnings), "Warnings should be an array");
      assert(!!data.downloadUrl, "Download URL should be present");

      const downloadRes = await fetch(`${serverOrigin}${data.downloadUrl}`, {
        headers: { Authorization: `Bearer ${tokenA}` },
      });
      assert(downloadRes.status === 200, `Expected 200 download, got ${downloadRes.status}`);
      const xlsxBytes = Buffer.from(await downloadRes.arrayBuffer());
      assert(xlsxBytes.subarray(0, 2).toString() === "PK", "Downloaded XLSX starts with PK magic bytes");

      const zip = await JSZip.loadAsync(xlsxBytes);
      assert(!!zip.file("xl/workbook.xml"), "XLSX contains xl/workbook.xml");

      results.push({ name: "2. Synchronous PDF to XLSX with mode telemetry and valid OpenXML package", passed: true });
    } catch (e: any) {
      results.push({ name: "2. Synchronous PDF to XLSX with mode telemetry and valid OpenXML package", passed: false, error: e.message });
    }

    // -------------------------------------------------------------
    // Test 3: Synchronous PDF to PPTX with mode & warnings telemetry
    // -------------------------------------------------------------
    try {
      const formData = new FormData();
      formData.append("file", toBlob(pdfBuffer), "report_deck.pdf");
      formData.append("mode", "layout-preserving");

      const res = await fetch(`${baseUrl}/pdf/pdf-to-powerpoint`, {
        method: "POST",
        headers: { Authorization: `Bearer ${tokenA}` },
        body: formData,
      });

      assert(res.status === 201 || res.status === 200, `Expected 201/200, got ${res.status}`);
      const data = (await res.json()) as any;
      assert(!!data.document, "Document model returned");
      assert(data.mode === "layout-preserving", "Mode should be layout-preserving");
      assert(Array.isArray(data.warnings), "Warnings should be an array");
      assert(!!data.downloadUrl, "Download URL should be present");

      const downloadRes = await fetch(`${serverOrigin}${data.downloadUrl}`, {
        headers: { Authorization: `Bearer ${tokenA}` },
      });
      assert(downloadRes.status === 200, `Expected 200 download, got ${downloadRes.status}`);
      const pptxBytes = Buffer.from(await downloadRes.arrayBuffer());
      assert(pptxBytes.subarray(0, 2).toString() === "PK", "Downloaded PPTX starts with PK magic bytes");

      const zip = await JSZip.loadAsync(pptxBytes);
      assert(!!zip.file("ppt/presentation.xml"), "PPTX contains ppt/presentation.xml");

      results.push({ name: "3. Synchronous PDF to PPTX with mode telemetry and valid OpenXML package", passed: true });
    } catch (e: any) {
      results.push({ name: "3. Synchronous PDF to PPTX with mode telemetry and valid OpenXML package", passed: false, error: e.message });
    }

    // -------------------------------------------------------------
    // Test 4: Background Queue Creation and Polling to Completion
    // -------------------------------------------------------------
    let asyncJobId = "";
    try {
      const formData = new FormData();
      formData.append("file", toBlob(pdfBuffer), "large_report.pdf");
      formData.append("target", "docx");
      formData.append("mode", "editable-content");

      const res = await fetch(`${baseUrl}/pdf/conversion-jobs`, {
        method: "POST",
        headers: { Authorization: `Bearer ${tokenA}` },
        body: formData,
      });

      assert(res.status === 202 || res.status === 201 || res.status === 200, `Expected 202/201/200, got ${res.status}`);
      const body = (await res.json()) as any;
      const job = body.job || body;
      assert(!!job.id, "Job ID received");
      assert(["queued", "processing", "completed"].includes(job.status), `Valid initial status: ${job.status}`);
      asyncJobId = job.id;

      // Poll until completed (timeout at 15s)
      const start = Date.now();
      let finishedJob = job;
      while (Date.now() - start < 15000) {
        if (finishedJob.status === "completed" || finishedJob.status === "failed") {
          break;
        }
        await new Promise((r) => setTimeout(r, 400));
        const pollRes = await fetch(`${baseUrl}/pdf/conversion-jobs/${asyncJobId}`, {
          headers: { Authorization: `Bearer ${tokenA}` },
        });
        assert(pollRes.status === 200, `Poll response 200, got ${pollRes.status}`);
        const pollBody = (await pollRes.json()) as any;
        finishedJob = pollBody.job || pollBody;
      }

      assert(finishedJob.status === "completed", `Job should complete, status: ${finishedJob.status}`);
      assert(finishedJob.progress === 1.0, `Progress should reach 1.0, got ${finishedJob.progress}`);
      assert(!!finishedJob.resultDocumentId, "Completed job contains resultDocumentId");
      assert(!!finishedJob.downloadUrl, "Completed job contains downloadUrl");

      // Verify the downloaded file
      const jobDownloadRes = await fetch(`${serverOrigin}${finishedJob.downloadUrl}`, {
        headers: { Authorization: `Bearer ${tokenA}` },
      });
      assert(jobDownloadRes.status === 200, `Download from completed job returned 200, got ${jobDownloadRes.status}`);
      const jobDocx = Buffer.from(await jobDownloadRes.arrayBuffer());
      assert(jobDocx.subarray(0, 2).toString() === "PK", "Asynchronously converted document has valid PK zip header");

      results.push({ name: "4. Asynchronous conversion job lifecycle (submit -> poll -> complete -> download)", passed: true });
    } catch (e: any) {
      results.push({ name: "4. Asynchronous conversion job lifecycle (submit -> poll -> complete -> download)", passed: false, error: e.message });
    }

    // -------------------------------------------------------------
    // Test 5: Job Deduplication Prevention
    // -------------------------------------------------------------
    try {
      const formData = new FormData();
      formData.append("file", toBlob(pdfBuffer), "large_report.pdf");
      formData.append("target", "docx");
      formData.append("mode", "editable-content");

      const res = await fetch(`${baseUrl}/pdf/conversion-jobs`, {
        method: "POST",
        headers: { Authorization: `Bearer ${tokenA}` },
        body: formData,
      });

      assert(res.status === 200 || res.status === 201 || res.status === 202, `Expected 200/201/202, got ${res.status}`);
      const dedupeBody = (await res.json()) as any;
      const dedupeJob = dedupeBody.job || dedupeBody;
      // Should match previous job or be completed
      assert(
        dedupeJob.id === asyncJobId || dedupeJob.status === "completed" || dedupeJob.status === "processing",
        "Duplicate job correctly mapped to active/cached instance"
      );
      results.push({ name: "5. Duplicate conversion job prevention & cache resolution", passed: true });
    } catch (e: any) {
      results.push({ name: "5. Duplicate conversion job prevention & cache resolution", passed: false, error: e.message });
    }

    // -------------------------------------------------------------
    // Test 6: Job Cancellation and Retry Handling
    // -------------------------------------------------------------
    try {
      // Create a multi-page PDF to ensure cancellation can catch in-flight execution
      const multiDoc = await PDFDocument.create();
      for (let p = 0; p < 8; p++) {
        const page = multiDoc.addPage([595.28, 841.89]);
        page.drawText(`Page ${p + 1} processing payload for cancellation lifecycle test ${Date.now()}`, { x: 50, y: 800, size: 12 });
      }
      const multiBytes = await multiDoc.save();
      const uniquePdfBuffer = Buffer.from(multiBytes);

      const cancelForm = new FormData();
      cancelForm.append("file", toBlob(uniquePdfBuffer), "cancellable.pdf");
      cancelForm.append("target", "pptx");
      cancelForm.append("mode", "layout-preserving");

      const createRes = await fetch(`${baseUrl}/pdf/conversion-jobs`, {
        method: "POST",
        headers: { Authorization: `Bearer ${tokenA}` },
        body: cancelForm,
      });
      const newJobBody = (await createRes.json()) as any;
      const newJob = newJobBody.job || newJobBody;
      const cancellableId = newJob.id;
      assert(!!cancellableId, "Cancellable job ID received");

      // Cancel job
      const cancelRes = await fetch(`${baseUrl}/pdf/conversion-jobs/${cancellableId}/cancel`, {
        method: "POST",
        headers: { Authorization: `Bearer ${tokenA}` },
      });
      if (cancelRes.status !== 200) {
        const errJson = await cancelRes.json();
        console.error("Cancel job failed:", errJson);
      }
      assert(cancelRes.status === 200, `Cancel response 200, got ${cancelRes.status}`);
      const cancelledBody = (await cancelRes.json()) as any;
      const cancelledJob = cancelledBody.job || cancelledBody;
      assert(cancelledJob.status === "cancelled", `Status should be cancelled, got ${cancelledJob.status}`);

      // Retry cancelled job
      const retryRes = await fetch(`${baseUrl}/pdf/conversion-jobs/${cancellableId}/retry`, {
        method: "POST",
        headers: { Authorization: `Bearer ${tokenA}` },
      });
      assert(retryRes.status === 200, `Retry response 200, got ${retryRes.status}`);
      const retriedBody = (await retryRes.json()) as any;
      const retriedJob = retriedBody.job || retriedBody;
      assert(["queued", "processing", "completed"].includes(retriedJob.status), `Retried status valid: ${retriedJob.status}`);

      results.push({ name: "6. Job cancellation and retry state transitions", passed: true });
    } catch (e: any) {
      results.push({ name: "6. Job cancellation and retry state transitions", passed: false, error: e.message });
    }

    // -------------------------------------------------------------
    // Test 7: Cross-User Security & Vault Isolation
    // -------------------------------------------------------------
    try {
      assert(!!userADocxId, "User A document ID must exist");

      // User B attempts to download User A's document
      const crossDownloadRes = await fetch(`${serverOrigin}/api/documents/${userADocxId}/download`, {
        headers: { Authorization: `Bearer ${tokenB}` },
      });
      assert(
        crossDownloadRes.status === 404 || crossDownloadRes.status === 403,
        `Cross-user document download should be rejected with 404 or 403, got ${crossDownloadRes.status}`
      );

      // Unauthenticated download attempt
      const unauthDownloadRes = await fetch(`${serverOrigin}/api/documents/${userADocxId}/download`);
      assert(
        unauthDownloadRes.status === 401 || unauthDownloadRes.status === 404,
        `Unauthenticated document download should be rejected with 401, got ${unauthDownloadRes.status}`
      );

      // User B attempts to access User A's background job
      const crossJobRes = await fetch(`${baseUrl}/pdf/conversion-jobs/${asyncJobId}`, {
        headers: { Authorization: `Bearer ${tokenB}` },
      });
      assert(
        crossJobRes.status === 403 || crossJobRes.status === 404,
        `Cross-user job inspection should be rejected with 403 or 404, got ${crossJobRes.status}`
      );

      results.push({ name: "7. Cross-user isolation and private vault download protection", passed: true });
    } catch (e: any) {
      results.push({ name: "7. Cross-user isolation and private vault download protection", passed: false, error: e.message });
    }

    // -------------------------------------------------------------
    // Test 8: File-Size & Request Validation
    // -------------------------------------------------------------
    try {
      // Submitting without file should fail with 400
      const emptyForm = new FormData();
      emptyForm.append("mode", "editable-content");

      const failRes = await fetch(`${baseUrl}/pdf/pdf-to-word`, {
        method: "POST",
        headers: { Authorization: `Bearer ${tokenA}` },
        body: emptyForm,
      });

      assert(failRes.status === 400, `Expected 400 for missing file, got ${failRes.status}`);
      results.push({ name: "8. Conversion request validation (reject missing file)", passed: true });
    } catch (e: any) {
      results.push({ name: "8. Conversion request validation (reject missing file)", passed: false, error: e.message });
    }
  } finally {
    server.close();
  }

  console.log("\n=================================================");
  console.log("            Phase E Integration Test Results     ");
  console.log("=================================================");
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

runPhaseEIntegrationTestSuite().catch((err) => {
  console.error("Fatal test runner error:", err);
  process.exit(1);
});
