import { prisma } from "../lib/prisma";
import { adminEventsBus } from "./admin-events.service";

export const PRESENCE_ONLINE_WINDOW_MS = 90 * 1000; // 90 seconds
const PRESENCE_STALE_DELETE_MS = 24 * 60 * 60 * 1000; // 24 hours

export interface PresenceUserEntry {
  id: string;
  fullName: string | null;
  email: string;
  role: string;
  isActive: boolean;
  status: "ONLINE" | "OFFLINE";
  lastActiveAt: Date | null;
  lastLoginAt: Date | null;
  activeSessionCount: number;
}

export interface PresenceSnapshot {
  serverTime: string;
  onlineWindowSeconds: number;
  onlineCount: number;
  offlineCount: number;
  activeSessionsCount: number;
  statusesByUserId?: Record<string, "ONLINE" | "OFFLINE">;
  onlineUsers: PresenceUserEntry[];
  offlineUsers: PresenceUserEntry[];
  recentAuthEvents: Array<{
    id: string;
    email: string;
    role: string | null;
    eventType: "LOGIN" | "LOGOUT" | "LOGIN_FAILED";
    success: boolean;
    failureReason: string | null;
    createdAt: Date;
  }>;
}

export class PresenceService {
  /**
   * Cleans up expired/stale presence rows without touching active sessions.
   */
  public static async cleanupStalePresence(now = new Date()): Promise<void> {
    try {
      const offlineCutoff = new Date(now.getTime() - PRESENCE_ONLINE_WINDOW_MS);
      const deleteCutoff = new Date(now.getTime() - PRESENCE_STALE_DELETE_MS);

      await prisma.$transaction([
        prisma.userPresence.updateMany({
          where: {
            status: "ONLINE",
            lastSeenAt: { lt: offlineCutoff },
          },
          data: { status: "OFFLINE" },
        }),
        prisma.userPresence.deleteMany({
          where: {
            lastSeenAt: { lt: deleteCutoff },
          },
        }),
      ]);
    } catch {
      // Best-effort cleanup
    }
  }

  /**
   * Records a server-timestamped heartbeat for an authenticated user.
   * Emits a domain event only when transitioning from OFFLINE -> ONLINE.
   */
  public static async recordHeartbeat(
    userId: string,
    options: { skipSessionTouch?: boolean } = {}
  ): Promise<{
    online: boolean;
    serverTime: string;
  }> {
    const now = new Date();
    const onlineCutoff = new Date(now.getTime() - PRESENCE_ONLINE_WINDOW_MS);

    const [existing, latestSession] = await Promise.all([
      prisma.userPresence.findUnique({
        where: { userId },
        select: { status: true, lastSeenAt: true },
      }),
      options.skipSessionTouch
        ? Promise.resolve(null)
        : prisma.refreshToken.findFirst({
            where: {
              userId,
              revoked: false,
              expiresAt: { gt: now },
            },
            orderBy: { lastActiveAt: "desc" },
            select: { id: true, lastActiveAt: true },
          }),
    ]);

    const wasOnline = Boolean(
      existing &&
        existing.status === "ONLINE" &&
        existing.lastSeenAt >= onlineCutoff
    );

    const shouldTouchSession = Boolean(
      !options.skipSessionTouch &&
        latestSession &&
        now.getTime() - latestSession.lastActiveAt.getTime() > 30_000
    );

    await Promise.all([
      prisma.userPresence.upsert({
        where: { userId },
        create: {
          userId,
          status: "ONLINE",
          lastSeenAt: now,
        },
        update: {
          status: "ONLINE",
          lastSeenAt: now,
        },
      }),
      shouldTouchSession && latestSession
        ? prisma.refreshToken.update({
            where: { id: latestSession.id },
            data: { lastActiveAt: now },
          })
        : Promise.resolve(null),
    ]);

    if (!wasOnline) {
      adminEventsBus.emitDomainEvent("PRESENCE_CHANGED");
    }

    return {
      online: true,
      serverTime: now.toISOString(),
    };
  }

  /**
   * Marks a user OFFLINE immediately when they log out or all sessions are revoked.
   */
  public static async markOffline(userId: string): Promise<void> {
    const now = new Date();
    const updated = await prisma.userPresence.updateMany({
      where: { userId, status: "ONLINE" },
      data: { status: "OFFLINE", lastSeenAt: now },
    });

    if (updated.count > 0) {
      adminEventsBus.emitDomainEvent("PRESENCE_CHANGED");
    }
  }

