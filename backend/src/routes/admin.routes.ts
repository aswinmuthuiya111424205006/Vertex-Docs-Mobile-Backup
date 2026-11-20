import { Router } from "express";
import { adminController } from "../controllers/admin.controller";
import { authenticateToken } from "../middlewares/auth.middleware";
import { requireAdmin, requireMainAdmin } from "../middlewares/role.middleware";

export const adminRouter = Router();

// All admin routes require valid authentication token
adminRouter.use(authenticateToken);

// Dashboard Overview - requires MAIN_ADMIN or TEAM_ADMIN
adminRouter.get("/dashboard", requireAdmin, (req, res, next) =>
  adminController.getDashboard(req, res, next)
);

// User Management - requires MAIN_ADMIN or TEAM_ADMIN
adminRouter.get("/users", requireAdmin, (req, res, next) =>
  adminController.listUsers(req, res, next)
);

// Toggle User Status (Activate/Deactivate) - requires MAIN_ADMIN or TEAM_ADMIN
adminRouter.patch("/users/:id/status", requireAdmin, (req, res, next) =>
  adminController.updateUserStatus(req, res, next)
);

// Update User Role - strictly requires MAIN_ADMIN
adminRouter.patch("/users/:id/role", requireMainAdmin, (req, res, next) =>
  adminController.updateUserRole(req, res, next)
);

// Security & Signature Audit Logs - requires MAIN_ADMIN or TEAM_ADMIN
adminRouter.get("/audit-logs", requireAdmin, (req, res, next) =>
  adminController.getAuditLogs(req, res, next)
);
