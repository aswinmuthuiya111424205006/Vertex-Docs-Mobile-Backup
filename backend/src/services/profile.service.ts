import fs from "fs";
import path from "path";
import { prisma } from "../lib/prisma";
import { env } from "../config/environment";
import { S3Service } from "./s3.service";
import { AppError } from "../errors/app-error";
import { UpdateProfileInput } from "../schemas/profile.schema";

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

    const documentCount = await prisma.document.count({
      where: { userId },
    });

    const teamCount = await prisma.teamMember.count({
      where: { userId },
    });

    const signatureCount = await prisma.signature.count({
      where: { userId },
    });

    const workflowCount = await prisma.workflow.count({
      where: { userId },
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
      id: user.id,
      email: user.email,
      fullName: user.fullName,
      role: user.role,
      avatarUrl: user.avatarUrl,
      preferences: user.preferences || {
        theme: "system",
        notifications: { push: true, email: false },
        autoSync: true,
      },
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
   * Updates profile metadata (fullName, preferences, avatarUrl).
   */
  public static async updateProfile(userId: string, input: UpdateProfileInput) {
    const user = await prisma.user.findUnique({
      where: { id: userId },
    });

    if (!user) {
      throw new AppError(404, "NotFound", "User not found");
    }

    const updated = await prisma.user.update({
      where: { id: userId },
      data: {
        ...(input.fullName !== undefined ? { fullName: input.fullName } : {}),
        ...(input.avatarUrl !== undefined ? { avatarUrl: input.avatarUrl } : {}),
        ...(input.preferences !== undefined ? { preferences: input.preferences as any } : {}),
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

    return updated;
  }

  /**
   * Updates avatar URL.
   */
  public static async updateAvatar(userId: string, avatarUrl: string) {
    const updated = await prisma.user.update({
      where: { id: userId },
      data: { avatarUrl },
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
   * Permanently deletes user account, unlinks storage files from disk and S3, and deletes database records.
   */
  public static async deleteAccount(userId: string) {
    const user = await prisma.user.findUnique({
      where: { id: userId },
    });

    if (!user) {
      throw new AppError(404, "NotFound", "User not found");
    }

    // 1. Query all documents owned by user to clean up physical storage files
    const documents = await prisma.document.findMany({
      where: { userId },
      select: { id: true, storagePath: true, storageKey: true },
    });

    const userStorageDir = path.resolve(env.STORAGE_LOCAL_PATH, "documents", userId);
    const baseStoragePath = path.resolve(env.STORAGE_LOCAL_PATH);

    for (const doc of documents) {
      try {
        if (doc.storagePath && doc.storagePath.startsWith("s3://")) {
          const parts = doc.storagePath.replace(/^s3:\/\//, "").split("/");
          parts.shift(); // remove bucket
          const s3Key = parts.join("/");
          // Validate that the key strictly belongs to this user before deletion
          if (s3Key.startsWith(`users/${userId}/`) && S3Service.isConfigured()) {
            await S3Service.deleteObject(s3Key);
          }
        } else if (doc.storagePath && fs.existsSync(doc.storagePath)) {
          // Verify that file is strictly within this user's storage directory to prevent deleting other users' files
          const resolvedPath = path.resolve(doc.storagePath);
          if (resolvedPath.startsWith(userStorageDir)) {
            await fs.promises.unlink(resolvedPath);
          } else {
            console.warn(`[ProfileService] Refusing to delete file outside user directory: ${resolvedPath}`);
          }
        }
      } catch (fileErr) {
        console.warn(`[ProfileService] Could not remove storage file for document ${doc.id}:`, fileErr);
      }
    }

    // 2. Clean up user's entire local document directory if it exists
    try {
      if (userStorageDir.startsWith(baseStoragePath) && fs.existsSync(userStorageDir)) {
        await fs.promises.rm(userStorageDir, { recursive: true, force: true });
      }
    } catch (dirErr) {
      console.warn(`[ProfileService] Could not remove user directory for ${userId}:`, dirErr);
    }

    // 3. Delete database user record (Prisma onDelete: Cascade removes linked tokens, documents, etc.)
    await prisma.user.delete({
      where: { id: userId },
    });

    return {
      message: "Account and associated data deleted permanently",
    };
  }
}
