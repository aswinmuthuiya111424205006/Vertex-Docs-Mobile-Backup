import crypto from "crypto";
import { prisma } from "../lib/prisma";
import { AppError } from "../errors/app-error";

export type DocumentRole = "OWNER" | "EDITOR" | "VIEWER" | "NONE";
export type CollaboratorRole = "EDITOR" | "VIEWER";
export type GeneralAccessMode = "RESTRICTED" | "ANYONE_WITH_LINK";

export interface ResolvedDocumentAccess {
  document: any;
  role: DocumentRole;
  isOwner: boolean;
}

export interface DocumentPermissionsSummary {
  documentId: string;
  fileName: string;
  owner: {
    id: string;
    email: string;
    fullName: string | null;
  };
  currentUserRole: DocumentRole;
  generalAccess: GeneralAccessMode;
  linkPermission: CollaboratorRole;
  shareToken: string | null;
  collaborators: Array<{
    id: string;
    userId: string | null;
    email: string;
    fullName: string | null;
    permissionRole: CollaboratorRole;
    accessStatus: string;
    createdAt: string;
    updatedAt: string;
  }>;
}

export class DocumentPermissionService {
  /**
   * Resolves the authenticated user's effective permission on [documentId].
   * Never trusts client-supplied roles.
   */
  public static async resolveAccess(
    documentId: string,
    userId: string,
    options: { shareToken?: string } = {}
  ): Promise<ResolvedDocumentAccess> {
    const doc = await prisma.document.findUnique({
      where: { id: documentId },
      include: {
        user: {
          select: { id: true, email: true, fullName: true },
        },
      },
    });

    if (!doc) {
      throw new AppError(404, "NotFound", "Document not found");
    }

    if (doc.userId === userId) {
      return { document: doc, role: "OWNER", isOwner: true };
    }

    const requester = await prisma.user.findUnique({
      where: { id: userId },
      select: { id: true, email: true, isActive: true },
    });

    if (!requester || !requester.isActive) {
      throw new AppError(401, "Unauthorized", "User account is inactive or not found.");
    }

    const normalizedEmail = requester.email.trim().toLowerCase();

    const explicitPerm = await prisma.documentPermission.findFirst({
      where: {
        documentId,
        accessStatus: "ACTIVE",
        OR: [
          { userId: requester.id },
          { invitedEmail: normalizedEmail },
        ],
      },
    });

    if (explicitPerm) {
      const role: DocumentRole =
        explicitPerm.permissionRole === "EDITOR" ? "EDITOR" : "VIEWER";
      return { document: doc, role, isOwner: false };
    }

    // Check Anyone-with-link access when a valid shareToken is supplied
    if (
      doc.generalAccess === "ANYONE_WITH_LINK" &&
      doc.shareToken &&
      options.shareToken &&
      options.shareToken === doc.shareToken
    ) {
      const linkRole: DocumentRole =
        doc.linkPermission === "EDITOR" ? "EDITOR" : "VIEWER";
      return { document: doc, role: linkRole, isOwner: false };
    }

    return { document: doc, role: "NONE", isOwner: false };
  }

  public static async requireReadAccess(
    documentId: string,
    userId: string,
    shareToken?: string
  ): Promise<ResolvedDocumentAccess> {
    const resolved = await this.resolveAccess(documentId, userId, { shareToken });
    if (resolved.role === "NONE") {
      throw new AppError(
        403,
        "Forbidden",
        "Access denied. You do not have permission to view this document."
      );
    }
    return resolved;
  }

  public static async requireWriteAccess(
    documentId: string,
    userId: string,
    shareToken?: string
  ): Promise<ResolvedDocumentAccess> {
    const resolved = await this.resolveAccess(documentId, userId, { shareToken });
    if (resolved.role !== "OWNER" && resolved.role !== "EDITOR") {
      throw new AppError(
        403,
        "Forbidden",
        "Access denied. Editor or Owner permission is required to modify this document."
      );
    }
    return resolved;
  }

  public static async requireOwnerAccess(
    documentId: string,
    userId: string
  ): Promise<ResolvedDocumentAccess> {
    const resolved = await this.resolveAccess(documentId, userId);
    if (!resolved.isOwner) {
      throw new AppError(
        403,
        "Forbidden",
        "Access denied. Only the document owner can manage permissions."
      );
    }
    return resolved;
  }

  public static async getPermissionsSummary(
    documentId: string,
    requesterId: string,
    shareToken?: string
  ): Promise<DocumentPermissionsSummary> {
    const resolved = await this.requireReadAccess(documentId, requesterId, shareToken);
    const doc = resolved.document;

    const perms = resolved.isOwner
      ? await prisma.documentPermission.findMany({
          where: { documentId, accessStatus: "ACTIVE" },
          include: {
            user: {
              select: { id: true, email: true, fullName: true },
            },
          },
          orderBy: { createdAt: "asc" },
        })
      : [];

    return {
      documentId: doc.id,
      fileName: doc.originalName || doc.fileName || doc.title,
      owner: {
        id: doc.user.id,
        email: doc.user.email,
        fullName: doc.user.fullName ?? null,
      },
      currentUserRole: resolved.role,
      generalAccess:
        doc.generalAccess === "ANYONE_WITH_LINK"
          ? "ANYONE_WITH_LINK"
          : "RESTRICTED",
      linkPermission: doc.linkPermission === "EDITOR" ? "EDITOR" : "VIEWER",
      shareToken: resolved.isOwner ? doc.shareToken ?? null : null,
      collaborators: perms.map((p: any) => ({
        id: p.id,
        userId: p.userId ?? null,
        email: p.invitedEmail,
        fullName: p.user?.fullName ?? null,
        permissionRole: p.permissionRole === "EDITOR" ? "EDITOR" : "VIEWER",
        accessStatus: p.accessStatus,
        createdAt: p.createdAt instanceof Date ? p.createdAt.toISOString() : p.createdAt,
        updatedAt: p.updatedAt instanceof Date ? p.updatedAt.toISOString() : p.updatedAt,
      })),
    };
  }

