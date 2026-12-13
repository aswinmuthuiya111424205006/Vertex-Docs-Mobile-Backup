import fs from "fs";
import path from "path";
import crypto from "crypto";
import { PDFDocument, rgb, StandardFonts } from "pdf-lib";
import { prisma } from "../lib/prisma";
import { AppError } from "../errors/app-error";
import { EmailService } from "./email.service";
import { S3Service } from "./s3.service";
import { env } from "../config/environment";
import {
  computeSha256Hex,
  hashSigningToken,
  encryptSigningToken,
  decryptSigningToken,
  hashRecipientOtp,
  maskEmail,
  recordAuditAndEvent,
  createSignatureUserNotification,
} from "./signature-crypto.helper";

export interface RecipientInput {
  name: string;
  email: string;
  phoneNumber?: string;
  orderIndex?: number;
}

export interface FieldInput {
  recipientEmail: string;
  fieldType: "SIGNATURE" | "INITIALS" | "DATE" | "NAME" | "TEXT";
  pageIndex: number;
  normalizedX: number;
  normalizedY: number;
  normalizedWidth: number;
  normalizedHeight: number;
  isRequired?: boolean;
}

export interface CreateSignatureRequestInput {
  title: string;
  message?: string;
  signingOrder?: "PARALLEL" | "SEQUENTIAL";
  expiresInDays?: number;
  expiresAt?: string;
  documentId?: string;
  allowGuestSigning?: boolean;
  requireOtpVerification?: boolean;
  recipients: RecipientInput[];
  fields: FieldInput[];
  sendImmediately?: boolean;
  publicBaseUrl?: string;
}

export interface EmailDeliveryItem {
  recipientId: string;
  email: string;
  name: string;
  delivered: boolean;
  status: "PENDING" | "ACCEPTED" | "FAILED";
  messageId?: string;
  reason?: string;
  signingUrl: string;
}

export interface EmailDeliverySummary {
  smtpConfigured: boolean;
  totalTargets: number;
  acceptedCount: number;
  failedCount: number;
}

export class SignatureRequestService {
  private static readonly STORAGE_DIR = path.resolve(process.cwd(), "storage", "signature_requests");

  private static ensureStorageDir() {
    if (!fs.existsSync(this.STORAGE_DIR)) {
      fs.mkdirSync(this.STORAGE_DIR, { recursive: true });
    }
  }

  /**
   * Generates a cryptographically strong, unguessable token for recipient signing links.
   */
  public static generateSecureToken(): string {
    return crypto.randomBytes(32).toString("hex");
  }

  /**
   * Creates a new signature request with recipients, fields, and initial audit log.
   */
  public static async createRequest(
    senderId: string,
    senderEmail: string,
    senderName: string,
    input: CreateSignatureRequestInput,
    fileBuffer: Buffer,
    originalFileName: string
  ) {
    this.ensureStorageDir();

    if (!input.recipients || input.recipients.length === 0) {
      throw new AppError(400, "InvalidRecipients", "At least one recipient is required.");
    }

    const emailRegex = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
    const seenEmails = new Set<string>();
    for (const rec of input.recipients) {
      const cleanEmail = (rec.email || "").trim().toLowerCase();
      if (!rec.name || !rec.name.trim()) {
        throw new AppError(400, "InvalidRecipients", "Every recipient must have a name.");
      }
      if (!emailRegex.test(cleanEmail)) {
        throw new AppError(400, "InvalidRecipientEmail", `Invalid recipient email address: ${rec.email}`);
      }
      if (seenEmails.has(cleanEmail)) {
        throw new AppError(400, "DuplicateRecipient", `Duplicate recipient email: ${cleanEmail}`);
      }
      seenEmails.add(cleanEmail);
    }

    // Prevent accidental duplicate submissions within 10 seconds
    const normalizedTitle = input.title.trim() || originalFileName;
    const tenSecondsAgo = new Date(Date.now() - 10 * 1000);
    const recentDuplicate = await prisma.signatureRequest.findFirst({
      where: {
        senderId,
        title: normalizedTitle,
        originalFileName,
        createdAt: { gte: tenSecondsAgo },
      },
    });
    if (recentDuplicate) {
      throw new AppError(
        409,
        "DuplicateSubmission",
        "This signature request was already submitted a moment ago."
      );
    }

    const signingOrder = input.signingOrder === "SEQUENTIAL" ? "SEQUENTIAL" : "PARALLEL";
    let expiresAt: Date;
    if (input.expiresAt) {
      const parsed = new Date(input.expiresAt);
      if (isNaN(parsed.getTime()) || parsed <= new Date()) {
        throw new AppError(400, "InvalidExpiry", "Expiration date must be a valid future timestamp.");
      }
      expiresAt = parsed;
    } else {
      const expiresInDays = input.expiresInDays && input.expiresInDays > 0 ? input.expiresInDays : 14;
      expiresAt = new Date(Date.now() + expiresInDays * 24 * 60 * 60 * 1000);
    }

    const allowGuestSigning = input.allowGuestSigning !== false;
    const requireOtpVerification = input.requireOtpVerification === true;
    const originalSha256 = computeSha256Hex(fileBuffer);

    const requestId = crypto.randomUUID();
    const originalStorageFileName = `original_${requestId}.pdf`;
    const originalStoragePath = path.join(this.STORAGE_DIR, originalStorageFileName);

    await fs.promises.writeFile(originalStoragePath, fileBuffer);

    const initialStatus = input.sendImmediately !== false ? "SENT" : "DRAFT";

    // Prepare recipients with hashed DB tokens + AES-GCM encrypted tokens for sender management
    const sortedInputRecipients = [...input.recipients].sort(
      (a, b) => (a.orderIndex ?? 0) - (b.orderIndex ?? 0)
    );
    const recipientRecords = sortedInputRecipients.map((rec, index) => {
      const rawToken = this.generateSecureToken();
      const orderIdx = rec.orderIndex ?? index;
      const shouldSendNow =
        initialStatus === "SENT" && (signingOrder !== "SEQUENTIAL" || index === 0);
      return {
        id: crypto.randomUUID(),
        name: rec.name.trim(),
        email: rec.email.trim().toLowerCase(),
        phoneNumber: rec.phoneNumber ? rec.phoneNumber.trim() : null,
        orderIndex: orderIdx,
        rawToken,
        tokenHash: hashSigningToken(rawToken),
        encryptedSigningToken: encryptSigningToken(rawToken),
        status: shouldSendNow ? "SENT" : "PENDING",
      };
    });

    // Map recipient email to recipient id
    const recipientMap = new Map<string, string>();
    for (const r of recipientRecords) {
      recipientMap.set(r.email, r.id);
    }

    // Prepare fields with bounded normalized coordinates
    const fieldRecords = (input.fields || []).map((f) => {
      const recipientId = recipientMap.get(f.recipientEmail.trim().toLowerCase()) || recipientRecords[0].id;
      return {
        id: crypto.randomUUID(),
        recipientId,
        fieldType: f.fieldType,
        pageIndex: Math.max(0, Math.floor(f.pageIndex || 0)),
        normalizedX: Math.min(1, Math.max(0, f.normalizedX)),
        normalizedY: Math.min(1, Math.max(0, f.normalizedY)),
        normalizedWidth: Math.min(1, Math.max(0.02, f.normalizedWidth)),
        normalizedHeight: Math.min(1, Math.max(0.02, f.normalizedHeight)),
        isRequired: f.isRequired !== false,
      };
    });

    const created = await prisma.$transaction(async (tx) => {
      const request = await tx.signatureRequest.create({
        data: {
          id: requestId,
          senderId,
          documentId: input.documentId || null,
          title: normalizedTitle,
          message: input.message?.trim() || null,
          originalFileName,
          originalStoragePath,
          signingOrder,
          status: initialStatus,
          allowGuestSigning,
          requireOtpVerification,
          originalSha256,
          documentVersion: 1,
          expiresAt,
          recipients: {
            create: recipientRecords.map((r) => ({
              id: r.id,
              name: r.name,
              email: r.email,
              phoneNumber: r.phoneNumber,
              orderIndex: r.orderIndex,
              tokenHash: r.tokenHash,
              encryptedSigningToken: r.encryptedSigningToken,
              status: r.status,
            })),
          },
          fields: {
            create: fieldRecords.map((f) => ({
              id: f.id,
              recipientId: f.recipientId,
              fieldType: f.fieldType,
              pageIndex: f.pageIndex,
              normalizedX: f.normalizedX,
              normalizedY: f.normalizedY,
              normalizedWidth: f.normalizedWidth,
              normalizedHeight: f.normalizedHeight,
              isRequired: f.isRequired,
            })),
          },
        },
        include: {
          recipients: { orderBy: { orderIndex: "asc" } },
          fields: true,
          auditLogs: { orderBy: { timestamp: "asc" } },
          events: { orderBy: { createdAt: "asc" } },
        },
      });

      return request;
    });

    await recordAuditAndEvent({
      requestId: created.id,
      actorUserId: senderId,
      action: "CREATED",
      eventType: "CREATED",
      actorEmail: senderEmail,
      actorName: senderName,
      documentHash: originalSha256,
      details: `Document "${input.title}" prepared for ${recipientRecords.length} recipient(s) (${signingOrder}, OTP=${requireOtpVerification}, Guest=${allowGuestSigning}).`,
      metadata: {
        signingOrder,
        recipientCount: recipientRecords.length,
        originalSha256,
      },
    });

    await createSignatureUserNotification({
      userId: senderId,
      recipientEmail: senderEmail,
      type: "SIGNATURE_REQUEST_CREATED",
      title: `Signature Request Created: ${created.title}`,
      body: `Prepared "${created.title}" for ${recipientRecords.length} recipient(s).`,
      requestId: created.id,
    });

    // Build transient raw-token map for immediate dispatch + response
    const rawTokenById = new Map<string, string>();
    for (const r of recipientRecords) {
      const matched = created.recipients.find((cr) => cr.email === r.email);
      if (matched) rawTokenById.set(matched.id, r.rawToken);
    }

    const emailDelivery: EmailDeliveryItem[] = [];
    const smtpConfigured =
      EmailService.isConfigured() || EmailService.invitationSendOverride !== null;

    const publicBaseUrl = (
      input.publicBaseUrl ||
      process.env.API_BASE_URL ||
      "http://localhost:5000"
    ).replace(/\/+$/, "");

    if (initialStatus === "SENT") {
      await recordAuditAndEvent({
        requestId: created.id,
        actorUserId: senderId,
        action: "SENT",
        eventType: "INVITATION_SENT",
        actorEmail: senderEmail,
        actorName: senderName,
        documentHash: originalSha256,
        details: `Signature request dispatched to ${
          signingOrder === "SEQUENTIAL" ? "first recipient" : "all recipients"
        }.`,
      });

      const targets =
        signingOrder === "SEQUENTIAL"
          ? created.recipients.filter((r) => r.orderIndex === 0)
          : created.recipients;

      for (const target of targets) {
        const rawTok = rawTokenById.get(target.id) || decryptSigningToken(target.encryptedSigningToken) || "";
        const signingUrl = `${publicBaseUrl}/api/signature-requests/sign/${rawTok}`;
        const sendRes = await EmailService.sendSignatureInvitationEmail(
          target.email,
          target.name,
          senderName,
          created.title,
          signingUrl,
          created.message || undefined,
          created.expiresAt || undefined
        );

        const deliveryStatus: "ACCEPTED" | "FAILED" = sendRes.delivered ? "ACCEPTED" : "FAILED";
        emailDelivery.push({
          recipientId: target.id,
          email: target.email,
          name: target.name,
          delivered: sendRes.delivered,
          status: deliveryStatus,
          messageId: sendRes.messageId,
          reason: sendRes.reason,
          signingUrl,
        });

        await recordAuditAndEvent({
          requestId: created.id,
          recipientId: target.id,
          action: sendRes.delivered ? "EMAIL_ACCEPTED" : "EMAIL_FAILED",
          eventType: sendRes.delivered ? "INVITATION_SENT" : "EMAIL_FAILED",
          actorEmail: target.email,
          actorName: target.name,
          details: sendRes.delivered
            ? `Invitation email accepted for ${target.email} (Message-ID: ${sendRes.messageId || "n/a"}).`
            : `Email not delivered to ${target.email}: ${sendRes.reason || "SMTP unavailable"}`,
        });

        await createSignatureUserNotification({
          recipientEmail: target.email,
          type: "SIGNATURE_INVITATION",
          title: `Signature Requested: ${created.title}`,
          body: `${senderName} requested your signature on "${created.title}".`,
          requestId: created.id,
        });
      }
    }

    const refreshed = await prisma.signatureRequest.findUnique({
      where: { id: created.id },
      include: {
        recipients: { orderBy: { orderIndex: "asc" } },
        fields: true,
        auditLogs: { orderBy: { timestamp: "asc" } },
        events: { orderBy: { createdAt: "asc" } },
      },
    });

    const acceptedCount = emailDelivery.filter((d) => d.delivered).length;
    const failedCount = emailDelivery.filter((d) => !d.delivered).length;

    const sanitized = this.sanitizeRequestForViewer(refreshed || created, senderId, senderEmail);
    return {
      ...sanitized,
      emailDelivery,
      emailSummary: {
        smtpConfigured,
        totalTargets: emailDelivery.length,
        acceptedCount,
        failedCount,
      } satisfies EmailDeliverySummary,
    };
  }

