import http from "http";
import { PDFDocument, StandardFonts, rgb } from "pdf-lib";
import { app } from "../app";
import { prisma } from "../lib/prisma";
import { AiProviderManager } from "../lib/ai-provider";
import { EmailService } from "../services/email.service";
import { PdfIntelligenceService } from "../services/pdf-intelligence.service";
import { AppError } from "../errors/app-error";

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

async function createTextPdf(pagesContent: string[]): Promise<Buffer> {
  const pdfDoc = await PDFDocument.create();
  const font = await pdfDoc.embedFont(StandardFonts.Helvetica);

  for (const content of pagesContent) {
    const page = pdfDoc.addPage([600, 800]);
    const lines = content.split("\n");
    let y = 750;
    for (const line of lines) {
      page.drawText(line, { x: 40, y, size: 11, font, color: rgb(0, 0, 0) });
      y -= 16;
    }
  }
  return Buffer.from(await pdfDoc.save());
}

async function createBlankScannedPdf(pageCount: number): Promise<Buffer> {
  const pdfDoc = await PDFDocument.create();
  for (let i = 0; i < pageCount; i++) {
    pdfDoc.addPage([600, 800]);
  }
  return Buffer.from(await pdfDoc.save());
}

async function runTests(): Promise<void> {
  console.log("\n=================================================");
  console.log("  Vertex Docs Mobile — AI PDF Summarizer Tests");
  console.log("=================================================\n");

  const server = http.createServer(app);
  await new Promise<void>((resolve) => server.listen(0, resolve));
  const port = (server.address() as { port: number }).port;
  const baseUrl = `http://localhost:${port}/api`;

  const ts = Date.now();
  const testEmail = `pdf-summarizer-${ts}@example.com`;
  let accessToken = "";
  let userId = "";

  const origIsConfigured = AiProviderManager.isConfigured;
  const origGenerate = AiProviderManager.generateCompletion;
  const origExtract = PdfIntelligenceService.extractDocumentContent;

  try {
    // Verify OTP & register test user
    let otpCode = "";
    EmailService.registrationOtpSendOverride = async ({ otp }) => {
      otpCode = otp;
      return { delivered: true, status: "ACCEPTED", messageId: "sum-otp" };
    };
    await fetch(`${baseUrl}/auth/email-otp/send`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: testEmail }),
    });
    const verRes = await fetch(`${baseUrl}/auth/email-otp/verify`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: testEmail, otp: otpCode }),
    });
    const verData = (await verRes.json()) as any;
    EmailService.registrationOtpSendOverride = null;

    const regRes = await fetch(`${baseUrl}/auth/register`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email: testEmail,
        password: "StrongPassword123!",
        fullName: "Summarizer Tester",
        verificationTicket: verData.verificationTicket,
        termsAccepted: true,
        privacyNoticeAcknowledged: true,
        cloudAiConsent: true,
      }),
    });
    const regData = (await regRes.json()) as any;
    accessToken = regData.accessToken || regData.tokens?.accessToken;
    userId = regData.user?.id;
    assert(Boolean(accessToken && userId), "Failed to register test user");

    let aiCallCount = 0;
    (AiProviderManager as any).isConfigured = () => true;
    (AiProviderManager as any).generateCompletion = async (prompt: string) => {
      aiCallCount++;
      if (prompt.includes("Extract all key topics")) {
        return {
          text: "- Chunk finding from document [Page 1]",
          model: "test-model",
          tokensUsed: 120,
        };
      }
      return {
        text: JSON.stringify({
          summary: "## Document Overview\nVerified summary generated from extracted pages [Page 1].",
          keyTopics: ["Architecture", "Security"],
          importantFindings: ["Tenant isolation verified [Page 1]"],
          importantDefinitions: ["Vault: Local encrypted storage [Page 1]"],
          chapterBreakdown: [
            { chapterTitle: "Section 1", pageRange: "Pages 1-2", summary: "Overview of system." },
          ],
          conclusion: "All checks passed.",
          actionableRecommendations: ["Continue monitoring extraction quality."],
          pageReferences: [{ page: 1, topic: "Overview" }],
        }),
        model: "test-model",
        tokensUsed: 300,
      };
    };

    // 1. Normal text PDF
    try {
      const buf = await createTextPdf([
        "Vertex Docs Architecture Overview\nThis document describes secure PDF processing, tenant isolation, and encrypted storage across mobile clients.",
      ]);
      const res = await PdfIntelligenceService.summarize(userId, {
        fileBuffer: buf,
        fileName: "normal.pdf",
        mode: "EXECUTIVE",
        length: "MEDIUM",
        language: "en",
      });
      assert(res.totalPages === 1, "Expected 1 page");
      assert(res.processedPages.length === 1, "Expected 1 processed page");
      assert(!res.isPartialExtraction, "Should not be partial extraction");
      assert(res.importantDefinitions.length === 1, "Expected definitions");
      assert(res.actionableRecommendations.length === 1, "Expected recommendations");
      results.push({ name: "1. Normal text PDF summarization", passed: true });
    } catch (e: any) {
      results.push({ name: "1. Normal text PDF summarization", passed: false, error: e.message });
    }

    // 2. Multi-page PDF with repeated header/footer stripping
    try {
      const buf = await createTextPdf([
        "CONFIDENTIAL HEADER\nPage one introduces the quarterly financial performance and operational metrics.\nFooter Corp",
        "CONFIDENTIAL HEADER\nPage two covers risk mitigation, compliance audits, and engineering milestones.\nFooter Corp",
        "CONFIDENTIAL HEADER\nPage three outlines future roadmap targets and customer growth projections.\nFooter Corp",
      ]);
      const extracted = await PdfIntelligenceService.extractDocumentContent(buf, "multi.pdf");
      assert(extracted.totalPages === 3, "Expected 3 pages");
      assert(!extracted.pages[0].text.includes("CONFIDENTIAL HEADER"), "Header should be stripped");
      assert(!extracted.pages[0].text.includes("Footer Corp"), "Footer should be stripped");
      results.push({ name: "2. Multi-page PDF header/footer cleanup", passed: true });
    } catch (e: any) {
      results.push({ name: "2. Multi-page PDF header/footer cleanup", passed: false, error: e.message });
    }

    // 3. Large PDF page-based chunking (> 10,000 chars)
    try {
      aiCallCount = 0;
      const lineBlock = Array.from(
        { length: 45 },
        (_, i) => `Line ${i + 1}: Vertex Docs enterprise document processing validation.`
      ).join("\n");
      const buf = await createTextPdf([lineBlock, lineBlock, lineBlock, lineBlock, lineBlock]);
      const res = await PdfIntelligenceService.summarize(userId, {
        fileBuffer: buf,
        fileName: "large.pdf",
        mode: "DETAILED",
        length: "LONG",
      });
      assert(res.totalPages === 5, "Expected 5 pages");
      assert(aiCallCount > 1, `Expected multi-chunk map-reduce calls, got ${aiCallCount}`);
      results.push({ name: "3. Large PDF page-based chunking", passed: true });
    } catch (e: any) {
      results.push({ name: "3. Large PDF page-based chunking", passed: false, error: e.message });
    }

    // 4. Scanned/image-only PDF -> ScannedPdfOcrRequired (422)
    try {
      const buf = await createBlankScannedPdf(2);
      let caught: any = null;
      try {
        await PdfIntelligenceService.summarize(userId, {
          fileBuffer: buf,
          fileName: "scanned.pdf",
          mode: "QUICK",
        });
      } catch (err) {
        caught = err;
      }
      assert(caught instanceof AppError, "Expected AppError");
      assert(caught.statusCode === 422, `Expected 422, got ${caught.statusCode}`);
      assert(caught.errorType === "ScannedPdfOcrRequired", `Expected ScannedPdfOcrRequired, got ${caught.errorType}`);
      assert(caught.details?.scannedPages?.length === 2, "Expected 2 scanned pages");
      results.push({ name: "4. Scanned/image-only PDF returns ScannedPdfOcrRequired", passed: true });
    } catch (e: any) {
      results.push({ name: "4. Scanned/image-only PDF returns ScannedPdfOcrRequired", passed: false, error: e.message });
    }

    // 5. Scanned PDF + OCR text fallback succeeds
    try {
      const buf = await createBlankScannedPdf(1);
      const res = await PdfIntelligenceService.summarize(userId, {
        fileBuffer: buf,
        fileName: "scanned-ocr.pdf",
        mode: "QUICK",
        ocrText: "Recognized OCR text from scanned invoice number INV-2026-001 totaling $1,250.00.",
      });
      assert(res.usedOcr === true, "Expected usedOcr=true");
      assert(res.processedPages.includes(1), "Expected page 1 processed");
      results.push({ name: "5. Scanned PDF with OCR text succeeds", passed: true });
    } catch (e: any) {
      results.push({ name: "5. Scanned PDF with OCR text succeeds", passed: false, error: e.message });
    }

    // 6. Empty payload & Corrupted PDF
    try {
      let emptyErr: any = null;
      try {
        await PdfIntelligenceService.summarize(userId, {
          fileBuffer: Buffer.alloc(0),
          fileName: "empty.pdf",
          mode: "QUICK",
        });
      } catch (e) {
        emptyErr = e;
      }
      assert(emptyErr?.errorType === "EmptyPayload", "Expected EmptyPayload");

      let invalidErr: any = null;
      try {
        await PdfIntelligenceService.summarize(userId, {
          fileBuffer: Buffer.from("NOT_A_PDF_HEADER"),
          fileName: "bad.pdf",
          mode: "QUICK",
        });
      } catch (e) {
        invalidErr = e;
      }
      assert(invalidErr?.errorType === "InvalidPdf", "Expected InvalidPdf");

      let corruptErr: any = null;
      try {
        await PdfIntelligenceService.summarize(userId, {
          fileBuffer: Buffer.from("%PDF-1.7\n%%CORRUPT_XREF_STREAM_GARBAGE"),
          fileName: "corrupt.pdf",
          mode: "QUICK",
        });
      } catch (e) {
        corruptErr = e;
      }
      assert(corruptErr?.statusCode === 422, `Expected 422 for corrupt PDF, got ${corruptErr?.statusCode}`);
      results.push({ name: "6. Empty & corrupted PDF detection", passed: true });
    } catch (e: any) {
      results.push({ name: "6. Empty & corrupted PDF detection", passed: false, error: e.message });
    }

    // 7. Partial extraction warning & allowPartial=false rejection
    try {
      const buf = await createTextPdf([
        "Page 1 has ample readable text describing software architecture, testing, and security compliance.",
        "", // Scanned / empty page 2
      ]);
      let partialBlocked: any = null;
      try {
        await PdfIntelligenceService.summarize(userId, {
          fileBuffer: buf,
          fileName: "partial.pdf",
          mode: "QUICK",
          allowPartial: false,
        });
      } catch (e) {
        partialBlocked = e;
      }
      assert(partialBlocked?.errorType === "PartialExtractionError", "Expected PartialExtractionError");

      const partialOk = await PdfIntelligenceService.summarize(userId, {
        fileBuffer: buf,
        fileName: "partial.pdf",
        mode: "QUICK",
        allowPartial: true,
      });
      assert(partialOk.isPartialExtraction === true, "Expected isPartialExtraction=true");
      assert(partialOk.failedPages.includes(2), "Expected page 2 in failedPages");
      assert(Boolean(partialOk.extractionWarning), "Expected extractionWarning");
      results.push({ name: "7. Partial extraction warning and guard", passed: true });
    } catch (e: any) {
      results.push({ name: "7. Partial extraction warning and guard", passed: false, error: e.message });
    }

    // 8. Unsupported encoding & Encrypted PDF detection
    try {
      (PdfIntelligenceService as any).extractDocumentContent = async () => ({
        pages: [{ pageNumber: 1, text: "", charCount: 0, isScanned: false, isGarbled: true }],
        totalPages: 1,
        fullText: "",
      });
      let encErr: any = null;
      try {
        await PdfIntelligenceService.summarize(userId, {
          fileBuffer: Buffer.from("%PDF-1.4\n"),
          fileName: "garbled.pdf",
          mode: "QUICK",
        });
      } catch (e) {
        encErr = e;
      }
      assert(encErr?.errorType === "UnsupportedEncodingError", `Expected UnsupportedEncodingError, got ${encErr?.errorType}`);

      (PdfIntelligenceService as any).extractDocumentContent = async () => {
        throw new AppError(422, "EncryptedPdfError", "Password required", {
          reason: "Encrypted",
          recoveryAction: "Provide password",
        });
      };
      let pwdErr: any = null;
      try {
        await PdfIntelligenceService.summarize(userId, {
          fileBuffer: Buffer.from("%PDF-1.4\n"),
          fileName: "locked.pdf",
          mode: "QUICK",
        });
      } catch (e) {
        pwdErr = e;
      }
      assert(pwdErr?.errorType === "EncryptedPdfError", "Expected EncryptedPdfError");
      results.push({ name: "8. Unsupported encoding & encrypted PDF errors", passed: true });
    } catch (e: any) {
      results.push({ name: "8. Unsupported encoding & encrypted PDF errors", passed: false, error: e.message });
    } finally {
      (PdfIntelligenceService as any).extractDocumentContent = origExtract;
    }

    // 9. AI service failure -> 503 AiServiceError / AiProviderUnavailable
    try {
      (AiProviderManager as any).isConfigured = () => false;
      const buf = await createTextPdf([
        "Valid document text that requires an AI provider to summarize accurately.",
      ]);
      let aiDown: any = null;
      try {
        await PdfIntelligenceService.summarize(userId, {
          fileBuffer: buf,
          fileName: "ai-down.pdf",
          mode: "QUICK",
        });
      } catch (e) {
        aiDown = e;
      }
      assert(aiDown?.statusCode === 503, `Expected 503, got ${aiDown?.statusCode}`);
      assert(aiDown?.errorType === "AiProviderUnavailable", "Expected AiProviderUnavailable");
      results.push({ name: "9. AI service unavailable returns 503", passed: true });
    } catch (e: any) {
      results.push({ name: "9. AI service unavailable returns 503", passed: false, error: e.message });
    }

    // 10. HTTP POST /api/pdf/ai/summarize endpoint validation
    try {
      (AiProviderManager as any).isConfigured = () => true;
      await prisma.user.update({
        where: { id: userId },
        data: { storagePlan: "PRO", subscriptionStatus: "ACTIVE" },
      });
      const res = await fetch(`${baseUrl}/pdf/ai/summarize`, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${accessToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({}),
      });
      assert(res.status === 400, `Expected 400 MissingFile, got ${res.status}`);
      results.push({ name: "10. HTTP /api/pdf/ai/summarize validates missing payload", passed: true });
    } catch (e: any) {
      results.push({ name: "10. HTTP /api/pdf/ai/summarize validates missing payload", passed: false, error: e.message });
    }
  } finally {
    (AiProviderManager as any).isConfigured = origIsConfigured;
    (AiProviderManager as any).generateCompletion = origGenerate;
    (PdfIntelligenceService as any).extractDocumentContent = origExtract;

    if (userId) {
      await prisma.aiJob.deleteMany({ where: { userId } }).catch(() => {});
    }
    await prisma.user.deleteMany({ where: { email: testEmail } }).catch(() => {});
    await new Promise<void>((resolve) => server.close(() => resolve()));
  }

  console.log("\n==================== Summarizer Test Results ====================");
  for (const r of results) {
    console.log(r.passed ? `  ✓ ${r.name}` : `  ✗ ${r.name}: ${r.error}`);
  }
  const failed = results.filter((r) => !r.passed);
  console.log("=================================================================");
  if (failed.length > 0) {
    process.exit(1);
  }
  console.log(`\nAll ${results.length} AI PDF Summarizer scenarios PASSED! 🚀\n`);
}

runTests().catch((err) => {
  console.error("Test runner failed:", err);
  process.exit(1);
});
