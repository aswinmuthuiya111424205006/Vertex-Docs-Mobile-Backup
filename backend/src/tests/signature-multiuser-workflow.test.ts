import assert from "assert";
import fs from "fs";
import http from "http";
import { PDFDocument } from "pdf-lib";
import { app } from "../app";
import { prisma } from "../lib/prisma";
import { EmailService } from "../services/email.service";
import { signAccessToken } from "../utils/token";
import {
  computeSha256Hex,
  computeAuditEntryHash,
} from "../services/signature-crypto.helper";

async function startTestServer(): Promise<{ server: http.Server; baseUrl: string }> {
  return new Promise((resolve) => {
    const server = app.listen(0, "127.0.0.1", () => {
      const addr = server.address() as any;
      resolve({ server, baseUrl: `http://127.0.0.1:${addr.port}` });
    });
  });
}

async function createSamplePdfBuffer(label: string): Promise<Buffer> {
  const doc = await PDFDocument.create();
  const page = doc.addPage([600, 800]);
  page.drawText(label, { x: 50, y: 740, size: 16 });
  return Buffer.from(await doc.save());
}

// Valid 1x1 PNG pixel (distinct from empty string; valid PNG signature & IHDR/IDAT)
const REAL_PNG_DATA_URL =
  "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAEklEQVR42mP8z8BQz0AEwMQAAAkOAwL8rC6aAAAAAElFTkSuQmCC";

