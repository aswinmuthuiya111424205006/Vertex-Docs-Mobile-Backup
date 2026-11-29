import { prisma } from "../lib/prisma";
import { AppError } from "../errors/app-error";
import {
  ADMIN_ROLE_DEFINITIONS,
  ASSIGNABLE_ROLES,
  getPermissionsForRole,
  normalizeAdminRole,
} from "../config/admin-rbac";
import { AdminAuditService } from "./admin-audit.service";
import { S3Service } from "./s3.service";
import { OllamaService } from "./ollama.service";
import { getRazorpayInstance, isRazorpayConfigured } from "../config/razorpay";
import { hashPassword, verifyPassword } from "../utils/password";

export interface AdminActor {
  id: string;
  email: string;
  role: string;
  ipAddress?: string;
  userAgent?: string;
}

function buildDateRange(days?: number, startDate?: string, endDate?: string) {
  const end = endDate ? new Date(endDate) : new Date();
  if (Number.isNaN(end.getTime())) {
    throw new AppError(400, "BadRequest", "Invalid endDate parameter");
  }
  const start = startDate
    ? new Date(startDate)
    : new Date(end.getTime() - Math.max(1, days || 30) * 24 * 60 * 60 * 1000);
  if (Number.isNaN(start.getTime())) {
    throw new AppError(400, "BadRequest", "Invalid startDate parameter");
  }
  return { start, end };
}

function toDayKey(date: Date): string {
  return date.toISOString().slice(0, 10);
}

