import { Request, Response, NextFunction } from "express";
import { StorageService } from "../services/storage.service";
import { S3Service } from "../services/s3.service";
import { AppError } from "../errors/app-error";

export class StorageController {
  /**
   * GET /api/storage/status
   * Reports cloud storage provider driver (S3 vs local) and configuration status.
   */
  public static async getStatus(_req: Request, res: Response): Promise<void> {
    res.status(200).json(S3Service.getStatus());
  }

  /**
   * GET /api/storage/usage
   * Returns current cloud storage consumption, 100 MiB quota, remaining space and percentage.
   */
  public static async getUsage(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      if (!req.user) {
        throw new AppError(401, "Unauthorized", "User is not authenticated");
      }

      const usage = await StorageService.getUserStorageUsage(req.user.id);

      res.status(200).json(usage);
    } catch (err) {
      next(err);
    }
  }
}