  private static sanitizeRequestForViewer(req: any, viewerUserId: string, viewerEmail?: string) {
    const isSender = req.senderId === viewerUserId;
    const normalizedViewerEmail = (viewerEmail || "").trim().toLowerCase();

    const orderedRecipients = [...(req.recipients || [])].sort(
      (a: any, b: any) => (a.orderIndex ?? 0) - (b.orderIndex ?? 0)
    );

    const sanitizedRecipients = orderedRecipients.map((r: any) => {
      const isMe =
        normalizedViewerEmail.length > 0 &&
        (r.email || "").trim().toLowerCase() === normalizedViewerEmail;
      const isTurnEligible =
        req.signingOrder !== "SEQUENTIAL" ||
        !orderedRecipients.some((p: any) => p.orderIndex < r.orderIndex && p.status !== "SIGNED");

      let signingToken: string | undefined;
      if (req.status !== "CANCELLED") {
        if (isSender) {
          signingToken =
            decryptSigningToken(r.encryptedSigningToken) ||
            (!r.encryptedSigningToken ? r.tokenHash : undefined);
        } else if (isMe && req.status !== "EXPIRED" && req.status !== "DECLINED" && isTurnEligible) {
          signingToken =
            decryptSigningToken(r.encryptedSigningToken) ||
            (!r.encryptedSigningToken ? r.tokenHash : undefined);
        }
      }

      return {
        id: r.id,
        name: r.name,
        email: r.email,
        phoneNumber: r.phoneNumber || null,
        orderIndex: r.orderIndex,
        status: r.status,
        viewedAt: r.viewedAt,
        signedAt: r.signedAt,
        declineReason: r.declineReason,
        otpVerifiedAt: r.otpVerifiedAt,
        consentAcceptedAt: r.consentAcceptedAt,
        ...(signingToken ? { signingToken, tokenHash: signingToken } : {}),
      };
    });

    const myRecipient = !isSender
      ? sanitizedRecipients.find(
          (r: any) => (r.email || "").trim().toLowerCase() === normalizedViewerEmail
        ) || null
      : null;

    return {
      id: req.id,
      senderId: req.senderId,
      senderName: req.sender?.fullName || req.sender?.email || undefined,
      senderEmail: req.sender?.email || undefined,
      documentId: req.documentId,
      completedDocumentId: req.completedDocumentId,
      title: req.title,
      message: req.message,
      originalFileName: req.originalFileName,
      signingOrder: req.signingOrder,
      status: req.status,
      allowGuestSigning: req.allowGuestSigning ?? true,
      requireOtpVerification: req.requireOtpVerification ?? false,
      originalSha256: req.originalSha256 || null,
      signedSha256: req.signedSha256 || null,
      documentVersion: req.documentVersion ?? 1,
      expiresAt: req.expiresAt,
      completedAt: req.completedAt,
      createdAt: req.createdAt,
      updatedAt: req.updatedAt,
      direction: isSender ? ("SENT" as const) : ("RECEIVED" as const),
      myRecipient,
      recipients: sanitizedRecipients,
      fields: (req.fields || []) as Array<any>,
      auditLogs: (req.auditLogs || []) as Array<any>,
      events: (req.events || []) as Array<any>,
      _count: req._count,
    };
  }

  private static async resolveRecipientByToken(
    rawOrLegacyToken: string,
    includeOptions?: any
  ): Promise<any> {
    const clean = (rawOrLegacyToken || "").trim();
    if (!clean) return null;
    const hashed = hashSigningToken(clean);

    return prisma.signatureRecipient.findFirst({
      where: {
        OR: [
          { tokenHash: hashed },
          {
            AND: [{ tokenHash: clean }, { encryptedSigningToken: null }],
          },
        ],
      },
      include: includeOptions,
    });
  }