export class AdminService {
  public static async getDashboardOverview(params: {
    days?: number;
    startDate?: string;
    endDate?: string;
  }) {
    const { start, end } = buildDateRange(params.days, params.startDate, params.endDate);
    const dateFilter = { gte: start, lte: end };

    const [
      totalUsers,
      activeUsers,
      suspendedUsers,
      newRegistrations,
      freeUsers,
      premiumUsers,
      capturedPaymentsAgg,
      successfulPaymentsCount,
      failedPaymentsCount,
      refundedPaymentsCount,
      totalDocuments,
      storageAgg,
      docOpsSuccess,
      docOpsFailed,
      aiJobsCompleted,
      aiJobsFailed,
      aiMessagesCount,
      usageEventsCount,
      recentAuditLogs,
      recentUsers,
      usersInRange,
      paymentsInRange,
      docOpsInRange,
      aiMessagesInRange,
    ] = await Promise.all([
      prisma.user.count(),
      prisma.user.count({ where: { isActive: true } }),
      prisma.user.count({ where: { isActive: false } }),
      prisma.user.count({ where: { createdAt: dateFilter } }),
      prisma.user.count({
        where: {
          OR: [
            { subscriptionStatus: "FREE" },
            { storagePlan: "FREE", subscriptionStatus: { not: "ACTIVE" } },
          ],
        },
      }),
      prisma.user.count({
        where: {
          subscriptionStatus: { in: ["ACTIVE", "SUBSCRIPTION"] },
        },
      }),
      prisma.payment.aggregate({
        where: { status: "CAPTURED", createdAt: dateFilter },
        _sum: { amount: true },
      }),
      prisma.payment.count({ where: { status: "CAPTURED", createdAt: dateFilter } }),
      prisma.payment.count({ where: { status: "FAILED", createdAt: dateFilter } }),
      prisma.payment.count({ where: { status: "REFUNDED", createdAt: dateFilter } }),
      prisma.document.count(),
      prisma.document.aggregate({ _sum: { fileSizeBytes: true } }),
      prisma.documentOperationLog.count({ where: { status: "SUCCESS", createdAt: dateFilter } }),
      prisma.documentOperationLog.count({ where: { status: "FAILED", createdAt: dateFilter } }),
      prisma.aiJob.count({ where: { status: "COMPLETED", createdAt: dateFilter } }),
      prisma.aiJob.count({ where: { status: "FAILED", createdAt: dateFilter } }),
      prisma.aiMessage.count({ where: { createdAt: dateFilter } }),
      prisma.usageEvent.count({ where: { createdAt: dateFilter } }),
      prisma.adminAuditLog.findMany({
        orderBy: { createdAt: "desc" },
        take: 10,
      }),
      prisma.user.findMany({
        orderBy: { createdAt: "desc" },
        take: 8,
        select: {
          id: true,
          email: true,
          fullName: true,
          role: true,
          isActive: true,
          storagePlan: true,
          subscriptionStatus: true,
          storageUsedBytes: true,
          createdAt: true,
          _count: { select: { documents: true } },
        },
      }),
      prisma.user.findMany({
        where: { createdAt: dateFilter },
        select: { createdAt: true },
      }),
      prisma.payment.findMany({
        where: { createdAt: dateFilter },
        select: { createdAt: true, amount: true, status: true },
      }),
      prisma.documentOperationLog.findMany({
        where: { createdAt: dateFilter },
        select: { createdAt: true, status: true },
      }),
      prisma.aiMessage.findMany({
        where: { createdAt: dateFilter },
        select: { createdAt: true },
      }),
    ]);

    // Real-time connectivity checks (never fabricated)
    let dbConnected = false;
    try {
      await prisma.$queryRaw`SELECT 1`;
      dbConnected = true;
    } catch {
      dbConnected = false;
    }

    const s3Status = S3Service.getStatus();
    let ollamaHealth: { isOnline: boolean; status: string; latencyMs?: number } = {
      isOnline: false,
      status: "unknown",
    };
    try {
      const trustedUrl = OllamaService.resolveTrustedBaseUrl();
      const h = await OllamaService.getStatus(trustedUrl);
      ollamaHealth = { isOnline: h.isOnline, status: h.status, latencyMs: h.latencyMs };
    } catch {
      ollamaHealth = { isOnline: false, status: "offline" };
    }

    // Build daily time-series from real DB rows
    const dailyMap = new Map<
      string,
      {
        date: string;
        registrations: number;
        revenueInr: number;
        successfulPayments: number;
        failedPayments: number;
        documentOps: number;
        aiRequests: number;
      }
    >();

    const ensureDay = (day: string) => {
      let entry = dailyMap.get(day);
      if (!entry) {
        entry = {
          date: day,
          registrations: 0,
          revenueInr: 0,
          successfulPayments: 0,
          failedPayments: 0,
          documentOps: 0,
          aiRequests: 0,
        };
        dailyMap.set(day, entry);
      }
      return entry;
    };

    for (const u of usersInRange) {
      ensureDay(toDayKey(u.createdAt)).registrations += 1;
    }
    for (const p of paymentsInRange) {
      const bucket = ensureDay(toDayKey(p.createdAt));
      if (p.status === "CAPTURED") {
        bucket.revenueInr += Math.round((p.amount / 100) * 100) / 100;
        bucket.successfulPayments += 1;
      } else if (p.status === "FAILED") {
        bucket.failedPayments += 1;
      }
    }
    for (const d of docOpsInRange) {
      ensureDay(toDayKey(d.createdAt)).documentOps += 1;
    }
    for (const m of aiMessagesInRange) {
      ensureDay(toDayKey(m.createdAt)).aiRequests += 1;
    }

    const timeSeries = Array.from(dailyMap.values()).sort((a, b) =>
      a.date.localeCompare(b.date)
    );

    const verifiedRevenuePaise = capturedPaymentsAgg._sum.amount || 0;
    const totalStorageBytes = Number(storageAgg._sum.fileSizeBytes || 0);

    return {
      generatedAt: new Date().toISOString(),
      range: { start: start.toISOString(), end: end.toISOString() },
      kpis: {
        totalUsers,
        activeUsers,
        suspendedUsers,
        newRegistrations,
        freeSubscriptions: freeUsers,
        premiumSubscriptions: premiumUsers,
        verifiedRevenuePaise,
        verifiedRevenueInr: verifiedRevenuePaise / 100,
        successfulPayments: successfulPaymentsCount,
        failedPayments: failedPaymentsCount,
        refundedPayments: refundedPaymentsCount,
        totalDocuments,
        totalStorageBytes,
        completedDocumentOps: docOpsSuccess + aiJobsCompleted,
        failedDocumentOps: docOpsFailed + aiJobsFailed,
        aiRequests: aiMessagesCount + usageEventsCount,
      },
      system: {
        backendStatus: "ONLINE",
        databaseStatus: dbConnected ? "ONLINE" : "OFFLINE",
        storageStatus: s3Status.configured ? "CONFIGURED" : "LOCAL_ONLY",
        storageDriver: s3Status.driver,
        aiStatus: ollamaHealth.isOnline ? "ONLINE" : "OFFLINE",
        aiLatencyMs: ollamaHealth.latencyMs ?? null,
        razorpayConfigured: isRazorpayConfigured(),
        uptimeSeconds: Math.floor(process.uptime()),
        nodeVersion: process.version,
      },
      charts: {
        timeSeries,
        subscriptionDistribution: [
          { name: "Free", value: freeUsers },
          { name: "Premium", value: premiumUsers },
        ],
        paymentBreakdown: [
          { name: "Captured", value: successfulPaymentsCount },
          { name: "Failed", value: failedPaymentsCount },
          { name: "Refunded", value: refundedPaymentsCount },
        ],
      },
      recentUsers: recentUsers.map((u) => ({
        id: u.id,
        email: u.email,
        fullName: u.fullName,
        role: u.role,
        isActive: u.isActive,
        storagePlan: u.storagePlan,
        subscriptionStatus: u.subscriptionStatus,
        storageUsedBytes: u.storageUsedBytes.toString(),
        documentsCount: u._count.documents,
        createdAt: u.createdAt,
      })),
      recentActivity: recentAuditLogs,
    };
  }