  /**
   * Computes a live, deduplicated online/offline presence snapshot from PostgreSQL.
   * When `userIds` is provided, also computes an exact `statusesByUserId` map for
   * those requested users regardless of pagination or total user count.
   * Never returns password hashes or tokens.
   */
  public static async getPresenceSnapshot(
    limit = 50,
    userIds?: string[]
  ): Promise<PresenceSnapshot> {
    const now = new Date();
    await this.cleanupStalePresence(now);

    const onlineCutoff = new Date(now.getTime() - PRESENCE_ONLINE_WINDOW_MS);
    const requestedIds = Array.from(
      new Set(
        (userIds || [])
          .map((id) => id.trim())
          .filter((id) => id.length > 0)
      )
    ).slice(0, 100);

    const [
      users,
      activeSessionGroups,
      recentLogs,
      totalUsersCount,
      exactOnlineCount,
      requestedUsers,
      requestedSessionGroups,
    ] = await Promise.all([
      prisma.user.findMany({
        select: {
          id: true,
          fullName: true,
          email: true,
          role: true,
          isActive: true,
          lastLoginAt: true,
          userPresence: {
            select: {
              status: true,
              lastSeenAt: true,
            },
          },
        },
        orderBy: [{ lastLoginAt: "desc" }, { createdAt: "desc" }],
        take: Math.max(limit, 100),
      }),
      prisma.refreshToken.groupBy({
        by: ["userId"],
        where: {
          revoked: false,
          expiresAt: { gt: now },
        },
        _count: { _all: true },
      }),
      prisma.adminLoginHistory.findMany({
        select: {
          id: true,
          email: true,
          role: true,
          success: true,
          failureReason: true,
          createdAt: true,
        },
        orderBy: { createdAt: "desc" },
        take: 25,
      }),
      prisma.user.count(),
      prisma.userPresence.count({
        where: {
          status: "ONLINE",
          lastSeenAt: { gte: onlineCutoff },
          user: {
            isActive: true,
            refreshTokens: {
              some: {
                revoked: false,
                expiresAt: { gt: now },
              },
            },
          },
        },
      }),
      requestedIds.length > 0
        ? prisma.user.findMany({
            where: { id: { in: requestedIds } },
            select: {
              id: true,
              isActive: true,
              userPresence: {
                select: {
                  status: true,
                  lastSeenAt: true,
                },
              },
            },
          })
        : Promise.resolve([]),
      requestedIds.length > 0
        ? prisma.refreshToken.groupBy({
            by: ["userId"],
            where: {
              userId: { in: requestedIds },
              revoked: false,
              expiresAt: { gt: now },
            },
            _count: { _all: true },
          })
        : Promise.resolve([]),
    ]);

    const sessionCountMap = new Map<string, number>();
    let activeSessionsCount = 0;
    for (const row of activeSessionGroups) {
      sessionCountMap.set(row.userId, row._count._all);
      activeSessionsCount += row._count._all;
    }

    const onlineUsers: PresenceUserEntry[] = [];
    const offlineUsers: PresenceUserEntry[] = [];

    for (const u of users) {
      const sessionCount = sessionCountMap.get(u.id) || 0;
      const hasRecentHeartbeat = Boolean(
        u.isActive &&
          u.userPresence &&
          u.userPresence.status === "ONLINE" &&
          u.userPresence.lastSeenAt >= onlineCutoff &&
          sessionCount > 0
      );

      const entry: PresenceUserEntry = {
        id: u.id,
        fullName: u.fullName,
        email: u.email,
        role: u.role,
        isActive: u.isActive,
        status: hasRecentHeartbeat ? "ONLINE" : "OFFLINE",
        lastActiveAt: u.userPresence?.lastSeenAt ?? u.lastLoginAt ?? null,
        lastLoginAt: u.lastLoginAt,
        activeSessionCount: sessionCount,
      };

      if (hasRecentHeartbeat) {
        onlineUsers.push(entry);
      } else {
        offlineUsers.push(entry);
      }
    }

    let statusesByUserId: Record<string, "ONLINE" | "OFFLINE"> | undefined;
    if (requestedIds.length > 0) {
      const reqSessionMap = new Map<string, number>();
      for (const row of requestedSessionGroups) {
        reqSessionMap.set(row.userId, row._count._all);
      }
      statusesByUserId = {};
      for (const ru of requestedUsers) {
        const sCount = reqSessionMap.get(ru.id) || 0;
        const isOnline = Boolean(
          ru.isActive &&
            ru.userPresence &&
            ru.userPresence.status === "ONLINE" &&
            ru.userPresence.lastSeenAt >= onlineCutoff &&
            sCount > 0
        );
        statusesByUserId[ru.id] = isOnline ? "ONLINE" : "OFFLINE";
      }
    }

    return {
      serverTime: now.toISOString(),
      onlineWindowSeconds: Math.floor(PRESENCE_ONLINE_WINDOW_MS / 1000),
      onlineCount: exactOnlineCount,
      offlineCount: Math.max(0, totalUsersCount - exactOnlineCount),
      activeSessionsCount,
      ...(statusesByUserId ? { statusesByUserId } : {}),
      onlineUsers: onlineUsers.slice(0, limit),
      offlineUsers: offlineUsers.slice(0, limit),
      recentAuthEvents: recentLogs.map((log) => ({
        id: log.id,
        email: log.email,
        role: log.role,
        eventType:
          log.failureReason === "LOGOUT"
            ? "LOGOUT"
            : log.success
            ? "LOGIN"
            : "LOGIN_FAILED",
        success: log.success,
        failureReason: log.failureReason,
        createdAt: log.createdAt,
      })),
    };
  }
}
