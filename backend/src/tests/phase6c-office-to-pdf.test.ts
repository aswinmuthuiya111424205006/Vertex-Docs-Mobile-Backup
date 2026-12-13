import http from "http";
import fs from "fs";
import os from "os";
import path from "path";
import zlib from "zlib";
import { app } from "../app";
import { prisma } from "../lib/prisma";
import { hashPassword } from "../utils/password";
import { DocumentService } from "../services/document.service";
import { PdfConversionWorkerService } from "../services/pdf-conversion-worker.service";

function assert(condition: boolean, message: string): void {
  if (!condition) {
    throw new Error(`Assertion failed: ${message}`);
  }
}

function buildMinimalZip(entries: Array<{ name: string; content: Buffer }>): Buffer {
  const localChunks: Buffer[] = [];
  const centralChunks: Buffer[] = [];
  let offset = 0;

  for (const e of entries) {
    const nameBuf = Buffer.from(e.name, "utf8");
    const compressed = zlib.deflateRawSync(e.content);

    const lfh = Buffer.alloc(30);
    lfh.writeUInt32LE(0x04034b50, 0);
    lfh.writeUInt16LE(20, 4);
    lfh.writeUInt16LE(8, 8);
    lfh.writeUInt32LE(compressed.length, 18);
    lfh.writeUInt32LE(e.content.length, 22);
    lfh.writeUInt16LE(nameBuf.length, 26);

    localChunks.push(lfh, nameBuf, compressed);

    const cdh = Buffer.alloc(46);
    cdh.writeUInt32LE(0x02014b50, 0);
    cdh.writeUInt16LE(20, 4);
    cdh.writeUInt16LE(20, 6);
    cdh.writeUInt16LE(8, 10);
    cdh.writeUInt32LE(compressed.length, 20);
    cdh.writeUInt32LE(e.content.length, 24);
    cdh.writeUInt16LE(nameBuf.length, 28);
    cdh.writeUInt32LE(offset, 42);

    centralChunks.push(cdh, nameBuf);
    offset += lfh.length + nameBuf.length + compressed.length;
  }

  const cdBuf = Buffer.concat(centralChunks);
  const eocd = Buffer.alloc(22);
  eocd.writeUInt32LE(0x06054b50, 0);
  eocd.writeUInt16LE(entries.length, 8);
  eocd.writeUInt16LE(entries.length, 10);
  eocd.writeUInt32LE(cdBuf.length, 12);
  eocd.writeUInt32LE(offset, 16);

  return Buffer.concat([...localChunks, cdBuf, eocd]);
}

function samplePdfBytes(pages = 2): Buffer {
  const kids = Array.from({ length: pages }, (_, i) => `${i + 3} 0 R`).join(" ");
  const objs = Array.from(
    { length: pages },
    (_, i) => `${i + 3} 0 obj << /Type /Page /Parent 2 0 R >> endobj\n`
  ).join("");
  return Buffer.from(
    `%PDF-1.4\n1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n2 0 obj << /Type /Pages /Count ${pages} /Kids [${kids}] >> endobj\n${objs}%%EOF\n`,
    "ascii"
  );
}

function toBlob(buffer: Buffer): Blob {
  return new Blob([new Uint8Array(buffer)]);
}

function makeDocx(): Buffer {
  return buildMinimalZip([
    { name: "[Content_Types].xml", content: Buffer.from("<Types/>") },
    { name: "word/document.xml", content: Buffer.from("<w:document/>") },
  ]);
}

function makeXlsx(): Buffer {
  return buildMinimalZip([
    { name: "[Content_Types].xml", content: Buffer.from("<Types/>") },
    { name: "xl/workbook.xml", content: Buffer.from("<workbook/>") },
  ]);
}

function makePptx(): Buffer {
  return buildMinimalZip([
    { name: "[Content_Types].xml", content: Buffer.from("<Types/>") },
    { name: "ppt/presentation.xml", content: Buffer.from("<presentation/>") },
  ]);
}

function makeOle2(): Buffer {
  const b = Buffer.alloc(512, 0);
  Buffer.from([0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]).copy(b, 0);
  return b;
}