  private static async expireOverdueRequests(whereScope: any): Promise<void> {
    const overdue = await prisma.signatureRequest.findMany({
      where: {
        ...whereScope,
        expiresAt: { lt: new Date() },
        status: { in: ["DRAFT", "SENT", "VIEWED", "PARTIALLY_SIGNED"] },
      },
      include: { sender: true },
    });

    for (const req of overdue) {
      await prisma.signatureRequest.update({
        where: { id: req.id },
        data: { status: "EXPIRED" },
      });

      await recordAuditAndEvent({
        requestId: req.id,
        action: "EXPIRED",
        eventType: "EXPIRED",
        actorEmail: "system@vertexdocs.com",
        actorName: "Vertex Docs System",
        documentHash: req.originalSha256 || null,
        details: `Signature request "${req.title}" expired at ${req.expiresAt?.toISOString()}.`,
      });

      await createSignatureUserNotification({
        userId: req.senderId,
        recipientEmail: req.sender?.email,
        type: "REQUEST_EXPIRED",
        title: `Signature Request Expired: ${req.title}`,
        body: `Your signature request "${req.title}" expired before completion.`,
        requestId: req.id,
      });

      if (req.sender?.email) {
        await EmailService.sendSignatureStatusEmail(
          req.sender.email,
          req.sender.fullName || "Sender",
          req.title,
          "EXPIRED",
          `Your signature request "${req.title}" reached its expiration date without completion.`
        ).catch(() => {});
      }
    }
  }

  /**
   * Lists signature requests for the authenticated user (sent, received, or both).
   * Automatically marks expired requests before filtering and logs expiration events.
   */
  public static async listRequests(
    userId: string,
    statusFilter?: string,
    scope: "sent" | "received" | "all" = "sent",
    userEmail?: string
  ) {
    const normalizedEmail = (userEmail || "").trim().toLowerCase();

    const scopeWhere: any =
      scope === "received" && normalizedEmail
        ? {
            recipients: {
              some: { email: { equals: normalizedEmail, mode: "insensitive" } },
            },
          }
        : scope === "all" && normalizedEmail
        ? {
            OR: [
              { senderId: userId },
              {
                recipients: {
                  some: { email: { equals: normalizedEmail, mode: "insensitive" } },
                },
              },
            ],
          }
        : { senderId: userId };

    await this.expireOverdueRequests(scopeWhere);

    const where: any = { ...scopeWhere };
    const normalizedStatus = (statusFilter || "").trim().toUpperCase();
    if (normalizedStatus && normalizedStatus !== "ALL") {
      if (normalizedStatus === "PENDING") {
        where.status = { in: ["DRAFT", "SENT", "VIEWED", "PARTIALLY_SIGNED"] };
      } else {
        where.status = normalizedStatus;
      }
    }

    const requests = await prisma.signatureRequest.findMany({
      where,
      orderBy: { createdAt: "desc" },
      include: {
        sender: { select: { id: true, email: true, fullName: true } },
        recipients: {
          orderBy: { orderIndex: "asc" },
          select: {
            id: true,
            name: true,
            email: true,
            phoneNumber: true,
            orderIndex: true,
            status: true,
            viewedAt: true,
            signedAt: true,
            declineReason: true,
            otpVerifiedAt: true,
            consentAcceptedAt: true,
            encryptedSigningToken: true,
            tokenHash: true,
          },
        },
        auditLogs: {
          orderBy: { timestamp: "asc" },
        },
        _count: {
          select: { fields: true, auditLogs: true, events: true },
        },
      },
    });

    return requests.map((r) => this.sanitizeRequestForViewer(r, userId, normalizedEmail));
  }

  /**
   * Retrieves full details, recipients, fields, events, and audit trail for a specific request.
   * Accessible by either the sender OR an authorized recipient matching their account email.
   */
  public static async getRequestById(userId: string, requestId: string, userEmail?: string) {
    const normalizedEmail = (userEmail || "").trim().toLowerCase();

    const request = await prisma.signatureRequest.findUnique({
      where: { id: requestId },
      include: {
        sender: { select: { id: true, email: true, fullName: true } },
        recipients: { orderBy: { orderIndex: "asc" } },
        fields: true,
        auditLogs: { orderBy: { timestamp: "asc" } },
        events: { orderBy: { createdAt: "asc" } },
      },
    });

    if (!request) {
      throw new AppError(404, "NotFound", "Signature request not found.");
    }

    const isSender = request.senderId === userId;
    const isRecipient =
      normalizedEmail.length > 0 &&
      request.recipients.some((r) => r.email.trim().toLowerCase() === normalizedEmail);

    if (!isSender && !isRecipient) {
      throw new AppError(404, "NotFound", "Signature request not found.");
    }

    return this.sanitizeRequestForViewer(request, userId, normalizedEmail);
  }

  /**
   * Adds additional recipients (and optional fields) to an active signature request.
   */
  public static async addRecipients(
    userId: string,
    userEmail: string,
    userName: string,
    requestId: string,
    newRecipients: Array<{ name: string; email: string; phoneNumber?: string; orderIndex?: number }>,
    newFields: Array<{
      recipientEmail: string;
      fieldType: "SIGNATURE" | "INITIALS" | "DATE" | "NAME" | "TEXT";
      pageIndex: number;
      normalizedX: number;
      normalizedY: number;
      normalizedWidth: number;
      normalizedHeight: number;
      isRequired: boolean;
    }> = [],
    publicBaseUrlOverride?: string
  ) {
    const request = await prisma.signatureRequest.findFirst({
      where: { id: requestId, senderId: userId },
      include: { recipients: { orderBy: { orderIndex: "asc" } } },
    });

    if (!request) {
      throw new AppError(404, "NotFound", "Signature request not found.");
    }

    if (["COMPLETED", "CANCELLED", "DECLINED", "EXPIRED"].includes(request.status)) {
      throw new AppError(
        400,
        "InvalidState",
        `Cannot add recipients to a request with status ${request.status}.`
      );
    }

    if (!Array.isArray(newRecipients) || newRecipients.length === 0) {
      throw new AppError(400, "BadRequest", "At least one recipient must be provided.");
    }

    const existingEmails = new Set(request.recipients.map((r) => r.email.trim().toLowerCase()));
    const seenNew = new Set<string>();
    const emailRegex = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

    let maxOrderIndex = request.recipients.reduce(
      (max, r) => Math.max(max, r.orderIndex),
      -1
    );

    const prepared: Array<{
      name: string;
      email: string;
      phoneNumber: string | null;
      orderIndex: number;
      rawToken: string;
      tokenHash: string;
      encryptedSigningToken: string;
    }> = [];

    for (const r of newRecipients) {
      const cleanName = (r.name || "").trim();
      const cleanEmail = (r.email || "").trim().toLowerCase();
      if (!cleanName) {
        throw new AppError(400, "BadRequest", "Recipient name is required.");
      }
      if (!emailRegex.test(cleanEmail)) {
        throw new AppError(400, "InvalidRecipientEmail", `Invalid email address: "${r.email}"`);
      }
      if (existingEmails.has(cleanEmail) || seenNew.has(cleanEmail)) {
        throw new AppError(400, "DuplicateRecipient", `Recipient "${cleanEmail}" is already in this request.`);
      }
      seenNew.add(cleanEmail);
      maxOrderIndex += 1;
      const rawToken = this.generateSecureToken();
      prepared.push({
        name: cleanName,
        email: cleanEmail,
        phoneNumber: r.phoneNumber ? r.phoneNumber.trim() : null,
        orderIndex: r.orderIndex ?? maxOrderIndex,
        rawToken,
        tokenHash: hashSigningToken(rawToken),
        encryptedSigningToken: encryptSigningToken(rawToken),
      });
    }

    const createdRecipients = await prisma.$transaction(async (tx) => {
      const createdList: any[] = [];
      const emailToRecipientId = new Map<string, string>(
        request.recipients.map((r) => [r.email.toLowerCase(), r.id])
      );

      for (const p of prepared) {
        const shouldSendNow =
          request.status !== "DRAFT" &&
          (request.signingOrder === "PARALLEL" ||
            request.recipients.every((r) => r.status === "SIGNED") && createdList.length === 0);

        const rec = await tx.signatureRecipient.create({
          data: {
            requestId,
            name: p.name,
            email: p.email,
            phoneNumber: p.phoneNumber,
            orderIndex: p.orderIndex,
            tokenHash: p.tokenHash,
            encryptedSigningToken: p.encryptedSigningToken,
            status: shouldSendNow ? "SENT" : "PENDING",
          },
        });
        createdList.push({ ...rec, rawToken: p.rawToken, shouldSendNow });
        emailToRecipientId.set(p.email, rec.id);
      }

      for (const f of newFields) {
        const recId = emailToRecipientId.get((f.recipientEmail || "").trim().toLowerCase());
        if (!recId) {
          throw new AppError(
            400,
            "BadRequest",
            `Field recipient "${f.recipientEmail}" does not belong to this request.`
          );
        }
        await tx.signatureField.create({
          data: {
            requestId,
            recipientId: recId,
            fieldType: f.fieldType,
            pageIndex: Math.max(0, Math.floor(f.pageIndex || 0)),
            normalizedX: Math.min(1, Math.max(0, f.normalizedX)),
            normalizedY: Math.min(1, Math.max(0, f.normalizedY)),
            normalizedWidth: Math.min(1, Math.max(0.02, f.normalizedWidth)),
            normalizedHeight: Math.min(1, Math.max(0.02, f.normalizedHeight)),
            isRequired: f.isRequired ?? true,
          },
        });
      }

      return createdList;
    });

    const publicBaseUrl = (
      publicBaseUrlOverride ||
      process.env.API_BASE_URL ||
      "http://localhost:5000"
    ).replace(/\/+$/, "");

    for (const cr of createdRecipients) {
      await recordAuditAndEvent({
        requestId,
        recipientId: cr.id,
        actorUserId: userId,
        action: "RECIPIENT_ADDED",
        eventType: "RECIPIENT_ADDED",
        actorEmail: userEmail,
        actorName: userName,
        details: `Added recipient ${cr.name} (${cr.email}) to signature request.`,
      });

      if (cr.shouldSendNow) {
        const signingUrl = `${publicBaseUrl}/api/signature-requests/sign/${cr.rawToken}`;
        await EmailService.sendSignatureInvitationEmail(
          cr.email,
          cr.name,
          userName,
          request.title,
          signingUrl,
          request.message || undefined,
          request.expiresAt || undefined
        );
        await createSignatureUserNotification({
          recipientEmail: cr.email,
          type: "SIGNATURE_INVITATION",
          title: `Signature Requested: ${request.title}`,
          body: `${userName} requested your signature on "${request.title}".`,
          requestId,
        });
      }
    }

    return this.getRequestById(userId, requestId, userEmail);
  }

