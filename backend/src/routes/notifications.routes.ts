import { Router, Request, Response, NextFunction } from "express";
import { z } from "zod";
import { authenticateToken } from "../middlewares/auth.middleware";
import { validateBody } from "../middlewares/validate.middleware";
import { prisma } from "../lib/prisma";

export const notificationsRouter = Router();

notificationsRouter.use(authenticateToken);

const createTicketSchema = z.object({
  subject: z.string().min(3).max(200),
  category: z.enum(["BILLING", "TECHNICAL", "ACCOUNT", "DOCUMENT_TOOL", "AI_ASSISTANT", "GENERAL"]).optional(),
  priority: z.enum(["LOW", "MEDIUM", "HIGH", "URGENT"]).optional(),
  message: z.string().min(5).max(4000),
});

// Published announcements feed for authenticated mobile/web users
notificationsRouter.get("/announcements", async (_req: Request, res: Response, next: NextFunction) => {
  try {
    const now = new Date();
    const items = await prisma.announcement.findMany({
      where: {
        status: "PUBLISHED",
        OR: [{ expiresAt: null }, { expiresAt: { gt: now } }],
      },
      orderBy: { publishedAt: "desc" },
      take: 25,
      select: {
        id: true,
        title: true,
        message: true,
        category: true,
        severity: true,
        publishedAt: true,
      },
    });
    res.json({ data: { items } });
  } catch (err) {
    next(err);
  }
});

// User support ticket submission & listing
notificationsRouter.get("/support-tickets/my", async (req: Request, res: Response, next: NextFunction) => {
  try {
    const items = await prisma.supportTicket.findMany({
      where: { userId: req.user!.id },
      orderBy: { updatedAt: "desc" },
      include: {
        messages: {
          where: { isInternalNote: false },
          orderBy: { createdAt: "asc" },
        },
      },
    });
    res.json({ data: { items } });
  } catch (err) {
    next(err);
  }
});

notificationsRouter.post(
  "/support-tickets",
  validateBody(createTicketSchema),
  async (req: Request, res: Response, next: NextFunction) => {
    try {
      const ticket = await prisma.supportTicket.create({
        data: {
          userId: req.user!.id,
          userEmail: req.user!.email,
          subject: req.body.subject,
          category: req.body.category || "GENERAL",
          priority: req.body.priority || "MEDIUM",
          status: "OPEN",
          messages: {
            create: {
              senderId: req.user!.id,
              senderRole: "USER",
              message: req.body.message,
              isInternalNote: false,
            },
          },
        },
        include: { messages: true },
      });
      res.status(201).json({ data: ticket });
    } catch (err) {
      next(err);
    }
  }
);

/**
 * GET /api/notifications/user
 * Returns user-specific in-app signature and workflow notifications.
 */
notificationsRouter.get("/user", async (req: Request, res: Response, next: NextFunction) => {
  try {
    const userId = req.user!.id;
    const email = (req.user!.email || "").trim().toLowerCase();
    const notifications = await prisma.userNotification.findMany({
      where: {
        OR: [
          { userId },
          ...(email ? [{ recipientEmail: email }] : []),
        ],
      },
      orderBy: { createdAt: "desc" },
      take: 50,
    });
    res.json({ success: true, data: notifications });
  } catch (err) {
    next(err);
  }
});

/**
 * POST /api/notifications/user/mark-all-read
 */
notificationsRouter.post("/user/mark-all-read", async (req: Request, res: Response, next: NextFunction) => {
  try {
    const userId = req.user!.id;
    const email = (req.user!.email || "").trim().toLowerCase();
    await prisma.userNotification.updateMany({
      where: {
        isRead: false,
        OR: [
          { userId },
          ...(email ? [{ recipientEmail: email }] : []),
        ],
      },
      data: { isRead: true },
    });
    res.json({ success: true });
  } catch (err) {
    next(err);
  }
});

/**
 * PATCH /api/notifications/user/:id/read
 */
notificationsRouter.patch("/user/:id/read", async (req: Request, res: Response, next: NextFunction) => {
  try {
    const userId = req.user!.id;
    const email = (req.user!.email || "").trim().toLowerCase();
    const id = String(req.params.id);
    await prisma.userNotification.updateMany({
      where: {
        id,
        OR: [
          { userId },
          ...(email ? [{ recipientEmail: email }] : []),
        ],
      },
      data: { isRead: true },
    });
    res.json({ success: true });
  } catch (err) {
    next(err);
  }
});
