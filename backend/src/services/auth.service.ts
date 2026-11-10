import crypto from "crypto";
import { prisma } from "../lib/prisma";
import { AppError } from "../errors/app-error";
import { hashPassword, verifyPassword } from "../utils/password";
import {
  signAccessToken,
  generateRefreshTokenString,
  hashToken,
  getRefreshTokenExpiresAt,
} from "../utils/token";
import {
  RegisterInput,
  LoginInput,
  ForgotPasswordInput,
  ResetPasswordInput,
} from "../schemas/auth.schema";
import {
  RegisterResponse,
  LoginResponse,
  AuthTokensResponse,
  SafeUserProfile,
} from "../types/auth.types";
import { EmailService } from "./email.service";

export class AuthService {
  /**
   * Registers a new user with email and hashed password, and establishes initial session tokens.
   */
  public static async register(input: RegisterInput): Promise<RegisterResponse> {
    const existing = await prisma.user.findUnique({
      where: { email: input.email },
      select: { id: true },
    });

    if (existing) {
      throw new AppError(409, "Conflict", "A user with this email already exists");
    }

    const passwordHash = await hashPassword(input.password);

    const user = await prisma.user.create({
      data: {
        email: input.email,
        passwordHash,
        fullName: input.fullName || null,
      },
      select: {
        id: true,
        email: true,
        fullName: true,
        role: true,
        storagePlan: true,
        subscriptionStatus: true,
        subscriptionExpiresAt: true,
        createdAt: true,
      },
    });

    const accessToken = signAccessToken({
      id: user.id,
      email: user.email,
      role: user.role,
    });

    const rawRefreshToken = generateRefreshTokenString();
    const tokenHash = hashToken(rawRefreshToken);
    const expiresAt = getRefreshTokenExpiresAt();

    await prisma.refreshToken.create({
      data: {
        tokenHash,
        userId: user.id,
        expiresAt,
        deviceInfo: "Mobile App",
        lastActiveAt: new Date(),
      },
    });

    const hasCloudAccess =
      (user.storagePlan || "").toUpperCase() === "SUBSCRIPTION" &&
      (user.subscriptionStatus || "").toUpperCase() === "ACTIVE";

    return {
      message: "User registered successfully",
      accessToken,
      refreshToken: rawRefreshToken,
      user: {
        id: user.id,
        email: user.email,
        fullName: user.fullName,
        role: user.role,
        storagePlan: user.storagePlan,
        subscriptionStatus: user.subscriptionStatus,
        hasCloudAccess,
        createdAt: user.createdAt,
      },
    };
  }

  /**
   * Authenticates user credentials and issues an access token + hashed refresh token.
   */
  public static async login(input: LoginInput): Promise<LoginResponse> {
    const user = await prisma.user.findUnique({
      where: { email: input.email },
    });

    if (!user) {
      throw new AppError(
        404,
        "NotFound",
        "No account found with this email. Please register first."
      );
    }

    if (!user.isActive) {
      throw new AppError(
        403,
        "Forbidden",
        "This account has been deactivated. Please contact support."
      );
    }

    const isMatch = await verifyPassword(input.password, user.passwordHash);
    if (!isMatch) {
      throw new AppError(
        401,
        "Unauthorized",
        "Incorrect password. Please try again or reset your password."
      );
    }

    const accessToken = signAccessToken({
      id: user.id,
      email: user.email,
      role: user.role,
    });

    const rawRefreshToken = generateRefreshTokenString();
    const tokenHash = hashToken(rawRefreshToken);
    const expiresAt = getRefreshTokenExpiresAt();

    await prisma.refreshToken.create({
      data: {
        tokenHash,
        userId: user.id,
        expiresAt,
        deviceInfo: input.deviceInfo || "Mobile App",
        ipAddress: input.ipAddress || null,
        lastActiveAt: new Date(),
      },
    });

    const plan = (user.storagePlan || "FREE").toUpperCase();
    const status = (user.subscriptionStatus || "FREE").toUpperCase();
    const isPaidPlan =
      plan === "SUBSCRIPTION" ||
      plan === "PRO_MONTHLY" ||
      plan === "PRO_YEARLY" ||
      status === "ACTIVE";
    const now = new Date();
    const hasPastExpiry = user.subscriptionExpiresAt !== null && user.subscriptionExpiresAt < now;
    const isExpired =
      status === "EXPIRED" ||
      hasPastExpiry ||
      (status === "CANCELLED" && (user.subscriptionExpiresAt === null || hasPastExpiry));
    const hasCloudAccess = isPaidPlan && !isExpired && status !== "FREE";

    return {
      message: "Login successful",
      accessToken,
      refreshToken: rawRefreshToken,
      user: {
        id: user.id,
        email: user.email,
        fullName: user.fullName,
        role: user.role,
        storagePlan: user.storagePlan,
        subscriptionStatus: user.subscriptionStatus,
        hasCloudAccess,
      },
    };
  }