  /**
   * Cancels a pending or active signature request and revokes pending signing tokens.
   */
  public static async cancelRequest(
    userId: string,
    userEmail: string,
    userName: string,
    requestId: string
  ) {
    const request = await prisma.signatureRequest.findFirst({
      where: { id: requestId, senderId: userId },
      include: { recipients: true },
    });

    if (!request) {
      throw new AppError(404, "NotFound", "Signature request not found.");
    }

    if (request.status === "COMPLETED") {
      throw new AppError(400, "AlreadyCompleted", "Cannot cancel a completed signature request.");
    }

    await prisma.$transaction(async (tx) => {
      await tx.signatureRequest.update({
        where: { id: requestId },
        data: { status: "CANCELLED" },
      });

      // Revoke encrypted signing tokens & any active OTPs for unsigned recipients
      await tx.signatureRecipient.updateMany({
        where: { requestId, status: { not: "SIGNED" } },
        data: {
          encryptedSigningToken: null,
          otpCodeHash: null,
          otpExpiresAt: null,
        },
      });
    });

    await recordAuditAndEvent({
      requestId,
      actorUserId: userId,
      action: "CANCELLED",
      eventType: "CANCELLED",
      actorEmail: userEmail,
      actorName: userName,
      documentHash: request.originalSha256 || null,
      details: `Signature request was cancelled by the sender and active invitation links were revoked.`,
    });

    for (const r of request.recipients) {
      if (r.status !== "SIGNED") {
        await createSignatureUserNotification({
          recipientEmail: r.email,
          type: "REQUEST_CANCELLED",
          title: `Signature Request Cancelled: ${request.title}`,
          body: `${userName} cancelled the signature request for "${request.title}".`,
          requestId,
        });
      }
    }

    return this.getRequestById(userId, requestId, userEmail);
  }

  /**
   * Sends a reminder email to active pending/viewed recipients.
   * Respects sequential signing order (only notifies the active turn recipient).
   */
  public static async sendReminder(
    userId: string,
    userEmail: string,
    userName: string,
    requestId: string,
    publicBaseUrlOverride?: string
  ) {
    const request = await prisma.signatureRequest.findFirst({
      where: { id: requestId, senderId: userId },
      include: { recipients: { orderBy: { orderIndex: "asc" } } },
    });

    if (!request) {
      throw new AppError(404, "NotFound", "Signature request not found.");
    }

    if (["COMPLETED", "CANCELLED", "DECLINED", "EXPIRED"].includes(request.status)) {
      throw new AppError(
        400,
        "InvalidState",
        `Cannot send reminder for request with status ${request.status}.`
      );
    }

    const publicBaseUrl = (
      publicBaseUrlOverride ||
      process.env.API_BASE_URL ||
      "http://localhost:5000"
    ).replace(/\/+$/, "");

    const pendingRecipients = request.recipients.filter(
      (r) => r.status === "PENDING" || r.status === "SENT" || r.status === "VIEWED"
    );

    const targets =
      request.signingOrder === "SEQUENTIAL"
        ? pendingRecipients.slice(0, 1)
        : pendingRecipients;

    const emailDelivery: EmailDeliveryItem[] = [];

    for (const target of targets) {
      let rawTok = decryptSigningToken(target.encryptedSigningToken);
      if (!rawTok) {
        // Rotate to a new cryptographically secure token if encrypted payload absent
        rawTok = this.generateSecureToken();
        await prisma.signatureRecipient.update({
          where: { id: target.id },
          data: {
            tokenHash: hashSigningToken(rawTok),
            encryptedSigningToken: encryptSigningToken(rawTok),
            status: target.status === "PENDING" ? "SENT" : target.status,
          },
        });
      }

      const signingUrl = `${publicBaseUrl}/api/signature-requests/sign/${rawTok}`;
      const sendRes = await EmailService.sendSignatureInvitationEmail(
        target.email,
        target.name,
        userName,
        request.title,
        signingUrl,
        `REMINDER: Please review and sign "${request.title}"`,
        request.expiresAt || undefined
      );

      emailDelivery.push({
        recipientId: target.id,
        email: target.email,
        name: target.name,
        delivered: sendRes.delivered,
        status: sendRes.delivered ? "ACCEPTED" : "FAILED",
        messageId: sendRes.messageId,
        reason: sendRes.reason,
        signingUrl,
      });

      await createSignatureUserNotification({
        recipientEmail: target.email,
        type: "SIGNATURE_INVITATION",
        title: `Reminder: Sign "${request.title}"`,
        body: `${userName} sent a reminder to sign "${request.title}".`,
        requestId,
      });
    }

    await recordAuditAndEvent({
      requestId,
      actorUserId: userId,
      action: "REMINDER_SENT",
      eventType: "REMINDER_SENT",
      actorEmail: userEmail,
      actorName: userName,
      details: `Reminder email dispatched to ${targets.length} active pending recipient(s).`,
    });

    const acceptedCount = emailDelivery.filter((d) => d.delivered).length;
    return { sentCount: targets.length, acceptedCount, emailDelivery };
  }

  /**
   * Public token endpoint: Generates & dispatches a 6-digit OTP when OTP verification is enabled.
   */
  public static async requestRecipientOtp(rawToken: string, ipAddress?: string) {
    const recipient = await this.resolveRecipientByToken(rawToken, {
      request: {
        include: {
          recipients: { orderBy: { orderIndex: "asc" } },
        },
      },
    });

    if (!recipient) {
      throw new AppError(404, "InvalidToken", "The signing link is invalid or has been revoked.");
    }

    const request = recipient.request;

    if (request.expiresAt && new Date() > request.expiresAt) {
      throw new AppError(410, "ExpiredLink", "This signature request has expired.");
    }
    if (request.status === "CANCELLED") {
      throw new AppError(410, "RequestCancelled", "This signature request was cancelled by the sender.");
    }
    if (request.status === "DECLINED") {
      throw new AppError(410, "RequestDeclined", "This signature request was declined.");
    }
    if (!request.requireOtpVerification) {
      throw new AppError(400, "OtpNotRequired", "OTP verification is not enabled for this request.");
    }
    if (request.signingOrder === "SEQUENTIAL") {
      const priorPending = request.recipients.find(
        (r: any) => r.orderIndex < recipient.orderIndex && r.status !== "SIGNED"
      );
      if (priorPending) {
        throw new AppError(403, "SequentialOrderPending", "Previous recipient has not completed signing yet.");
      }
    }

    const otpCode = String(crypto.randomInt(100000, 1000000));
    const otpCodeHash = hashRecipientOtp(recipient.id, otpCode);
    const otpExpiresAt = new Date(Date.now() + 10 * 60 * 1000);

    await prisma.signatureRecipient.update({
      where: { id: recipient.id },
      data: {
        otpCodeHash,
        otpExpiresAt,
        otpVerifiedAt: null,
      },
    });

    const sendRes = await EmailService.sendSignatureOtpEmail(
      recipient.email,
      recipient.name,
      request.title,
      otpCode
    );

    await recordAuditAndEvent({
      requestId: request.id,
      recipientId: recipient.id,
      action: "OTP_SENT",
      eventType: "OTP_SENT",
      actorEmail: recipient.email,
      actorName: recipient.name,
      ipAddress: ipAddress || null,
      details: `One-time verification code sent to ${maskEmail(recipient.email)}.`,
    });

    return {
      sent: true,
      delivered: sendRes.delivered,
      maskedEmail: maskEmail(recipient.email),
      expiresInMinutes: 10,
      reason: sendRes.reason,
    };
  }

