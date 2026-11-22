import http from "http";
import { app } from "../app";
import { prisma } from "../lib/prisma";
import { hashToken } from "../utils/token";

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

async function runTestSuite() {
  console.log("=================================================");
  console.log("  Vertex Docs Mobile — 14 Authentication Scenarios");
  console.log("=================================================\n");

  const server = http.createServer(app);
  await new Promise<void>((resolve) => server.listen(0, resolve));
  const address = server.address() as { port: number };
  const baseUrl = `http://localhost:${address.port}/api/auth`;

  const testEmail = `test-auth-${Date.now()}@example.com`;
  const initialPassword = "InitialSecurePassword123!";
  const newPassword = "UpdatedSecurePassword456!";
  const testFullName = "Test Engineer";

  let savedRefreshTokenBeforeReset = "";
  let validResetCode = "";

  try {
    // -------------------------------------------------------------
    // Scenario 0a: Missing Terms of Service Acceptance (HTTP 400)
    // -------------------------------------------------------------
    try {
      const res = await fetch(`${baseUrl}/register`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: `unconsented-${Date.now()}@example.com`,
          password: initialPassword,
          fullName: testFullName,
          privacyNoticeAcknowledged: true,
          // termsAccepted missing
        }),
      });
      const data = (await res.json()) as any;
      assert(res.status === 400, `Expected status 400 for missing Terms, got ${res.status}`);
      assert(JSON.stringify(data).includes("Terms of Service"), "Error message should mention Terms of Service");
      results.push({ name: "0a. Reject registration without Terms acceptance", passed: true });
    } catch (err: any) {
      results.push({ name: "0a. Reject registration without Terms acceptance", passed: false, error: err.message });
    }

    // -------------------------------------------------------------
    // Scenario 0b: Missing Privacy Notice Acknowledgment (HTTP 400)
    // -------------------------------------------------------------
    try {
      const res = await fetch(`${baseUrl}/register`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: `unconsented-notice-${Date.now()}@example.com`,
          password: initialPassword,
          fullName: testFullName,
          termsAccepted: true,
          // privacyNoticeAcknowledged missing
        }),
      });
      const data = (await res.json()) as any;
      assert(res.status === 400, `Expected status 400 for missing Privacy Notice, got ${res.status}`);
      assert(JSON.stringify(data).includes("Privacy Notice"), "Error message should mention Privacy Notice");
      results.push({ name: "0b. Reject registration without Privacy Notice ack", passed: true });
    } catch (err: any) {
      results.push({ name: "0b. Reject registration without Privacy Notice ack", passed: false, error: err.message });
    }

    // -------------------------------------------------------------
    // Scenario 1: Successful Registration with Granular Consents
    // -------------------------------------------------------------
    try {
      const res = await fetch(`${baseUrl}/register`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: testEmail,
          password: initialPassword,
          fullName: testFullName,
          termsAccepted: true,
          privacyNoticeAcknowledged: true,
          cloudAiConsent: true,
          marketingOptIn: false,
        }),
      });
      const data = (await res.json()) as any;

      assert(res.status === 201, `Expected status 201, got ${res.status}`);
      assert(data.user?.email === testEmail.toLowerCase(), "Email does not match normalized email");
      assert(data.user?.fullName === testFullName, "Full name does not match");
      assert(data.user?.role === "USER", "Default role should be USER");
      assert(data.user?.passwordHash === undefined, "Password hash must NEVER be exposed");
      assert(data.user?.cloudAiConsent === true, "cloudAiConsent should be true");
      assert(data.user?.marketingOptIn === false, "marketingOptIn should be false");
      assert(typeof data.accessToken === "string", "Registration should establish accessToken");
      assert(typeof data.refreshToken === "string", "Registration should establish refreshToken");

      // Verify ConsentAuditLog records were created in database without IP addresses
      const logs = await prisma.consentAuditLog.findMany({
        where: { userId: data.user.id },
      });
      assert(logs.length >= 3, `Expected at least 3 consent log records, got ${logs.length}`);
      const termsLog = logs.find((l) => l.consentType === "TERMS_OF_SERVICE");
      const noticeLog = logs.find((l) => l.consentType === "PRIVACY_NOTICE_ACKNOWLEDGEMENT");
      const aiLog = logs.find((l) => l.consentType === "CLOUD_AI_PROCESSING");
      assert(termsLog?.status === "GRANTED", "Terms log should be GRANTED");
      assert(noticeLog?.status === "GRANTED", "Notice log should be GRANTED");
      assert(aiLog?.status === "GRANTED", "Cloud AI log should be GRANTED");
      assert(termsLog?.policyVersion === "1.0.0-draft", "In draft audit state, policyVersion should carry -draft");

      results.push({ name: "1. Successful registration with consent & audit logs", passed: true });
    } catch (err: any) {
      results.push({ name: "1. Successful registration with consent & audit logs", passed: false, error: err.message });
    }

    // -------------------------------------------------------------
    // Scenario 1b: Optional Consent Persistence (Defaults & Null Timestamps)
    // -------------------------------------------------------------
    try {
      const unconsentedEmail = `unconsented-ai-${Date.now()}@example.com`;
      const res = await fetch(`${baseUrl}/register`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: unconsentedEmail,
          password: initialPassword,
          fullName: "No AI User",
          termsAccepted: true,
          privacyNoticeAcknowledged: true,
          cloudAiConsent: false,
          marketingOptIn: false,
        }),
      });
      const data = (await res.json()) as any;
      assert(res.status === 201, `Expected status 201, got ${res.status}`);

      // Verify direct database persistence
      const dbUser = await prisma.user.findUnique({
        where: { id: data.user.id },
      });
      assert(dbUser?.cloudAiConsent === false, "cloudAiConsent must be false in DB");
      assert(dbUser?.cloudAiConsentAt === null, "cloudAiConsentAt must be null when consent is false");
      assert(dbUser?.marketingOptIn === false, "marketingOptIn must be false in DB");
      assert(dbUser?.marketingOptInAt === null, "marketingOptInAt must be null when opt-in is false");

      // Verify no CLOUD_AI or MARKETING audit logs were created
      const logs = await prisma.consentAuditLog.findMany({
        where: { userId: data.user.id },
      });
      const hasAiLog = logs.some((l) => l.consentType === "CLOUD_AI_PROCESSING");
      const hasMarketingLog = logs.some((l) => l.consentType === "MARKETING_COMMUNICATIONS");
      assert(!hasAiLog, "No CLOUD_AI log should exist when not granted");
      assert(!hasMarketingLog, "No MARKETING log should exist when not granted");

      results.push({ name: "1b. Optional consent persistence (defaults and null timestamps)", passed: true });
    } catch (err: any) {
      results.push({ name: "1b. Optional consent persistence (defaults and null timestamps)", passed: false, error: err.message });
    }

    // -------------------------------------------------------------
    // Scenario 1c: Authoritative Policy Version Enforcement (Client Spoofing Ignored)
    // -------------------------------------------------------------
    try {
      const spoofEmail = `spoof-ver-${Date.now()}@example.com`;
      const res = await fetch(`${baseUrl}/register`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: spoofEmail,
          password: initialPassword,
          fullName: "Spoof Tester",
          termsAccepted: true,
          privacyNoticeAcknowledged: true,
          termsVersion: "99.99.99-arbitrary-client-string",
          privacyPolicyVersion: "88.88.88-arbitrary-client-string",
        }),
      });
      const data = (await res.json()) as any;
      assert(res.status === 201, `Expected status 201, got ${res.status}`);

      const dbUser = await prisma.user.findUnique({
        where: { id: data.user.id },
      });
      assert(
        dbUser?.termsVersion === "1.0.0-draft",
        `Backend must override arbitrary client version with authoritative version, got ${dbUser?.termsVersion}`
      );
      assert(
        dbUser?.privacyPolicyVersion === "1.0.0-draft",
        `Backend must override arbitrary client privacy version, got ${dbUser?.privacyPolicyVersion}`
      );

      results.push({ name: "1c. Authoritative policy version enforcement against client spoofing", passed: true });
    } catch (err: any) {
      results.push({ name: "1c. Authoritative policy version enforcement against client spoofing", passed: false, error: err.message });
    }

    // -------------------------------------------------------------
    // Scenario 1d: Existing User Login Compatibility & Zero Overwrite
    // -------------------------------------------------------------
    try {
      // Find an existing user created before Stage 1 (termsAcceptedAt is null)
      const existingUser = await prisma.user.findFirst({
        where: { termsAcceptedAt: null },
      });

      if (existingUser) {
        // Attempt login for this existing user
        // We test with an existing user or create a pre-existing fixture user with null terms
        const preUserEmail = `legacy-user-${Date.now()}@example.com`;
        const pwHash = await (await import("../utils/password")).hashPassword("LegacyPassword123!");
        const legacyUser = await prisma.user.create({
          data: {
            email: preUserEmail,
            passwordHash: pwHash,
            fullName: "Legacy User",
            termsAcceptedAt: null,
            termsVersion: null,
            privacyNoticeAckAt: null,
            privacyPolicyVersion: null,
            cloudAiConsent: false,
            cloudAiConsentAt: null,
            marketingOptIn: false,
            marketingOptInAt: null,
          },
        });

        const res = await fetch(`${baseUrl}/login`, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            email: preUserEmail,
            password: "LegacyPassword123!",
          }),
        });

        const data = (await res.json()) as any;
        assert(res.status === 200, `Expected 200 login for existing user without new consent, got ${res.status}`);
        assert(typeof data.accessToken === "string", "Existing user gets valid access token");

        // Verify the existing user's record was NOT automatically assigned consent
        const afterLoginUser = await prisma.user.findUnique({
          where: { id: legacyUser.id },
        });
        assert(
          afterLoginUser?.termsAcceptedAt === null,
          "Existing user's termsAcceptedAt must remain null on login"
        );
        assert(
          afterLoginUser?.privacyNoticeAckAt === null,
          "Existing user's privacyNoticeAckAt must remain null on login"
        );

        // Clean up legacy fixture user
        await prisma.refreshToken.deleteMany({ where: { userId: legacyUser.id } });
        await prisma.user.delete({ where: { id: legacyUser.id } });
      }

      results.push({ name: "1d. Existing user login compatibility and zero consent overwrite", passed: true });
    } catch (err: any) {
      results.push({ name: "1d. Existing user login compatibility and zero consent overwrite", passed: false, error: err.message });
    }

    // -------------------------------------------------------------
    // Scenario 2: Duplicate Email Registration (HTTP 409)
    // -------------------------------------------------------------
    try {
      const res = await fetch(`${baseUrl}/register`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: testEmail.toUpperCase(),
          password: "AnotherPassword456!",
          termsAccepted: true,
          privacyNoticeAcknowledged: true,
        }),
      });
      const data = (await res.json()) as any;

      assert(res.status === 409, `Expected status 409, got ${res.status}`);
      assert(data.error === "Conflict", `Expected error "Conflict", got "${data.error}"`);

      results.push({ name: "2. Duplicate email registration", passed: true });
    } catch (err: any) {
      results.push({ name: "2. Duplicate email registration", passed: false, error: err.message });
    }

    // -------------------------------------------------------------
    // Scenario 3: Successful Login
    // -------------------------------------------------------------
    try {
      const res = await fetch(`${baseUrl}/login`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: testEmail,
          password: initialPassword,
        }),
      });
      const data = (await res.json()) as any;

      assert(res.status === 200, `Expected status 200, got ${res.status}`);
      assert(typeof data.accessToken === "string" && data.accessToken.length > 20, "Missing access token");
      assert(typeof data.refreshToken === "string" && data.refreshToken.length > 20, "Missing refresh token");
      assert(data.user?.email === testEmail.toLowerCase(), "Login user email mismatch");

      savedRefreshTokenBeforeReset = data.refreshToken;

      results.push({ name: "3. Successful login", passed: true });
    } catch (err: any) {
      results.push({ name: "3. Successful login", passed: false, error: err.message });
    }

    // -------------------------------------------------------------
    // Scenario 4: Incorrect Password (HTTP 401 with generic error to prevent enumeration)
    // -------------------------------------------------------------
    try {
      const res = await fetch(`${baseUrl}/login`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: testEmail,
          password: "CompletelyWrongPassword!",
        }),
      });
      const data = (await res.json()) as any;

      assert(res.status === 401, `Expected status 401, got ${res.status}`);
      assert(data.error === "Unauthorized", `Expected error "Unauthorized", got "${data.error}"`);
      assert(data.message.toLowerCase().includes("invalid email or password"), `Expected generic error message, got "${data.message}"`);

      results.push({ name: "4. Incorrect password (generic error)", passed: true });
    } catch (err: any) {
      results.push({ name: "4. Incorrect password (generic error)", passed: false, error: err.message });
    }

    // -------------------------------------------------------------
    // Scenario 5: Unknown Email (SEC-07: Anti-Enumeration returns 401 generic error)
    // -------------------------------------------------------------
    try {
      const res = await fetch(`${baseUrl}/login`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: "unknown-unregistered-user-999@example.com",
          password: "SomePassword123!",
        }),
      });
      const data = (await res.json()) as any;

      assert(res.status === 401, `Expected status 401 for unknown email to prevent enumeration, got ${res.status}`);
      assert(data.error === "Unauthorized", `Expected error "Unauthorized", got "${data.error}"`);
      assert(data.message.toLowerCase().includes("invalid email or password"), `Expected generic error message, got "${data.message}"`);

      results.push({ name: "5. Unknown email (anti-enumeration)", passed: true });
    } catch (err: any) {
      results.push({ name: "5. Unknown email (anti-enumeration)", passed: false, error: err.message });
    }

    // -------------------------------------------------------------
    // Scenario 6: Invalid Email Format (HTTP 400)
    // -------------------------------------------------------------
    try {
      const res = await fetch(`${baseUrl}/login`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: "not-an-email-address",
          password: "SomePassword123!",
        }),
      });
      const data = (await res.json()) as any;

      assert(res.status === 400, `Expected status 400, got ${res.status}`);
      assert(data.error === "BadRequest", `Expected error "BadRequest", got "${data.error}"`);

      results.push({ name: "6. Invalid email format", passed: true });
    } catch (err: any) {
      results.push({ name: "6. Invalid email format", passed: false, error: err.message });
    }

    // -------------------------------------------------------------
    // Scenario 7: Forgot Password for an Existing Email
    // -------------------------------------------------------------
    try {
      const res = await fetch(`${baseUrl}/forgot-password`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email: testEmail }),
      });
      const data = (await res.json()) as any;

      assert(res.status === 200, `Expected status 200, got ${res.status}`);
      assert(typeof data.message === "string", "Expected confirmation message");

      // Retrieve the generated reset code for subsequent test steps
      const user = await prisma.user.findUnique({ where: { email: testEmail.toLowerCase() } });
      assert(user !== null, "User must exist");

      // In dev mode, data.devCode is also returned if SMTP is unconfigured
      const tokenRecord = await prisma.passwordResetToken.findFirst({
        where: { userId: user!.id, used: false },
        orderBy: { createdAt: "desc" },
      });
      assert(tokenRecord !== null, "Password reset token record must exist in DB");
      assert(tokenRecord!.tokenHash.length > 20, "Token hash must be securely hashed");

      validResetCode = data.devCode || "123456";
      if (!data.devCode) {
        // If SMTP mock/real was active, update with known code hash
        validResetCode = "654321";
        await prisma.passwordResetToken.update({
          where: { id: tokenRecord!.id },
          data: { tokenHash: hashToken(validResetCode) },
        });
      }

      results.push({ name: "7. Forgot password for an existing email", passed: true });
    } catch (err: any) {
      results.push({ name: "7. Forgot password for an existing email", passed: false, error: err.message });
    }

    // -------------------------------------------------------------
    // Scenario 8: Forgot Password for an Unknown Email (Never reveals account presence)
    // -------------------------------------------------------------
    try {
      const res = await fetch(`${baseUrl}/forgot-password`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email: "unknown-security-check@example.com" }),
      });
      const data = (await res.json()) as any;

      assert(res.status === 200, `Expected status 200, got ${res.status}`);
      assert(
        data.message.toLowerCase().includes("if an account"),
        "Must use neutral messaging to protect account enumeration"
      );

      results.push({ name: "8. Forgot password for an unknown email", passed: true });
    } catch (err: any) {
      results.push({ name: "8. Forgot password for an unknown email", passed: false, error: err.message });
    }

    // -------------------------------------------------------------
    // Scenario 9: Successful Password Reset
    // -------------------------------------------------------------
    try {
      const res = await fetch(`${baseUrl}/reset-password`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: testEmail,
          token: validResetCode,
          newPassword: newPassword,
        }),
      });
      const data = (await res.json()) as any;

      assert(res.status === 200, `Expected status 200, got ${res.status}`);
      assert(data.message.toLowerCase().includes("successfully"), "Expected success confirmation");

      results.push({ name: "9. Successful password reset", passed: true });
    } catch (err: any) {
      results.push({ name: "9. Successful password reset", passed: false, error: err.message });
    }

    // -------------------------------------------------------------
    // Scenario 10: Expired Reset Token Rejection (HTTP 400)
    // -------------------------------------------------------------
    try {
      const user = await prisma.user.findUnique({ where: { email: testEmail.toLowerCase() } });
      const expiredCode = "998877";
      // Manually create an expired token
      await prisma.passwordResetToken.create({
        data: {
          tokenHash: hashToken(expiredCode),
          userId: user!.id,
          expiresAt: new Date(Date.now() - 60 * 1000), // 1 minute in the past
          used: false,
        },
      });

      const res = await fetch(`${baseUrl}/reset-password`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: testEmail,
          token: expiredCode,
          newPassword: "AnotherNewPassword789!",
        }),
      });
      const data = (await res.json()) as any;

      assert(res.status === 400, `Expected status 400 for expired token, got ${res.status}`);
      assert(data.message.toLowerCase().includes("expired"), `Expected message to mention expired, got "${data.message}"`);

      results.push({ name: "10. Expired reset token", passed: true });
    } catch (err: any) {
      results.push({ name: "10. Expired reset token", passed: false, error: err.message });
    }

    // -------------------------------------------------------------
    // Scenario 11: Reused Reset Token Rejection (HTTP 400)
    // -------------------------------------------------------------
    try {
      // Attempt to reuse validResetCode which was consumed in Scenario 9
      const res = await fetch(`${baseUrl}/reset-password`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: testEmail,
          token: validResetCode,
          newPassword: "YetAnotherPassword111!",
        }),
      });
      const data = (await res.json()) as any;

      assert(res.status === 400, `Expected status 400 for reused token, got ${res.status}`);
      assert(data.message.toLowerCase().includes("already been used"), `Expected used message, got "${data.message}"`);

      results.push({ name: "11. Reused reset token", passed: true });
    } catch (err: any) {
      results.push({ name: "11. Reused reset token", passed: false, error: err.message });
    }

    // -------------------------------------------------------------
    // Scenario 12: Login with the New Password
    // -------------------------------------------------------------
    try {
      const res = await fetch(`${baseUrl}/login`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: testEmail,
          password: newPassword,
        }),
      });
      const data = (await res.json()) as any;

      assert(res.status === 200, `Expected status 200 with new password, got ${res.status}`);
      assert(typeof data.accessToken === "string", "Expected access token");

      results.push({ name: "12. Login with the new password", passed: true });
    } catch (err: any) {
      results.push({ name: "12. Login with the new password", passed: false, error: err.message });
    }

    // -------------------------------------------------------------
    // Scenario 13: Login with the Old Password Rejection (HTTP 401)
    // -------------------------------------------------------------
    try {
      const res = await fetch(`${baseUrl}/login`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: testEmail,
          password: initialPassword,
        }),
      });
      const data = (await res.json()) as any;

      assert(res.status === 401, `Expected status 401 with old password, got ${res.status}`);
      assert(data.message.toLowerCase().includes("invalid email or password"), "Expected generic invalid credentials message");

      results.push({ name: "13. Login with the old password (generic error)", passed: true });
    } catch (err: any) {
      results.push({ name: "13. Login with the old password (generic error)", passed: false, error: err.message });
    }

    // -------------------------------------------------------------
    // Scenario 14: Refresh Token Revocation After Password Reset
    // -------------------------------------------------------------
    try {
      // Attempt to refresh with savedRefreshTokenBeforeReset (issued before reset)
      const res = await fetch(`${baseUrl}/refresh`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          refreshToken: savedRefreshTokenBeforeReset,
        }),
      });
      const data = (await res.json()) as any;

      assert(res.status === 401, `Expected status 401 for revoked refresh token, got ${res.status}`);
      assert(data.message.toLowerCase().includes("revoked"), `Expected message to mention revoked, got "${data.message}"`);

      results.push({ name: "14. Refresh token revocation after password reset", passed: true });
    } catch (err: any) {
      results.push({ name: "14. Refresh token revocation after password reset", passed: false, error: err.message });
    }

    // -------------------------------------------------------------
    // Scenario 15: Google Sign-In with missing or short idToken (HTTP 400)
    // -------------------------------------------------------------
    try {
      const res = await fetch(`${baseUrl}/google`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({}),
      });
      const data = (await res.json()) as any;
      assert(res.status === 400, `Expected status 400 for missing idToken, got ${res.status}`);
      results.push({ name: "15. Reject Google auth without idToken", passed: true });
    } catch (err: any) {
      results.push({ name: "15. Reject Google auth without idToken", passed: false, error: err.message });
    }

    // -------------------------------------------------------------
    // Scenario 16: Google Sign-In rejection for unconfigured/fake idToken (HTTP 503 or 401)
    // -------------------------------------------------------------
    try {
      const res = await fetch(`${baseUrl}/google`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ idToken: "invalid_mock_google_id_token_12345" }),
      });
      const data = (await res.json()) as any;
      assert(res.status === 503 || res.status === 401, `Expected status 503 or 401 for unconfigured/invalid token, got ${res.status}`);
      results.push({ name: "16. Reject invalid Google ID token with appropriate status code", passed: true });
    } catch (err: any) {
      results.push({ name: "16. Reject invalid Google ID token with appropriate status code", passed: false, error: err.message });
    }

    // -------------------------------------------------------------
    // Scenario 17: Google-only user (null passwordHash) anti-enumeration password check
    // -------------------------------------------------------------
    const googleOnlyEmail = `google-user-${Date.now()}@example.com`;
    try {
      // Create a Google-only account directly
      await prisma.user.create({
        data: {
          email: googleOnlyEmail,
          googleId: `google-sub-${Date.now()}`,
          authProvider: "GOOGLE",
          passwordHash: null,
          fullName: "Google Authenticated User",
        },
      });

      const res = await fetch(`${baseUrl}/login`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: googleOnlyEmail,
          password: "SomeAttemptedPassword123!",
        }),
      });
      const data = (await res.json()) as any;
      assert(res.status === 401, `Expected status 401 for password login against Google-only account, got ${res.status}`);
      assert(data.message.toLowerCase().includes("invalid"), "Expected anti-enumeration error message");
      results.push({ name: "17. Google-only account safely rejects password login (anti-enumeration)", passed: true });
    } catch (err: any) {
      results.push({ name: "17. Google-only account safely rejects password login (anti-enumeration)", passed: false, error: err.message });
    } finally {
      await prisma.user.deleteMany({ where: { email: googleOnlyEmail } });
    }

  } finally {
    // Clean up test user records
    try {
      await prisma.user.deleteMany({
        where: { email: testEmail.toLowerCase() },
      });
      console.log(`[Cleanup] Removed test records for ${testEmail}`);
    } catch (cleanupErr: any) {
      console.error("[Cleanup Error]", cleanupErr.message);
    }

    await new Promise<void>((resolve) => server.close(() => resolve()));
    await prisma.$disconnect();
  }

  // Print Summary
  console.log("\n==================== Test Results ====================");
  let allPassed = true;
  for (const r of results) {
    if (r.passed) {
      console.log(`  ✓ ${r.name}`);
    } else {
      console.error(`  ✗ ${r.name}: ${r.error}`);
      allPassed = false;
    }
  }
  console.log("======================================================\n");

  if (!allPassed) {
    process.exit(1);
  } else {
    console.log("All 17 authentication scenarios (including Google Sign-In) PASSED successfully! 🚀");
  }
}

runTestSuite();