  public static async listUsers(params: {
    page: number;
    limit: number;
    search?: string;
    role?: string;
    status?: string;
  }) {
    const where: any = {};
    if (params.search && params.search.trim()) {
      const q = params.search.trim();
      where.OR = [
        { email: { contains: q, mode: "insensitive" } },
        { fullName: { contains: q, mode: "insensitive" } },
        { id: { equals: q } },
      ];
    }
    if (params.role && params.role !== "ALL") {
      where.role = params.role.toUpperCase();
    }
    if (params.status === "ACTIVE") {
      where.isActive = true;
    } else if (params.status === "SUSPENDED") {
      where.isActive = false;
    } else if (params.status === "DELETION_REQUESTED") {
      where.deletionRequestedAt = { not: null };
    }

    const skip = (params.page - 1) * params.limit;
    const [total, rows] = await Promise.all([
      prisma.user.count({ where }),
      prisma.user.findMany({
        where,
        orderBy: { createdAt: "desc" },
        skip,
        take: params.limit,
        select: {
          id: true,
          email: true,
          fullName: true,
          role: true,
          isActive: true,
          storagePlan: true,
          subscriptionStatus: true,
          subscriptionExpiresAt: true,
          storageUsedBytes: true,
          storageQuotaBytes: true,
          cloudAiConsent: true,
          suspendedAt: true,
          suspendedReason: true,
          deletionRequestedAt: true,
          lastLoginAt: true,
          createdAt: true,
          _count: { select: { documents: true, payments: true } },
        },
      }),
    ]);

    return {
      items: rows.map((u) => ({
        ...u,
        storageUsedBytes: u.storageUsedBytes.toString(),
        storageQuotaBytes: u.storageQuotaBytes.toString(),
        documentsCount: u._count.documents,
        paymentsCount: u._count.payments,
      })),
      pagination: {
        page: params.page,
        limit: params.limit,
        total,
        totalPages: Math.max(1, Math.ceil(total / params.limit)),
      },
    };
  }

