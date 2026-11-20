import { prisma } from "../lib/prisma";

export interface DashboardStats {
  totalUsers: number;
  activeUsers: number;
  deactivatedUsers: number;
  planBreakdown: {
    free: number;
    pro: number;
    enterprise: number;
  };
  totalDocuments: number;
  totalStorageBytes: string;
  totalAuditLogs: number;
  system: {
    nodeVersion: string;
    uptimeSeconds: number;
    databaseStatus: string;
    timestamp: string;
  };
  recentUsers: Array<{
    id: string;
    email: string;
    fullName: string | null;
    role: string;
    isActive: boolean;
    storagePlan: string;
    createdAt: Date;
  }>;
}

export class AdminService {
  async getDashboardStats(): Promise<DashboardStats> {
    const [
      totalUsers,
      activeUsers,
      freeUsers,
      proUsers,
      enterpriseUsers,
      totalDocuments,
      storageAggregate,
      totalAuditLogs,
      recentUsers,
    ] = await Promise.all([
      prisma.user.count(),
      prisma.user.count({ where: { isActive: true } }),
      prisma.user.count({ where: { storagePlan: "FREE" } }),
      prisma.user.count({ where: { storagePlan: "PRO" } }),
      prisma.user.count({ where: { storagePlan: "ENTERPRISE" } }),
      prisma.document.count(),
      prisma.user.aggregate({
        _sum: {
          storageUsedBytes: true,
        },
      }),
      prisma.signatureAuditLog.count().catch(() => 0),
      prisma.user.findMany({
        take: 5,
        orderBy: { createdAt: "desc" },
        select: {
          id: true,
          email: true,
          fullName: true,
          role: true,
          isActive: true,
          storagePlan: true,
          createdAt: true,
        },
      }),
    ]);

    const totalStorage = storageAggregate._sum.storageUsedBytes || BigInt(0);

    return {
      totalUsers,
      activeUsers,
      deactivatedUsers: totalUsers - activeUsers,
      planBreakdown: {
        free: freeUsers,
        pro: proUsers,
        enterprise: enterpriseUsers,
      },
      totalDocuments,
      totalStorageBytes: totalStorage.toString(),
      totalAuditLogs,
      system: {
        nodeVersion: process.version,
        uptimeSeconds: Math.floor(process.uptime()),
        databaseStatus: "CONNECTED",
        timestamp: new Date().toISOString(),
      },
      recentUsers,
    };
  }

  async listUsers(options: {
    page?: number;
    limit?: number;
    search?: string;
    role?: string;
  }) {
    const page = Math.max(1, options.page || 1);
    const limit = Math.min(100, Math.max(1, options.limit || 20));
    const skip = (page - 1) * limit;

    const where: any = {};
    if (options.search) {
      where.OR = [
        { email: { contains: options.search, mode: "insensitive" } },
        { fullName: { contains: options.search, mode: "insensitive" } },
      ];
    }
    if (options.role) {
      where.role = options.role.toUpperCase();
    }

    const [total, users] = await Promise.all([
      prisma.user.count({ where }),
      prisma.user.findMany({
        where,
        skip,
        take: limit,
        orderBy: { createdAt: "desc" },
        select: {
          id: true,
          email: true,
          fullName: true,
          role: true,
          isActive: true,
          storagePlan: true,
          storageUsedBytes: true,
          storageQuotaBytes: true,
          createdAt: true,
          updatedAt: true,
          _count: {
            select: {
              documents: true,
            },
          },
        },
      }),
    ]);

    return {
      users: users.map((u) => ({
        ...u,
        storageUsedBytes: u.storageUsedBytes.toString(),
        storageQuotaBytes: u.storageQuotaBytes.toString(),
        documentsCount: u._count.documents,
      })),
      pagination: {
        total,
        page,
        limit,
        totalPages: Math.ceil(total / limit),
      },
    };
  }

  async updateUserStatus(userId: string, isActive: boolean) {
    const updated = await prisma.user.update({
      where: { id: userId },
      data: { isActive },
      select: {
        id: true,
        email: true,
        fullName: true,
        role: true,
        isActive: true,
        updatedAt: true,
      },
    });
    return updated;
  }

  async updateUserRole(userId: string, role: string) {
    const validRoles = ["MAIN_ADMIN", "TEAM_ADMIN", "USER", "ADMIN"];
    const normalizedRole = role.toUpperCase();
    if (!validRoles.includes(normalizedRole)) {
      throw new Error(`Invalid role: ${role}. Valid roles are: ${validRoles.join(", ")}`);
    }

    const updated = await prisma.user.update({
      where: { id: userId },
      data: { role: normalizedRole },
      select: {
        id: true,
        email: true,
        fullName: true,
        role: true,
        updatedAt: true,
      },
    });
    return updated;
  }

  async getAuditLogs(limit: number = 50) {
    const logs = await prisma.signatureAuditLog.findMany({
      take: Math.min(100, Math.max(1, limit)),
      orderBy: { timestamp: "desc" },
      select: {
        id: true,
        requestId: true,
        action: true,
        actorEmail: true,
        actorName: true,
        details: true,
        ipAddress: true,
        timestamp: true,
      },
    });
    return logs;
  }
}

export const adminService = new AdminService();