  /**
   * Public token endpoint: Verifies a 6-digit recipient OTP code.
   */
  public static async verifyRecipientOtp(rawToken: string, otpCode: string, ipAddress?: string) {
    const cleanOtp = (otpCode || "").trim();
    if (!/^\d{6}$/.test(cleanOtp)) {
      throw new AppError(400, "InvalidOtp", "Please provide a valid 6-digit verification code.");
    }

    const recipient = await this.resolveRecipientByToken(rawToken, { request: true });
    if (!recipient) {
      throw new AppError(404, "InvalidToken", "The signing link is invalid.");
    }

    if (!recipient.otpCodeHash || !recipient.otpExpiresAt) {
      throw new AppError(400, "OtpNotRequested", "No active verification code found. Please request a new code.");
    }

    if (new Date() > recipient.otpExpiresAt) {
      throw new AppError(410, "OtpExpired", "Verification code has expired. Please request a new code.");
    }

    const expectedBuf = Buffer.from(recipient.otpCodeHash, "hex");
    const candidateBuf = Buffer.from(hashRecipientOtp(recipient.id, cleanOtp), "hex");
    const matches =
      expectedBuf.length === candidateBuf.length &&
      crypto.timingSafeEqual(expectedBuf, candidateBuf);

    if (!matches) {
      throw new AppError(401, "InvalidOtp", "The verification code you entered is incorrect.");
    }

    const verifiedAt = new Date();
    await prisma.signatureRecipient.update({
      where: { id: recipient.id },
      data: {
        otpVerifiedAt: verifiedAt,
        otpCodeHash: null,
        otpExpiresAt: null,
      },
    });

    await recordAuditAndEvent({
      requestId: recipient.requestId,
      recipientId: recipient.id,
      action: "OTP_VERIFIED",
      eventType: "OTP_VERIFIED",
      actorEmail: recipient.email,
      actorName: recipient.name,
      ipAddress: ipAddress || null,
      details: `Recipient identity verified via one-time passcode (${maskEmail(recipient.email)}).`,
    });

    return { verified: true, otpVerifiedAt: verifiedAt };
  }

  /**
   * Public/Guest or authenticated recipient endpoint: Retrieves signing context.
   */
  public static async getRecipientSigningContext(
    token: string,
    ipAddress?: string,
    userAgent?: string,
    options?: { authenticatedUserEmail?: string }
  ) {
    const recipient = await this.resolveRecipientByToken(token, {
      request: {
        include: {
          sender: { select: { id: true, email: true, fullName: true } },
          fields: true,
          recipients: {
            select: { id: true, name: true, email: true, orderIndex: true, status: true },
            orderBy: { orderIndex: "asc" },
          },
        },
      },
      fields: true,
    });

    if (!recipient) {
      throw new AppError(404, "InvalidToken", "The signing link is invalid or has expired.");
    }

    const request = recipient.request;

    // Check expiration
    if (request.expiresAt && new Date() > request.expiresAt) {
      if (request.status !== "EXPIRED") {
        await prisma.signatureRequest.update({
          where: { id: request.id },
          data: { status: "EXPIRED" },
        });
        await recordAuditAndEvent({
          requestId: request.id,
          recipientId: recipient.id,
          action: "EXPIRED",
          eventType: "EXPIRED",
          actorEmail: "system@vertexdocs.com",
          actorName: "Vertex Docs System",
          details: `Signing link accessed after expiration (${request.expiresAt.toISOString()}).`,
        });
        await createSignatureUserNotification({
          userId: request.senderId,
          recipientEmail: request.sender?.email,
          type: "REQUEST_EXPIRED",
          title: `Signature Request Expired: ${request.title}`,
          body: `Recipient ${recipient.name} accessed "${request.title}" after expiration.`,
          requestId: request.id,
        });
      }
      throw new AppError(410, "ExpiredLink", "This signature request has expired.");
    }

    if (request.status === "CANCELLED") {
      throw new AppError(410, "RequestCancelled", "This signature request was cancelled by the sender.");
    }

    if (request.status === "DECLINED") {
      throw new AppError(410, "RequestDeclined", "This signature request was declined and is closed.");
    }

    // Check guest signing policy
    if (request.allowGuestSigning === false) {
      const authEmail = (options?.authenticatedUserEmail || "").trim().toLowerCase();
      if (!authEmail) {
        throw new AppError(
          401,
          "AuthenticationRequired",
          "Guest signing is disabled for this document. Please sign in to your Vertex Docs account."
        );
      }
      if (authEmail !== recipient.email.trim().toLowerCase()) {
        throw new AppError(
          403,
          "RecipientMismatch",
          "You are not authorized to access another recipient's signing invitation."
        );
      }
    }

    // If sequential, verify recipient's turn
    if (request.signingOrder === "SEQUENTIAL") {
      const priorPending = request.recipients.find(
        (r: any) => r.orderIndex < recipient.orderIndex && r.status !== "SIGNED"
      );
      if (priorPending) {
        throw new AppError(
          403,
          "SequentialOrderPending",
          "It is not yet your turn to sign. The document is waiting for previous recipients."
        );
      }
    }

    const firstView = recipient.status === "PENDING" || recipient.status === "SENT";
    if (firstView) {
      await prisma.$transaction([
        prisma.signatureRecipient.update({
          where: { id: recipient.id },
          data: {
            status: "VIEWED",
            viewedAt: new Date(),
            ipAddress: ipAddress || null,
            userAgent: userAgent || null,
          },
        }),
        ...(request.status === "SENT"
          ? [
              prisma.signatureRequest.update({
                where: { id: request.id },
                data: { status: "VIEWED" },
              }),
            ]
          : []),
      ]);

      await recordAuditAndEvent({
        requestId: request.id,
        recipientId: recipient.id,
        action: "VIEWED",
        eventType: "VIEWED",
        actorEmail: recipient.email,
        actorName: recipient.name,
        documentHash: request.originalSha256 || null,
        ipAddress: ipAddress || null,
        details: `Document viewed by recipient ${recipient.name} (${recipient.email}).`,
      });

      await createSignatureUserNotification({
        userId: request.senderId,
        recipientEmail: request.sender?.email,
        type: "DOCUMENT_VIEWED",
        title: `Document Viewed: ${request.title}`,
        body: `${recipient.name} (${recipient.email}) opened "${request.title}".`,
        requestId: request.id,
      });

      if (request.sender?.email) {
        await EmailService.sendSignatureStatusEmail(
          request.sender.email,
          request.sender.fullName || "Sender",
          request.title,
          "VIEWED",
          `${recipient.name} (${recipient.email}) viewed "${request.title}".`
        ).catch(() => {});
      }
    }

    const otpRequired = Boolean(request.requireOtpVerification);
    const otpVerified = !otpRequired || Boolean(recipient.otpVerifiedAt);

    return {
      requestId: request.id,
      title: request.title,
      message: request.message,
      originalFileName: request.originalFileName,
      senderName: request.sender?.fullName || request.sender?.email || "Vertex Docs Sender",
      status: firstView && request.status === "SENT" ? "VIEWED" : request.status,
      signingOrder: request.signingOrder,
      allowGuestSigning: request.allowGuestSigning ?? true,
      requireOtpVerification: otpRequired,
      otpVerified,
      originalSha256: request.originalSha256 || null,
      signedSha256: request.signedSha256 || null,
      documentVersion: request.documentVersion ?? 1,
      instructions:
        "Review the complete PDF document, accept electronic signing consent, verify identity if requested, and complete your assigned signature fields.",
      expiresAt: request.expiresAt,
      recipient: {
        id: recipient.id,
        name: recipient.name,
        email: recipient.email,
        phoneNumber: recipient.phoneNumber || null,
        orderIndex: recipient.orderIndex,
        status: firstView ? "VIEWED" : recipient.status,
        signedAt: recipient.signedAt,
        otpVerifiedAt: recipient.otpVerifiedAt,
        consentAcceptedAt: recipient.consentAcceptedAt,
      },
      fields: recipient.fields,
      allRecipients: request.recipients.map((r: any) => ({
        id: r.id,
        name: r.name,
        email: r.email,
        orderIndex: r.orderIndex,
        status: r.status,
      })),
    };
  }

