import assert from "node:assert/strict";
import fs from "node:fs";
import http from "node:http";
import { app } from "../app";
import { prisma } from "../lib/prisma";
import { DocumentService } from "../services/document.service";
import { WopiService } from "../services/wopi.service";
import { hashPassword } from "../utils/password";

function toBlob(buffer: Buffer, type = "application/octet-stream"): Blob {
  return new Blob([new Uint8Array(buffer)], { type });
}

const PK_HEADER = Buffer.from([0x50, 0x4b, 0x03, 0x04, 0x14, 0x00, 0x01, 0x02]);
const OLE2_HEADER = Buffer.from([
  0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1, 0x00, 0x00,
]);

async function runPhase5c1Tests() {
  console.log("===============================================================");
  console.log("  JM Vertex Docs — Phase 5C.1 Backend Multi-Format WOPI Tests");
  console.log("===============================================================\n");

  const server = http.createServer(app);
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  const addr = server.address() as { port: number };
  const baseUrl = `http://127.0.0.1:${addr.port}`;
  const apiBase = `${baseUrl}/api`;

  const ts = Date.now();
  const password = "Phase5c1TestPassword123!";
  const passwordHash = await hashPassword(password);
  const createdUserIds: string[] = [];
  const createdDocIds: string[] = [];
  const activeSessionIds: Array<{ id: string; userId: string }> = [];

  let passed = 0;
  const check = async (name: string, fn: () => Promise<void>) => {
    await fn();
    passed++;
    console.log(`  [PASS] ${name}`);
  };

  try {
    const now = new Date();
    const createTestUser = async (email: string) => {
      const u = await prisma.user.create({
        data: {
          email,
          passwordHash,
          fullName: "Phase 5C1 Tester",
          role: "USER",
          isActive: true,
          storagePlan: "SUBSCRIPTION",
          subscriptionStatus: "ACTIVE",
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

    const userA = await createTestUser(`p5c1-a-${ts}@example.com`);
    const userB = await createTestUser(`p5c1-b-${ts}@example.com`);

    const login = async (email: string): Promise<string> => {
      const res = await fetch(`${apiBase}/auth/login`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email, password }),
      });
      const json = (await res.json()) as any;
      assert.equal(res.status, 200, `Login failed for ${email}`);
      return json.accessToken as string;
    };

    const tokenA = await login(userA.email);
    const tokenB = await login(userB.email);

    // 1. All six supported formats: DOC, DOCX, XLS, XLSX, PPT, PPTX
    await check(
      "1. Creates authenticated WOPI sessions for DOC, DOCX, XLS, XLSX, PPT, and PPTX",
      async () => {
        const fixtures = [
          {
            fileName: "legacy_memo.doc",
            bytes: OLE2_HEADER,
            ext: ".doc",
            docType: "word",
            mime: "application/msword",
          },
          {
            fileName: "contract.docx",
            bytes: PK_HEADER,
            ext: ".docx",
            docType: "word",
            mime: "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
          },
          {
            fileName: "budget97.xls",
            bytes: OLE2_HEADER,
            ext: ".xls",
            docType: "spreadsheet",
            mime: "application/vnd.ms-excel",
          },
          {
            fileName: "financials.xlsx",
            bytes: PK_HEADER,
            ext: ".xlsx",
            docType: "spreadsheet",
            mime: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
          },
          {
            fileName: "deck97.ppt",
            bytes: OLE2_HEADER,
            ext: ".ppt",
            docType: "presentation",
            mime: "application/vnd.ms-powerpoint",
          },
          {
            fileName: "roadmap.pptx",
            bytes: PK_HEADER,
            ext: ".pptx",
            docType: "presentation",
            mime: "application/vnd.openxmlformats-officedocument.presentationml.presentation",
          },
        ];

        for (const f of fixtures) {
          const fd = new FormData();
          fd.append("file", toBlob(f.bytes), f.fileName);

          const res = await fetch(`${apiBase}/office/sessions`, {
            method: "POST",
            headers: { Authorization: `Bearer ${tokenA}` },
            body: fd,
          });
          assert.equal(res.status, 201, `Expected 201 for ${f.fileName}`);
          const data = (await res.json()) as any;
          activeSessionIds.push({ id: data.sessionId, userId: userA.id });

          assert.equal(data.fileName, f.fileName);
          assert.equal(data.extension, f.ext);
          assert.equal(data.documentType, f.docType);
          assert.ok(typeof data.accessToken === "string" && data.accessToken.length > 20);
          assert.ok(String(data.editorUrl).includes("WOPISrc="));

          // Verify WOPI CheckFileInfo & GetFile
          const infoRes = await fetch(
            `${baseUrl}/wopi/files/${data.sessionId}?access_token=${encodeURIComponent(
              data.accessToken
            )}`
          );
          assert.equal(infoRes.status, 200);
          const info = (await infoRes.json()) as any;
          assert.equal(info.BaseFileName, f.fileName);
          assert.equal(info.FileExtension, f.ext);
          assert.equal(info.UserCanWrite, true);

          const getRes = await fetch(
            `${baseUrl}/wopi/files/${data.sessionId}/contents?access_token=${encodeURIComponent(
              data.accessToken
            )}`
          );
          assert.equal(getRes.status, 200);
          const fetched = Buffer.from(await getRes.arrayBuffer());
          assert.deepEqual(fetched, f.bytes);

          // Verify authenticated download preserves exact MIME type & bytes
          const dlRes = await fetch(
            `${apiBase}/office/sessions/${data.sessionId}/download`,
            { headers: { Authorization: `Bearer ${tokenA}` } }
          );
          assert.equal(dlRes.status, 200);
          assert.ok((dlRes.headers.get("content-type") || "").includes(f.mime));
        }
      }
    );

    // 2. Reject unsupported extensions, disallowed signatures, empty files & unauthorized requests
    await check(
      "2. Rejects unsupported extensions, spoofed binaries, empty files & unauthenticated calls",
      async () => {
        // Unauthenticated
        const noAuthFd = new FormData();
        noAuthFd.append("file", toBlob(PK_HEADER), "ok.xlsx");
        const noAuthRes = await fetch(`${apiBase}/office/sessions`, {
          method: "POST",
          body: noAuthFd,
        });
        assert.equal(noAuthRes.status, 401);

        // Unsupported extensions
        for (const badName of ["document.pdf", "script.exe", "notes.txt", "data.csv", "archive.zip"]) {
          const fd = new FormData();
          fd.append("file", toBlob(PK_HEADER), badName);
          const r = await fetch(`${apiBase}/office/sessions`, {
            method: "POST",
            headers: { Authorization: `Bearer ${tokenA}` },
            body: fd,
          });
          assert.equal(r.status, 400, `Expected 400 for ${badName}, got ${r.status}`);
        }

        // Disguised EXE / PDF inside .xlsx / .docx
        const exeFd = new FormData();
        exeFd.append("file", toBlob(Buffer.from([0x4d, 0x5a, 0x90, 0x00])), "malware.doc");
        const exeRes = await fetch(`${apiBase}/office/sessions`, {
          method: "POST",
          headers: { Authorization: `Bearer ${tokenA}` },
          body: exeFd,
        });
        assert.equal(exeRes.status, 400);

        const pdfAsXlsxFd = new FormData();
        pdfAsXlsxFd.append("file", toBlob(Buffer.from("%PDF-1.4\n")), "fake.xlsx");
        const pdfRes = await fetch(`${apiBase}/office/sessions`, {
          method: "POST",
          headers: { Authorization: `Bearer ${tokenA}` },
          body: pdfAsXlsxFd,
        });
        assert.equal(pdfRes.status, 400);

        // Empty buffer
        const emptyFd = new FormData();
        emptyFd.append("file", toBlob(Buffer.alloc(0)), "empty.pptx");
        const emptyRes = await fetch(`${apiBase}/office/sessions`, {
          method: "POST",
          headers: { Authorization: `Bearer ${tokenA}` },
          body: emptyFd,
        });
        assert.equal(emptyRes.status, 400);
      }
    );

    // 3. Ownership verification on sessions and Cloud Vault documentId
    await check(
      "3. Enforces session and Cloud Vault document ownership verification across users",
      async () => {
        const savedDoc = await DocumentService.saveBufferAsDocument(
          userA.id,
          PK_HEADER,
          { title: "BoardDeck", originalName: "board_deck.pptx" }
        );
        createdDocIds.push(savedDoc.id);

        // User B cannot open User A's Cloud Vault PPTX
        const stolenOpen = await fetch(`${apiBase}/office/sessions`, {
          method: "POST",
          headers: {
            Authorization: `Bearer ${tokenB}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({ documentId: savedDoc.id }),
        });
        assert.ok(
          stolenOpen.status === 404 || stolenOpen.status === 403,
          `Expected 404/403 for cross-user documentId, got ${stolenOpen.status}`
        );

        // User A opens own Cloud Vault PPTX
        const ownerOpen = await fetch(`${apiBase}/office/sessions`, {
          method: "POST",
          headers: {
            Authorization: `Bearer ${tokenA}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({ documentId: savedDoc.id }),
        });
        assert.equal(ownerOpen.status, 201);
        const sess = (await ownerOpen.json()) as any;
        activeSessionIds.push({ id: sess.sessionId, userId: userA.id });
        assert.equal(sess.extension, ".pptx");
        assert.equal(sess.documentType, "presentation");

        // User B cannot renew, download, or delete User A's session
        for (const [method, url] of [
          ["POST", `${apiBase}/office/sessions/${sess.sessionId}/renew`],
          ["GET", `${apiBase}/office/sessions/${sess.sessionId}/download`],
          ["DELETE", `${apiBase}/office/sessions/${sess.sessionId}`],
        ] as const) {
          const r = await fetch(url, {
            method,
            headers: { Authorization: `Bearer ${tokenB}` },
          });
          assert.equal(r.status, 403, `Expected 403 for User B ${method} ${url}`);
        }
      }
    );

    // 4. Atomic save-back, empty PutFile rejection, lock conflicts, and Excel/PPT roundtrip
    await check(
      "4. Enforces WOPI lock conflicts, rejects empty overwrites, and saves Excel/PPT atomically",
      async () => {
        const fd = new FormData();
        fd.append("file", toBlob(PK_HEADER), "forecast.xlsx");
        const res = await fetch(`${apiBase}/office/sessions`, {
          method: "POST",
          headers: { Authorization: `Bearer ${tokenA}` },
          body: fd,
        });
        assert.equal(res.status, 201);
        const sess = (await res.json()) as any;
        activeSessionIds.push({ id: sess.sessionId, userId: userA.id });

        const wopiUrl = `${baseUrl}/wopi/files/${sess.sessionId}?access_token=${encodeURIComponent(
          sess.accessToken
        )}`;
        const wopiContentsUrl = `${baseUrl}/wopi/files/${sess.sessionId}/contents?access_token=${encodeURIComponent(
          sess.accessToken
        )}`;

        // Acquire lock
        const lockRes = await fetch(wopiUrl, {
          method: "POST",
          headers: { "X-WOPI-Override": "LOCK", "X-WOPI-Lock": "excel-lock-1" },
        });
        assert.equal(lockRes.status, 200);

        // Conflicting lock must return 409 + X-WOPI-Lock
        const conflictLock = await fetch(wopiUrl, {
          method: "POST",
          headers: { "X-WOPI-Override": "LOCK", "X-WOPI-Lock": "other-lock" },
        });
        assert.equal(conflictLock.status, 409);
        assert.equal(conflictLock.headers.get("x-wopi-lock"), "excel-lock-1");

        // Empty PutFile must fail 400 and preserve original bytes
        const emptyPut = await fetch(wopiContentsUrl, {
          method: "POST",
          headers: { "X-WOPI-Lock": "excel-lock-1" },
          body: Buffer.alloc(0),
        });
        assert.equal(emptyPut.status, 400);

        const afterEmptyDl = Buffer.from(
          await (
            await fetch(`${apiBase}/office/sessions/${sess.sessionId}/download`, {
              headers: { Authorization: `Bearer ${tokenA}` },
            })
          ).arrayBuffer()
        );
        assert.deepEqual(afterEmptyDl, PK_HEADER);

        // Valid PutFile updates atomically & bumps version
        const editedXlsx = Buffer.concat([PK_HEADER, Buffer.from("UPDATED_CELL_DATA")]);
        const validPut = await fetch(wopiContentsUrl, {
          method: "POST",
          headers: { "X-WOPI-Lock": "excel-lock-1" },
          body: editedXlsx,
        });
        assert.equal(validPut.status, 200);
        assert.equal(validPut.headers.get("x-wopi-itemversion"), "2");

        const dlAfterPut = Buffer.from(
          await (
            await fetch(`${apiBase}/office/sessions/${sess.sessionId}/download`, {
              headers: { Authorization: `Bearer ${tokenA}` },
            })
          ).arrayBuffer()
        );
        assert.deepEqual(dlAfterPut, editedXlsx);

        // Refresh lock and unlock
        const refreshLockRes = await fetch(wopiUrl, {
          method: "POST",
          headers: { "X-WOPI-Override": "REFRESH_LOCK", "X-WOPI-Lock": "excel-lock-1" },
        });
        assert.equal(refreshLockRes.status, 200);

        const unlockRes = await fetch(wopiUrl, {
          method: "POST",
          headers: { "X-WOPI-Override": "UNLOCK", "X-WOPI-Lock": "excel-lock-1" },
        });
        assert.equal(unlockRes.status, 200);
      }
    );

    // 5. Expired tokens, session renewal, session expiration & revocation cleanup
    await check(
      "5. Handles session renewal and blocks downloads/saves on expired or revoked sessions & expired tokens",
      async () => {
        // 5a. Renew active session over HTTP
        const fd = new FormData();
        fd.append("file", toBlob(PK_HEADER), "slides_long.pptx");
        const createRes = await fetch(`${apiBase}/office/sessions`, {
          method: "POST",
          headers: { Authorization: `Bearer ${tokenA}` },
          body: fd,
        });
        assert.equal(createRes.status, 201);
        const created = (await createRes.json()) as any;
        activeSessionIds.push({ id: created.sessionId, userId: userA.id });

        await new Promise((r) => setTimeout(r, 25));
        const renewRes = await fetch(
          `${apiBase}/office/sessions/${created.sessionId}/renew`,
          {
            method: "POST",
            headers: { Authorization: `Bearer ${tokenA}` },
          }
        );
        assert.equal(renewRes.status, 200);
        const renewed = (await renewRes.json()) as any;
        assert.ok(renewed.expiresAt > created.expiresAt, "Renewed expiresAt must advance");
        assert.ok(typeof renewed.accessToken === "string" && renewed.accessToken.length > 20);

        // 5b. Expired WOPI token rejected even if session itself is active
        const expiredToken = WopiService.signWopiToken(
          created.sessionId,
          userA.id,
          Date.now() - 5000
        );
        const expTokInfo = await fetch(
          `${baseUrl}/wopi/files/${created.sessionId}?access_token=${encodeURIComponent(
            expiredToken
          )}`
        );
        assert.equal(expTokInfo.status, 401);

        // 5c. Revoke/delete session -> download, renew, CheckFileInfo, GetFile, PutFile all fail and file deleted
        const savedPath = WopiService.getOwnedSession(created.sessionId, userA.id).filePath;
        assert.equal(fs.existsSync(savedPath), true);

        const delRes = await fetch(
          `${apiBase}/office/sessions/${created.sessionId}`,
          {
            method: "DELETE",
            headers: { Authorization: `Bearer ${tokenA}` },
          }
        );
        assert.equal(delRes.status, 200);
        assert.equal(fs.existsSync(savedPath), false);

        const dlRevoked = await fetch(
          `${apiBase}/office/sessions/${created.sessionId}/download`,
          { headers: { Authorization: `Bearer ${tokenA}` } }
        );
        assert.equal(dlRevoked.status, 410);

        const renewRevoked = await fetch(
          `${apiBase}/office/sessions/${created.sessionId}/renew`,
          {
            method: "POST",
            headers: { Authorization: `Bearer ${tokenA}` },
          }
        );
        assert.equal(renewRevoked.status, 410);

        const wopiPutRevoked = await fetch(
          `${baseUrl}/wopi/files/${created.sessionId}/contents?access_token=${encodeURIComponent(
            renewed.accessToken
          )}`,
          { method: "POST", body: PK_HEADER }
        );
        assert.equal(wopiPutRevoked.status, 401);

        // 5d. Expired session (idle timeout passed) cannot download, renew, or save
        const expUnit = WopiService.createSession({
          userId: userA.id,
          userName: userA.email,
          originalName: "timeout_test.xlsx",
          fileBuffer: PK_HEADER,
          sessionTtlMs: 100,
          maxLifetimeMs: 200,
        });
        const expFilePath = expUnit.session.filePath;
        WopiService.expireSessionForTesting(expUnit.session.sessionId);

        const dlExpired = await fetch(
          `${apiBase}/office/sessions/${expUnit.session.sessionId}/download`,
          { headers: { Authorization: `Bearer ${tokenA}` } }
        );
        assert.equal(dlExpired.status, 404);
        assert.equal(fs.existsSync(expFilePath), false, "Expired session temp file must be removed");

        const putExpired = await fetch(
          `${baseUrl}/wopi/files/${expUnit.session.sessionId}/contents?access_token=${encodeURIComponent(
            expUnit.accessToken
          )}`,
          { method: "POST", body: PK_HEADER }
        );
        assert.equal(putExpired.status, 404);

        // 5e. Max lifetime ceiling blocks unbounded renewal
        const capped = WopiService.createSession({
          userId: userA.id,
          userName: userA.email,
          originalName: "capped.doc",
          fileBuffer: OLE2_HEADER,
          sessionTtlMs: 60,
          maxLifetimeMs: 120,
        });
        activeSessionIds.push({ id: capped.session.sessionId, userId: userA.id });
        await new Promise((r) => setTimeout(r, 140));
        assert.throws(
          () => WopiService.renewSession(capped.session.sessionId, userA.id),
          /not found|expired|lifetime/i
        );
      }
    );

    console.log(`\nPhase 5C.1 Multi-Format WOPI Tests: ${passed} passed, 0 failed.`);
  } finally {
    for (const s of activeSessionIds) {
      try {
        WopiService.deleteSession(s.id, s.userId);
      } catch {
        // already deleted or expired
      }
    }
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
    await new Promise<void>((resolve) => server.close(() => resolve()));
    await prisma.$disconnect();
  }
}

runPhase5c1Tests().catch((err) => {
  console.error("Phase 5C.1 WOPI test suite failed:", err);
  process.exit(1);
});
