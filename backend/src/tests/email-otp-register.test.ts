import http from "http";
import { app } from "../app";
import { prisma } from "../lib/prisma";
import { EmailService } from "../services/email.service";

function assert(condition: boolean, message: string): void {
  if (!condition) {
    throw new Error(`Assertion failed: ${message}`);
  }
}

async function runTests() {
  console.log("Running Email OTP Registration security & integration tests...");
  const server = http.createServer(app);
  await new Promise<void>((resolve) => server.listen(0, resolve));
  const port = (server.address() as { port: number }).port;
  const baseUrl = `http://localhost:${port}/api/auth`;

  const ts = Date.now();
  const emailA = `otp-test-a-${ts}@example.com`;
  const emailB = `otp-test-b-${ts}@example.com`;
  const emailFail = `otp-fail-${ts}@example.com`;
  const password = "StrongPassword123!";
  let lastOtp = "";

  try {
    // 1. Invalid email rejected
    {
      const res = await fetch(`${baseUrl}/email-otp/send`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email: "not-an-email" }),
      });
      assert(res.status === 400, `Invalid email should return 400, got ${res.status}`);
    }

    // 2. Email provider failure rolls back / does not report success
    {
      EmailService.registrationOtpSendOverride = async () => ({
        delivered: false,
        status: "FAILED",
        reason: "Simulated provider outage",
      });
      const res = await fetch(`${baseUrl}/email-otp/send`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email: emailFail }),
      });
      assert(res.status === 502, `Provider failure should return 502, got ${res.status}`);
      const stored = await prisma.emailVerificationOtp.findFirst({
        where: { normalizedEmail: emailFail },
        orderBy: { createdAt: "desc" },
      });
      assert(stored !== null && stored.consumedAt !== null, "Failed delivery OTP must be marked consumed");
    }

    // 3. Successful OTP send stores hash only and never exposes OTP in response
    {
      EmailService.registrationOtpSendOverride = async ({ otp }) => {
        lastOtp = otp;
        return { delivered: true, status: "ACCEPTED", messageId: "msg-1" };
      };
      const res = await fetch(`${baseUrl}/email-otp/send`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email: emailA.toUpperCase() }),
      });
      const body = (await res.json()) as any;
      assert(res.status === 200, `Send OTP expected 200, got ${res.status}`);
      assert(/^\d{6}$/.test(lastOtp), "Generated OTP must be 6 digits");
      assert(!JSON.stringify(body).includes(lastOtp), "API response must NEVER contain plaintext OTP");

      const row = await prisma.emailVerificationOtp.findFirst({
        where: { normalizedEmail: emailA },
        orderBy: { createdAt: "desc" },
      });
      assert(row !== null && row.codeHash !== lastOtp, "DB must store hashed OTP, not plaintext");
    }

    // 4. Resend before 60s cooldown returns 429
    {
      const res = await fetch(`${baseUrl}/email-otp/send`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email: emailA }),
      });
      assert(res.status === 429, `Cooldown resend should return 429, got ${res.status}`);
    }

    // 5. Incorrect OTP rejected & 5 failed attempts locks OTP
    {
      const wrongOtp = lastOtp === "000000" ? "111111" : "000000";
      for (let i = 0; i < 5; i++) {
        const res = await fetch(`${baseUrl}/email-otp/verify`, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ email: emailA, otp: wrongOtp }),
        });
        assert(res.status === 400, `Wrong OTP attempt ${i + 1} should return 400, got ${res.status}`);
      }
      // 6th attempt with the real OTP must fail because maxAttempts (5) consumed it
      const lockedRes = await fetch(`${baseUrl}/email-otp/verify`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email: emailA, otp: lastOtp }),
      });
      assert(
        lockedRes.status === 400 || lockedRes.status === 429,
        `Locked OTP should return 400/429, got ${lockedRes.status}`
      );
    }

    // 6. Expired OTP rejected
    {
      await prisma.emailVerificationOtp.updateMany({
        where: { normalizedEmail: emailB },
        data: { consumedAt: new Date() },
      });
      const res = await fetch(`${baseUrl}/email-otp/send`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email: emailB }),
      });
      assert(res.status === 200, `Send OTP for emailB expected 200, got ${res.status}`);
      await prisma.emailVerificationOtp.updateMany({
        where: { normalizedEmail: emailB, consumedAt: null },
        data: { expiresAt: new Date(Date.now() - 1000) },
      });
      const expRes = await fetch(`${baseUrl}/email-otp/verify`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email: emailB, otp: lastOtp }),
      });
      assert(expRes.status === 400, `Expired OTP should return 400, got ${expRes.status}`);
    }

    // 7. Clear cooldown on emailB, send fresh OTP, verify -> get single-use ticket
    let validTicket = "";
    {
      await prisma.emailVerificationOtp.updateMany({
        where: { normalizedEmail: emailB, consumedAt: null },
        data: { cooldownUntil: new Date(Date.now() - 1000) },
      });
      const sendRes = await fetch(`${baseUrl}/email-otp/send`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email: emailB }),
      });
      assert(sendRes.status === 200, `Fresh send expected 200, got ${sendRes.status}`);

      const verifyRes = await fetch(`${baseUrl}/email-otp/verify`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email: emailB, otp: lastOtp }),
      });
      const verifyData = (await verifyRes.json()) as any;
      assert(verifyRes.status === 200, `Verify expected 200, got ${verifyRes.status}`);
      assert(verifyData.verified === true, "Expected verified: true");
      assert(typeof verifyData.verificationTicket === "string", "Expected verificationTicket");
      validTicket = verifyData.verificationTicket;
    }

    // 8. Register with mismatched email vs ticket rejected
    {
      const res = await fetch(`${baseUrl}/register`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          fullName: "Mismatch User",
          email: emailA,
          password,
          verificationTicket: validTicket,
          termsAccepted: true,
          privacyAccepted: true,
        }),
      });
      assert(res.status === 400, `Ticket email mismatch should return 400, got ${res.status}`);
    }

    // 9. Register without mandatory privacyAccepted rejected
    {
      const res = await fetch(`${baseUrl}/register`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          fullName: "No Consent",
          email: emailB,
          password,
          verificationTicket: validTicket,
          termsAccepted: true,
          privacyAccepted: false,
        }),
      });
      assert(res.status === 400, `Missing privacy consent should return 400, got ${res.status}`);
    }

    // 10. Successful registration with valid ticket & consents
    {
      const res = await fetch(`${baseUrl}/register`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          fullName: "Verified User",
          email: emailB,
          password,
          verificationTicket: validTicket,
          termsAccepted: true,
          privacyAccepted: true,
        }),
      });
      const data = (await res.json()) as any;
      assert(res.status === 201, `Register expected 201, got ${res.status}`);
      assert(typeof data.accessToken === "string", "Expected accessToken");
      const dbUser = await prisma.user.findUnique({
        where: { email: emailB },
        select: { emailVerified: true, emailVerifiedAt: true },
      });
      assert(dbUser?.emailVerified === true, "User must be persisted with emailVerified=true");
      assert(dbUser?.emailVerifiedAt !== null, "User must have emailVerifiedAt timestamp");
    }

    // 11. Reused ticket or already registered email rejected
    {
      const reuseRes = await fetch(`${baseUrl}/register`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          fullName: "Replay User",
          email: `new-${emailB}`,
          password,
          verificationTicket: validTicket,
          termsAccepted: true,
          privacyAccepted: true,
        }),
      });
      assert(reuseRes.status === 400, `Reused ticket should return 400, got ${reuseRes.status}`);

      const dupOtpRes = await fetch(`${baseUrl}/email-otp/send`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email: emailB }),
      });
      assert(dupOtpRes.status === 409, `Already registered email should return 409, got ${dupOtpRes.status}`);
    }

    console.log("All 11 Email OTP Registration security & integration tests passed!");
  } finally {
    EmailService.registrationOtpSendOverride = null;
    await prisma.user.deleteMany({
      where: { email: { in: [emailA, emailB, emailFail] } },
    });
    await prisma.emailVerificationOtp.deleteMany({
      where: { normalizedEmail: { in: [emailA, emailB, emailFail] } },
    });
    await prisma.emailVerificationTicket.deleteMany({
      where: { normalizedEmail: { in: [emailA, emailB, emailFail] } },
    });
    await new Promise<void>((resolve) => server.close(() => resolve()));
    await prisma.$disconnect();
  }
}

runTests().catch((err) => {
  console.error("Test suite failed:", err);
  process.exit(1);
});
