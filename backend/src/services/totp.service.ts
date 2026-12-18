import crypto from "crypto";
import { prisma } from "../lib/prisma";
import { env } from "../config/environment";
import { AppError } from "../errors/app-error";
import { verifyPassword } from "../utils/password";
import {
  generateRefreshTokenString,
  getRefreshTokenExpiresAt,
  hashToken,
  signAccessToken,
  verifyMfaChallengeToken,
} from "../utils/token";
import { normalizeUserPreferences } from "./profile.service";
import { isAdminRole, resolveEffectivePermissions } from "../config/admin-rbac";

const BASE32_ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";

export class TotpService {
  private static readonly STEP_SECONDS = 30;
  private static readonly DIGITS = 6;
  private static readonly WINDOW = 1; // ±1 time step (30s)

  private static deriveEncryptionKey(): Buffer {
    return crypto
      .createHash("sha256")
      .update(`totp_aes_key:${env.JWT_ACCESS_SECRET}`)
      .digest();
  }

  public static encryptSecret(plainBase32: string): string {
    const iv = crypto.randomBytes(12);
    const key = this.deriveEncryptionKey();
    const cipher = crypto.createCipheriv("aes-256-gcm", key, iv);
    const encrypted = Buffer.concat([
      cipher.update(plainBase32, "utf8"),
      cipher.final(),
    ]);
    const tag = cipher.getAuthTag();
    return `${iv.toString("hex")}:${tag.toString("hex")}:${encrypted.toString("hex")}`;
  }

  public static decryptSecret(ciphertext: string): string {
    const parts = ciphertext.split(":");
    if (parts.length !== 3) {
      throw new AppError(500, "InternalError", "Invalid MFA factor state.");
    }
    const iv = Buffer.from(parts[0], "hex");
    const tag = Buffer.from(parts[1], "hex");
    const data = Buffer.from(parts[2], "hex");
    const key = this.deriveEncryptionKey();
    const decipher = crypto.createDecipheriv("aes-256-gcm", key, iv);
    decipher.setAuthTag(tag);
    return Buffer.concat([decipher.update(data), decipher.final()]).toString("utf8");
  }

  public static generateBase32Secret(byteLength = 20): string {
    const bytes = crypto.randomBytes(byteLength);
    let bits = 0;
    let value = 0;
    let output = "";
    for (const byte of bytes) {
      value = (value << 8) | byte;
      bits += 8;
      while (bits >= 5) {
        output += BASE32_ALPHABET[(value >>> (bits - 5)) & 31];
        bits -= 5;
      }
    }
    if (bits > 0) {
      output += BASE32_ALPHABET[(value << (5 - bits)) & 31];
    }
    return output;
  }

  public static decodeBase32(input: string): Buffer {
    const clean = input.toUpperCase().replace(/[^A-Z2-7]/g, "");
    let bits = 0;
    let value = 0;
    const out: number[] = [];
    for (const ch of clean) {
      const idx = BASE32_ALPHABET.indexOf(ch);
      if (idx < 0) continue;
      value = (value << 5) | idx;
      bits += 5;
      if (bits >= 8) {
        out.push((value >>> (bits - 8)) & 0xff);
        bits -= 8;
      }
    }
    return Buffer.from(out);
  }

  public static generateTotpAtStep(base32Secret: string, step: number): string {
    const key = this.decodeBase32(base32Secret);
    const counter = Buffer.alloc(8);
    counter.writeBigUInt64BE(BigInt(step));
    const hmac = crypto.createHmac("sha1", key).update(counter).digest();
    const offset = hmac[hmac.length - 1] & 0x0f;
    const code =
      ((hmac[offset] & 0x7f) << 24) |
      ((hmac[offset + 1] & 0xff) << 16) |
      ((hmac[offset + 2] & 0xff) << 8) |
      (hmac[offset + 3] & 0xff);
    return (code % 10 ** this.DIGITS).toString().padStart(this.DIGITS, "0");
  }

