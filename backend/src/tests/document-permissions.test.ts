import assert from "node:assert/strict";
import { prisma } from "../lib/prisma";
import { DocumentPermissionService } from "../services/document-permission.service";

async function runTests() {
  console.log("Running Document Access Control & Security tests...");

  // In-memory store mocking Prisma delegates for deterministic isolated testing
  const users = new Map<string, any>([
    ["owner-1", { id: "owner-1", email: "owner@vertex.app", fullName: "Owner User", isActive: true }],
    ["viewer-1", { id: "viewer-1", email: "viewer@vertex.app", fullName: "Viewer User", isActive: true }],
    ["editor-1", { id: "editor-1", email: "editor@vertex.app", fullName: "Editor User", isActive: true }],
    ["stranger-1", { id: "stranger-1", email: "stranger@vertex.app", fullName: "Stranger User", isActive: true }],
  ]);

  const doc: any = {
    id: "doc-xlsx-1",
    userId: "owner-1",
    title: "Q4 Budget",
    fileName: "q4_budget.xlsx",
    originalName: "q4_budget.xlsx",
    generalAccess: "RESTRICTED",
    linkPermission: "VIEWER",
    shareToken: null,
  };

  const permissions = new Map<string, any>();

  // Patch Prisma delegates cleanly for this test run
  const origDocFindUnique = prisma.document.findUnique;
  const origDocFindFirst = prisma.document.findFirst;
  const origDocUpdate = prisma.document.update;
  const origUserFindUnique = prisma.user.findUnique;
  const origPermFindFirst = prisma.documentPermission.findFirst;
  const origPermFindMany = prisma.documentPermission.findMany;
  const origPermUpsert = prisma.documentPermission.upsert;
  const origPermUpdate = prisma.documentPermission.update;

  (prisma.document as any).findUnique = async ({ where }: any) => {
    if (where.id !== doc.id) return null;
    return { ...doc, user: users.get(doc.userId) };
  };
  (prisma.document as any).findFirst = async ({ where }: any) => {
    if (where.shareToken && where.shareToken === doc.shareToken) {
      return { ...doc };
    }
    return null;
  };
  (prisma.document as any).update = async ({ where, data }: any) => {
    assert.equal(where.id, doc.id);
    Object.assign(doc, data);
    return { ...doc };
  };
  (prisma.user as any).findUnique = async ({ where }: any) => {
    if (where.id) return users.get(where.id) ?? null;
    if (where.email) {
      for (const u of users.values()) {
        if (u.email === where.email) return u;
      }
    }
    return null;
  };
  (prisma.documentPermission as any).findFirst = async ({ where }: any) => {
    for (const p of permissions.values()) {
      if (where.id && p.id !== where.id) continue;
      if (where.documentId && p.documentId !== where.documentId) continue;
      if (where.accessStatus && p.accessStatus !== where.accessStatus) continue;
      if (where.OR) {
        const matched = where.OR.some(
          (cond: any) =>
            (cond.userId && p.userId === cond.userId) ||
            (cond.invitedEmail && p.invitedEmail === cond.invitedEmail)
        );
        if (!matched) continue;
      }
      return { ...p };
    }
    return null;
  };
  (prisma.documentPermission as any).findMany = async ({ where }: any) => {
    const out: any[] = [];
    for (const p of permissions.values()) {
      if (p.documentId === where.documentId && p.accessStatus === where.accessStatus) {
        out.push({ ...p, user: p.userId ? users.get(p.userId) : null });
      }
    }
    return out;
  };
  (prisma.documentPermission as any).upsert = async ({ where, create, update }: any) => {
    const key = `${where.documentId_invitedEmail.documentId}:${where.documentId_invitedEmail.invitedEmail}`;
    const existing = permissions.get(key);
    if (existing) {
      Object.assign(existing, update, { updatedAt: new Date() });
      return { ...existing, user: existing.userId ? users.get(existing.userId) : null };
    }
    const created = {
      id: `perm-${permissions.size + 1}`,
      ...create,
      createdAt: new Date(),
      updatedAt: new Date(),
    };
    permissions.set(key, created);
    return { ...created, user: created.userId ? users.get(created.userId) : null };
  };
  (prisma.documentPermission as any).update = async ({ where, data }: any) => {
    for (const p of permissions.values()) {
      if (p.id === where.id) {
        Object.assign(p, data, { updatedAt: new Date() });
        return { ...p, user: p.userId ? users.get(p.userId) : null };
      }
    }
    throw new Error("Permission not found");
  };

  try {
    // 1. Owner has full access
    const ownerRes = await DocumentPermissionService.requireOwnerAccess(doc.id, "owner-1");
    assert.equal(ownerRes.role, "OWNER");

    // 2. Restricted document rejects unauthorized user
    await assert.rejects(
      () => DocumentPermissionService.requireReadAccess(doc.id, "stranger-1"),
      (err: any) => err.statusCode === 403
    );
    await assert.rejects(
      () => DocumentPermissionService.requireWriteAccess(doc.id, "stranger-1"),
      (err: any) => err.statusCode === 403
    );

    // 3. Grant VIEWER access -> can read, CANNOT write, CANNOT manage permissions
    const viewerPerm = await DocumentPermissionService.grantAccess(
      doc.id,
      "owner-1",
      "viewer@vertex.app",
      "VIEWER"
    );
    assert.equal(viewerPerm.permissionRole, "VIEWER");
    const vRead = await DocumentPermissionService.requireReadAccess(doc.id, "viewer-1");
    assert.equal(vRead.role, "VIEWER");

    await assert.rejects(
      () => DocumentPermissionService.requireWriteAccess(doc.id, "viewer-1"),
      (err: any) => err.statusCode === 403
    );
    await assert.rejects(
      () => DocumentPermissionService.grantAccess(doc.id, "viewer-1", "stranger@vertex.app", "EDITOR"),
      (err: any) => err.statusCode === 403
    );

    // 4. Promote to EDITOR -> can read & write, CANNOT manage owner-level permissions
    const updatedPerm = await DocumentPermissionService.updatePermission(
      doc.id,
      "owner-1",
      viewerPerm.id,
      "EDITOR"
    );
    assert.equal(updatedPerm.permissionRole, "EDITOR");
    const eWrite = await DocumentPermissionService.requireWriteAccess(doc.id, "viewer-1");
    assert.equal(eWrite.role, "EDITOR");

    await assert.rejects(
      () => DocumentPermissionService.updateGeneralAccess(doc.id, "viewer-1", "ANYONE_WITH_LINK", "EDITOR"),
      (err: any) => err.statusCode === 403
    );

    // 5. Revoke access -> user loses all access immediately
    await DocumentPermissionService.revokePermission(doc.id, "owner-1", viewerPerm.id);
    await assert.rejects(
      () => DocumentPermissionService.requireReadAccess(doc.id, "viewer-1"),
      (err: any) => err.statusCode === 403
    );

    // 6. General access ANYONE_WITH_LINK (VIEWER vs EDITOR)
    const linkRes = await DocumentPermissionService.updateGeneralAccess(
      doc.id,
      "owner-1",
      "ANYONE_WITH_LINK",
      "VIEWER"
    );
    assert.ok(linkRes.shareToken && linkRes.shareToken.length > 10);

    // Without token, stranger is still blocked
    await assert.rejects(
      () => DocumentPermissionService.requireReadAccess(doc.id, "stranger-1"),
      (err: any) => err.statusCode === 403
    );

    // With valid token as VIEWER, stranger can read but NOT write
    const linkRead = await DocumentPermissionService.requireReadAccess(
      doc.id,
      "stranger-1",
      linkRes.shareToken!
    );
    assert.equal(linkRead.role, "VIEWER");
    await assert.rejects(
      () => DocumentPermissionService.requireWriteAccess(doc.id, "stranger-1", linkRes.shareToken!),
      (err: any) => err.statusCode === 403
    );

    // Switch link permission to EDITOR -> stranger with token can write
    await DocumentPermissionService.updateGeneralAccess(
      doc.id,
      "owner-1",
      "ANYONE_WITH_LINK",
      "EDITOR"
    );
    const linkWrite = await DocumentPermissionService.requireWriteAccess(
      doc.id,
      "stranger-1",
      linkRes.shareToken!
    );
    assert.equal(linkWrite.role, "EDITOR");

    console.log("All 6 Document Access Control & Security test scenarios PASSED!");
  } finally {
    (prisma.document as any).findUnique = origDocFindUnique;
    (prisma.document as any).findFirst = origDocFindFirst;
    (prisma.document as any).update = origDocUpdate;
    (prisma.user as any).findUnique = origUserFindUnique;
    (prisma.documentPermission as any).findFirst = origPermFindFirst;
    (prisma.documentPermission as any).findMany = origPermFindMany;
    (prisma.documentPermission as any).upsert = origPermUpsert;
    (prisma.documentPermission as any).update = origPermUpdate;
  }
}

runTests().catch((err) => {
  console.error("Test failed:", err);
  process.exit(1);
});
