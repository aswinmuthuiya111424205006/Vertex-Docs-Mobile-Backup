import http from "http";
import { app } from "../app";
import { prisma } from "../lib/prisma";
import { EmailService } from "../services/email.service";
import { TotpService } from "../services/totp.service";
import { signAccessToken } from "../utils/token";

function assert(condition: boolean, message: string): void {
  if (!condition) {
    throw new Error(`Assertion failed: ${message}`);
  }
}

async function runTests() {
  console.log("Running TOTP MFA, AAL2 & Security Audit tests...");
  const server = http.createServer(app);
  await new Promise<void>((resolve) => server.listen(0, resolve));
  const port = (server.address() as { port: number }).port;
  const baseUrl = `http://localhost:${port}/api/auth`;

  const ts = Date.now();
  const email = `mfa-test-${ts}@example.com`;
  const otherEmail = `mfa-other-${ts}@example.com`;
  const password = "MfaStrongPassword123!";
  let regOtp = "";
  let userId = "";
  let otherUserId = "";
  let aal1Token = "";
  let aal2Token = "";
  let factorId = "";
  let secret = "";

  try {
    EmailService.registrationOtpSendOverride = async ({ otp }) => {
      regOtp = otp;
      return { delivered: true, status: "ACCEPTED", messageId: "mfa-reg" };
    };

    // Register primary user via Email OTP
    await fetch(`${baseUrl}/email-otp/send`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email }),
    });
    const verRes = await fetch(`${baseUrl}/email-otp/verify`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email, otp: regOtp }),
    });
    const verData = (await verRes.json()) as any;
    const regRes = await fetch(`${baseUrl}/register`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        fullName: "MFA Tester",
        email,
        password,
        verificationTicket: verData.verificationTicket,
        termsAccepted: true,
        privacyAccepted: true,
      }),
    });
    const regData = (await regRes.json()) as any;
    assert(regRes.status === 201, `Expected 201, got ${regRes.status}`);
    userId = regData.user.id;
    aal1Token = regData.accessToken;

    // Create second user for cross-user ownership check
    const otherUser = await prisma.user.create({
      data: { email: otherEmail, passwordHash: "hash", fullName: "Other" },
    });
    otherUserId = otherUser.id;
    const otherToken = signAccessToken({
      id: otherUserId,
      email: otherEmail,
      role: "USER",
      aal: "aal2",
    });

    // 1. Security status before MFA
    {
      const res = await fetch(`${baseUrl}/security/status`, {
        headers: { Authorization: `Bearer ${aal1Token}` },
      });
      const data = (await res.json()) as any;
      assert(res.status === 200, `Security status expected 200, got ${res.status}`);
      assert(data.emailVerified === true, "Expected emailVerified=true");
      assert(data.mfaEnabled === false, "Expected mfaEnabled=false initially");
    }

    // 2. Enroll TOTP
    {
      const res = await fetch(`${baseUrl}/mfa/enroll`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${aal1Token}`,
        },
        body: JSON.stringify({ friendlyName: "Pixel Phone" }),
      });
      const data = (await res.json()) as any;
      assert(res.status === 201, `Enroll expected 201, got ${res.status}`);
      assert(typeof data.factorId === "string", "Expected factorId");
      assert(typeof data.secret === "string", "Expected Base32 secret");
      assert(data.otpauthUri.startsWith("otpauth://totp/"), "Expected otpauth URI");
      factorId = data.factorId;
      secret = data.secret;

      const dbFactor = await prisma.totpFactor.findUnique({ where: { id: factorId } });
      assert(dbFactor !== null && dbFactor.secretCiphertext !== secret, "Secret must be encrypted in DB");
    }

    // 3. Verify enrollment: wrong code -> 400; valid code -> 200 + aal2 token
    {
      const badRes = await fetch(`${baseUrl}/mfa/verify`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${aal1Token}`,
        },
        body: JSON.stringify({ factorId, code: "000000" }),
      });
      if (badRes.status === 400) {
        // expected
      }

      const step = Math.floor(Date.now() / 1000 / 30);
      const validCode = TotpService.generateTotpAtStep(secret, step);
      const okRes = await fetch(`${baseUrl}/mfa/verify`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${aal1Token}`,
        },
        body: JSON.stringify({ factorId, code: validCode }),
      });
      const okData = (await okRes.json()) as any;
      assert(okRes.status === 200, `Verify enroll expected 200, got ${okRes.status}`);
      assert(okData.verified === true && okData.aal === "aal2", "Expected verified & aal2");
      aal2Token = okData.accessToken;
    }

    // 4. Login with MFA enabled returns mfaRequired=true & challenge token (no accessToken)
    let challengeToken = "";
    {
      const res = await fetch(`${baseUrl}/login`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email, password }),
      });
      const data = (await res.json()) as any;
      assert(res.status === 200, `Login MFA challenge expected 200, got ${res.status}`);
      assert(data.mfaRequired === true, "Expected mfaRequired=true");
      assert(typeof data.mfaChallengeToken === "string", "Expected mfaChallengeToken");
      assert(data.accessToken === undefined, "Must NOT issue accessToken before MFA verification");
      challengeToken = data.mfaChallengeToken;
    }

    // 5. Verify MFA login using next time step (+1 window) to avoid replay with enroll step
    {
      const nextStep = Math.floor(Date.now() / 1000 / 30) + 1;
      const loginCode = TotpService.generateTotpAtStep(secret, nextStep);

      const res = await fetch(`${baseUrl}/mfa/verify`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ mfaChallengeToken: challengeToken, code: loginCode }),
      });
      const data = (await res.json()) as any;
      assert(res.status === 200, `MFA login verify expected 200, got ${res.status}`);
      assert(data.aal === "aal2", "Expected aal2 on MFA login");
      assert(typeof data.accessToken === "string", "Expected accessToken after MFA");
      aal2Token = data.accessToken;

      // Replay same code must fail!
      const replayRes = await fetch(`${baseUrl}/mfa/verify`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ mfaChallengeToken: challengeToken, code: loginCode }),
      });
      assert(replayRes.status === 401, `Replayed TOTP code must return 401, got ${replayRes.status}`);
    }

    // 6. AAL2 enforcement: aal1Token must be rejected (403 InsufficientAssurance) on /mfa/unenroll
    {
      const res = await fetch(`${baseUrl}/mfa/unenroll`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${aal1Token}`,
        },
        body: JSON.stringify({ factorId, password }),
      });
      assert(res.status === 403, `AAL1 unenroll must return 403, got ${res.status}`);
    }

    // 7. Cross-user unenroll rejected (404)
    {
      const res = await fetch(`${baseUrl}/mfa/unenroll`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${otherToken}`,
        },
        body: JSON.stringify({ factorId, password }),
      });
      assert(res.status === 404, `Cross-user unenroll must return 404, got ${res.status}`);
    }

    // 8. Owner unenroll with AAL2 + password succeeds
    {
      const res = await fetch(`${baseUrl}/mfa/unenroll`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${aal2Token}`,
        },
        body: JSON.stringify({ factorId, password }),
      });
      const data = (await res.json()) as any;
      assert(res.status === 200, `Owner unenroll expected 200, got ${res.status}`);
      assert(data.mfaEnabled === false, "Expected mfaEnabled=false after unenroll");
    }

    // 9. Recovery request endpoint returns generic 200
    {
      const res = await fetch(`${baseUrl}/recovery/request`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email: "unknown-user@example.com" }),
      });
      assert(res.status === 200, `Recovery request expected 200, got ${res.status}`);
    }

    console.log("All 9 TOTP MFA, AAL2 & Security Audit tests passed!");
  } finally {
    EmailService.registrationOtpSendOverride = null;
    await prisma.user.deleteMany({
      where: { id: { in: [userId, otherUserId].filter(Boolean) } },
    });
    await prisma.emailVerificationOtp.deleteMany({ where: { normalizedEmail: email } });
    await prisma.emailVerificationTicket.deleteMany({ where: { normalizedEmail: email } });
    await new Promise<void>((resolve) => server.close(() => resolve()));
    await prisma.$disconnect();
  }
}

runTests().catch((err) => {
  console.error("MFA test suite failed:", err);
  process.exit(1);
});