  public static verifyTotpCode(
    base32Secret: string,
    code: string,
    lastUsedStep?: bigint | null,
    nowMs: number = Date.now()
  ): { valid: boolean; matchedStep?: number } {
    const cleanCode = code.trim();
    if (!/^\d{6}$/.test(cleanCode)) {
      return { valid: false };
    }
    const currentStep = Math.floor(nowMs / 1000 / this.STEP_SECONDS);
    for (let offset = -this.WINDOW; offset <= this.WINDOW; offset++) {
      const step = currentStep + offset;
      if (lastUsedStep !== null && lastUsedStep !== undefined && BigInt(step) <= lastUsedStep) {
        continue;
      }
      const expected = this.generateTotpAtStep(base32Secret, step);
      const a = Buffer.from(expected, "utf8");
      const b = Buffer.from(cleanCode, "utf8");
      if (a.length === b.length && crypto.timingSafeEqual(a, b)) {
        return { valid: true, matchedStep: step };
      }
    }
    return { valid: false };
  }

  public static buildOtpAuthUri(params: {
    email: string;
    secret: string;
    issuer?: string;
  }): string {
    const issuer = params.issuer || "JM Vertex Docs";
    const label = encodeURIComponent(`${issuer}:${params.email}`);
    const query =
      `secret=${encodeURIComponent(params.secret)}` +
      `&issuer=${encodeURIComponent(issuer)}` +
      `&algorithm=SHA1&digits=6&period=30`;
    return `otpauth://totp/${label}?${query}`;
  }

  public static async recordSecurityEvent(params: {
    userId: string;
    eventType: string;
    metadata?: Record<string, unknown>;
    ipAddress?: string;
  }): Promise<void> {
    await prisma.securityAuditEvent.create({
      data: {
        userId: params.userId,
        eventType: params.eventType,
        metadata: (params.metadata || {}) as any,
        ipAddress: params.ipAddress || null,
      },
    });
  }

  public static async getSecurityStatus(userId: string, currentAal: "aal1" | "aal2") {
    const [user, factors, events] = await Promise.all([
      prisma.user.findUnique({
        where: { id: userId },
        select: {
          id: true,
          email: true,
          emailVerified: true,
          emailVerifiedAt: true,
        },
      }),
      prisma.totpFactor.findMany({
        where: { userId, status: "VERIFIED" },
        select: {
          id: true,
          friendlyName: true,
          issuer: true,
          status: true,
          verifiedAt: true,
          lastUsedAt: true,
          createdAt: true,
        },
        orderBy: { createdAt: "desc" },
      }),
      prisma.securityAuditEvent.findMany({
        where: { userId },
        select: {
          id: true,
          eventType: true,
          metadata: true,
          createdAt: true,
        },
        orderBy: { createdAt: "desc" },
        take: 15,
      }),
    ]);

    if (!user) {
      throw new AppError(404, "NotFound", "User account not found.");
    }

    return {
      email: user.email,
      emailVerified: user.emailVerified,
      emailVerifiedAt: user.emailVerifiedAt,
      mfaEnabled: factors.length > 0,
      aal: factors.length > 0 ? currentAal : "aal1",
      factors,
      recentEvents: events,
    };
  }

  public static async enrollTotp(params: {
    userId: string;
    email: string;
    friendlyName?: string;
    ipAddress?: string;
  }) {
    const friendlyName = params.friendlyName?.trim() || "Vertex Docs Authenticator";
    const issuer = "JM Vertex Docs";
    const secret = this.generateBase32Secret(20);
    const secretCiphertext = this.encryptSecret(secret);

    // Clean up stale unverified enrollments for this user
    await prisma.totpFactor.deleteMany({
      where: { userId: params.userId, status: "UNVERIFIED" },
    });

    const factor = await prisma.totpFactor.create({
      data: {
        userId: params.userId,
        friendlyName,
        issuer,
        secretCiphertext,
        status: "UNVERIFIED",
      },
      select: {
        id: true,
        friendlyName: true,
        issuer: true,
        status: true,
      },
    });

    await this.recordSecurityEvent({
      userId: params.userId,
      eventType: "MFA_ENROLL_STARTED",
      metadata: { factorId: factor.id, friendlyName },
      ipAddress: params.ipAddress,
    });

    return {
      factorId: factor.id,
      friendlyName: factor.friendlyName,
      issuer: factor.issuer,
      status: factor.status,
      secret,
      otpauthUri: this.buildOtpAuthUri({
        email: params.email,
        secret,
        issuer,
      }),
    };
  }