  public static async grantAccess(
    documentId: string,
    requesterId: string,
    rawEmail: string,
    rawRole: string
  ) {
    const resolved = await this.requireOwnerAccess(documentId, requesterId);
    const email = rawEmail.trim().toLowerCase();
    if (!email || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
      throw new AppError(400, "BadRequest", "A valid collaborator email is required.");
    }

    const role = rawRole.trim().toUpperCase();
    if (role !== "VIEWER" && role !== "EDITOR") {
      throw new AppError(400, "BadRequest", "Permission role must be VIEWER or EDITOR.");
    }

    if (resolved.document.user?.email?.toLowerCase() === email) {
      throw new AppError(400, "BadRequest", "The owner already has full access.");
    }

    const targetUser = await prisma.user.findUnique({
      where: { email },
      select: { id: true, email: true, fullName: true },
    });

    const permission = await prisma.documentPermission.upsert({
      where: {
        documentId_invitedEmail: {
          documentId,
          invitedEmail: email,
        },
      },
      create: {
        documentId,
        ownerId: resolved.document.userId,
        userId: targetUser?.id ?? null,
        invitedEmail: email,
        permissionRole: role,
        accessStatus: "ACTIVE",
      },
      update: {
        userId: targetUser?.id ?? undefined,
        permissionRole: role,
        accessStatus: "ACTIVE",
      },
      include: {
        user: { select: { id: true, email: true, fullName: true } },
      },
    });

    return {
      id: permission.id,
      userId: permission.userId,
      email: permission.invitedEmail,
      fullName: permission.user?.fullName ?? null,
      permissionRole: permission.permissionRole,
      accessStatus: permission.accessStatus,
      createdAt: permission.createdAt.toISOString(),
      updatedAt: permission.updatedAt.toISOString(),
    };
  }

  public static async updatePermission(
    documentId: string,
    requesterId: string,
    permissionId: string,
    rawRole: string
  ) {
    await this.requireOwnerAccess(documentId, requesterId);
    const role = rawRole.trim().toUpperCase();
    if (role !== "VIEWER" && role !== "EDITOR") {
      throw new AppError(400, "BadRequest", "Permission role must be VIEWER or EDITOR.");
    }

    const existing = await prisma.documentPermission.findFirst({
      where: { id: permissionId, documentId },
    });
    if (!existing) {
      throw new AppError(404, "NotFound", "Permission entry not found.");
    }

    const updated = await prisma.documentPermission.update({
      where: { id: permissionId },
      data: { permissionRole: role, accessStatus: "ACTIVE" },
      include: { user: { select: { id: true, email: true, fullName: true } } },
    });

    return {
      id: updated.id,
      userId: updated.userId,
      email: updated.invitedEmail,
      fullName: updated.user?.fullName ?? null,
      permissionRole: updated.permissionRole,
      accessStatus: updated.accessStatus,
      createdAt: updated.createdAt.toISOString(),
      updatedAt: updated.updatedAt.toISOString(),
    };
  }

  public static async revokePermission(
    documentId: string,
    requesterId: string,
    permissionId: string
  ): Promise<void> {
    await this.requireOwnerAccess(documentId, requesterId);
    const existing = await prisma.documentPermission.findFirst({
      where: { id: permissionId, documentId },
    });
    if (!existing) {
      throw new AppError(404, "NotFound", "Permission entry not found.");
    }

    await prisma.documentPermission.update({
      where: { id: permissionId },
      data: { accessStatus: "REVOKED" },
    });
  }

  public static async updateGeneralAccess(
    documentId: string,
    requesterId: string,
    rawGeneralAccess: string,
    rawLinkPermission: string
  ) {
    const resolved = await this.requireOwnerAccess(documentId, requesterId);
    const generalAccess = rawGeneralAccess.trim().toUpperCase();
    const linkPermission = rawLinkPermission.trim().toUpperCase();

    if (generalAccess !== "RESTRICTED" && generalAccess !== "ANYONE_WITH_LINK") {
      throw new AppError(
        400,
        "BadRequest",
        "generalAccess must be RESTRICTED or ANYONE_WITH_LINK."
      );
    }
    if (linkPermission !== "VIEWER" && linkPermission !== "EDITOR") {
      throw new AppError(
        400,
        "BadRequest",
        "linkPermission must be VIEWER or EDITOR."
      );
    }

    const shareToken =
      generalAccess === "ANYONE_WITH_LINK"
        ? resolved.document.shareToken || crypto.randomBytes(18).toString("hex")
        : resolved.document.shareToken;

    const updated = await prisma.document.update({
      where: { id: documentId },
      data: {
        generalAccess,
        linkPermission,
        shareToken,
      },
    });

    return {
      documentId: updated.id,
      generalAccess: updated.generalAccess,
      linkPermission: updated.linkPermission,
      shareToken: updated.shareToken,
    };
  }

  public static async resolveByShareToken(
    shareToken: string,
    requesterId: string
  ) {
    const doc = await prisma.document.findFirst({
      where: { shareToken },
    });
    if (!doc) {
      throw new AppError(404, "NotFound", "Shared document link is invalid or expired.");
    }
    const resolved = await this.requireReadAccess(doc.id, requesterId, shareToken);
    return {
      documentId: doc.id,
      permissionRole: resolved.role,
      title: doc.title,
      fileName: doc.originalName || doc.fileName,
    };
  }
}