async function runTests() {
  console.log("Running Comprehensive Multi-User Signature Workflow Tests...");
  const { server, baseUrl } = await startTestServer();

  const ts = Date.now();
  const senderEmail = `sig.sender.${ts}@vertexdocs.test`;
  const aliceEmail = `alice.signer.${ts}@vertexdocs.test`;
  const bobEmail = `bob.signer.${ts}@vertexdocs.test`;
  const charlieEmail = `charlie.signer.${ts}@vertexdocs.test`;

  const createdRequestIds: string[] = [];
  const createdFilePaths: string[] = [];

  const sentInvitations: Array<{ toEmail: string; signingUrl: string }> = [];
  const sentOtps = new Map<string, string>();
  const sentCompletions: Array<{ toEmail: string; downloadUrl: string }> = [];

  EmailService.invitationSendOverride = async ({ toEmail, signingUrl }) => {
    sentInvitations.push({ toEmail, signingUrl });
    return {
      delivered: true,
      status: "ACCEPTED",
      messageId: `<inv-${toEmail}-${Date.now()}@test>`,
      signingUrl,
    };
  };
  EmailService.signatureOtpSendOverride = async ({ toEmail, otpCode }) => {
    sentOtps.set(toEmail.toLowerCase(), otpCode);
    return { delivered: true, status: "ACCEPTED", messageId: `<otp-${Date.now()}@test>` };
  };
  EmailService.signatureCompletionSendOverride = async ({ toEmail, downloadUrl }) => {
    sentCompletions.push({ toEmail, downloadUrl });
    return { delivered: true, status: "ACCEPTED", messageId: `<comp-${Date.now()}@test>` };
  };
  EmailService.signatureStatusSendOverride = async () => ({
    delivered: true,
    status: "ACCEPTED",
  });

  const senderUser = await prisma.user.create({
    data: {
      email: senderEmail,
      passwordHash: "hash_dummy",
      fullName: "Sender User",
      role: "USER",
    },
  });
  const aliceUser = await prisma.user.create({
    data: {
      email: aliceEmail,
      passwordHash: "hash_dummy",
      fullName: "Alice Signer",
      role: "USER",
    },
  });
  const bobUser = await prisma.user.create({
    data: {
      email: bobEmail,
      passwordHash: "hash_dummy",
      fullName: "Bob Signer",
      role: "USER",
    },
  });

  const senderJwt = signAccessToken({
    id: senderUser.id,
    email: senderUser.email,
    role: "USER",
  });
  const aliceJwt = signAccessToken({
    id: aliceUser.id,
    email: aliceUser.email,
    role: "USER",
  });
  const bobJwt = signAccessToken({
    id: bobUser.id,
    email: bobUser.email,
    role: "USER",
  });

  try {
    // -----------------------------------------------------------------------
    // 1. PARALLEL MULTI-USER SIGNING + PORTAL HTML + CONSENT + VAULT SAVE
    // -----------------------------------------------------------------------
    const pdfBuf = await createSamplePdfBuffer("Parallel MSA Contract");
    const form = new FormData();
    form.append("file", new Blob([new Uint8Array(pdfBuf)], { type: "application/pdf" }), "Parallel_MSA.pdf");
    form.append("title", "Parallel MSA Agreement");
    form.append("message", "Please sign concurrently.");
    form.append("signingOrder", "PARALLEL");
    form.append("expiresInDays", "7");
    form.append("allowGuestSigning", "true");
    form.append("requireOtpVerification", "false");
    form.append(
      "recipients",
      JSON.stringify([
        { name: "Alice Signer", email: aliceEmail, phoneNumber: "+919876543210", orderIndex: 0 },
        { name: "Bob Signer", email: bobEmail, phoneNumber: "+919876543211", orderIndex: 1 },
      ])
    );
    form.append(
      "fields",
      JSON.stringify([
        {
          recipientEmail: aliceEmail,
          fieldType: "SIGNATURE",
          pageIndex: 0,
          normalizedX: 0.1,
          normalizedY: 0.7,
          normalizedWidth: 0.3,
          normalizedHeight: 0.08,
          isRequired: true,
        },
        {
          recipientEmail: aliceEmail,
          fieldType: "NAME",
          pageIndex: 0,
          normalizedX: 0.1,
          normalizedY: 0.8,
          normalizedWidth: 0.25,
          normalizedHeight: 0.05,
          isRequired: true,
        },
        {
          recipientEmail: bobEmail,
          fieldType: "SIGNATURE",
          pageIndex: 0,
          normalizedX: 0.55,
          normalizedY: 0.7,
          normalizedWidth: 0.3,
          normalizedHeight: 0.08,
          isRequired: true,
        },
      ])
    );

    const createRes = await fetch(`${baseUrl}/api/signature-requests`, {
      method: "POST",
      headers: { Authorization: `Bearer ${senderJwt}` },
      body: form,
    });
    assert.strictEqual(createRes.status, 201, "Expected 201 on createRequest");
    const parallelData = (await createRes.json() as any).data;
    createdRequestIds.push(parallelData.id);

    const dbParallel = await prisma.signatureRequest.findUnique({
      where: { id: parallelData.id },
      include: { recipients: true },
    });
    assert.ok(dbParallel);
    createdFilePaths.push(dbParallel!.originalStoragePath);

    const aliceRec = parallelData.recipients.find((r: any) => r.email === aliceEmail);
    const bobRec = parallelData.recipients.find((r: any) => r.email === bobEmail);
    assert.ok(aliceRec?.signingToken && bobRec?.signingToken, "Sender receives signing tokens");

    // Verify raw tokens are NOT stored in DB tokenHash
    const dbAliceRec = dbParallel!.recipients.find((r) => r.email === aliceEmail)!;
    assert.notStrictEqual(dbAliceRec.tokenHash, aliceRec.signingToken, "DB tokenHash must be hashed, not raw");

    // Verify parallel mode sent invitations to BOTH emails simultaneously
    assert.ok(
      sentInvitations.some((i) => i.toEmail === aliceEmail) &&
        sentInvitations.some((i) => i.toEmail === bobEmail),
      "Parallel mode must invite all recipients immediately"
    );
    console.log("[PASS] 1. Parallel request created with hashed DB tokens & simultaneous invites");

    // Verify Received scope authorization & token isolation
    const bobListRes = await fetch(`${baseUrl}/api/signature-requests?scope=received`, {
      headers: { Authorization: `Bearer ${bobJwt}` },
    });
    assert.strictEqual(bobListRes.status, 200);
    const bobList = (await bobListRes.json() as any).data;
    const bobItem = bobList.find((r: any) => r.id === parallelData.id);
    assert.ok(bobItem, "Bob sees received request in scope=received");
    assert.strictEqual(bobItem.direction, "RECEIVED");
    assert.ok(bobItem.myRecipient?.signingToken, "Bob receives only his own token");
    const aliceInsideBobView = bobItem.recipients.find((r: any) => r.email === aliceEmail);
    assert.strictEqual(aliceInsideBobView.signingToken, undefined, "Bob must NOT see Alice's signing token");

    // Verify Alice CANNOT read another unrelated request's detail (404)
    const fakeReqRes = await fetch(`${baseUrl}/api/signature-requests/nonexistent-id-123`, {
      headers: { Authorization: `Bearer ${aliceJwt}` },
    });
    assert.strictEqual(fakeReqRes.status, 404);
    console.log("[PASS] 2. Received dashboard & cross-recipient token isolation verified");

    // Verify public HTML portal renders PDF iframe & consent checkbox
    const htmlPortalRes = await fetch(
      `${baseUrl}/api/signature-requests/sign/${aliceRec.signingToken}`,
      { headers: { Accept: "text/html" } }
    );
    assert.strictEqual(htmlPortalRes.status, 200);
    const htmlBody = await htmlPortalRes.text();
    assert.ok(htmlBody.includes("iframe") && htmlBody.includes("consentCheck"), "Portal includes PDF frame & consent");

    // Verify consent is enforced on POST
    const noConsentRes = await fetch(
      `${baseUrl}/api/signature-requests/sign/${aliceRec.signingToken}`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          signatureData: REAL_PNG_DATA_URL,
          consentAccepted: false,
        }),
      }
    );
    assert.strictEqual(noConsentRes.status, 400);

    // Alice signs with consent
    const aliceSignRes = await fetch(
      `${baseUrl}/api/signature-requests/sign/${aliceRec.signingToken}`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          signatureData: REAL_PNG_DATA_URL,
          fieldValues: parallelData.fields
            .filter((f: any) => f.recipientId === aliceRec.id)
            .map((f: any) => ({
              fieldId: f.id,
              value: f.fieldType === "NAME" ? "Alice Signer" : REAL_PNG_DATA_URL,
            })),
          consentAccepted: true,
        }),
      }
    );
    assert.strictEqual(aliceSignRes.status, 200);
    const aliceSignJson = (await aliceSignRes.json() as any).data;
    assert.strictEqual(aliceSignJson.allCompleted, false);

    // Duplicate submission rejected
    const dupRes = await fetch(
      `${baseUrl}/api/signature-requests/sign/${aliceRec.signingToken}`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ signatureData: REAL_PNG_DATA_URL, consentAccepted: true }),
      }
    );
    assert.strictEqual(dupRes.status, 409, "Duplicate signature submission must return 409 Conflict");
    console.log("[PASS] 3. Consent enforcement & duplicate submission rejection verified");

    // Bob signs -> request completes, Cloud Vault copy saved, completions sent
    const bobSignRes = await fetch(
      `${baseUrl}/api/signature-requests/sign/${bobRec.signingToken}`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          signatureData: REAL_PNG_DATA_URL,
          consentAccepted: true,
        }),
      }
    );
    assert.strictEqual(bobSignRes.status, 200);
    const bobSignJson = (await bobSignRes.json() as any).data;
    assert.strictEqual(bobSignJson.allCompleted, true);

    const completedDb = await prisma.signatureRequest.findUnique({
      where: { id: parallelData.id },
      include: {
        auditLogs: { orderBy: [{ timestamp: "asc" }, { id: "asc" }] },
        events: { orderBy: { createdAt: "asc" } },
      },
    });
    assert.ok(completedDb);
    assert.strictEqual(completedDb!.status, "COMPLETED");
    assert.ok(completedDb!.signedStoragePath && fs.existsSync(completedDb!.signedStoragePath));
    createdFilePaths.push(completedDb!.signedStoragePath!);
    assert.ok(completedDb!.completedDocumentId, "Completed PDF must be mirrored into requester's Cloud Vault");

    const vaultDoc = await prisma.document.findUnique({
      where: { id: completedDb!.completedDocumentId! },
    });
    assert.ok(vaultDoc && vaultDoc.userId === senderUser.id);
    createdFilePaths.push(vaultDoc!.storagePath);

    const signedPdfBytes = await fs.promises.readFile(completedDb!.signedStoragePath!);
    assert.strictEqual(computeSha256Hex(signedPdfBytes), completedDb!.signedSha256);
    const loadedSignedPdf = await PDFDocument.load(signedPdfBytes);
    assert.strictEqual(loadedSignedPdf.getPageCount(), 2, "Completed PDF must have original page + audit certificate page");

    // Verify tamper-evident hash chain across all audit logs
    let prevHash = "GENESIS";
    for (const log of completedDb!.auditLogs) {
      assert.strictEqual(log.previousHash, prevHash, "Audit hash chain previousHash must link cleanly");
      const recomputed = computeAuditEntryHash({
        previousHash: log.previousHash!,
        requestId: log.requestId,
        action: log.action,
        actorEmail: log.actorEmail,
        timestampIso: log.timestamp.toISOString(),
        details: log.details,
        documentHash: log.documentHash,
      });
      assert.strictEqual(log.entryHash, recomputed, "Audit entryHash must match deterministic SHA-256");
      prevHash = log.entryHash!;
    }
    assert.ok(
      completedDb!.events.some((e) => e.eventType === "COMPLETED") &&
        sentCompletions.some((c) => c.toEmail === aliceEmail) &&
        sentCompletions.some((c) => c.toEmail === bobEmail),
      "Completion events and recipient completion downloads sent"
    );

    // Authorized recipient download succeeds; cross-token rejected
    const aliceDlRes = await fetch(
      `${baseUrl}/api/signature-requests/${parallelData.id}/download?type=completed&token=${aliceRec.signingToken}`
    );
    assert.strictEqual(aliceDlRes.status, 200);
    const badDlRes = await fetch(
      `${baseUrl}/api/signature-requests/${parallelData.id}/download?type=completed&token=forged_tok_999`
    );
    assert.strictEqual(badDlRes.status, 403);
    console.log("[PASS] 4. Completed PDF, Cloud Vault copy, tamper-evident hash chain & recipient download verified");

    // -----------------------------------------------------------------------
    // 2. SEQUENTIAL + GUEST-DISABLED + OTP VERIFICATION + DYNAMIC ADD RECIPIENT
    // -----------------------------------------------------------------------
    sentInvitations.length = 0;
    const seqForm = new FormData();
    seqForm.append("file", new Blob([new Uint8Array(pdfBuf)], { type: "application/pdf" }), "Sequential_NDA.pdf");
    seqForm.append("title", "Protected Sequential NDA");
    seqForm.append("signingOrder", "SEQUENTIAL");
    seqForm.append("allowGuestSigning", "false");
    seqForm.append("requireOtpVerification", "true");
    seqForm.append(
      "recipients",
      JSON.stringify([
        { name: "Alice Signer", email: aliceEmail, orderIndex: 0 },
        { name: "Bob Signer", email: bobEmail, orderIndex: 1 },
      ])
    );
    seqForm.append(
      "fields",
      JSON.stringify([
        {
          recipientEmail: aliceEmail,
          fieldType: "SIGNATURE",
          pageIndex: 0,
          normalizedX: 0.1,
          normalizedY: 0.7,
          normalizedWidth: 0.3,
          normalizedHeight: 0.08,
          isRequired: true,
        },
        {
          recipientEmail: bobEmail,
          fieldType: "SIGNATURE",
          pageIndex: 0,
          normalizedX: 0.5,
          normalizedY: 0.7,
          normalizedWidth: 0.3,
          normalizedHeight: 0.08,
          isRequired: true,
        },
      ])
    );

    const seqCreateRes = await fetch(`${baseUrl}/api/signature-requests`, {
      method: "POST",
      headers: { Authorization: `Bearer ${senderJwt}` },
      body: seqForm,
    });
    assert.strictEqual(seqCreateRes.status, 201);
    const seqData = (await seqCreateRes.json() as any).data;
    createdRequestIds.push(seqData.id);
    const dbSeq = await prisma.signatureRequest.findUnique({ where: { id: seqData.id } });
    if (dbSeq) createdFilePaths.push(dbSeq.originalStoragePath);

    const seqAliceTok = seqData.recipients.find((r: any) => r.email === aliceEmail).signingToken;
    const seqBobTok = seqData.recipients.find((r: any) => r.email === bobEmail).signingToken;

    // Sequential mode invites ONLY first signer initially
    assert.strictEqual(sentInvitations.filter((i) => i.toEmail === aliceEmail).length, 1);
    assert.strictEqual(sentInvitations.filter((i) => i.toEmail === bobEmail).length, 0);

    // Guest access disabled -> unauthenticated fails 401; wrong user fails 403
    const unauthCtxRes = await fetch(`${baseUrl}/api/signature-requests/sign/${seqAliceTok}?format=json`);
    assert.strictEqual(unauthCtxRes.status, 401);
    const wrongUserCtxRes = await fetch(`${baseUrl}/api/signature-requests/sign/${seqAliceTok}?format=json`, {
      headers: { Authorization: `Bearer ${bobJwt}` },
    });
    assert.strictEqual(wrongUserCtxRes.status, 403);

    // Alice authenticated succeeds and sees otpVerified=false
    const aliceAuthCtxRes = await fetch(`${baseUrl}/api/signature-requests/sign/${seqAliceTok}?format=json`, {
      headers: { Authorization: `Bearer ${aliceJwt}` },
    });
    assert.strictEqual(aliceAuthCtxRes.status, 200);
    assert.strictEqual((await aliceAuthCtxRes.json() as any).data.otpVerified, false);

    // Alice cannot sign before OTP
    const preOtpSign = await fetch(`${baseUrl}/api/signature-requests/sign/${seqAliceTok}`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${aliceJwt}`,
      },
      body: JSON.stringify({ signatureData: REAL_PNG_DATA_URL, consentAccepted: true }),
    });
    assert.strictEqual(preOtpSign.status, 403);

    // Request OTP, reject wrong OTP, verify right OTP
    const reqOtpRes = await fetch(`${baseUrl}/api/signature-requests/sign/${seqAliceTok}/otp/request`, {
      method: "POST",
    });
    assert.strictEqual(reqOtpRes.status, 200);
    const deliveredOtp = sentOtps.get(aliceEmail.toLowerCase())!;
    assert.ok(/^\d{6}$/.test(deliveredOtp));

    const badOtpRes = await fetch(`${baseUrl}/api/signature-requests/sign/${seqAliceTok}/otp/verify`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ otpCode: "000000" }),
    });
    assert.strictEqual(badOtpRes.status, 401);

    const goodOtpRes = await fetch(`${baseUrl}/api/signature-requests/sign/${seqAliceTok}/otp/verify`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ otpCode: deliveredOtp }),
    });
    assert.strictEqual(goodOtpRes.status, 200);

    // Requester dynamically adds Charlie while active
    const addRecRes = await fetch(`${baseUrl}/api/signature-requests/${seqData.id}/recipients`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${senderJwt}`,
      },
      body: JSON.stringify({
        recipients: [{ name: "Charlie Third", email: charlieEmail, orderIndex: 2 }],
        fields: [
          {
            recipientEmail: charlieEmail,
            fieldType: "SIGNATURE",
            pageIndex: 0,
            normalizedX: 0.1,
            normalizedY: 0.5,
            normalizedWidth: 0.25,
            normalizedHeight: 0.08,
            isRequired: true,
          },
        ],
      }),
    });
    assert.strictEqual(addRecRes.status, 201);
    const updatedSeq = (await addRecRes.json() as any).data;
    assert.strictEqual(updatedSeq.recipients.length, 3);

    // Alice signs -> Bob gets invited next
    const seqAliceSign = await fetch(`${baseUrl}/api/signature-requests/sign/${seqAliceTok}`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${aliceJwt}`,
      },
      body: JSON.stringify({ signatureData: REAL_PNG_DATA_URL, consentAccepted: true }),
    });
    assert.strictEqual(seqAliceSign.status, 200);
    assert.ok(sentInvitations.some((i) => i.toEmail === bobEmail), "Bob invited once Alice finished");

    // Bob declines -> request becomes DECLINED and blocks further signing
    const bobDeclineRes = await fetch(`${baseUrl}/api/signature-requests/sign/${seqBobTok}/decline`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${bobJwt}`,
      },
      body: JSON.stringify({ reason: "Terms need revision" }),
    });
    assert.strictEqual(bobDeclineRes.status, 200);
    const afterDeclineCtx = await fetch(`${baseUrl}/api/signature-requests/sign/${seqAliceTok}?format=json`, {
      headers: { Authorization: `Bearer ${aliceJwt}` },
    });
    assert.strictEqual(afterDeclineCtx.status, 410);
    console.log("[PASS] 5. Sequential turn order, Guest-Disabled Auth, OTP 2FA, Add-Recipient & Decline verified");

    // -----------------------------------------------------------------------
    // 3. EXPIRED LINK + CANCEL REVOCATION + NOTIFICATIONS API
    // -----------------------------------------------------------------------
    const cancelForm = new FormData();
    cancelForm.append("file", new Blob([new Uint8Array(pdfBuf)], { type: "application/pdf" }), "Cancel_Test.pdf");
    cancelForm.append("title", "Cancel & Expire Verification");
    cancelForm.append(
      "recipients",
      JSON.stringify([{ name: "Alice Signer", email: aliceEmail, orderIndex: 0 }])
    );
    cancelForm.append("fields", JSON.stringify([]));
    const cancelCreateRes = await fetch(`${baseUrl}/api/signature-requests`, {
      method: "POST",
      headers: { Authorization: `Bearer ${senderJwt}` },
      body: cancelForm,
    });
    assert.strictEqual(cancelCreateRes.status, 201);
    const cancelReq = (await cancelCreateRes.json() as any).data;
    createdRequestIds.push(cancelReq.id);
    const cancelDb = await prisma.signatureRequest.findUnique({ where: { id: cancelReq.id } });
    if (cancelDb) createdFilePaths.push(cancelDb.originalStoragePath);
    const cancelTok = cancelReq.recipients[0].signingToken;

    // Backdate expiresAt to simulate expired link -> GET & POST both return 410 ExpiredLink
    await prisma.signatureRequest.update({
      where: { id: cancelReq.id },
      data: { expiresAt: new Date(Date.now() - 60_000) },
    });
    const expGet = await fetch(`${baseUrl}/api/signature-requests/sign/${cancelTok}?format=json`);
    assert.strictEqual(expGet.status, 410);
    const expPost = await fetch(`${baseUrl}/api/signature-requests/sign/${cancelTok}`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ signatureData: REAL_PNG_DATA_URL, consentAccepted: true }),
    });
    assert.strictEqual(expPost.status, 410);

    // Restore future expiry & test cancel -> revokes token (410 RequestCancelled)
    await prisma.signatureRequest.update({
      where: { id: cancelReq.id },
      data: { status: "SENT", expiresAt: new Date(Date.now() + 3600_000) },
    });
    const cancelPost = await fetch(`${baseUrl}/api/signature-requests/${cancelReq.id}/cancel`, {
      method: "POST",
      headers: { Authorization: `Bearer ${senderJwt}` },
    });
    assert.strictEqual(cancelPost.status, 200);
    const revokedGet = await fetch(`${baseUrl}/api/signature-requests/sign/${cancelTok}?format=json`);
    assert.strictEqual(revokedGet.status, 410);
    console.log("[PASS] 6. Expired link & sender cancel revocation (HTTP 410) verified");

    const notifRes = await fetch(`${baseUrl}/api/notifications/user`, {
      headers: { Authorization: `Bearer ${senderJwt}` },
    });
    assert.strictEqual(notifRes.status, 200);
    const notifList = (await notifRes.json() as any).data;
    assert.ok(
      notifList.some((n: any) => n.type === "DOCUMENT_COMPLETED") &&
        notifList.some((n: any) => n.type === "REQUEST_DECLINED"),
      "In-app notifications captured completed & declined events"
    );

    const markReadRes = await fetch(`${baseUrl}/api/notifications/user/mark-all-read`, {
      method: "POST",
      headers: { Authorization: `Bearer ${senderJwt}` },
    });
    assert.strictEqual(markReadRes.status, 200);
    console.log("[PASS] 7. In-app user notifications API verified");

    console.log("=================================================================");
    console.log("  ALL 7 MULTI-USER SIGNATURE WORKFLOW TESTS PASSED!");
    console.log("=================================================================");
  } finally {
    EmailService.invitationSendOverride = null;
    EmailService.signatureOtpSendOverride = null;
    EmailService.signatureCompletionSendOverride = null;
    EmailService.signatureStatusSendOverride = null;
    server.close();

    // Cleanup DB and temp files
    if (createdRequestIds.length > 0) {
      await prisma.userNotification.deleteMany({
        where: { requestId: { in: createdRequestIds } },
      });
      await prisma.signatureEvent.deleteMany({
        where: { requestId: { in: createdRequestIds } },
      });
      await prisma.signatureAuditLog.deleteMany({
        where: { requestId: { in: createdRequestIds } },
      });
      await prisma.signatureField.deleteMany({
        where: { requestId: { in: createdRequestIds } },
      });
      await prisma.signatureRecipient.deleteMany({
        where: { requestId: { in: createdRequestIds } },
      });
      await prisma.signatureRequest.deleteMany({
        where: { id: { in: createdRequestIds } },
      });
    }
    await prisma.userNotification.deleteMany({
      where: { userId: { in: [senderUser.id, aliceUser.id, bobUser.id] } },
    });
    await prisma.document.deleteMany({
      where: { userId: { in: [senderUser.id, aliceUser.id, bobUser.id] } },
    });
    await prisma.user.deleteMany({
      where: { id: { in: [senderUser.id, aliceUser.id, bobUser.id] } },
    });

    for (const fp of createdFilePaths) {
      if (fp && fs.existsSync(fp)) {
        await fs.promises.unlink(fp).catch(() => {});
      }
    }
    await prisma.$disconnect();
  }
}

runTests()
  .then(() => process.exit(0))
  .catch((err) => {
    console.error("Multi-user signature workflow test failed:", err);
    process.exit(1);
  });
