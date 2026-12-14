import assert from "node:assert/strict";
import fs from "node:fs";
import http from "node:http";
import express from "express";
import { WopiService } from "../services/wopi.service";
import { wopiRouter } from "../routes/wopi.routes";
import { env } from "../config/environment";

async function runTests() {
  console.log("Running WOPI Office Editor Service security & functional tests...");

  const sampleDocx = Buffer.from([0x50, 0x4b, 0x03, 0x04, 0x14, 0x00, 0x01, 0x02]);
  const updatedDocx = Buffer.from([0x50, 0x4b, 0x03, 0x04, 0x14, 0x00, 0x09, 0x0a, 0x0b]);

  // 1. Reject unsupported extension outside DOC/DOCX/XLS/XLSX/PPT/PPTX allowlist
  assert.throws(
    () =>
      WopiService.createSession({
        userId: "user-1",
        userName: "user1@example.com",
        originalName: "manual.pdf",
        fileBuffer: sampleDocx,
      }),
    /UnsupportedFormat|Unsupported Office format/
  );

  // 2. Reject empty file
  assert.throws(
    () =>
      WopiService.createSession({
        userId: "user-1",
        userName: "user1@example.com",
        originalName: "empty.docx",
        fileBuffer: Buffer.alloc(0),
      }),
    /EmptyFile|empty/
  );

  // 3. Create valid Word session (.docx)
  const created = WopiService.createSession({
    userId: "user-1",
    userName: "user1@example.com",
    originalName: "../../evil/contract.docx",
    fileBuffer: sampleDocx,
  });
  const sid = created.session.sessionId;
  assert.equal(created.session.baseFileName, "contract.docx");
  assert.equal(fs.existsSync(created.session.filePath), true);

  // 4. Verify WOPI token & CheckFileInfo
  const verifiedSession = WopiService.verifyWopiToken(created.accessToken, sid);
  const info = WopiService.getCheckFileInfo(verifiedSession);
  assert.equal(info.BaseFileName, "contract.docx");
  assert.equal(info.Size, sampleDocx.length);
  assert.equal(info.UserCanWrite, true);
  assert.equal(info.OwnerId, "user-1");

  // 5. Reject invalid / tampered / mismatched WOPI tokens
  assert.throws(
    () => WopiService.verifyWopiToken("invalid.token", sid),
    /Invalid WOPI token/
  );
  assert.throws(
    () => WopiService.verifyWopiToken(created.accessToken, "other-session-id"),
    /does not match/
  );

  // 6. Reject unauthorized cross-user session access
  assert.throws(
    () => WopiService.getOwnedSession(sid, "user-2"),
    /do not own/
  );

  // 7. GetFile
  const readBack = WopiService.readFileBuffer(verifiedSession);
  assert.deepEqual(readBack, sampleDocx);

  // 8. LOCK, conflict (409), PutFile with valid lock, and UNLOCK
  const lockOk = WopiService.handleLockOperation(verifiedSession, "LOCK", "lock-A");
  assert.equal(lockOk.status, 200);

  const lockConflict = WopiService.handleLockOperation(verifiedSession, "LOCK", "lock-B");
  assert.equal(lockConflict.status, 409);
  assert.equal(lockConflict.currentLock, "lock-A");

  // PutFile with wrong lock fails with 409
  assert.throws(
    () => WopiService.writeFileBuffer(verifiedSession, updatedDocx, "lock-B"),
    /locked by another session/
  );

  // PutFile with matching lock succeeds atomically and increments version
  const writeOk = WopiService.writeFileBuffer(verifiedSession, updatedDocx, "lock-A");
  assert.equal(writeOk.version, 2);
  assert.equal(writeOk.sizeBytes, updatedDocx.length);
  assert.deepEqual(WopiService.readFileBuffer(verifiedSession), updatedDocx);

  // Reject oversized PutFile
  const tooBig = Buffer.alloc(env.MAX_FILE_SIZE_BYTES + 1);
  assert.throws(
    () => WopiService.writeFileBuffer(verifiedSession, tooBig, "lock-A"),
    /exceeds maximum/
  );

  const unlockOk = WopiService.handleLockOperation(verifiedSession, "UNLOCK", "lock-A");
  assert.equal(unlockOk.status, 200);

  // 9. HTTP-level Express WOPI route roundtrip (CheckFileInfo -> GetFile -> LOCK -> PutFile -> UNLOCK)
  const testApp = express();
  testApp.use("/wopi", wopiRouter);
  const server = http.createServer(testApp);
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  const addr = server.address() as { port: number };
  const baseUrl = `http://127.0.0.1:${addr.port}/wopi/files/${sid}`;

  try {
    // Unauthorized without token -> 401
    const unauthRes = await fetch(baseUrl);
    assert.equal(unauthRes.status, 401);

    // CheckFileInfo with valid token -> 200
    const infoRes = await fetch(
      `${baseUrl}?access_token=${encodeURIComponent(created.accessToken)}`
    );
    assert.equal(infoRes.status, 200);
    const infoJson = (await infoRes.json()) as Record<string, unknown>;
    assert.equal(infoJson.BaseFileName, "contract.docx");
    assert.equal(infoJson.UserCanWrite, true);

    // GetFile -> 200
    const getRes = await fetch(
      `${baseUrl}/contents?access_token=${encodeURIComponent(created.accessToken)}`
    );
    assert.equal(getRes.status, 200);
    const getBuf = Buffer.from(await getRes.arrayBuffer());
    assert.deepEqual(getBuf, updatedDocx);

    // HTTP LOCK -> PutFile -> UNLOCK
    const httpLock = await fetch(
      `${baseUrl}?access_token=${encodeURIComponent(created.accessToken)}`,
      {
        method: "POST",
        headers: { "X-WOPI-Override": "LOCK", "X-WOPI-Lock": "http-lock-1" },
      }
    );
    assert.equal(httpLock.status, 200);

    const httpPutBytes = Buffer.from([0x50, 0x4b, 0x03, 0x04, 0x14, 0x00, 0x77, 0x66]);
    const httpPut = await fetch(
      `${baseUrl}/contents?access_token=${encodeURIComponent(created.accessToken)}`,
      {
        method: "POST",
        headers: { "X-WOPI-Lock": "http-lock-1" },
        body: httpPutBytes,
      }
    );
    assert.equal(httpPut.status, 200);
    assert.equal(httpPut.headers.get("x-wopi-itemversion"), "3");

    const httpUnlock = await fetch(
      `${baseUrl}?access_token=${encodeURIComponent(created.accessToken)}`,
      {
        method: "POST",
        headers: { "X-WOPI-Override": "UNLOCK", "X-WOPI-Lock": "http-lock-1" },
      }
    );
    assert.equal(httpUnlock.status, 200);
  } finally {
    await new Promise<void>((resolve) => server.close(() => resolve()));
  }

  // 10. Delete session cleans up temp file and marks session revoked
  const savedFilePath = created.session.filePath;
  WopiService.deleteSession(sid, "user-1");
  assert.equal(fs.existsSync(savedFilePath), false);
  assert.throws(() => WopiService.getOwnedSession(sid, "user-1"), /revoked/);

  // 11. Public HTTPS Collabora & WOPI URL resolution + production missing-config guard
  const origCollabora = process.env.COLLABORA_CODE_URL;
  const origWopiBackend = process.env.WOPI_BACKEND_URL;
  const origNodeEnv = env.NODE_ENV;
  try {
    process.env.COLLABORA_CODE_URL = "https://collabora.vertexdocs.example/";
    process.env.WOPI_BACKEND_URL = "https://api.vertexdocs.example/";
    assert.equal(WopiService.getCollaboraBaseUrl(), "https://collabora.vertexdocs.example");
    assert.equal(
      WopiService.getBackendPublicBaseUrl("http://localhost:5000"),
      "https://api.vertexdocs.example"
    );

    delete process.env.COLLABORA_CODE_URL;
    (env as any).COLLABORA_CODE_URL = "";
    (env as any).NODE_ENV = "production";
    assert.throws(() => WopiService.getCollaboraBaseUrl(), /COLLABORA_CODE_URL is missing/);

    // Verify COLLABORA_BASE_URL / WOPI_BASE_URL aliases & production localhost rejection
    process.env.COLLABORA_BASE_URL = "http://127.0.0.1:9980";
    assert.throws(() => WopiService.getCollaboraBaseUrl(), /cannot point to localhost or 127\.0\.0\.1/);
    process.env.COLLABORA_BASE_URL = "https://collabora-alias.vertexdocs.example/";
    assert.equal(WopiService.getCollaboraBaseUrl(), "https://collabora-alias.vertexdocs.example");
    delete process.env.COLLABORA_BASE_URL;
    delete process.env.WOPI_BACKEND_URL;
    process.env.WOPI_BASE_URL = "https://wopi-alias.vertexdocs.example/";
    assert.equal(WopiService.getBackendPublicBaseUrl(), "https://wopi-alias.vertexdocs.example");
    delete process.env.WOPI_BASE_URL;
  } finally {
    if (origCollabora !== undefined) process.env.COLLABORA_CODE_URL = origCollabora;
    else delete process.env.COLLABORA_CODE_URL;
    if (origWopiBackend !== undefined) process.env.WOPI_BACKEND_URL = origWopiBackend;
    else delete process.env.WOPI_BACKEND_URL;
    (env as any).NODE_ENV = origNodeEnv;
  }

  console.log("All 11 WOPI Office Editor tests (unit + HTTP) passed!");
}

runTests().catch((err) => {
  console.error("WOPI tests failed:", err);
  process.exit(1);
});