  /**
   * Public/Guest or authenticated recipient endpoint: Submits signatures & field values.
   */
  public static async submitRecipientSignature(
    token: string,
    fieldValues: Array<{ fieldId: string; value: string; signatureBase64?: string }>,
    signatureData?: string,
    ipAddress?: string,
    userAgent?: string,
    options?: {
      consentAccepted?: boolean;
      consentText?: string;
      enforceConsent?: boolean;
      authenticatedUserEmail?: string;
      publicBaseUrl?: string;
    }
  ) {
    const recipient = await this.resolveRecipientByToken(token, {
      request: {
        include: {
          sender: { select: { id: true, email: true, fullName: true } },
          recipients: { orderBy: { orderIndex: "asc" } },
          fields: true,
        },
      },
      fields: true,
    });

    if (!recipient) {
      throw new AppError(404, "InvalidToken", "The signing link is invalid or has expired.");
    }

    const request = recipient.request;

    if (request.expiresAt && new Date() > request.expiresAt) {
      if (request.status !== "EXPIRED") {
        await prisma.signatureRequest.update({
          where: { id: request.id },
          data: { status: "EXPIRED" },
        });
      }
      throw new AppError(410, "ExpiredLink", "This signature request has expired.");
    }

    if (recipient.status === "SIGNED") {
      throw new AppError(409, "AlreadySigned", "You have already completed signing this document.");
    }

    if (request.status === "CANCELLED" || request.status === "EXPIRED" || request.status === "DECLINED") {
      throw new AppError(400, "InvalidState", `Cannot sign a request that is ${request.status}.`);
    }

    if (request.allowGuestSigning === false) {
      const authEmail = (options?.authenticatedUserEmail || "").trim().toLowerCase();
      if (!authEmail) {
        throw new AppError(401, "AuthenticationRequired", "Sign-in is required to sign this document.");
      }
      if (authEmail !== recipient.email.trim().toLowerCase()) {
        throw new AppError(403, "RecipientMismatch", "This invitation belongs to another email address.");
      }
    }

    if (request.signingOrder === "SEQUENTIAL") {
      const priorPending = request.recipients.find(
        (r: any) => r.orderIndex < recipient.orderIndex && r.status !== "SIGNED"
      );
      if (priorPending) {
        throw new AppError(
          403,
          "SequentialOrderPending",
          "It is not yet your turn to sign. The document is waiting for previous recipients."
        );
      }
    }

    if (request.requireOtpVerification && !recipient.otpVerifiedAt) {
      throw new AppError(
        403,
        "OtpVerificationRequired",
        "Please complete one-time passcode verification before signing."
      );
    }

    if (options?.enforceConsent && options.consentAccepted !== true) {
      throw new AppError(
        400,
        "ConsentRequired",
        "Explicit electronic signing consent must be accepted before submitting your signature."
      );
    }

    const valueMap = new Map<string, string>();
    for (const fv of fieldValues || []) {
      const resolvedVal = fv.value || fv.signatureBase64 || "";
      if (fv.fieldId && resolvedVal) {
        valueMap.set(fv.fieldId, resolvedVal);
      }
    }

    const now = new Date();
    const consentText =
      options?.consentText ||
      "I agree to execute this document electronically with Vertex Docs Electronic Signatures and acknowledge receipt of the audit trail.";

    await prisma.$transaction(async (tx) => {
      for (const field of recipient.fields) {
        const val =
          valueMap.get(field.id) ||
          (field.fieldType === "SIGNATURE" || field.fieldType === "INITIALS"
            ? signatureData
            : field.fieldType === "NAME"
            ? recipient.name
            : field.fieldType === "DATE"
            ? now.toISOString().split("T")[0]
            : null);

        if (field.isRequired && (!val || !val.trim())) {
          throw new AppError(400, "MissingRequiredField", `Field "${field.fieldType}" is required.`);
        }
        await tx.signatureField.update({
          where: { id: field.id },
          data: {
            value: val,
            signedAt: now,
          },
        });
      }

      await tx.signatureRecipient.update({
        where: { id: recipient.id },
        data: {
          status: "SIGNED",
          signedAt: now,
          signatureData: signatureData || null,
          consentAcceptedAt: options?.consentAccepted !== false ? now : null,
          consentIp: ipAddress || null,
          consentText,
          ipAddress: ipAddress || null,
          userAgent: userAgent || null,
        },
      });
    });

    await recordAuditAndEvent({
      requestId: request.id,
      recipientId: recipient.id,
      action: "FIELD_SIGNED",
      eventType: "SIGNED",
      actorEmail: recipient.email,
      actorName: recipient.name,
      documentHash: request.originalSha256 || null,
      ipAddress: ipAddress || null,
      details: `Recipient ${recipient.name} accepted electronic consent and signed ${recipient.fields.length} field(s).`,
      metadata: {
        consentAcceptedAt: now.toISOString(),
        fieldCount: recipient.fields.length,
      },
    });

    await createSignatureUserNotification({
      userId: request.senderId,
      recipientEmail: request.sender?.email,
      type: "RECIPIENT_SIGNED",
      title: `Signed by ${recipient.name}: ${request.title}`,
      body: `${recipient.name} (${recipient.email}) signed "${request.title}".`,
      requestId: request.id,
    });

    if (request.sender?.email) {
      await EmailService.sendSignatureStatusEmail(
        request.sender.email,
        request.sender.fullName || "Sender",
        request.title,
        "SIGNED",
        `${recipient.name} (${recipient.email}) completed signing "${request.title}".`
      ).catch(() => {});
    }

    // Check if all recipients have now signed
    const freshRecipients = await prisma.signatureRecipient.findMany({
      where: { requestId: request.id },
      orderBy: { orderIndex: "asc" },
    });

    const allSigned = freshRecipients.every((r) => r.id === recipient.id || r.status === "SIGNED");

    if (allSigned) {
      await this.finalizeCompletedDocument(request.id, options?.publicBaseUrl);
    } else {
      await prisma.signatureRequest.update({
        where: { id: request.id },
        data: { status: "PARTIALLY_SIGNED" },
      });

      if (request.signingOrder === "SEQUENTIAL") {
        const nextRecipient = freshRecipients.find(
          (r) => r.status === "PENDING" || r.status === "SENT"
        );
        if (nextRecipient) {
          let nextRawTok = decryptSigningToken(nextRecipient.encryptedSigningToken);
          if (!nextRawTok) {
            nextRawTok = this.generateSecureToken();
            await prisma.signatureRecipient.update({
              where: { id: nextRecipient.id },
              data: {
                status: "SENT",
                tokenHash: hashSigningToken(nextRawTok),
                encryptedSigningToken: encryptSigningToken(nextRawTok),
              },
            });
          } else {
            await prisma.signatureRecipient.update({
              where: { id: nextRecipient.id },
              data: { status: "SENT" },
            });
          }

          const publicBaseUrl = (
            options?.publicBaseUrl ||
            process.env.API_BASE_URL ||
            "http://localhost:5000"
          ).replace(/\/+$/, "");
          const signingUrl = `${publicBaseUrl}/api/signature-requests/sign/${nextRawTok}`;

          await EmailService.sendSignatureInvitationEmail(
            nextRecipient.email,
            nextRecipient.name,
            request.sender?.fullName || "Vertex Docs Signatures",
            request.title,
            signingUrl,
            request.message || undefined,
            request.expiresAt || undefined
          );

          await createSignatureUserNotification({
            recipientEmail: nextRecipient.email,
            type: "SIGNATURE_INVITATION",
            title: `Your Turn to Sign: ${request.title}`,
            body: `Previous signer completed. Please review and sign "${request.title}".`,
            requestId: request.id,
          });
        }
      }
    }

    return { success: true, allCompleted: allSigned };
  }

