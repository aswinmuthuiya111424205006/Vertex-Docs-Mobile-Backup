import { prisma } from "../lib/prisma";
import { AppError } from "../errors/app-error";
import { UpdateProfileInput } from "../schemas/profile.schema";

const MAX_INLINE_AVATAR_LENGTH = 7_500_000;

export function normalizeUserPreferences(
  existingPrefs?: unknown,
  incomingPrefs?: Record<string, unknown> | null,
  phoneNumberInput?: string | null
): Record<string, any> {
  const existing =
    existingPrefs && typeof existingPrefs === "object" && !Array.isArray(existingPrefs)
      ? ({ ...(existingPrefs as Record<string, any>) } as Record<string, any>)
      : {};
  const incoming =
    incomingPrefs && typeof incomingPrefs === "object" && !Array.isArray(incomingPrefs)
      ? ({ ...incomingPrefs } as Record<string, any>)
      : {};

  const existingNotifs =
    existing.notifications && typeof existing.notifications === "object"
      ? existing.notifications
      : {};
  const incomingNotifs =
    incoming.notifications && typeof incoming.notifications === "object"
      ? incoming.notifications
      : {};

  const merged: Record<string, any> = {
    ...existing,
    ...incoming,
    // Light Mode is permanently enforced across mobile and backend preferences
    theme: "light",
    notifications: {
      push: true,
      email: false,
      ...existingNotifs,
      ...incomingNotifs,
    },
    autoSync:
      typeof incoming.autoSync === "boolean"
        ? incoming.autoSync
        : typeof existing.autoSync === "boolean"
          ? existing.autoSync
          : true,
  };

  if (phoneNumberInput !== undefined) {
    const normalizedPhone = typeof phoneNumberInput === "string" ? phoneNumberInput.trim() : "";
    merged.phoneNumber = normalizedPhone.length > 0 ? normalizedPhone : null;
  } else if (typeof incoming.phoneNumber === "string") {
    const trimmed = incoming.phoneNumber.trim();
    merged.phoneNumber = trimmed.length > 0 ? trimmed : null;
  }

  return merged;
}

function validateAvatarUrl(avatarUrl: string): string {
  const trimmed = avatarUrl.trim();
  if (!trimmed) {
    throw new AppError(400, "BadRequest", "Avatar image payload cannot be empty");
  }
  const isDataUri = /^data:image\/(png|jpeg|jpg|webp);base64,[A-Za-z0-9+/=]+$/i.test(trimmed);
  const isHttpUrl = /^https?:\/\/[^\s]+$/i.test(trimmed);
  if (!isDataUri && !isHttpUrl) {
    throw new AppError(
      400,
      "BadRequest",
      "Avatar must be a valid HTTP(S) image URL or PNG/JPEG/WEBP data URI"
    );
  }
  if (trimmed.length > MAX_INLINE_AVATAR_LENGTH) {
    throw new AppError(400, "BadRequest", "Avatar image exceeds maximum allowed size (5 MB)");
  }
  return trimmed;
}