  public static async getUserDetails(userId: string) {
    const user = await prisma.user.findUnique({
      where: { id: userId },
      select: {
        id: true,
        email: true,
        fullName: true,
        role: true,
        isActive: true,
        authProvider: true,
        storagePlan: true,
        subscriptionStatus: true,
        subscriptionStartDate: true,
        subscriptionEndDate: true,
        subscriptionExpiresAt: true,
        storageUsedBytes: true,
        storageQuotaBytes: true,
        cloudAiConsent: true,
        cloudAiConsentAt: true,
        termsAcceptedAt: true,
        privacyNoticeAckAt: true,
        suspendedAt: true,
        suspendedReason: true,
        deletionRequestedAt: true,
        lastLoginAt: true,
        createdAt: true,
        updatedAt: true,
        _count: {
          select: {
            documents: true,
            aiConversations: true,
            aiJobs: true,
            documentOperationLogs: true,
            signatureRequests: true,
            supportTickets: true,
          },
        },
      },
    });

    if (!user) {
      throw new AppError(404, "NotFound", "User not found");
    }

    const [payments, dailyAiUsage, recentOps] = await Promise.all([
      prisma.payment.findMany({
        where: { userId },
        orderBy: { createdAt: "desc" },
        take: 10,
        select: {
          id: true,
          orderId: true,
          paymentId: true,
          amount: true,
          currency: true,
          status: true,
          planName: true,
          createdAt: true,
        },
      }),
      prisma.assistantDailyUsage.findMany({
        where: { userId },
        orderBy: { date: "desc" },
        take: 7,
      }),
      prisma.documentOperationLog.groupBy({
        by: ["operationType", "status"],
        where: { userId },
        _count: { _all: true },
      }),
    ]);

    return {
      user: {
        ...user,
        storageUsedBytes: user.storageUsedBytes.toString(),
        storageQuotaBytes: user.storageQuotaBytes.toString(),
      },
      payments,
      dailyAiUsage,
      operationStats: recentOps.map((o) => ({
        operationType: o.operationType,
        status: o.status,
        count: o._count._all,
      })),
    };
  }

  public static async updateUserStatus(
    actor: AdminActor,
    userId: string,
    input: { isActive: boolean; reason?: string }
  ) {
    if (actor.id === userId && !input.isActive) {
      throw new AppError(400, "BadRequest", "Administrators cannot suspend their own account");
    }

    const target = await prisma.user.findUnique({
      where: { id: userId },
      select: { id: true, email: true, role: true, isActive: true },
    });
    if (!target) {
      throw new AppError(404, "NotFound", "User not found");
    }

    if (normalizeAdminRole(target.role) === "SUPER_ADMIN" && normalizeAdminRole(actor.role) !== "SUPER_ADMIN") {
      throw new AppError(403, "Forbidden", "Only a Super Administrator can modify a Super Administrator");
    }

    const updated = await prisma.user.update({
      where: { id: userId },
      data: {
        isActive: input.isActive,
        suspendedAt: input.isActive ? null : new Date(),
        suspendedReason: input.isActive ? null : input.reason || "Suspended by administrator",
      },
      select: { id: true, email: true, isActive: true, suspendedAt: true, suspendedReason: true },
    });

    await AdminAuditService.log({
      actorId: actor.id,
      actorEmail: actor.email,
      actorRole: actor.role,
      action: input.isActive ? "USER_REACTIVATED" : "USER_SUSPENDED",
      targetType: "USER",
      targetId: userId,
      result: "SUCCESS",
      metadata: { targetEmail: target.email, reason: input.reason || null },
      ipAddress: actor.ipAddress,
      userAgent: actor.userAgent,
    });

    return updated;
  }