  /**
   * Validates the refresh token, performs atomic rotation, and issues a new token pair.
   */
  public static async refreshToken(rawRefreshToken: string): Promise<AuthTokensResponse> {
    const tokenHash = hashToken(rawRefreshToken);

    const existingToken = await prisma.refreshToken.findUnique({
      where: { tokenHash },
      include: { user: true },
    });

    if (!existingToken) {
      throw new AppError(401, "Unauthorized", "Invalid or expired refresh token");
    }

    // Reuse detection: If a revoked token is used, revoke all tokens for this user family
    if (existingToken.revoked) {
      await prisma.refreshToken.updateMany({
        where: { userId: existingToken.userId },
        data: { revoked: true },
      });
      throw new AppError(401, "Unauthorized", "Refresh token has been revoked");
    }

    if (existingToken.expiresAt < new Date()) {
      throw new AppError(401, "Unauthorized", "Refresh token has expired");
    }

    if (!existingToken.user.isActive) {
      throw new AppError(401, "Unauthorized", "User account is invalid or deactivated");
    }

    const newRawRefreshToken = generateRefreshTokenString();
    const newHash = hashToken(newRawRefreshToken);
    const newExpiresAt = getRefreshTokenExpiresAt();

    const newAccessToken = signAccessToken({
      id: existingToken.user.id,
      email: existingToken.user.email,
      role: existingToken.user.role,
    });

    // Atomic transaction: invalidate old refresh token and create new one
    await prisma.$transaction([
      prisma.refreshToken.update({
        where: { id: existingToken.id },
        data: { revoked: true },
      }),
      prisma.refreshToken.create({
        data: {
          tokenHash: newHash,
          userId: existingToken.userId,
          expiresAt: newExpiresAt,
        },
      }),
    ]);

    return {
      accessToken: newAccessToken,
      refreshToken: newRawRefreshToken,
    };
  }

  /**
   * Revokes the provided refresh token.
   */
  public static async logout(rawRefreshToken: string): Promise<{ message: string }> {
    const tokenHash = hashToken(rawRefreshToken);

    const record = await prisma.refreshToken.findUnique({
      where: { tokenHash },
    });

    if (record && !record.revoked) {
      await prisma.refreshToken.update({
        where: { id: record.id },
        data: { revoked: true },
      });
    }

    return { message: "Logged out successfully" };
  }

  /**
   * Retrieves profile details for the authenticated user without sensitive credentials.
   */
  public static async getCurrentUser(userId: string): Promise<SafeUserProfile> {
    const user = await prisma.user.findUnique({
      where: { id: userId },
      select: {
        id: true,
        email: true,
        fullName: true,
        role: true,
        isActive: true,
        avatarUrl: true,
        preferences: true,
        storagePlan: true,
        subscriptionStatus: true,
        subscriptionExpiresAt: true,
        storageQuotaBytes: true,
        storageUsedBytes: true,
        createdAt: true,
        updatedAt: true,
      },
    });

    if (!user || !user.isActive) {
      throw new AppError(404, "NotFound", "User not found or inactive");
    }

    const plan = (user.storagePlan || "FREE").toUpperCase();
    const status = (user.subscriptionStatus || "FREE").toUpperCase();
    const isPaidPlan =
      plan === "SUBSCRIPTION" ||
      plan === "PRO_MONTHLY" ||
      plan === "PRO_YEARLY" ||
      status === "ACTIVE";
    const now = new Date();
    const hasPastExpiry = user.subscriptionExpiresAt !== null && user.subscriptionExpiresAt < now;
    const isExpired =
      status === "EXPIRED" ||
      hasPastExpiry ||
      (status === "CANCELLED" && (user.subscriptionExpiresAt === null || hasPastExpiry));
    const hasCloudAccess = isPaidPlan && !isExpired && status !== "FREE";

    return {
      id: user.id,
      email: user.email,
      fullName: user.fullName,
      role: user.role,
      isActive: user.isActive,
      avatarUrl: user.avatarUrl,
      preferences: user.preferences,
      storagePlan: user.storagePlan,
      subscriptionStatus: user.subscriptionStatus,
      subscriptionExpiresAt: user.subscriptionExpiresAt,
      storageQuotaBytes: Number(user.storageQuotaBytes),
      storageUsedBytes: Number(user.storageUsedBytes),
      hasCloudAccess,
      createdAt: user.createdAt,
      updatedAt: user.updatedAt,
    };
  }

  /**
   * Verifies current password and updates to new password.
   */
  public static async changePassword(
    userId: string,
    input: { oldPassword: string; newPassword: string }
  ): Promise<{ message: string }> {
    const user = await prisma.user.findUnique({
      where: { id: userId },
    });

    if (!user) {
      throw new AppError(404, "NotFound", "User not found");
    }

    const isMatch = await verifyPassword(input.oldPassword, user.passwordHash);
    if (!isMatch) {
      throw new AppError(400, "BadRequest", "Current password does not match");
    }

    const newPasswordHash = await hashPassword(input.newPassword);

    await prisma.user.update({
      where: { id: userId },
      data: { passwordHash: newPasswordHash },
    });

    return { message: "Password updated successfully" };
  }