  /**
   * Public token endpoint: Declines the signing request with a reason.
   */
  public static async declineRecipientSignature(
    token: string,
    reason: string,
    ipAddress?: string,
    options?: { authenticatedUserEmail?: string }
  ) {
    const recipient = await this.resolveRecipientByToken(token, {
      request: {
        include: {
          sender: { select: { id: true, email: true, fullName: true } },
          recipients: { orderBy: { orderIndex: "asc" } },
        },
      },
    });

    if (!recipient) {
      throw new AppError(404, "InvalidToken", "The signing link is invalid.");
    }

    const request = recipient.request;

    if (recipient.status === "SIGNED") {
      throw new AppError(400, "AlreadySigned", "A signed recipient cannot later decline.");
    }
    if (request.status === "CANCELLED" || request.status === "EXPIRED") {
      throw new AppError(400, "InvalidState", `Cannot decline a request that is ${request.status}.`);
    }
    if (request.allowGuestSigning === false) {
      const authEmail = (options?.authenticatedUserEmail || "").trim().toLowerCase();
      if (!authEmail || authEmail !== recipient.email.trim().toLowerCase()) {
        throw new AppError(403, "RecipientMismatch", "Unauthorized to decline this request.");
      }
    }

    const cleanReason = (reason || "No reason specified.").trim();

    await prisma.$transaction([
      prisma.signatureRecipient.update({
        where: { id: recipient.id },
        data: {
          status: "DECLINED",
          declineReason: cleanReason,
          ipAddress: ipAddress || null,
        },
      }),
      prisma.signatureRequest.update({
        where: { id: request.id },
        data: { status: "DECLINED" },
      }),
    ]);

    await recordAuditAndEvent({
      requestId: request.id,
      recipientId: recipient.id,
      action: "DECLINED",
      eventType: "DECLINED",
      actorEmail: recipient.email,
      actorName: recipient.name,
      documentHash: request.originalSha256 || null,
      ipAddress: ipAddress || null,
      details: `Signature declined by ${recipient.name} (${recipient.email}). Reason: "${cleanReason}"`,
    });

    await createSignatureUserNotification({
      userId: request.senderId,
      recipientEmail: request.sender?.email,
      type: "REQUEST_DECLINED",
      title: `Signature Declined: ${request.title}`,
      body: `${recipient.name} declined "${request.title}": ${cleanReason}`,
      requestId: request.id,
    });

    if (request.sender?.email) {
      await EmailService.sendSignatureStatusEmail(
        request.sender.email,
        request.sender.fullName || "Sender",
        request.title,
        "DECLINED",
        `${recipient.name} (${recipient.email}) declined to sign "${request.title}". Reason: ${cleanReason}`
      ).catch(() => {});
    }

    return { success: true, declined: true };
  }

  /**
   * Persists the finalized signed PDF into the requester's Cloud Vault without blocking completion on transient errors.
   */
  private static async saveCompletedPdfToRequesterVault(
    request: any,
    completedBytes: Buffer,
    signedSha256: string
  ): Promise<string | null> {
    try {
      const storageKey = crypto.randomUUID();
      const safeOrig = request.originalFileName.replace(/[^a-zA-Z0-9._-]/g, "_");
      const signedName = `Signed_${safeOrig.endsWith(".pdf") ? safeOrig : `${safeOrig}.pdf`}`;
      const storedFileName = `${storageKey}.pdf`;
      const fileSizeBytes = BigInt(completedBytes.length);

      let storagePath: string;
      if (S3Service.shouldUseS3() && S3Service.isConfigured()) {
        const s3Key = S3Service.buildObjectKey(request.senderId, storageKey, "pdf");
        const uploaded = await S3Service.uploadObject({
          key: s3Key,
          buffer: completedBytes,
          contentType: "application/pdf",
          originalFileName: signedName,
          metadata: {
            "checksum-sha256": signedSha256,
            "signature-request-id": request.id,
          },
        });
        storagePath = uploaded.location;
      } else {
        const userStorageDir = path.resolve(
          env.STORAGE_LOCAL_PATH,
          "documents",
          request.senderId
        );
        if (!fs.existsSync(userStorageDir)) {
          await fs.promises.mkdir(userStorageDir, { recursive: true });
        }
        storagePath = path.join(userStorageDir, storedFileName);
        await fs.promises.writeFile(storagePath, completedBytes);
      }

      const [doc] = await prisma.$transaction([
        prisma.document.create({
          data: {
            id: storageKey,
            userId: request.senderId,
            title: `${request.title} (Signed)`,
            fileName: storedFileName,
            originalName: signedName,
            mimeType: "application/pdf",
            fileSizeBytes,
            storagePath,
            storageKey,
            fileExtension: "pdf",
            checksumSha256: signedSha256,
            description: `Completed signed PDF for Signature Request ${request.id}. Electronic audit hash: ${signedSha256.slice(0, 16)}...`,
          },
        }),
        prisma.user.update({
          where: { id: request.senderId },
          data: { storageUsedBytes: { increment: fileSizeBytes } },
        }),
      ]);

      return doc.id;
    } catch (err) {
      console.warn(
        `[SignatureRequestService] Could not mirror completed PDF into Cloud Vault for request ${request.id}:`,
        err
      );
      return null;
    }
  }