  public static async updateUserRole(actor: AdminActor, userId: string, newRole: string) {
    const normalized = newRole.trim().toUpperCase();
    if (!ASSIGNABLE_ROLES.includes(normalized as any)) {
      throw new AppError(400, "BadRequest", `Invalid role: ${newRole}`);
    }

    const target = await prisma.user.findUnique({
      where: { id: userId },
      select: { id: true, email: true, role: true },
    });
    if (!target) {
      throw new AppError(404, "NotFound", "User not found");
    }

    if (actor.id === userId && normalized !== "SUPER_ADMIN") {
      const superAdminCount = await prisma.user.count({
        where: { role: { in: ["SUPER_ADMIN", "MAIN_ADMIN"] }, isActive: true },
      });
      if (superAdminCount <= 1) {
        throw new AppError(400, "BadRequest", "Cannot demote the last active Super Administrator");
      }
    }

    const updated = await prisma.user.update({
      where: { id: userId },
      data: { role: normalized },
      select: { id: true, email: true, role: true },
    });

    await AdminAuditService.log({
      actorId: actor.id,
      actorEmail: actor.email,
      actorRole: actor.role,
      action: "ROLE_CHANGED",
      targetType: "USER",
      targetId: userId,
      result: "SUCCESS",
      metadata: {
        targetEmail: target.email,
        previousRole: target.role,
        newRole: normalized,
      },
      ipAddress: actor.ipAddress,
      userAgent: actor.userAgent,
    });

    return updated;
  }

  public static async handleDeletionRequest(
    actor: AdminActor,
    userId: string,
    action: "APPROVE_DEACTIVATE" | "CLEAR_REQUEST"
  ) {
    const target = await prisma.user.findUnique({
      where: { id: userId },
      select: { id: true, email: true, role: true },
    });
    if (!target) {
      throw new AppError(404, "NotFound", "User not found");
    }
    if (actor.id === userId) {
      throw new AppError(400, "BadRequest", "Cannot process deletion request for your own active admin session");
    }

    const updated = await prisma.user.update({
      where: { id: userId },
      data:
        action === "APPROVE_DEACTIVATE"
          ? {
              isActive: false,
              suspendedAt: new Date(),
              suspendedReason: "Account deactivated per deletion request",
            }
          : { deletionRequestedAt: null },
      select: { id: true, email: true, isActive: true, deletionRequestedAt: true },
    });

    await AdminAuditService.log({
      actorId: actor.id,
      actorEmail: actor.email,
      actorRole: actor.role,
      action: `DELETION_REQUEST_${action}`,
      targetType: "USER",
      targetId: userId,
      result: "SUCCESS",
      metadata: { targetEmail: target.email },
      ipAddress: actor.ipAddress,
      userAgent: actor.userAgent,
    });

    return updated;
  }

  public static async getRolesMatrix() {
    const counts = await prisma.user.groupBy({
      by: ["role"],
      _count: { _all: true },
    });
    return {
      roles: ADMIN_ROLE_DEFINITIONS,
      assignableRoles: ASSIGNABLE_ROLES,
      userCountsByRole: counts.map((c) => ({ role: c.role, count: c._count._all })),
    };
  }

  public static async getSubscriptions(params: {
    page: number;
    limit: number;
    status?: string;
    planId?: string;
  }) {
    const [plans, activeCount, expiredCount, cancelledCount, freeCount] = await Promise.all([
      prisma.subscriptionPlan.findMany({ orderBy: { pricePaise: "asc" } }),
      prisma.user.count({ where: { subscriptionStatus: { in: ["ACTIVE", "SUBSCRIPTION"] } } }),
      prisma.user.count({ where: { subscriptionStatus: "EXPIRED" } }),
      prisma.user.count({ where: { subscriptionStatus: "CANCELLED" } }),
      prisma.user.count({ where: { subscriptionStatus: "FREE" } }),
    ]);

    const txWhere: any = {};
    if (params.status && params.status !== "ALL") {
      txWhere.status = params.status.toUpperCase();
    }
    if (params.planId && params.planId !== "ALL") {
      txWhere.planId = params.planId;
    }

    const skip = (params.page - 1) * params.limit;
    const [total, transactions, subscribedUsers] = await Promise.all([
      prisma.subscriptionTransaction.count({ where: txWhere }),
      prisma.subscriptionTransaction.findMany({
        where: txWhere,
        orderBy: { createdAt: "desc" },
        skip,
        take: params.limit,
        include: {
          user: { select: { id: true, email: true, fullName: true } },
        },
      }),
      prisma.user.findMany({
        where: { subscriptionStatus: { in: ["ACTIVE", "SUBSCRIPTION", "EXPIRED", "CANCELLED"] } },
        orderBy: { updatedAt: "desc" },
        take: 25,
        select: {
          id: true,
          email: true,
          fullName: true,
          storagePlan: true,
          subscriptionStatus: true,
          subscriptionStartDate: true,
          subscriptionEndDate: true,
          subscriptionExpiresAt: true,
        },
      }),
    ]);

    return {
      generatedAt: new Date().toISOString(),
      summary: { activeCount, expiredCount, cancelledCount, freeCount },
      plans: plans.map((p) => ({
        ...p,
        storageQuotaBytes: p.storageQuotaBytes.toString(),
      })),
      subscribedUsers,
      transactions,
      pagination: {
        page: params.page,
        limit: params.limit,
        total,
        totalPages: Math.max(1, Math.ceil(total / params.limit)),
      },
    };
  }