  /**
   * Lists active sessions for the user.
   */
  public static async getSessions(
    userId: string,
    rawCurrentRefreshToken?: string
  ): Promise<any[]> {
    const currentHash = rawCurrentRefreshToken ? hashToken(rawCurrentRefreshToken) : null;

    const tokens = await prisma.refreshToken.findMany({
      where: {
        userId,
        revoked: false,
        expiresAt: { gt: new Date() },
      },
      orderBy: { lastActiveAt: "desc" },
    });

    return tokens.map((t) => ({
      id: t.id,
      deviceInfo: t.deviceInfo || "Mobile Device",
      ipAddress: t.ipAddress || "Local",
      createdAt: t.createdAt,
      lastActiveAt: t.lastActiveAt,
      isCurrent: currentHash ? t.tokenHash === currentHash : false,
    }));
  }

  /**
   * Revokes a specific active session.
   */
  public static async revokeSession(
    userId: string,
    sessionId: string
  ): Promise<{ message: string }> {
    const session = await prisma.refreshToken.findFirst({
      where: { id: sessionId, userId },
    });

    if (!session) {
      throw new AppError(404, "NotFound", "Session not found or already expired");
    }

    await prisma.refreshToken.update({
      where: { id: sessionId },
      data: { revoked: true },
    });

    return { message: "Session revoked successfully" };
  }

  /**
   * Revokes all active refresh tokens for the user.
   */
  public static async logoutAll(userId: string): Promise<{ message: string }> {
    await prisma.refreshToken.updateMany({
      where: { userId, revoked: false },
      data: { revoked: true },
    });

    return { message: "All sessions have been revoked successfully" };
  }

  /**
   * Generates and dispatches a single-use password reset code.
   * Secure timing: Never reveals whether an email exists.
   */
  public static async forgotPassword(
    input: ForgotPasswordInput
  ): Promise<{ message: string; emailDelivered: boolean; devCode?: string }> {
    const user = await prisma.user.findUnique({
      where: { email: input.email },
    });

    const genericSuccess = {
      message:
        "If an account with this email address exists, a password reset code has been sent.",
      emailDelivered: false,
    };

    if (!user || !user.isActive) {
      return genericSuccess;
    }

    // Invalidate any previously pending reset tokens for this user
    await prisma.passwordResetToken.updateMany({
      where: { userId: user.id, used: false },
      data: { used: true, usedAt: new Date() },
    });

    // Generate cryptographically secure 6-digit numeric reset code
    const rawCode = crypto.randomInt(100000, 1000000).toString();
    const tokenHash = hashToken(rawCode);
    const expiresAt = new Date(Date.now() + 15 * 60 * 1000); // 15 minutes

    await prisma.passwordResetToken.create({
      data: {
        tokenHash,
        userId: user.id,
        expiresAt,
      },
    });

    const emailResult = await EmailService.sendPasswordResetEmail(user.email, rawCode);

    return {
      message:
        "If an account with this email address exists, a password reset code has been sent.",
      emailDelivered: emailResult.delivered,
      ...(process.env.NODE_ENV !== "production" && !emailResult.delivered
        ? { devCode: rawCode }
        : {}),
    };
  }

  /**
   * Validates reset code, changes password, and revokes all active refresh tokens.
   */
  public static async resetPassword(
    input: ResetPasswordInput
  ): Promise<{ message: string }> {
    const user = await prisma.user.findUnique({
      where: { email: input.email },
    });

    if (!user) {
      throw new AppError(400, "BadRequest", "Invalid reset code or email address.");
    }

    const tokenHash = hashToken(input.token.trim());

    const tokenRecord = await prisma.passwordResetToken.findFirst({
      where: {
        userId: user.id,
        tokenHash,
      },
      orderBy: { createdAt: "desc" },
    });

    if (!tokenRecord) {
      throw new AppError(400, "BadRequest", "Invalid reset code.");
    }

    if (tokenRecord.used) {
      throw new AppError(
        400,
        "BadRequest",
        "This reset code has already been used. Please request a new one."
      );
    }

    if (tokenRecord.expiresAt < new Date()) {
      throw new AppError(
        400,
        "BadRequest",
        "This reset code has expired. Please request a new one."
      );
    }

    const newPasswordHash = await hashPassword(input.newPassword);

    // Atomic transaction: invalidate reset code, revoke all refresh tokens, update password
    await prisma.$transaction([
      prisma.passwordResetToken.update({
        where: { id: tokenRecord.id },
        data: { used: true, usedAt: new Date() },
      }),
      prisma.refreshToken.updateMany({
        where: { userId: user.id, revoked: false },
        data: { revoked: true },
      }),
      prisma.user.update({
        where: { id: user.id },
        data: { passwordHash: newPasswordHash },
      }),
    ]);

    return {
      message: "Password has been reset successfully. Please log in with your new password.",
    };
  }
}
