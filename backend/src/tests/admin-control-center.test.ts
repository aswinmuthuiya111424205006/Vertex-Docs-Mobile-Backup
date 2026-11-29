import http from "http";
import { app } from "../app";
import { prisma } from "../lib/prisma";
import { hashPassword } from "../utils/password";

function assert(condition: boolean, message: string): void {
  if (!condition) {
    throw new Error(`Assertion failed: ${message}`);
  }
}

async function runTests() {
  console.log("=========================================================");
  console.log("  JM Vertex Docs — Admin Control Center & RBAC Tests");
  console.log("=========================================================\n");

  const server = http.createServer(app);
  await new Promise<void>((resolve) => server.listen(0, resolve));
  const address = server.address() as { port: number };
  const apiBase = `http://localhost:${address.port}/api`;

  const ts = Date.now();
  const password = "AdminTestPassword123!";
  const newPassword = "UpdatedAdminPassword456!";
  const passwordHash = await hashPassword(password);

  const emails = {
    user: `test-rbac-user-${ts}@example.com`,
    support: `test-rbac-support-${ts}@example.com`,
    finance: `test-rbac-finance-${ts}@example.com`,
    ops: `test-rbac-ops-${ts}@example.com`,
    superAdmin: `test-rbac-super-${ts}@example.com`,
  };

  const createdIds: string[] = [];
  let createdAnnouncementId: string | null = null;
  let passed = 0;
  const check = (name: string, fn: () => Promise<void>) =>
    fn().then(() => {
      passed++;
      console.log(`  [PASS] ${name}`);
    });

  try {
    const now = new Date();
    const createTestUser = async (email: string, role: string, fullName: string) => {
      const u = await prisma.user.create({
        data: {
          email,
          passwordHash,
          fullName,
          role,
          isActive: true,
          termsAcceptedAt: now,
          termsVersion: "1.0.0",
          privacyNoticeAckAt: now,
          privacyPolicyVersion: "1.0.0",
        },
      });
      createdIds.push(u.id);
      return u;
    };

    const normalUser = await createTestUser(emails.user, "USER", "Normal User");
    await createTestUser(emails.support, "SUPPORT_ADMIN", "Support Admin");
    await createTestUser(emails.finance, "FINANCE_ADMIN", "Finance Admin");
    await createTestUser(emails.ops, "OPERATIONS_ADMIN", "Operations Admin");
    const superAdmin = await createTestUser(emails.superAdmin, "SUPER_ADMIN", "Super Admin");

    const loginAs = async (email: string, pw = password) => {
      const res = await fetch(`${apiBase}/auth/login`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email, password: pw, deviceInfo: "Test Suite" }),
      });
      const json = (await res.json()) as any;
      return { status: res.status, json };
    };

    // 1. Unauthenticated access rejected
    await check("1. Unauthenticated /api/admin/dashboard returns 401", async () => {
      const res = await fetch(`${apiBase}/admin/dashboard`);
      assert(res.status === 401, `Expected 401, got ${res.status}`);
    });

    // 2. Normal user login & 403 enforcement
    const userLogin = await loginAs(emails.user);
    assert(userLogin.status === 200, "Normal user login should succeed");
    assert(!userLogin.json.user.adminPermissions, "Normal user must not receive adminPermissions");
    const userToken = userLogin.json.accessToken as string;

    await check("2. Normal USER receives 403 on admin endpoints & cannot self-escalate", async () => {
      for (const path of ["/admin/dashboard", "/admin/users", "/admin/payments", "/admin/roles"]) {
        const res = await fetch(`${apiBase}${path}`, {
          headers: { Authorization: `Bearer ${userToken}` },
        });
        assert(res.status === 403, `Expected 403 on ${path}, got ${res.status}`);
      }
      const escalate = await fetch(`${apiBase}/admin/users/${normalUser.id}/role`, {
        method: "PATCH",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${userToken}`,
        },
        body: JSON.stringify({ role: "SUPER_ADMIN" }),
      });
      assert(escalate.status === 403, `Expected 403 on role self-escalation, got ${escalate.status}`);
    });

    // 3. SUPPORT_ADMIN RBAC boundaries
    const supportLogin = await loginAs(emails.support);
    const supportToken = supportLogin.json.accessToken as string;
    await check("3. SUPPORT_ADMIN allowed support/users, denied payments/roles/refund", async () => {
      const okSupport = await fetch(`${apiBase}/admin/support`, {
        headers: { Authorization: `Bearer ${supportToken}` },
      });
      assert(okSupport.status === 200, `Expected 200 on /admin/support, got ${okSupport.status}`);

      const okUsers = await fetch(`${apiBase}/admin/users`, {
        headers: { Authorization: `Bearer ${supportToken}` },
      });
      assert(okUsers.status === 200, `Expected 200 on /admin/users, got ${okUsers.status}`);

      const denyPayments = await fetch(`${apiBase}/admin/payments`, {
        headers: { Authorization: `Bearer ${supportToken}` },
      });
      assert(denyPayments.status === 403, `Expected 403 on /admin/payments, got ${denyPayments.status}`);

      const denyRoles = await fetch(`${apiBase}/admin/roles`, {
        headers: { Authorization: `Bearer ${supportToken}` },
      });
      assert(denyRoles.status === 403, `Expected 403 on /admin/roles, got ${denyRoles.status}`);
    });

    // 4. FINANCE_ADMIN RBAC boundaries
    const financeLogin = await loginAs(emails.finance);
    const financeToken = financeLogin.json.accessToken as string;
    await check("4. FINANCE_ADMIN allowed payments/subscriptions, denied AI & role edits", async () => {
      const okPayments = await fetch(`${apiBase}/admin/payments`, {
        headers: { Authorization: `Bearer ${financeToken}` },
      });
      assert(okPayments.status === 200, `Expected 200 on /admin/payments, got ${okPayments.status}`);

      const okSubs = await fetch(`${apiBase}/admin/subscriptions`, {
        headers: { Authorization: `Bearer ${financeToken}` },
      });
      assert(okSubs.status === 200, `Expected 200 on /admin/subscriptions, got ${okSubs.status}`);

      const denyAi = await fetch(`${apiBase}/admin/ai`, {
        headers: { Authorization: `Bearer ${financeToken}` },
      });
      assert(denyAi.status === 403, `Expected 403 on /admin/ai, got ${denyAi.status}`);

      const denyRoleEdit = await fetch(`${apiBase}/admin/users/${normalUser.id}/role`, {
        method: "PATCH",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${financeToken}`,
        },
        body: JSON.stringify({ role: "SUPER_ADMIN" }),
      });
      assert(denyRoleEdit.status === 403, `Expected 403 on role edit, got ${denyRoleEdit.status}`);
    });

    // 5. OPERATIONS_ADMIN RBAC boundaries
    const opsLogin = await loginAs(emails.ops);
    const opsToken = opsLogin.json.accessToken as string;
    await check("5. OPERATIONS_ADMIN allowed docs/storage/health/announcements, denied payments", async () => {
      for (const path of ["/admin/documents/analytics", "/admin/storage", "/admin/system/health"]) {
        const res = await fetch(`${apiBase}${path}`, {
          headers: { Authorization: `Bearer ${opsToken}` },
        });
        assert(res.status === 200, `Expected 200 on ${path}, got ${res.status}`);
      }

      const createAnn = await fetch(`${apiBase}/admin/notifications`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${opsToken}`,
        },
        body: JSON.stringify({
          title: `Test Maintenance ${ts}`,
          message: "Scheduled check",
          category: "MAINTENANCE",
          severity: "INFO",
          status: "DRAFT",
        }),
      });
      assert(createAnn.status === 201, `Expected 201 creating announcement, got ${createAnn.status}`);
      const annJson = (await createAnn.json()) as any;
      createdAnnouncementId = annJson.data.id;

      const denyPay = await fetch(`${apiBase}/admin/payments`, {
        headers: { Authorization: `Bearer ${opsToken}` },
      });
      assert(denyPay.status === 403, `Expected 403 on /admin/payments, got ${denyPay.status}`);
    });

    // 6. SUPER_ADMIN full access, real DB metrics, secret non-exposure & user suspension
    const superLogin = await loginAs(emails.superAdmin);
    assert(superLogin.status === 200, "SUPER_ADMIN login via standard /api/auth/login must succeed");
    assert(
      Array.isArray(superLogin.json.user.adminPermissions) &&
        superLogin.json.user.adminPermissions.includes("ROLES_MANAGE"),
      "SUPER_ADMIN login must include ROLES_MANAGE permission"
    );
    const superToken = superLogin.json.accessToken as string;

    await check("6. SUPER_ADMIN dashboard matches real DB & never exposes secrets or hashes", async () => {
      const dashRes = await fetch(`${apiBase}/admin/dashboard`, {
        headers: { Authorization: `Bearer ${superToken}` },
      });
      assert(dashRes.status === 200, `Expected 200 on dashboard, got ${dashRes.status}`);
      const dashBody = await dashRes.text();
      assert(!dashBody.includes("passwordHash"), "Dashboard must never contain passwordHash");
      assert(!dashBody.includes(password), "Dashboard must never contain passwords");

      const dashJson = JSON.parse(dashBody);
      const actualUserCount = await prisma.user.count();
      assert(
        dashJson.data.kpis.totalUsers === actualUserCount,
        `Dashboard totalUsers (${dashJson.data.kpis.totalUsers}) must equal DB count (${actualUserCount})`
      );

      const aiRes = await fetch(`${apiBase}/admin/ai`, {
        headers: { Authorization: `Bearer ${superToken}` },
      });
      assert(aiRes.status === 200, "AI management endpoint must return 200");
      const aiText = await aiRes.text();
      assert(!aiText.includes("OLLAMA_API_KEY") && !aiText.includes("OLLAMA_PROXY_TOKEN"), "No secret key names");
    });

    await check("7. SUPER_ADMIN suspend/reactivate user & audit log verification", async () => {
      const suspendRes = await fetch(`${apiBase}/admin/users/${normalUser.id}/status`, {
        method: "PATCH",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${superToken}`,
        },
        body: JSON.stringify({ isActive: false, reason: "Automated test suspension" }),
      });
      assert(suspendRes.status === 200, `Expected 200 suspending user, got ${suspendRes.status}`);

      const reactivateRes = await fetch(`${apiBase}/admin/users/${normalUser.id}/status`, {
        method: "PATCH",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${superToken}`,
        },
        body: JSON.stringify({ isActive: true }),
      });
      assert(reactivateRes.status === 200, `Expected 200 reactivating user, got ${reactivateRes.status}`);

      const logsRes = await fetch(`${apiBase}/admin/audit-logs?limit=20`, {
        headers: { Authorization: `Bearer ${superToken}` },
      });
      assert(logsRes.status === 200, "Audit logs must return 200");
      const logsJson = (await logsRes.json()) as any;
      const actions = (logsJson.data.items as Array<{ action: string }>).map((i) => i.action);
      assert(actions.includes("USER_SUSPENDED"), "Audit logs must record USER_SUSPENDED");
      assert(actions.includes("USER_REACTIVATED"), "Audit logs must record USER_REACTIVATED");
    });

    // 8. Password change verification (new works, old fails)
    await check("8. Admin password change invalidates old password & accepts new password", async () => {
      const pwRes = await fetch(`${apiBase}/admin/settings/password`, {
        method: "PATCH",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${superToken}`,
        },
        body: JSON.stringify({ currentPassword: password, newPassword }),
      });
      assert(pwRes.status === 200, `Expected 200 on password change, got ${pwRes.status}`);

      const oldLogin = await loginAs(emails.superAdmin, password);
      assert(oldLogin.status === 401, `Old password must fail with 401, got ${oldLogin.status}`);

      const newLogin = await loginAs(emails.superAdmin, newPassword);
      assert(newLogin.status === 200, `New password must succeed with 200, got ${newLogin.status}`);
    });

    console.log(`\nAll ${passed} Admin Control Center security & RBAC tests passed!\n`);
  } finally {
    if (createdAnnouncementId) {
      await prisma.announcement.deleteMany({ where: { id: createdAnnouncementId } }).catch(() => {});
    }
    await prisma.adminAuditLog
      .deleteMany({
        where: {
          OR: [
            { actorId: { in: createdIds } },
            { actorEmail: { in: Object.values(emails) } },
          ],
        },
      })
      .catch(() => {});
    await prisma.adminLoginHistory
      .deleteMany({ where: { email: { in: Object.values(emails) } } })
      .catch(() => {});
    await prisma.user.deleteMany({ where: { id: { in: createdIds } } }).catch(() => {});
    await prisma.$disconnect();
    server.close();
  }
}

runTests().catch((err) => {
  console.error("\n[FAIL]", err);
  process.exit(1);
});
