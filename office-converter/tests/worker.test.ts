import assert from "node:assert/strict";
import fs from "node:fs";
import http from "node:http";
import os from "node:os";
import path from "node:path";
import { describe, it, afterEach, beforeEach } from "node:test";
import zlib from "node:zlib";

import { WorkerConfig } from "../src/config";
import {
  cleanupOrphanTempDirs,
  LibreOfficeRunner,
  SubprocessInvocation,
} from "../src/libreoffice-runner";
import { createWorkerServer } from "../src/server";
import { validateOfficeBuffer } from "../src/validator";

/**
 * Minimal pure-Node ZIP builder so tests craft valid, Zip-bomb, encrypted,
 * and XXE OOXML archives without extra npm packages.
 */
function buildTestZip(
  entries: Array<{
    name: string;
    content: Buffer;
    deflate?: boolean;
    gpFlag?: number;
    overrideUncompressedSize?: number;
  }>
): Buffer {
  const localChunks: Buffer[] = [];
  const centralChunks: Buffer[] = [];
  let offset = 0;

  for (const e of entries) {
    const nameBuf = Buffer.from(e.name, "utf8");
    const method = e.deflate ? 8 : 0;
    const compressed = e.deflate
      ? zlib.deflateRawSync(e.content)
      : e.content;
    const uncompressedSize = e.overrideUncompressedSize ?? e.content.length;
    const gpFlag = e.gpFlag ?? 0;

    const lfh = Buffer.alloc(30);
    lfh.writeUInt32LE(0x04034b50, 0);
    lfh.writeUInt16LE(20, 4);
    lfh.writeUInt16LE(gpFlag, 6);
    lfh.writeUInt16LE(method, 8);
    lfh.writeUInt32LE(compressed.length, 18);
    lfh.writeUInt32LE(uncompressedSize, 22);
    lfh.writeUInt16LE(nameBuf.length, 26);

    localChunks.push(lfh, nameBuf, compressed);

    const cdh = Buffer.alloc(46);
    cdh.writeUInt32LE(0x02014b50, 0);
    cdh.writeUInt16LE(20, 4);
    cdh.writeUInt16LE(20, 6);
    cdh.writeUInt16LE(gpFlag, 8);
    cdh.writeUInt16LE(method, 10);
    cdh.writeUInt32LE(compressed.length, 20);
    cdh.writeUInt32LE(uncompressedSize, 24);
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

function createMinimalDocx(xmlBody = "<w:document><w:body><w:p><w:r><w:t>Hello</w:t></w:r></w:p></w:body></w:document>"): Buffer {
  return buildTestZip([
    { name: "[Content_Types].xml", content: Buffer.from("<Types/>") },
    { name: "word/document.xml", content: Buffer.from(xmlBody) },
  ]);
}

function createMinimalXlsx(): Buffer {
  return buildTestZip([
    { name: "[Content_Types].xml", content: Buffer.from("<Types/>") },
    { name: "xl/workbook.xml", content: Buffer.from("<workbook/>") },
  ]);
}

function createMinimalPptx(): Buffer {
  return buildTestZip([
    { name: "[Content_Types].xml", content: Buffer.from("<Types/>") },
    { name: "ppt/presentation.xml", content: Buffer.from("<presentation/>") },
  ]);
}

function createOle2Buffer(marker?: string): Buffer {
  const buf = Buffer.alloc(1024, 0);
  Buffer.from([0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]).copy(buf, 0);
  if (marker) {
    Buffer.from(marker, "utf16le").copy(buf, 512);
  }
  return buf;
}

const SAMPLE_TWO_PAGE_PDF = Buffer.from(
  "%PDF-1.4\n1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n" +
    "2 0 obj << /Type /Pages /Count 2 /Kids [3 0 R 4 0 R] >> endobj\n" +
    "3 0 obj << /Type /Page /Parent 2 0 R >> endobj\n" +
    "4 0 obj << /Type /Page /Parent 2 0 R >> endobj\n%%EOF\n",
  "ascii"
);

describe("Vertex Office Converter Worker — Security, Limits, Concurrency & Cleanup", () => {
  let tempRoot: string;
  let baseConfig: WorkerConfig;

  beforeEach(() => {
    tempRoot = fs.mkdtempSync(path.join(os.tmpdir(), "vertex-worker-test-root-"));
    baseConfig = {
      port: 0,
      host: "127.0.0.1",
      internalSecret: "test-internal-secret-value-at-least-32-chars",
      libreOfficeBin: process.execPath, // binary existence check passes without requiring system soffice
      maxFileSizeBytes: 1_048_576, // 1 MB test ceiling
      maxUnpackedSizeBytes: 2_097_152, // 2 MB unpacked ceiling
      maxCompressionRatio: 50,
      maxZipEntries: 200,
      maxConcurrentJobs: 1,
      maxQueueDepth: 1,
      conversionTimeoutMs: 5000,
      maxPdfOutputBytes: 5_242_880,
      calcFilterOptions: "",
      tempRootDir: tempRoot,
    };
  });

  afterEach(async () => {
    await fs.promises.rm(tempRoot, { recursive: true, force: true }).catch(() => {});
  });

  it("validates all 6 supported Office extensions and rejects unsupported formats", () => {
    const limits = {
      maxFileSizeBytes: baseConfig.maxFileSizeBytes,
      maxUnpackedSizeBytes: baseConfig.maxUnpackedSizeBytes,
      maxCompressionRatio: baseConfig.maxCompressionRatio,
      maxZipEntries: baseConfig.maxZipEntries,
    };

    assert.equal(validateOfficeBuffer(createMinimalDocx(), "report.docx", limits).extension, "docx");
    assert.equal(validateOfficeBuffer(createMinimalXlsx(), "sheet.xlsx", limits).extension, "xlsx");
    assert.equal(validateOfficeBuffer(createMinimalPptx(), "deck.pptx", limits).extension, "pptx");
    assert.equal(validateOfficeBuffer(createOle2Buffer("WordDocument"), "legacy.doc", limits).extension, "doc");
    assert.equal(validateOfficeBuffer(createOle2Buffer("Workbook"), "legacy.xls", limits).extension, "xls");
    assert.equal(validateOfficeBuffer(createOle2Buffer("PowerPoint Document"), "legacy.ppt", limits).extension, "ppt");

    assert.throws(
      () => validateOfficeBuffer(Buffer.from("plain text"), "notes.txt", limits),
      (err: any) => err.statusCode === 400 && err.code === "UnsupportedFormat"
    );
  });

  it("rejects password-protected, corrupt, path-traversal, XXE, and ZIP-bomb inputs", () => {
    const limits = {
      maxFileSizeBytes: baseConfig.maxFileSizeBytes,
      maxUnpackedSizeBytes: baseConfig.maxUnpackedSizeBytes,
      maxCompressionRatio: baseConfig.maxCompressionRatio,
      maxZipEntries: baseConfig.maxZipEntries,
    };

    // 1. Password-protected OOXML wrapped in OLE2 EncryptedPackage
    assert.throws(
      () => validateOfficeBuffer(createOle2Buffer("EncryptedPackage"), "secret.docx", limits),
      (err: any) => err.statusCode === 422 && err.code === "PasswordProtectedDocument"
    );

    // 2. Password-protected ZIP bit-0 entry
    const encryptedZip = buildTestZip([
      { name: "[Content_Types].xml", content: Buffer.from("<Types/>"), gpFlag: 0x0001 },
      { name: "xl/workbook.xml", content: Buffer.from("<workbook/>") },
    ]);
    assert.throws(
      () => validateOfficeBuffer(encryptedZip, "locked.xlsx", limits),
      (err: any) => err.statusCode === 422 && err.code === "PasswordProtectedDocument"
    );

    // 3. Corrupt archive
    assert.throws(
      () => validateOfficeBuffer(Buffer.from("not-a-valid-zip"), "broken.docx", limits),
      (err: any) => err.statusCode === 422 && err.code === "CorruptDocument"
    );

    // 4. XXE DOCTYPE/ENTITY injection
    const xxeDocx = createMinimalDocx(
      '<?xml version="1.0"?><!DOCTYPE foo [<!ENTITY xxe SYSTEM "http://169.254.169.254/">]><w:document/>'
    );
    assert.throws(
      () => validateOfficeBuffer(xxeDocx, "xxe.docx", limits),
      (err: any) => err.statusCode === 422 && err.code === "UnsafeDocumentContent"
    );

    // 5. ZIP traversal path
    const traversalZip = buildTestZip([
      { name: "[Content_Types].xml", content: Buffer.from("<Types/>") },
      { name: "word/document.xml", content: Buffer.from("<w:document/>") },
      { name: "../../etc/cron.d/pwn", content: Buffer.from("bad") },
    ]);
    assert.throws(
      () => validateOfficeBuffer(traversalZip, "traversal.docx", limits),
      (err: any) => err.statusCode === 422 && err.code === "UnsafeDocumentContent"
    );

    // 6. Real deflated ZIP bomb exceeding maxCompressionRatio (1.1 MB of zeros compressed tiny)
    const zeroPayload = Buffer.alloc(1_200_000, 0x41);
    const bombZip = buildTestZip([
      { name: "[Content_Types].xml", content: Buffer.from("<Types/>") },
      { name: "word/document.xml", content: Buffer.from("<w:document/>") },
      { name: "word/media/huge.bin", content: zeroPayload, deflate: true },
    ]);
    assert.throws(
      () => validateOfficeBuffer(bombZip, "bomb.docx", limits),
      (err: any) => err.statusCode === 422 && err.code === "ZipBombDetected"
    );

    // 7. Declared unpacked header exceeding maxUnpackedSizeBytes
    const declaredBomb = buildTestZip([
      { name: "[Content_Types].xml", content: Buffer.from("<Types/>") },
      { name: "word/document.xml", content: Buffer.from("<w:document/>") },
      {
        name: "word/media/fake.bin",
        content: Buffer.from("tiny"),
        overrideUncompressedSize: 5_000_000,
      },
    ]);
    assert.throws(
      () => validateOfficeBuffer(declaredBomb, "declared_bomb.docx", limits),
      (err: any) => err.statusCode === 422 && err.code === "ZipBombDetected"
    );

    // 8. Oversized uploaded buffer
    assert.throws(
      () =>
        validateOfficeBuffer(
          Buffer.alloc(limits.maxFileSizeBytes + 10, 0x50),
          "huge.docx",
          limits
        ),
      (err: any) => err.statusCode === 413 && err.code === "PayloadTooLarge"
    );
  });

  it("isolates LibreOffice profile per job, disables macros, cleans temp dirs, and enforces concurrency=1", async () => {
    const capturedInvocations: SubprocessInvocation[] = [];
    let observedProfileXml = "";
    let inFlight = 0;
    let maxObservedInFlight = 0;

    const runner = new LibreOfficeRunner(baseConfig, async (inv) => {
      inFlight++;
      maxObservedInFlight = Math.max(maxObservedInFlight, inFlight);
      capturedInvocations.push(inv);

      const xcuPath = path.join(inv.profileDir, "user", "registrymodifications.xcu");
      observedProfileXml = fs.readFileSync(xcuPath, "utf8");

      await new Promise((r) => setTimeout(r, 40));
      fs.writeFileSync(inv.outputPath, SAMPLE_TWO_PAGE_PDF);
      inFlight--;
      return { exitCode: 0, signal: null, timedOut: false, stderr: "" };
    });

    const p1 = runner.convertToPdf({
      buffer: createMinimalDocx(),
      originalFileName: "../../weird name.docx",
      userId: "user-1",
    });
    const p2 = runner.convertToPdf({
      buffer: createMinimalXlsx(),
      originalFileName: "sheet.xlsx",
      userId: "user-1",
    });
    // Third simultaneous request exceeds maxConcurrentJobs(1) + maxQueueDepth(1)
    const p3 = runner.convertToPdf({
      buffer: createMinimalPptx(),
      originalFileName: "deck.pptx",
      userId: "user-1",
    });

    await assert.rejects(
      p3,
      (err: any) => err.statusCode === 503 && err.code === "WorkerBusy"
    );

    const [r1, r2] = await Promise.all([p1, p2]);
    assert.equal(maxObservedInFlight, 1);
    assert.equal(r1.pageCount, 2);
    assert.equal(r2.pageCount, 2);

    // Distinct per-job UserInstallation profiles & hardened UUID filenames
    assert.notEqual(capturedInvocations[0].profileDir, capturedInvocations[1].profileDir);
    assert.match(path.basename(capturedInvocations[0].inputPath), /^input\.docx$/);
    assert.ok(capturedInvocations[0].args.includes("--headless"));
    assert.ok(capturedInvocations[0].args.includes("--norestore"));
    assert.ok(observedProfileXml.includes("DisableMacrosExecution"));
    assert.ok(observedProfileXml.includes("<value>3</value>"));
    // Secrets never leak into subprocess env
    assert.equal(capturedInvocations[0].env.INTERNAL_SERVICE_SECRET, undefined);

    // All temporary job and profile dirs cleaned up
    assert.deepEqual(fs.readdirSync(tempRoot), []);
  });

  it("kills real runaway subprocesses on timeout and cleans up temporary files", async () => {
    // Use real Node child process running an infinite sleep until terminated by worker timeout
    const timeoutConfig: WorkerConfig = {
      ...baseConfig,
      conversionTimeoutMs: 180,
    };

    const runner = new LibreOfficeRunner(timeoutConfig, (inv, onPid) => {
      // Substitute args with a real OS sleep script inside Node to verify process termination
      const { defaultCommandExecutor } = require("../src/libreoffice-runner");
      const sleepInv: SubprocessInvocation = {
        ...inv,
        command: process.execPath,
        args: ["-e", "setInterval(() => {}, 1000);"],
      };
      return defaultCommandExecutor(sleepInv, onPid);
    });

    await assert.rejects(
      runner.convertToPdf({
        buffer: createMinimalDocx(),
        originalFileName: "hang.docx",
        userId: "user-timeout",
      }),
      (err: any) => err.statusCode === 504 && err.code === "ConversionTimeout"
    );

    assert.deepEqual(fs.readdirSync(tempRoot), []);
  });

  it("enforces worker HTTP auth, health check, PDF stream response, and orphan reaper", async () => {
    const runner = new LibreOfficeRunner(baseConfig, async (inv) => {
      fs.writeFileSync(inv.outputPath, SAMPLE_TWO_PAGE_PDF);
      return { exitCode: 0, signal: null, timedOut: false, stderr: "" };
    });

    const server = createWorkerServer(baseConfig, runner);
    await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
    const addr = server.address() as { port: number };
    const workerUrl = `http://127.0.0.1:${addr.port}`;

    try {
      // 1. Health endpoint
      const healthRes = await fetch(`${workerUrl}/health`);
      assert.equal(healthRes.status, 200);
      const healthJson: any = await healthRes.json();
      assert.equal(healthJson.status, "ok");
      assert.equal(healthJson.engine, "libreoffice-headless");
      assert.equal(healthJson.maxConcurrentJobs, 1);

      // 2. Reject unauthorized request without secret
      const unauthForm = new FormData();
      unauthForm.append("file", new Blob([createMinimalDocx()]), "test.docx");
      const unauthRes = await fetch(`${workerUrl}/convert`, {
        method: "POST",
        headers: { "X-User-Id": "user-1" },
        body: unauthForm,
      });
      assert.equal(unauthRes.status, 401);

      // 3. Reject missing X-User-Id
      const noUserForm = new FormData();
      noUserForm.append("file", new Blob([createMinimalDocx()]), "test.docx");
      const noUserRes = await fetch(`${workerUrl}/convert`, {
        method: "POST",
        headers: { "X-Internal-Secret": baseConfig.internalSecret },
        body: noUserForm,
      });
      assert.equal(noUserRes.status, 400);

      // 4. Valid conversion streams PDF bytes back
      const okForm = new FormData();
      okForm.append("file", new Blob([createMinimalDocx()]), "quarterly.docx");
      okForm.append("orientation", "landscape");
      okForm.append("fitToPage", "true");
      const okRes = await fetch(`${workerUrl}/convert`, {
        method: "POST",
        headers: {
          "X-Internal-Secret": baseConfig.internalSecret,
          "X-User-Id": "user-1",
        },
        body: okForm,
      });
      assert.equal(okRes.status, 200);
      assert.equal(okRes.headers.get("content-type"), "application/pdf");
      assert.equal(okRes.headers.get("x-vertex-page-count"), "2");
      const pdfBytes = Buffer.from(await okRes.arrayBuffer());
      assert.equal(pdfBytes.subarray(0, 5).toString("ascii"), "%PDF-");

      // 5. Orphan temp reaper cleans stale dirs
      const orphanJob = path.join(tempRoot, "vertex-lo-job-stale");
      fs.mkdirSync(orphanJob, { recursive: true });
      const cleaned = await cleanupOrphanTempDirs(tempRoot, 0);
      assert.equal(cleaned, 1);
      assert.equal(fs.existsSync(orphanJob), false);
    } finally {
      await new Promise<void>((resolve) => server.close(() => resolve()));
    }
  });
});