  public static async verifyTotpEnrollment(params: {
    userId: string;
    factorId: string;
    code: string;
    ipAddress?: string;
  }) {
    const factor = await prisma.totpFactor.findUnique({
      where: { id: params.factorId },
    });

    if (!factor || factor.userId !== params.userId) {
      throw new AppError(404, "NotFound", "Authenticator factor not found.");
    }

    const secret = this.decryptSecret(factor.secretCiphertext);
    const check = this.verifyTotpCode(secret, params.code, factor.lastUsedStep);
    if (!check.valid || check.matchedStep === undefined) {
      throw new AppError(400, "InvalidTotpCode", "Invalid or expired 6-digit authenticator code.");
    }

    const now = new Date();
    const [updated, user] = await Promise.all([
      prisma.totpFactor.update({
        where: { id: factor.id },
        data: {
          status: "VERIFIED",
          verifiedAt: now,
          lastUsedAt: now,
          lastUsedStep: BigInt(check.matchedStep),
        },
        select: {
          id: true,
          friendlyName: true,
          issuer: true,
          status: true,
          verifiedAt: true,
        },
      }),
      prisma.user.findUnique({
        where: { id: params.userId },
        select: { id: true, email: true, role: true },
      }),
    ]);

    await this.recordSecurityEvent({
      userId: params.userId,
      eventType: "MFA_ENROLLED",
      metadata: { factorId: updated.id, friendlyName: updated.friendlyName },
      ipAddress: params.ipAddress,
    });

    const accessToken = user
      ? signAccessToken({
          id: user.id,
          email: user.email,
          role: user.role,
          aal: "aal2",
        })
      : undefined;

    return {
      message: "Authenticator enabled successfully.",
      verified: true,
      aal: "aal2",
      factor: updated,
      ...(accessToken ? { accessToken } : {}),
    };
  }