  public static async getPayments(params: {
    page: number;
    limit: number;
    status?: string;
    search?: string;
  }) {
    const where: any = {};
    if (params.status && params.status !== "ALL") {
      where.status = params.status.toUpperCase();
    }
    if (params.search && params.search.trim()) {
      const q = params.search.trim();
      where.OR = [
        { orderId: { contains: q, mode: "insensitive" } },
        { paymentId: { contains: q, mode: "insensitive" } },
        { user: { email: { contains: q, mode: "insensitive" } } },
      ];
    }

    const skip = (params.page - 1) * params.limit;
    const [total, items, capturedAgg, failedCount, refundedCount, disputeCount] =
      await Promise.all([
        prisma.payment.count({ where }),
        prisma.payment.findMany({
          where,
          orderBy: { createdAt: "desc" },
          skip,
          take: params.limit,
          select: {
            id: true,
            orderId: true,
            paymentId: true,
            amount: true,
            currency: true,
            status: true,
            planId: true,
            planName: true,
            billingCycle: true,
            paymentMethod: true,
            errorMessage: true,
            disputePending: true,
            createdAt: true,
            user: { select: { id: true, email: true, fullName: true } },
          },
        }),
        prisma.payment.aggregate({
          where: { status: "CAPTURED" },
          _sum: { amount: true },
          _count: { _all: true },
        }),
        prisma.payment.count({ where: { status: "FAILED" } }),
        prisma.payment.count({ where: { status: "REFUNDED" } }),
        prisma.payment.count({ where: { disputePending: true } }),
      ]);

    return {
      generatedAt: new Date().toISOString(),
      razorpayConfigured: isRazorpayConfigured(),
      summary: {
        totalCapturedPaise: capturedAgg._sum.amount || 0,
        totalCapturedInr: (capturedAgg._sum.amount || 0) / 100,
        capturedCount: capturedAgg._count._all,
        failedCount,
        refundedCount,
        disputeCount,
      },
      items,
      pagination: {
        page: params.page,
        limit: params.limit,
        total,
        totalPages: Math.max(1, Math.ceil(total / params.limit)),
      },
    };
  }