async function runPhase6cBackendTests() {
  console.log("==========================================================");
  console.log("  JM Vertex Docs — Phase 6C Office-to-PDF Backend Tests");
  console.log("==========================================================\n");

  const workerSecret = "test_worker_secret_phase6c_32_characters_plus";
  let workerCalls = 0;
  let workerBehavior: "ok" | "password" | "zipbomb" | "timeout" | "oversized" | "badpdf" = "ok";
  let lastSeenSecret = "";
  let lastSeenUserId = "";
  let lastSeenBodyText = "";

  const mockWorker = http.createServer(async (req, res) => {
    const chunks: Buffer[] = [];
    for await (const chunk of req) {
      chunks.push(chunk as Buffer);
    }
    const rawBody = Buffer.concat(chunks);
    lastSeenBodyText = rawBody.toString("latin1");
    lastSeenSecret = String(req.headers["x-internal-secret"] || "");
    lastSeenUserId = String(req.headers["x-user-id"] || "");
    workerCalls++;

    if (lastSeenSecret !== workerSecret) {
      res.writeHead(401, { "Content-Type": "application/json" });
      res.end(JSON.stringify({ code: "Unauthorized", message: "Invalid worker secret" }));
      return;
    }

    if (workerBehavior === "password") {
      res.writeHead(422, { "Content-Type": "application/json" });
      res.end(
        JSON.stringify({
          code: "PasswordProtectedDocument",
          message: "Password-protected Office documents cannot be converted.",
        })
      );
      return;
    }

    if (workerBehavior === "zipbomb") {
      res.writeHead(422, { "Content-Type": "application/json" });
      res.end(
        JSON.stringify({
          code: "ZipBombDetected",
          message: "Suspicious archive compression ratio detected.",
        })
      );
      return;
    }

    if (workerBehavior === "timeout") {
      res.writeHead(504, { "Content-Type": "application/json" });
      res.end(
        JSON.stringify({
          code: "ConversionTimeout",
          message: "Conversion exceeded 45s limit.",
        })
      );
      return;
    }

    if (workerBehavior === "badpdf") {
      res.writeHead(200, { "Content-Type": "application/pdf" });
      res.end(Buffer.from("NOT_A_PDF"));
      return;
    }

    if (workerBehavior === "oversized") {
      // Exceed default 52,428,800 response bytes or Content-Length ceiling
      res.writeHead(200, {
        "Content-Type": "application/pdf",
        "Content-Length": String(60 * 1024 * 1024),
      });
      res.end(samplePdfBytes(1));
      return;
    }

    const pdf = samplePdfBytes(3);
    res.writeHead(200, {
      "Content-Type": "application/pdf",
      "Content-Length": String(pdf.length),
      "X-Vertex-Page-Count": "3",
      "X-Vertex-Engine": "libreoffice-headless",
    });
    res.end(pdf);
  });

  await new Promise<void>((resolve) => mockWorker.listen(0, "127.0.0.1", resolve));
  const workerAddr = mockWorker.address() as { port: number };
  const workerUrl = `http://127.0.0.1:${workerAddr.port}`;

  const server = http.createServer(app);
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  const apiAddr = server.address() as { port: number };
  const apiBase = `http://127.0.0.1:${apiAddr.port}/api`;

  const ts = Date.now();
  const password = "Phase6cTestPassword123!";
  const passwordHash = await hashPassword(password);
  const createdUserIds: string[] = [];
  const createdDocIds: string[] = [];
  const tempRoot = fs.mkdtempSync(path.join(os.tmpdir(), "phase6c-be-"));

  let passed = 0;
  const check = async (name: string, fn: () => Promise<void>) => {
    await fn();
    passed++;
    console.log(`  [PASS] ${name}`);
  };

  try {
    PdfConversionWorkerService.setTestOverrides({
      workerUrl,
      workerSecret,
    });

    const now = new Date();
    const mkUser = async (email: string, plan: "FREE" | "SUBSCRIPTION") => {
      const u = await prisma.user.create({
        data: {
          email,
          passwordHash,
          fullName: `Tester ${plan}`,
          role: "USER",
          isActive: true,
          storagePlan: plan,
          subscriptionStatus: plan === "SUBSCRIPTION" ? "ACTIVE" : "INACTIVE",
          storageQuotaBytes: BigInt(100 * 1024 * 1024),
          termsAcceptedAt: now,
          termsVersion: "1.0.0",
          privacyNoticeAckAt: now,
          privacyPolicyVersion: "1.0.0",
        },
      });
      createdUserIds.push(u.id);
      return u;
    };

    const freeUser = await mkUser(`p6c-free-${ts}@example.com`, "FREE");
    const subUserA = await mkUser(`p6c-suba-${ts}@example.com`, "SUBSCRIPTION");
    const subUserB = await mkUser(`p6c-subb-${ts}@example.com`, "SUBSCRIPTION");

    const login = async (email: string) => {
      const r = await fetch(`${apiBase}/auth/login`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email, password }),
      });
      const j = (await r.json()) as any;
      assert(r.status === 200 && j.accessToken, `Expected login success for ${email}`);
      return j.accessToken as string;
    };

    const freeToken = await login(freeUser.email);
    const tokenA = await login(subUserA.email);
    const tokenB = await login(subUserB.email);

    // 1. Unauthenticated rejected (401)
    await check("1. Rejects unauthenticated /api/pdf/office-to-pdf (401)", async () => {
      const fd = new FormData();
      fd.append("file", toBlob(makeDocx()), "doc.docx");
      fd.append("cloudUploadConsent", "true");
      const r = await fetch(`${apiBase}/pdf/office-to-pdf`, { method: "POST", body: fd });
      assert(r.status === 401, `Expected 401, got ${r.status}`);
      assert(workerCalls === 0, "Worker must not be called when unauthenticated");
    });

    // 2. Free user cannot bypass subscription rules (403 SUBSCRIPTION_REQUIRED)
    await check("2. Preserves subscription gate for FREE users (403)", async () => {
      const fd = new FormData();
      fd.append("file", toBlob(makeDocx()), "doc.docx");
      fd.append("cloudUploadConsent", "true");
      const r = await fetch(`${apiBase}/pdf/office-to-pdf`, {
        method: "POST",
        headers: { Authorization: `Bearer ${freeToken}` },
        body: fd,
      });
      assert(r.status === 403, `Expected 403, got ${r.status}`);
      assert(workerCalls === 0, "Worker must not be called for blocked FREE user");
    });

    // 3. Missing explicit upload consent rejected (403 ConsentRequired) & worker not invoked
    await check("3. Requires explicit user upload consent (403 ConsentRequired)", async () => {
      const fd = new FormData();
      fd.append("file", toBlob(makeDocx()), "private.docx");
      const r = await fetch(`${apiBase}/pdf/office-to-pdf`, {
        method: "POST",
        headers: { Authorization: `Bearer ${tokenA}` },
        body: fd,
      });
      const j = (await r.json()) as any;
      assert(r.status === 403, `Expected 403, got ${r.status}`);
      assert(j.error === "ConsentRequired", `Expected ConsentRequired, got ${j.error}`);
      assert(workerCalls === 0, "Worker must not receive unconsented file");
    });

    // 4. All 6 Office formats convert and stream PDF without auto-saving to Cloud Vault
    await check("4. Streams PDF for all 6 extensions without auto-saving to Cloud Vault", async () => {
      const countBefore = await prisma.document.count({ where: { userId: subUserA.id } });

      const fixtures: Array<{ name: string; bytes: Buffer }> = [
        { name: "report.doc", bytes: makeOle2() },
        { name: "report.docx", bytes: makeDocx() },
        { name: "sheet.xls", bytes: makeOle2() },
        { name: "sheet.xlsx", bytes: makeXlsx() },
        { name: "deck.ppt", bytes: makeOle2() },
        { name: "deck.pptx", bytes: makePptx() },
      ];

      for (const f of fixtures) {
        const fd = new FormData();
        fd.append("file", toBlob(f.bytes), f.name);
        fd.append("cloudUploadConsent", "true");
        if (f.name.endsWith("xlsx")) {
          fd.append("orientation", "landscape");
          fd.append("fitToPage", "true");
        }
        const r = await fetch(`${apiBase}/pdf/office-to-pdf`, {
          method: "POST",
          headers: { Authorization: `Bearer ${tokenA}` },
          body: fd,
        });
        assert(r.status === 200, `Expected 200 for ${f.name}, got ${r.status}`);
        assert(
          (r.headers.get("content-type") || "").includes("application/pdf"),
          `Expected application/pdf for ${f.name}`
        );
        assert(
          r.headers.get("x-vertex-page-count") === "3",
          `Expected X-Vertex-Page-Count=3 for ${f.name}`
        );
        const bytes = Buffer.from(await r.arrayBuffer());
        assert(bytes.subarray(0, 5).toString("ascii") === "%PDF-", "Expected PDF magic bytes");
        assert(lastSeenSecret === workerSecret, "Worker must receive internal secret");
        assert(lastSeenUserId === subUserA.id, "Worker must receive tenant userId");
        if (f.name.endsWith("xlsx")) {
          assert(lastSeenBodyText.includes("landscape"), "Expected orientation forwarded");
          assert(lastSeenBodyText.includes("fitToPage"), "Expected fitToPage forwarded");
        }
      }

      const countAfter = await prisma.document.count({ where: { userId: subUserA.id } });
      assert(
        countAfter === countBefore,
        `Cloud Vault must NOT auto-save converted PDFs (before=${countBefore}, after=${countAfter})`
      );
    });

    // 5. Cross-tenant documentId ownership check & owned document conversion
    await check("5. Enforces document ownership on cloud documentId conversion", async () => {
      const saved = await DocumentService.saveBufferAsDocument(subUserA.id, makeDocx(), {
        title: "UserA Confidential",
        originalName: "secret_a.docx",
      });
      createdDocIds.push(saved.id);

      // User B tries to convert User A's documentId
      const fdB = new FormData();
      fdB.append("documentId", saved.id);
      const rB = await fetch(`${apiBase}/pdf/office-to-pdf`, {
        method: "POST",
        headers: { Authorization: `Bearer ${tokenB}` },
        body: fdB,
      });
      assert(rB.status === 404 || rB.status === 403, `Expected 404/403 for cross-user ID, got ${rB.status}`);

      // User A converts own owned documentId
      const fdA = new FormData();
      fdA.append("documentId", saved.id);
      const rA = await fetch(`${apiBase}/pdf/office-to-pdf`, {
        method: "POST",
        headers: { Authorization: `Bearer ${tokenA}` },
        body: fdA,
      });
      assert(rA.status === 200, `Owner conversion failed with ${rA.status}`);
      const pdfBytes = Buffer.from(await rA.arrayBuffer());
      assert(pdfBytes.subarray(0, 5).toString("ascii") === "%PDF-", "Valid PDF stream expected");
    });

    // 6. Password-protected, ZIP-bomb, timeout, corrupt output, bad worker secret, and response-size limits
    await check("6. Handles password-protected, ZIP-bomb, timeout, secret mismatch, oversized, and unavailable errors", async () => {
      const sendDocx = async () => {
        const fd = new FormData();
        fd.append("file", toBlob(makeDocx()), "test.docx");
        fd.append("cloudUploadConsent", "true");
        return fetch(`${apiBase}/pdf/office-to-pdf`, {
          method: "POST",
          headers: { Authorization: `Bearer ${tokenA}` },
          body: fd,
        });
      };

      workerBehavior = "password";
      const rPwd = await sendDocx();
      const jPwd = (await rPwd.json()) as any;
      assert(rPwd.status === 422 && jPwd.error === "PasswordProtectedDocument", `Got ${rPwd.status}/${jPwd.error}`);

      workerBehavior = "zipbomb";
      const rBomb = await sendDocx();
      const jBomb = (await rBomb.json()) as any;
      assert(rBomb.status === 422 && jBomb.error === "ZipBombDetected", `Got ${rBomb.status}/${jBomb.error}`);

      workerBehavior = "timeout";
      const rTime = await sendDocx();
      assert(rTime.status === 504, `Expected 504, got ${rTime.status}`);

      workerBehavior = "badpdf";
      const rBad = await sendDocx();
      assert(rBad.status === 502, `Expected 502, got ${rBad.status}`);

      workerBehavior = "oversized";
      const rOver = await sendDocx();
      assert(rOver.status === 502, `Expected 502 for oversized worker PDF, got ${rOver.status}`);

      // Wrong worker secret must return 502 without leaking secret
      workerBehavior = "ok";
      PdfConversionWorkerService.setTestOverrides({
        workerUrl,
        workerSecret: "wrong_secret_must_never_be_printed_32ch",
      });
      const rAuth = await sendDocx();
      const bodyAuth = await rAuth.text();
      assert(rAuth.status === 502, `Expected 502 on worker auth failure, got ${rAuth.status}`);
      assert(!bodyAuth.includes("wrong_secret"), "Worker secret must never leak in error response");

      // Unreachable worker returns 503
      PdfConversionWorkerService.setTestOverrides({
        workerUrl: "http://127.0.0.1:1",
        workerSecret,
      });
      const rDown = await sendDocx();
      assert(rDown.status === 503, `Expected 503 when worker unreachable, got ${rDown.status}`);
    });

    console.log(`\nPhase 6C Backend Integration Tests: ${passed} passed, 0 failed.`);
  } finally {
    PdfConversionWorkerService.resetTestOverrides();

    for (const docId of createdDocIds) {
      await prisma.document.deleteMany({ where: { id: docId } }).catch(() => {});
    }
    if (createdUserIds.length > 0) {
      await prisma.documentOperationLog
        .deleteMany({ where: { userId: { in: createdUserIds } } })
        .catch(() => {});
      await prisma.document
        .deleteMany({ where: { userId: { in: createdUserIds } } })
        .catch(() => {});
      await prisma.user
        .deleteMany({ where: { id: { in: createdUserIds } } })
        .catch(() => {});
    }

    await fs.promises.rm(tempRoot, { recursive: true, force: true }).catch(() => {});
    await new Promise<void>((resolve) => server.close(() => resolve()));
    await new Promise<void>((resolve) => mockWorker.close(() => resolve()));
    await prisma.$disconnect();
  }
}

runPhase6cBackendTests().catch((err) => {
  console.error("Phase 6C Backend Test Suite failed:", err);
  process.exit(1);
});