  /**
   * Finalizes the signed PDF by stamping fields, signatures, and tamper-evident audit summary page,
   * saves to requester's Cloud Vault, and notifies sender and all recipients.
   */
  private static async finalizeCompletedDocument(requestId: string, publicBaseUrlOverride?: string) {
    const request = await prisma.signatureRequest.findUnique({
      where: { id: requestId },
      include: {
        recipients: { orderBy: { orderIndex: "asc" } },
        fields: { include: { recipient: true } },
        auditLogs: { orderBy: { timestamp: "asc" } },
        sender: true,
      },
    });

    if (!request) return;

    try {
      const originalBytes = await fs.promises.readFile(request.originalStoragePath);
      const originalSha256 = request.originalSha256 || computeSha256Hex(originalBytes);
      const pdfDoc = await PDFDocument.load(originalBytes);
      const font = await pdfDoc.embedFont(StandardFonts.Helvetica);
      const fontBold = await pdfDoc.embedFont(StandardFonts.HelveticaBold);

      const pages = pdfDoc.getPages();

      for (const field of request.fields) {
        if (field.pageIndex < 0 || field.pageIndex >= pages.length) continue;
        const page = pages[field.pageIndex];
        const { width: pageWidth, height: pageHeight } = page.getSize();

        const boxX = field.normalizedX * pageWidth;
        const boxY =
          pageHeight -
          field.normalizedY * pageHeight -
          field.normalizedHeight * pageHeight;
        const boxW = Math.max(field.normalizedWidth * pageWidth, 40);
        const boxH = Math.max(field.normalizedHeight * pageHeight, 20);

        if (field.fieldType === "SIGNATURE" || field.fieldType === "INITIALS") {
          const sigData = field.value || field.recipient.signatureData;
          if (sigData && sigData.startsWith("data:image/png;base64,")) {
            try {
              const base64Clean = sigData.replace(/^data:image\/png;base64,/, "");
              const imageBytes = Buffer.from(base64Clean, "base64");
              const embeddedImage = await pdfDoc.embedPng(imageBytes);
              page.drawImage(embeddedImage, {
                x: boxX,
                y: boxY,
                width: boxW,
                height: boxH,
              });
            } catch {
              page.drawText(`[e-Signed: ${field.recipient.name}]`, {
                x: boxX + 4,
                y: boxY + 4,
                size: 10,
                font: fontBold,
                color: rgb(0.1, 0.2, 0.6),
              });
            }
          } else {
            page.drawText(`[e-Signed by ${field.recipient.name}]`, {
              x: boxX + 4,
              y: boxY + 4,
              size: 10,
              font: fontBold,
              color: rgb(0.1, 0.2, 0.6),
            });
          }
        } else if (field.fieldType === "DATE") {
          const dateStr =
            field.value && field.value.trim().length > 0
              ? field.value
              : field.signedAt
              ? field.signedAt.toLocaleDateString()
              : new Date().toLocaleDateString();
          page.drawText(dateStr, {
            x: boxX + 4,
            y: boxY + 4,
            size: 10,
            font,
            color: rgb(0.1, 0.1, 0.1),
          });
        } else if (field.fieldType === "NAME") {
          page.drawText(field.value || field.recipient.name, {
            x: boxX + 4,
            y: boxY + 4,
            size: 10,
            font: fontBold,
            color: rgb(0.1, 0.1, 0.1),
          });
        } else {
          page.drawText(field.value || "", {
            x: boxX + 4,
            y: boxY + 4,
            size: 10,
            font,
            color: rgb(0.1, 0.1, 0.1),
          });
        }
      }

      // Append Electronic Signature Tamper-Evident Audit Certificate Page
      const auditPage = pdfDoc.addPage([612, 792]);
      const { width: certW, height: certH } = auditPage.getSize();

      auditPage.drawText("VERTEX DOCS - ELECTRONIC SIGNATURE AUDIT CERTIFICATE", {
        x: 40,
        y: certH - 50,
        size: 13,
        font: fontBold,
        color: rgb(0.2, 0.2, 0.6),
      });

      auditPage.drawLine({
        start: { x: 40, y: certH - 60 },
        end: { x: certW - 40, y: certH - 60 },
        thickness: 1.5,
        color: rgb(0.2, 0.2, 0.6),
      });

      let currY = certH - 85;
      const drawCertLine = (text: string, size = 9, bold = false) => {
        if (currY < 60) return;
        auditPage.drawText(text, {
          x: 40,
          y: currY,
          size,
          font: bold ? fontBold : font,
          color: rgb(0.1, 0.1, 0.15),
        });
        currY -= size + 6;
      };

      drawCertLine(`Document Title: ${request.title}`, 10, true);
      drawCertLine(`Request ID: ${request.id} | Version: ${request.documentVersion}`);
      drawCertLine(`Original SHA-256: ${originalSha256}`, 8);
      drawCertLine(
        `Sender: ${request.sender.fullName || request.sender.email} (${request.sender.email})`
      );
      drawCertLine(`Date Completed (UTC): ${new Date().toUTCString()}`);
      currY -= 10;

      drawCertLine("SIGNING RECIPIENTS:", 10, true);
      for (const rec of request.recipients) {
        drawCertLine(
          `- ${rec.name} <${rec.email}> | Status: ${rec.status} | IP: ${
            rec.ipAddress || "n/a"
          } | Consent: ${rec.consentAcceptedAt ? "YES" : "RECORDED"} | Signed: ${
            rec.signedAt?.toUTCString() || "N/A"
          }`,
          8
        );
      }
      currY -= 10;

      drawCertLine("TAMPER-EVIDENT AUDIT TRAIL:", 10, true);
      for (const log of request.auditLogs.slice(0, 14)) {
        const hashSuffix = log.entryHash ? ` [sha:${log.entryHash.slice(0, 10)}]` : "";
        drawCertLine(
          `[${log.timestamp.toISOString()}] ${log.action} - ${log.actorEmail}: ${
            (log.details || "").slice(0, 75)
          }${hashSuffix}`,
          7.5
        );
      }

      auditPage.drawText(
        "Electronic signature audit record generated by Vertex Docs. Hash-chained event log verifies integrity (non-PKI electronic execution).",
        {
          x: 40,
          y: 36,
          size: 7.5,
          font,
          color: rgb(0.45, 0.45, 0.5),
        }
      );

      const completedBytes = Buffer.from(await pdfDoc.save());
      const signedSha256 = computeSha256Hex(completedBytes);
      const signedStorageFileName = `completed_${request.id}.pdf`;
      const signedStoragePath = path.join(this.STORAGE_DIR, signedStorageFileName);

      await fs.promises.writeFile(signedStoragePath, completedBytes);

      const completedDocumentId = await this.saveCompletedPdfToRequesterVault(
        request,
        completedBytes,
        signedSha256
      );

      await prisma.signatureRequest.update({
        where: { id: request.id },
        data: {
          status: "COMPLETED",
          completedAt: new Date(),
          signedStoragePath,
          originalSha256,
          signedSha256,
          completedDocumentId,
        },
      });

      await recordAuditAndEvent({
        requestId: request.id,
        action: "COMPLETED",
        eventType: "COMPLETED",
        actorEmail: "system@vertexdocs.com",
        actorName: "Vertex Docs System",
        documentHash: signedSha256,
        details: `All recipients signed. Completed PDF generated (SHA-256: ${signedSha256.slice(
          0,
          16
        )}...) and saved to requester vault.`,
        metadata: {
          originalSha256,
          signedSha256,
          completedDocumentId,
        },
      });

      const publicBaseUrl = (
        publicBaseUrlOverride ||
        process.env.API_BASE_URL ||
        "http://localhost:5000"
      ).replace(/\/+$/, "");

      const senderDownloadUrl = `${publicBaseUrl}/api/signature-requests/${request.id}/download?type=completed`;

      await EmailService.sendSignatureCompletionEmail(
        request.sender.email,
        request.sender.fullName || "Sender",
        request.title,
        senderDownloadUrl
      );

      await createSignatureUserNotification({
        userId: request.senderId,
        recipientEmail: request.sender.email,
        type: "DOCUMENT_COMPLETED",
        title: `Completed: ${request.title}`,
        body: `All recipients signed "${request.title}". The completed PDF is saved in your Cloud Vault.`,
        requestId: request.id,
      });

      for (const rec of request.recipients) {
        const recTok =
          decryptSigningToken(rec.encryptedSigningToken) ||
          (!rec.encryptedSigningToken ? rec.tokenHash : "");
        const recDownloadUrl = `${publicBaseUrl}/api/signature-requests/${request.id}/download?type=completed&token=${encodeURIComponent(
          recTok
        )}`;

        await EmailService.sendSignatureCompletionEmail(
          rec.email,
          rec.name,
          request.title,
          recDownloadUrl
        );

        await createSignatureUserNotification({
          recipientEmail: rec.email,
          type: "DOCUMENT_COMPLETED",
          title: `Completed Copy Ready: ${request.title}`,
          body: `All signatures on "${request.title}" are complete. Your copy is ready to download.`,
          requestId: request.id,
        });
      }
    } catch (err: any) {
      console.error("[SignatureRequestService] Failed to finalize completed document:", err);
    }
  }

  /**
   * Returns storage file path for downloading original or completed document.
   * Enforces sender ownership, authenticated matching recipient email, or valid recipient token for THIS request.
   */
  public static async getDocumentFilePath(
    requestId: string,
    type: "original" | "completed" = "completed",
    auth?: {
      senderId?: string;
      authenticatedUserEmail?: string;
      tokenHash?: string;
    }
  ) {
    const request = await prisma.signatureRequest.findUnique({
      where: { id: requestId },
      include: {
        recipients: {
          select: {
            id: true,
            email: true,
            tokenHash: true,
            encryptedSigningToken: true,
            otpVerifiedAt: true,
            orderIndex: true,
            status: true,
          },
        },
      },
    });

    if (!request) {
      throw new AppError(404, "NotFound", "Signature request not found.");
    }

    const isSender = Boolean(auth?.senderId && request.senderId === auth.senderId);
    const normalizedEmail = (auth?.authenticatedUserEmail || "").trim().toLowerCase();
    const matchedByEmail =
      normalizedEmail.length > 0
        ? request.recipients.find(
            (r) => r.email.trim().toLowerCase() === normalizedEmail
          )
        : undefined;

    const rawTok = (auth?.tokenHash || "").trim();
    const hashedTok = rawTok ? hashSigningToken(rawTok) : "";
    const matchedByToken = rawTok
      ? request.recipients.find(
          (r) =>
            r.tokenHash === hashedTok ||
            (!r.encryptedSigningToken && r.tokenHash === rawTok)
        )
      : undefined;

    if (!isSender && !matchedByEmail && !matchedByToken) {
      throw new AppError(
        403,
        "Forbidden",
        "Valid sender authentication or recipient signing token is required to download this document."
      );
    }

    const activeRecipient = matchedByToken || matchedByEmail;
    if (!isSender && activeRecipient) {
      if (type === "original" && request.status === "CANCELLED") {
        throw new AppError(410, "RequestCancelled", "This signature request has been cancelled.");
      }
      if (
        type === "original" &&
        request.expiresAt &&
        new Date() > request.expiresAt &&
        request.status !== "COMPLETED"
      ) {
        throw new AppError(410, "ExpiredLink", "This signature request has expired.");
      }
      if (
        type === "original" &&
        request.requireOtpVerification &&
        !activeRecipient.otpVerifiedAt
      ) {
        throw new AppError(
          403,
          "OtpVerificationRequired",
          "Please verify your one-time passcode before downloading the document."
        );
      }
    }

    if (
      type === "completed" &&
      request.signedStoragePath &&
      fs.existsSync(request.signedStoragePath)
    ) {
      return {
        filePath: request.signedStoragePath,
        fileName: `Signed_${request.originalFileName}`,
      };
    }

    if (fs.existsSync(request.originalStoragePath)) {
      return {
        filePath: request.originalStoragePath,
        fileName: request.originalFileName,
      };
    }

    throw new AppError(404, "FileNotFound", "Document file could not be located on storage.");
  }
}