export class ProfileService {
  /**
   * Retrieves profile details and account metadata.
   */
  public static async getProfile(userId: string) {
    const user = await prisma.user.findUnique({
      where: { id: userId },
      select: {
        id: true,
        email: true,
        fullName: true,
        role: true,
        isActive: true,
        avatarUrl: true,
        authProvider: true,
        googleId: true,
        passwordHash: true,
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
      throw new AppError(404, "NotFound", "User account not found or deactivated");
    }

    const [documentCount, teamCount, signatureCount, workflowCount] = await Promise.all([
      prisma.document.count({ where: { userId } }),
      prisma.teamMember.count({ where: { userId } }),
      prisma.signature.count({ where: { userId } }),
      prisma.workflow.count({ where: { userId } }),
    ]);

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
    const normalizedPreferences = normalizeUserPreferences(user.preferences);

    return {
      id: user.id,
      email: user.email,
      fullName: user.fullName,
      phoneNumber: normalizedPreferences.phoneNumber ?? null,
      role: user.role,
      avatarUrl: user.avatarUrl,
      authProvider: user.authProvider,
      hasPassword: Boolean(user.passwordHash),
      googleLinked: Boolean(user.googleId),
      twoFactorSupported: false,
      preferences: normalizedPreferences,
      storagePlan: user.storagePlan,
      subscriptionStatus: user.subscriptionStatus,
      subscriptionExpiresAt: user.subscriptionExpiresAt,
      storageQuotaBytes: Number(user.storageQuotaBytes),
      storageUsedBytes: Number(user.storageUsedBytes),
      hasCloudAccess,
      documentCount,
      teamCount,
      signatureCount,
      workflowCount,
      createdAt: user.createdAt,
      updatedAt: user.updatedAt,
    };
  }

  /**
   * Updates profile metadata (fullName, phoneNumber, preferences, avatarUrl).
   */
  public static async updateProfile(userId: string, input: UpdateProfileInput) {
    const user = await prisma.user.findUnique({
      where: { id: userId },
      select: {
        id: true,
        isActive: true,
        preferences: true,
        authProvider: true,
        googleId: true,
        passwordHash: true,
      },
    });

    if (!user || !user.isActive) {
      throw new AppError(404, "NotFound", "User not found");
    }

    const sanitizedAvatar =
      input.avatarUrl === undefined
        ? undefined
        : input.avatarUrl === null || input.avatarUrl.trim() === ""
          ? null
          : validateAvatarUrl(input.avatarUrl);

    const shouldUpdatePreferences =
      input.preferences !== undefined || input.phoneNumber !== undefined;
    const nextPreferences = shouldUpdatePreferences
      ? normalizeUserPreferences(user.preferences, input.preferences ?? undefined, input.phoneNumber)
      : normalizeUserPreferences(user.preferences);

    const updated = await prisma.user.update({
      where: { id: userId },
      data: {
        ...(input.fullName !== undefined ? { fullName: input.fullName } : {}),
        ...(sanitizedAvatar !== undefined ? { avatarUrl: sanitizedAvatar } : {}),
        ...(shouldUpdatePreferences ? { preferences: nextPreferences as any } : {}),
      },
      select: {
        id: true,
        email: true,
        fullName: true,
        role: true,
        avatarUrl: true,
        preferences: true,
        updatedAt: true,
      },
    });

    const prefs = normalizeUserPreferences(updated.preferences);
    return {
      ...updated,
      phoneNumber: prefs.phoneNumber ?? null,
      authProvider: user.authProvider,
      hasPassword: Boolean(user.passwordHash),
      googleLinked: Boolean(user.googleId),
      twoFactorSupported: false,
      preferences: prefs,
    };
  }

  /**
   * Updates avatar URL.
   */
  public static async updateAvatar(userId: string, avatarUrl: string) {
    const validatedUrl = validateAvatarUrl(avatarUrl);
    const updated = await prisma.user.update({
      where: { id: userId },
      data: { avatarUrl: validatedUrl },
      select: {
        id: true,
        avatarUrl: true,
      },
    });

    return {
      message: "Avatar updated successfully",
      avatarUrl: updated.avatarUrl,
    };
  }

  /**
   * Returns authenticated user's own login history without exposing secrets.
   */
  public static async getLoginHistory(userId: string, limit = 25) {
    const user = await prisma.user.findUnique({
      where: { id: userId },
      select: { id: true, email: true, isActive: true },
    });

    if (!user || !user.isActive) {
      throw new AppError(404, "NotFound", "User account not found");
    }

    const clampedLimit = Math.min(Math.max(limit, 1), 50);
    const entries = await prisma.adminLoginHistory.findMany({
      where: {
        OR: [{ userId: user.id }, { email: user.email }],
      },
      orderBy: { createdAt: "desc" },
      take: clampedLimit,
      select: {
        id: true,
        success: true,
        failureReason: true,
        ipAddress: true,
        userAgent: true,
        createdAt: true,
      },
    });

    return entries;
  }

  /**
   * Permanently deletes user account and cascaded data.
   */
  public static async deleteAccount(userId: string) {
    const user = await prisma.user.findUnique({
      where: { id: userId },
    });

    if (!user) {
      throw new AppError(404, "NotFound", "User not found");
    }

    await prisma.user.delete({
      where: { id: userId },
    });

    return {
      message: "Account and associated data deleted permanently",
    };
  }
}