  public static async refundPayment(
    actor: AdminActor,
    paymentRecordId: string,
    input: { amountPaise?: number; reason: string }
  ) {
    const payment = await prisma.payment.findUnique({ where: { id: paymentRecordId } });
    if (!payment) {
      throw new AppError(404, "NotFound", "Payment record not found");
    }
    if (payment.status !== "CAPTURED" || !payment.paymentId) {
      throw new AppError(
        400,
        "BadRequest",
        "Only verified CAPTURED Razorpay payments with a paymentId can be refunded"
      );
    }

    const razorpay = getRazorpayInstance();
    if (!razorpay) {
      throw new AppError(
        503,
        "ServiceUnavailable",
        "Razorpay gateway is not configured on the server"
      );
    }

    const refundAmount = input.amountPaise && input.amountPaise > 0
      ? Math.min(input.amountPaise, payment.amount)
      : payment.amount;

    const refundResp = await razorpay.payments.refund(payment.paymentId, {
      amount: refundAmount,
      notes: {
        reason: input.reason.slice(0, 200),
        adminId: actor.id,
      },
    });

    const updated = await prisma.payment.update({
      where: { id: payment.id },
      data: {
        status: "REFUNDED",
        notes: {
          ...((payment.notes as Record<string, unknown>) || {}),
          refundId: (refundResp as any)?.id || null,
          refundAmount,
          refundReason: input.reason,
          refundedBy: actor.id,
          refundedAt: new Date().toISOString(),
        },
      },
    });

    await AdminAuditService.log({
      actorId: actor.id,
      actorEmail: actor.email,
      actorRole: actor.role,
      action: "PAYMENT_REFUND_INITIATED",
      targetType: "PAYMENT",
      targetId: payment.id,
      result: "SUCCESS",
      metadata: {
        orderId: payment.orderId,
        paymentId: payment.paymentId,
        refundAmount,
        reason: input.reason,
      },
      ipAddress: actor.ipAddress,
      userAgent: actor.userAgent,
    });

    return updated;
  }

  public static async updateOwnEmail(
    actor: AdminActor,
    input: { newEmail: string; currentPassword: string }
  ) {
    const normalizedEmail = input.newEmail.trim().toLowerCase();
    const user = await prisma.user.findUnique({ where: { id: actor.id } });
    if (!user || !user.passwordHash) {
      throw new AppError(404, "NotFound", "Administrator account not found");
    }

    const valid = await verifyPassword(input.currentPassword, user.passwordHash);
    if (!valid) {
      throw new AppError(401, "Unauthorized", "Current password is incorrect");
    }

    const duplicate = await prisma.user.findUnique({ where: { email: normalizedEmail } });
    if (duplicate && duplicate.id !== actor.id) {
      throw new AppError(409, "Conflict", "Email address is already in use");
    }

    const previousEmail = user.email;
    const updated = await prisma.user.update({
      where: { id: actor.id },
      data: { email: normalizedEmail },
      select: { id: true, email: true, fullName: true, role: true },
    });

    await AdminAuditService.log({
      actorId: actor.id,
      actorEmail: normalizedEmail,
      actorRole: actor.role,
      action: "ADMIN_EMAIL_CHANGED",
      targetType: "USER",
      targetId: actor.id,
      result: "SUCCESS",
      metadata: { previousEmail, newEmail: normalizedEmail },
      ipAddress: actor.ipAddress,
      userAgent: actor.userAgent,
    });

    return {
      user: updated,
      adminPermissions: [...getPermissionsForRole(updated.role)],
    };
  }

  public static async updateOwnPassword(
    actor: AdminActor,
    input: { currentPassword: string; newPassword: string }
  ) {
    const user = await prisma.user.findUnique({ where: { id: actor.id } });
    if (!user || !user.passwordHash) {
      throw new AppError(404, "NotFound", "Administrator account not found");
    }

    const valid = await verifyPassword(input.currentPassword, user.passwordHash);
    if (!valid) {
      throw new AppError(401, "Unauthorized", "Current password is incorrect");
    }

    const newHash = await hashPassword(input.newPassword);
    await prisma.$transaction([
      prisma.user.update({
        where: { id: actor.id },
        data: { passwordHash: newHash },
      }),
      prisma.refreshToken.updateMany({
        where: { userId: actor.id, revoked: false },
        data: { revoked: true },
      }),
    ]);

    await AdminAuditService.log({
      actorId: actor.id,
      actorEmail: actor.email,
      actorRole: actor.role,
      action: "ADMIN_PASSWORD_CHANGED",
      targetType: "USER",
      targetId: actor.id,
      result: "SUCCESS",
      metadata: { sessionsRevoked: true },
      ipAddress: actor.ipAddress,
      userAgent: actor.userAgent,
    });

    return { message: "Password updated and active refresh sessions revoked" };
  }
}
