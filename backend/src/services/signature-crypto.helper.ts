import crypto from "crypto";
import { prisma } from "../lib/prisma";

const DEFAULT_DEV_FALLBACK_KEY = "vertex-docs-dev-signature-token-key";

function getTokenEncryptionKey(): Buffer {
  const secret =
    process.env.SIGNATURE_TOKEN_KEY ||
    process.env.JWT_ACCESS_SECRET ||
    DEFAULT_DEV_FALLBACK_KEY;
  return crypto.createHash("sha256").update(secret).digest();
}

export function computeSha256Hex(data: Buffer | string): string {
  return crypto.createHash("sha256").update(data).digest("hex");
}

/**
 * Computes the salted SHA-256 index digest for a recipient signing token.
 * Raw tokens are NEVER stored in plaintext in the database.
 */
export function hashSigningToken(rawToken: string): string {
  const clean = rawToken.trim();
  return crypto
    .createHash("sha256")
    .update(`vertex-sig-tok:${clean}`)
    .digest("hex");
}

/**
 * Encrypts a recipient signing token with AES-256-GCM so only authorized
 * server workflows (e.g. sender reminders / sender dashboard) can reconstruct
 * the recipient link without persisting plaintext secrets in PostgreSQL.
 */
export function encryptSigningToken(rawToken: string): string {
  const key = getTokenEncryptionKey();
  const iv = crypto.randomBytes(12);
  const cipher = crypto.createCipheriv("aes-256-gcm", key, iv);
  const encrypted = Buffer.concat([
    cipher.update(rawToken, "utf8"),
    cipher.final(),
  ]);
  const authTag = cipher.getAuthTag();
  return `${iv.toString("hex")}:${authTag.toString("hex")}:${encrypted.toString("hex")}`;
}

export function decryptSigningToken(payload?: string | null): string | null {
  if (!payload) return null;
  const parts = payload.split(":");
  if (parts.length !== 3) return null;
  try {
    const key = getTokenEncryptionKey();
    const iv = Buffer.from(parts[0], "hex");
    const authTag = Buffer.from(parts[1], "hex");
    const ciphertext = Buffer.from(parts[2], "hex");
    const decipher = crypto.createDecipheriv("aes-256-gcm", key, iv);
    decipher.setAuthTag(authTag);
    const decrypted = Buffer.concat([
      decipher.update(ciphertext),
      decipher.final(),
    ]);
    return decrypted.toString("utf8");
  } catch {
    return null;
  }
}

export function hashRecipientOtp(recipientId: string, otpCode: string): string {
  return crypto
    .createHash("sha256")
    .update(`vertex-sig-otp:${recipientId}:${otpCode.trim()}`)
    .digest("hex");
}

export function maskEmail(email: string): string {
  const parts = email.trim().split("@");
  if (parts.length !== 2) return "***";
  const local = parts[0];
  const domain = parts[1];
  const visible = local.length <= 2 ? local[0] || "*" : local.slice(0, 2);
  return `${visible}***@${domain}`;
}

export function computeAuditEntryHash(params: {
  previousHash: string;
  requestId: string;
  action: string;
  actorEmail: string;
  timestampIso: string;
  details?: string | null;
  documentHash?: string | null;
}): string {
  const material = [
    params.previousHash,
    params.requestId,
    params.action,
    params.actorEmail.toLowerCase(),
    params.timestampIso,
    params.details || "",
    params.documentHash || "",
  ].join("|");
  return computeSha256Hex(material);
}

/**
 * Appends a tamper-evident hash-chained SignatureAuditLog entry and matching SignatureEvent.
 */
export async function recordAuditAndEvent(params: {
  requestId: string;
  recipientId?: string | null;
  actorUserId?: string | null;
  action: string;
  eventType: string;
  actorEmail: string;
  actorName?: string | null;
  details: string;
  ipAddress?: string | null;
  documentHash?: string | null;
  metadata?: Record<string, any>;
}): Promise<void> {
  const prev = await prisma.signatureAuditLog.findFirst({
    where: { requestId: params.requestId },
    orderBy: [{ timestamp: "desc" }, { id: "desc" }],
    select: { entryHash: true },
  });

  const now = new Date();
  const previousHash = prev?.entryHash || "GENESIS";
  const entryHash = computeAuditEntryHash({
    previousHash,
    requestId: params.requestId,
    action: params.action,
    actorEmail: params.actorEmail,
    timestampIso: now.toISOString(),
    details: params.details,
    documentHash: params.documentHash || null,
  });

  await prisma.$transaction([
    prisma.signatureAuditLog.create({
      data: {
        requestId: params.requestId,
        action: params.action,
        actorEmail: params.actorEmail,
        actorName: params.actorName || null,
        details: params.details,
        ipAddress: params.ipAddress || null,
        previousHash,
        entryHash,
        documentHash: params.documentHash || null,
        timestamp: now,
      },
    }),
    prisma.signatureEvent.create({
      data: {
        requestId: params.requestId,
        recipientId: params.recipientId || null,
        actorUserId: params.actorUserId || null,
        eventType: params.eventType,
        actorEmail: params.actorEmail,
        actorName: params.actorName || null,
        message: params.details,
        metadata: params.metadata || undefined,
        ipAddress: params.ipAddress || null,
        createdAt: now,
      },
    }),
  ]);
}

/**
 * Records an in-app user notification safely (resolves registered user by email if userId omitted).
 */
export async function createSignatureUserNotification(params: {
  userId?: string | null;
  recipientEmail?: string | null;
  type: string;
  title: string;
  body: string;
  requestId?: string | null;
}): Promise<void> {
  try {
    let resolvedUserId = params.userId || null;
    const normalizedEmail = params.recipientEmail?.trim().toLowerCase() || null;

    if (!resolvedUserId && normalizedEmail) {
      const matched = await prisma.user.findUnique({
        where: { email: normalizedEmail },
        select: { id: true },
      });
      resolvedUserId = matched?.id || null;
    }

    await prisma.userNotification.create({
      data: {
        userId: resolvedUserId,
        recipientEmail: normalizedEmail,
        type: params.type,
        title: params.title,
        body: params.body,
        requestId: params.requestId || null,
      },
    });
  } catch (err) {
    console.warn("[SignatureNotification] Failed to persist user notification:", err);
  }
}
