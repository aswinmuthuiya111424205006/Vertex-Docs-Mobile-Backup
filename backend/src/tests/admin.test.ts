import http from "http";
import { app } from "../app";
import { prisma } from "../lib/prisma";
import { signAccessToken } from "../utils/token";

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

async function runAdminTestSuite() {
  console.log("=================================================");
  console.log("  JM Doxs — Admin Panel & RBAC Test Suite");
  console.log("=================================================\n");

  const server = http.createServer(app);
  await new Promise<void>((resolve) => server.listen(0, resolve));
  const address = server.address() as { port: number };
  const baseUrl = `http://localhost:${address.port}/api/admin`;

  const normalUserId = `usr-normal-${Date.now()}`;
  const teamAdminUserId = `usr-teamadmin-${Date.now()}`;
  const mainAdminUserId = `usr-mainadmin-${Date.now()}`;

  let normalToken = "";
  let teamAdminToken = "";
  let mainAdminToken = "";

  try {
    // Seed users
    const [normalUser, teamAdminUser, mainAdminUser] = await Promise.all([
      prisma.user.create({
        data: {
          id: normalUserId,
          email: `normal-${Date.now()}@example.com`,
          passwordHash: "hash123",
          fullName: "Normal User",
          role: "USER",
          isActive: true,
        },
      }),
      prisma.user.create({
        data: {
          id: teamAdminUserId,
          email: `teamadmin-${Date.now()}@example.com`,
          passwordHash: "hash123",
          fullName: "Team Admin",
          role: "TEAM_ADMIN",
          isActive: true,
        },
      }),
      prisma.user.create({
        data: {
          id: mainAdminUserId,
          email: `mainadmin-${Date.now()}@example.com`,
          passwordHash: "hash123",
          fullName: "Main Admin",
          role: "MAIN_ADMIN",
          isActive: true,
        },
      }),
    ]);

    normalToken = signAccessToken({ id: normalUser.id, email: normalUser.email, role: normalUser.role });
    teamAdminToken = signAccessToken({ id: teamAdminUser.id, email: teamAdminUser.email, role: teamAdminUser.role });
    mainAdminToken = signAccessToken({ id: mainAdminUser.id, email: mainAdminUser.email, role: mainAdminUser.role });

    // Test 1: Unauthenticated request to /dashboard is blocked (401)
    try {
      const res = await fetch(`${baseUrl}/dashboard`);
      assert(res.status === 401, `Expected 401, got ${res.status}`);
      results.push({ name: "Unauthenticated access rejected (401)", passed: true });
    } catch (err: any) {
      results.push({ name: "Unauthenticated access rejected (401)", passed: false, error: err.message });
    }

    // Test 2: Normal user (role: USER) is forbidden from admin dashboard (403)
    try {
      const res = await fetch(`${baseUrl}/dashboard`, {
        headers: { Authorization: `Bearer ${normalToken}` },
      });
      assert(res.status === 403, `Expected 403, got ${res.status}`);
      results.push({ name: "Normal USER role forbidden (403)", passed: true });
    } catch (err: any) {
      results.push({ name: "Normal USER role forbidden (403)", passed: false, error: err.message });
    }

    // Test 3: TEAM_ADMIN can access dashboard
    try {
      const res = await fetch(`${baseUrl}/dashboard`, {
        headers: { Authorization: `Bearer ${teamAdminToken}` },
      });
      assert(res.status === 200, `Expected 200, got ${res.status}`);
      const body = await res.json();
      assert(body.success === true, "Expected success: true");
      assert(body.data.totalUsers >= 3, `Expected >=3 total users, got ${body.data.totalUsers}`);
      results.push({ name: "TEAM_ADMIN can access dashboard", passed: true });
    } catch (err: any) {
      results.push({ name: "TEAM_ADMIN can access dashboard", passed: false, error: err.message });
    }

    // Test 4: MAIN_ADMIN can access dashboard and user list
    try {
      const res = await fetch(`${baseUrl}/users?limit=10`, {
        headers: { Authorization: `Bearer ${mainAdminToken}` },
      });
      assert(res.status === 200, `Expected 200, got ${res.status}`);
      const body = await res.json();
      assert(body.success === true, "Expected success: true");
      assert(Array.isArray(body.data), "Expected data to be array of users");
      results.push({ name: "MAIN_ADMIN can list users", passed: true });
    } catch (err: any) {
      results.push({ name: "MAIN_ADMIN can list users", passed: false, error: err.message });
    }

    // Test 5: TEAM_ADMIN cannot change roles (403)
    try {
      const res = await fetch(`${baseUrl}/users/${normalUserId}/role`, {
        method: "PATCH",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${teamAdminToken}`,
        },
        body: JSON.stringify({ role: "TEAM_ADMIN" }),
      });
      assert(res.status === 403, `Expected 403 for TEAM_ADMIN role change, got ${res.status}`);
      results.push({ name: "TEAM_ADMIN cannot change user roles (403)", passed: true });
    } catch (err: any) {
      results.push({ name: "TEAM_ADMIN cannot change user roles (403)", passed: false, error: err.message });
    }

    // Test 6: MAIN_ADMIN can update user status and role
    try {
      const res = await fetch(`${baseUrl}/users/${normalUserId}/role`, {
        method: "PATCH",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${mainAdminToken}`,
        },
        body: JSON.stringify({ role: "TEAM_ADMIN" }),
      });
      assert(res.status === 200, `Expected 200, got ${res.status}`);
      const body = await res.json();
      assert(body.data.role === "TEAM_ADMIN", "Expected role to be updated to TEAM_ADMIN");
      results.push({ name: "MAIN_ADMIN successfully updates user role", passed: true });
    } catch (err: any) {
      results.push({ name: "MAIN_ADMIN successfully updates user role", passed: false, error: err.message });
    }
  } finally {
    // Cleanup
    await prisma.user.deleteMany({
      where: {
        id: { in: [normalUserId, teamAdminUserId, mainAdminUserId] },
      },
    }).catch(() => {});
    server.close();
  }

  console.log("\n================ TEST SUMMARY ================");
  let passedCount = 0;
  for (const r of results) {
    if (r.passed) {
      console.log(`[PASS] ${r.name}`);
      passedCount++;
    } else {
      console.log(`[FAIL] ${r.name} - Error: ${r.error}`);
    }
  }
  console.log(`\nTotal: ${results.length}, Passed: ${passedCount}, Failed: ${results.length - passedCount}`);
  if (passedCount !== results.length) {
    process.exit(1);
  }
}

runAdminTestSuite().catch((e) => {
  console.error("Test suite failed:", e);
  process.exit(1);
});