  public static async verifyTotpLogin(params: {
    mfaChallengeToken: string;
    code: string;
    ipAddress?: string;
    userAgent?: string;
  }) {
    let challenge: { sub: string; email: string; purpose: string };
    try {
      challenge = verifyMfaChallengeToken(params.mfaChallengeToken);
    } catch {
      throw new AppError(401, "ExpiredMfaChallenge", "MFA challenge expired. Please sign in again.");
    }

    const [user, factors] = await Promise.all([
      prisma.user.findUnique({
        where: { id: challenge.sub },
        select: {
          id: true,
          email: true,
          fullName: true,
          role: true,
          isActive: true,
          avatarUrl: true,
          preferences: true,
          authProvider: true,
          passwordHash: true,
          googleId: true,
          storagePlan: true,
          subscriptionStatus: true,
          subscriptionExpiresAt: true,
          useCustomPermissions: true,
          customPermissions: true,
        },
      }),
      prisma.totpFactor.findMany({
        where: { userId: challenge.sub, status: "VERIFIED" },
      }),
    ]);

    if (!user || !user.isActive) {
      throw new AppError(401, "Unauthorized", "Account is invalid or deactivated.");
    }
    if (factors.length === 0) {
      throw new AppError(400, "MfaNotConfigured", "No verified authenticator factor found.");
    }

    let matchedFactor: (typeof factors)[number] | null = null;
    let matchedStep: number | undefined;
    for (const f of factors) {
      const secret = this.decryptSecret(f.secretCiphertext);
      const check = this.verifyTotpCode(secret, params.code, f.lastUsedStep);
      if (check.valid && check.matchedStep !== undefined) {
        matchedFactor = f;
        matchedStep = check.matchedStep;
        break;
      }
    }

    if (!matchedFactor || matchedStep === undefined) {
      await this.recordSecurityEvent({
        userId: user.id,
        eventType: "MFA_LOGIN_FAILED",
        metadata: {},
        ipAddress: params.ipAddress,
      });
      throw new AppError(401, "InvalidTotpCode", "Incorrect or expired 6-digit authenticator code.");
    }

    const now = new Date();
    const accessToken = signAccessToken({
      id: user.id,
      email: user.email,
      role: user.role,
      aal: "aal2",
    });
    const rawRefreshToken = generateRefreshTokenString();
    const tokenHash = hashToken(rawRefreshToken);
    const expiresAt = getRefreshTokenExpiresAt();

    await Promise.all([
      prisma.totpFactor.update({
        where: { id: matchedFactor.id },
        data: {
          lastUsedAt: now,
          lastUsedStep: BigInt(matchedStep),
        },
      }),
      prisma.refreshToken.create({
        data: {
          tokenHash,
          userId: user.id,
          expiresAt,
          deviceInfo: "Mobile App (MFA)",
          ipAddress: params.ipAddress || null,
          lastActiveAt: now,
        },
      }),
      prisma.user.update({
        where: { id: user.id },
        data: { lastLoginAt: now },
        select: { id: true },
      }),
      this.recordSecurityEvent({
        userId: user.id,
        eventType: "MFA_LOGIN_VERIFIED",
        metadata: { factorId: matchedFactor.id },
        ipAddress: params.ipAddress,
      }),
    ]);

    const plan = (user.storagePlan || "FREE").toUpperCase();
    const status = (user.subscriptionStatus || "FREE").toUpperCase();
    const isPaidPlan =
      plan === "SUBSCRIPTION" ||
      plan === "PRO_MONTHLY" ||
      plan === "PRO_YEARLY" ||
      status === "ACTIVE";
    const hasPastExpiry =
      user.subscriptionExpiresAt !== null && user.subscriptionExpiresAt < now;
    const isExpired =
      status === "EXPIRED" ||
      hasPastExpiry ||
      (status === "CANCELLED" && (user.subscriptionExpiresAt === null || hasPastExpiry));
    const hasCloudAccess = isPaidPlan && !isExpired && status !== "FREE";
    const adminPermissions = isAdminRole(user.role)
      ? [
          ...resolveEffectivePermissions(
            user.role,
            user.useCustomPermissions,
            user.customPermissions
          ),
        ]
      : undefined;
    const prefs = normalizeUserPreferences(user.preferences);

    return {
      message: "MFA verification successful",
      aal: "aal2",
      accessToken,
      refreshToken: rawRefreshToken,
      user: {
        id: user.id,
        email: user.email,
        fullName: user.fullName,
        phoneNumber: prefs.phoneNumber ?? null,
        role: user.role,
        ...(adminPermissions ? { adminPermissions } : {}),
        authProvider: user.authProvider,
        hasPassword: Boolean(user.passwordHash),
        googleLinked: Boolean(user.googleId),
        avatarUrl: user.avatarUrl,
        storagePlan: user.storagePlan,
        subscriptionStatus: user.subscriptionStatus,
        subscriptionExpiresAt: user.subscriptionExpiresAt,
        hasCloudAccess,
      },
    };
  }

  public static async unenrollTotp(params: {
    userId: string;
    factorId: string;
    password?: string;
    code?: string;
    ipAddress?: string;
  }) {
    const [user, factor] = await Promise.all([
      prisma.user.findUnique({
        where: { id: params.userId },
        select: { id: true, passwordHash: true },
      }),
      prisma.totpFactor.findUnique({
        where: { id: params.factorId },
      }),
    ]);

    if (!user) {
      throw new AppError(404, "NotFound", "User account not found.");
    }
    if (!factor || factor.userId !== params.userId) {
      throw new AppError(404, "NotFound", "Authenticator factor not found.");
    }

    let reauthenticated = false;
    if (params.code && /^\d{6}$/.test(params.code.trim())) {
      const secret = this.decryptSecret(factor.secretCiphertext);
      const check = this.verifyTotpCode(secret, params.code, factor.lastUsedStep);
      if (check.valid) reauthenticated = true;
    }
    if (!reauthenticated && params.password && user.passwordHash) {
      const pwValid = await verifyPassword(params.password, user.passwordHash);
      if (pwValid) reauthenticated = true;
    }

    if (!reauthenticated) {
      throw new AppError(
        401,
        "ReauthenticationRequired",
        "Enter your current password or a valid 6-digit authenticator code to disable 2FA."
      );
    }

    await prisma.totpFactor.delete({
      where: { id: factor.id },
    });

    await this.recordSecurityEvent({
      userId: params.userId,
      eventType: "MFA_UNENROLLED",
      metadata: { factorId: factor.id },
      ipAddress: params.ipAddress,
    });

    return {
      message: "Authenticator removed successfully.",
      mfaEnabled: false,
    };
  }
}
