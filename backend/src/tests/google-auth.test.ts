import http from "http";
import { OAuth2Client } from "google-auth-library";
import { app } from "../app";
import { env } from "../config/environment";
import { prisma } from "../lib/prisma";
import { EmailService } from "../services/email.service";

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

async function runGoogleAuthTests() {
  console.log("=================================================");
  console.log("  Vertex Docs Mobile — Google Auth Tests");
  console.log("=================================================\n");

  const server = http.createServer(app);
  await new Promise<void>((resolve) => server.listen(0, resolve));
  const address = server.address() as { port: number };
  const baseUrl = `http://localhost:${address.port}/api/auth`;

  const ts = Date.now();
  const googleEmail = `google-user-${ts}@example.com`;
  const passwordEmail = `pwd-collision-${ts}@example.com`;
  const originalClientId = env.GOOGLE_WEB_CLIENT_ID;
  const originalVerifyIdToken = OAuth2Client.prototype.verifyIdToken;

  try {
    // 1. Missing ID token -> 400 Bad Request
    try {
      const res = await fetch(`${baseUrl}/google`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({}),
      });
      const data = (await res.json()) as any;
      assert(res.status === 400, `Expected 400 for missing idToken, got ${res.status}`);
      assert(typeof data.message === "string", "Expected validation error message");
      results.push({ name: "1. Missing ID token rejected (400)", passed: true });
    } catch (err: any) {
      results.push({ name: "1. Missing ID token rejected (400)", passed: false, error: err.message });
    }

    // 2. Unconfigured GOOGLE_WEB_CLIENT_ID -> 503 ServiceUnavailable
    try {
      (env as any).GOOGLE_WEB_CLIENT_ID = "";
      const res = await fetch(`${baseUrl}/google`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ idToken: "dummy-id-token-123456" }),
      });
      assert(res.status === 503, `Expected 503 when GOOGLE_WEB_CLIENT_ID is empty, got ${res.status}`);
      results.push({ name: "2. Unconfigured GOOGLE_WEB_CLIENT_ID returns 503", passed: true });
    } catch (err: any) {
      results.push({ name: "2. Unconfigured GOOGLE_WEB_CLIENT_ID returns 503", passed: false, error: err.message });
    }

    // Set a test Web Client ID in memory for token verification scenarios
    (env as any).GOOGLE_WEB_CLIENT_ID = "test-web-client-id.apps.googleusercontent.com";

    // 3. Invalid ID token -> 401 Unauthorized
    try {
      OAuth2Client.prototype.verifyIdToken = async () => {
        throw new Error("Wrong number of segments in token");
      };
      const res = await fetch(`${baseUrl}/google`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ idToken: "invalid-token-payload" }),
      });
      const data = (await res.json()) as any;
      assert(res.status === 401, `Expected 401 for invalid ID token, got ${res.status}`);
      assert(
        String(data.message).toLowerCase().includes("invalid or expired google id token"),
        `Unexpected error message: ${data.message}`
      );
      results.push({ name: "3. Invalid ID token rejected (401)", passed: true });
    } catch (err: any) {
      results.push({ name: "3. Invalid ID token rejected (401)", passed: false, error: err.message });
    }

    // 4. Successful Google authentication -> 200 OK with JWT & user payload
    try {
      OAuth2Client.prototype.verifyIdToken = (async () =>
        ({
          getPayload: () => ({
            sub: `google-sub-${ts}`,
            email: googleEmail,
            email_verified: true,
            name: "Google Test User",
            picture: "https://example.com/avatar.png",
          }),
        }) as any) as any;

      const res = await fetch(`${baseUrl}/google`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          idToken: "valid-mock-google-id-token",
          deviceInfo: "Pixel 8 Pro (Android 15)",
        }),
      });
      const data = (await res.json()) as any;
      assert(res.status === 200, `Expected 200 for valid Google auth, got ${res.status}: ${data.message}`);
      assert(typeof data.accessToken === "string" && data.accessToken.length > 20, "Expected accessToken");
      assert(typeof data.refreshToken === "string" && data.refreshToken.length > 20, "Expected refreshToken");
      assert(data.user?.email === googleEmail, "Expected matching user email");
      assert(typeof data.user?.id === "string", "Expected user.id");
      assert(data.message === "Google authentication successful", "Expected success message");
      const dbUser = await prisma.user.findUnique({ where: { email: googleEmail } });
      assert(dbUser?.authProvider === "GOOGLE", "Expected DB authProvider GOOGLE");
      assert(dbUser?.googleId === `google-sub-${ts}`, "Expected DB googleId");
      assert(dbUser?.passwordHash === null, "Expected Google user passwordHash to be null");
      results.push({ name: "4. Successful Google authentication (200)", passed: true });
    } catch (err: any) {
      results.push({ name: "4. Successful Google authentication (200)", passed: false, error: err.message });
    }

    // 5. Existing password-account collision -> 409 Conflict
    try {
      let otpCode = "";
      EmailService.registrationOtpSendOverride = async ({ otp }) => {
        otpCode = otp;
        return { delivered: true, status: "ACCEPTED", messageId: "g-otp" };
      };
      await fetch(`${baseUrl}/email-otp/send`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email: passwordEmail }),
      });
      const verRes = await fetch(`${baseUrl}/email-otp/verify`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email: passwordEmail, otp: otpCode }),
      });
      const verData = (await verRes.json()) as any;
      EmailService.registrationOtpSendOverride = null;

      const regRes = await fetch(`${baseUrl}/register`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: passwordEmail,
          password: "StrongPassword123!",
          fullName: "Password Account User",
          verificationTicket: verData.verificationTicket,
          termsAccepted: true,
          privacyAccepted: true,
        }),
      });
      assert(regRes.status === 201, `Expected 201 registering password user, got ${regRes.status}`);

      OAuth2Client.prototype.verifyIdToken = (async () =>
        ({
          getPayload: () => ({
            sub: `google-collision-sub-${ts}`,
            email: passwordEmail,
            email_verified: true,
            name: "Collision Attempt",
          }),
        }) as any) as any;

      const googleRes = await fetch(`${baseUrl}/google`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ idToken: "valid-mock-collision-token" }),
      });
      const data = (await googleRes.json()) as any;
      assert(googleRes.status === 409, `Expected 409 Conflict for password-account collision, got ${googleRes.status}`);
      assert(
        String(data.message).toLowerCase().includes("already exists using password authentication"),
        `Expected hijacking protection message, got: ${data.message}`
      );
      results.push({ name: "5. Existing password-account collision blocked (409)", passed: true });
    } catch (err: any) {
      results.push({ name: "5. Existing password-account collision blocked (409)", passed: false, error: err.message });
    }
  } finally {
    (env as any).GOOGLE_WEB_CLIENT_ID = originalClientId;
    OAuth2Client.prototype.verifyIdToken = originalVerifyIdToken;

    await prisma.user
      .deleteMany({
        where: { email: { in: [googleEmail, passwordEmail] } },
      })
      .catch(() => {});
    await new Promise<void>((resolve) => server.close(() => resolve()));
    await prisma.$disconnect();
  }

  console.log("\n==================== Google Auth Results ====================");
  let allPassed = true;
  for (const r of results) {
    if (r.passed) {
      console.log(`  ✓ ${r.name}`);
    } else {
      console.error(`  ✗ ${r.name}: ${r.error}`);
      allPassed = false;
    }
  }
  console.log("=============================================================\n");

  if (!allPassed) {
    process.exit(1);
  }
}

runGoogleAuthTests().catch((err) => {
  console.error("Fatal test error:", err);
  process.exit(1);
});
