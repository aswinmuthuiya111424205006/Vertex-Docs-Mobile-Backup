import { Request, Response, NextFunction } from "express";
import { adminService } from "../services/admin.service";

export class AdminController {
  async getDashboard(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const stats = await adminService.getDashboardStats();
      res.json({
        success: true,
        data: stats,
      });
    } catch (err) {
      next(err);
    }
  }

  async listUsers(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const page = req.query.page ? parseInt(req.query.page as string, 10) : 1;
      const limit = req.query.limit ? parseInt(req.query.limit as string, 10) : 20;
      const search = req.query.search as string | undefined;
      const role = req.query.role as string | undefined;

      const result = await adminService.listUsers({ page, limit, search, role });
      res.json({
        success: true,
        data: result.users,
        pagination: result.pagination,
      });
    } catch (err) {
      next(err);
    }
  }

  async updateUserStatus(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const id = Array.isArray(req.params.id) ? req.params.id[0] : req.params.id;
      const { isActive } = req.body;

      if (typeof isActive !== "boolean") {
        res.status(400).json({
          error: "ValidationError",
          message: "isActive must be a boolean",
        });
        return;
      }

      // Prevent deactivating own account
      if (req.user?.id === id && !isActive) {
        res.status(400).json({
          error: "ActionNotAllowed",
          message: "You cannot deactivate your own administrative account",
        });
        return;
      }

      const updated = await adminService.updateUserStatus(id, isActive);
      res.json({
        success: true,
        message: `User ${isActive ? "activated" : "deactivated"} successfully`,
        data: updated,
      });
    } catch (err) {
      next(err);
    }
  }

  async updateUserRole(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const id = Array.isArray(req.params.id) ? req.params.id[0] : req.params.id;
      const { role } = req.body;

      if (!role || typeof role !== "string") {
        res.status(400).json({
          error: "ValidationError",
          message: "role is required and must be a string",
        });
        return;
      }

      // Prevent demoting own MAIN_ADMIN role
      if (req.user?.id === id && role.toUpperCase() !== "MAIN_ADMIN") {
        res.status(400).json({
          error: "ActionNotAllowed",
          message: "You cannot change your own MAIN_ADMIN role",
        });
        return;
      }

      const updated = await adminService.updateUserRole(id, role);
      res.json({
        success: true,
        message: `User role updated to ${role} successfully`,
        data: updated,
      });
    } catch (err) {
      next(err);
    }
  }

  async getAuditLogs(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const limit = req.query.limit ? parseInt(req.query.limit as string, 10) : 50;
      const logs = await adminService.getAuditLogs(limit);
      res.json({
        success: true,
        data: logs,
      });
    } catch (err) {
      next(err);
    }
  }
}

export const adminController = new AdminController();
