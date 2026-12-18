import { Request, Response, NextFunction } from "express";
import { DocumentService } from "../services/document.service";
import { DocumentPermissionService } from "../services/document-permission.service";
import { S3Service } from "../services/s3.service";
import { AppError } from "../errors/app-error";

export class DocumentController {
  /**
   * POST /api/documents/upload
   * Uploads a single document to cloud storage with quota verification.
   */
  public static async upload(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      if (!req.user) {
        throw new AppError(401, "Unauthorized", "User is not authenticated");
      }

      const file = req.file;
      if (!file) {
        throw new AppError(400, "BadRequest", "No file uploaded. Please attach a file under 'file' key.");
      }

      const title = typeof req.body.title === "string" ? req.body.title : undefined;
      const description = typeof req.body.description === "string" ? req.body.description : undefined;

      const document = await DocumentService.uploadDocument(req.user.id, file, title, description);

      res.status(201).json({
        message: "Document uploaded successfully to cloud vault",
        document: {
          ...document,
          downloadUrl: `/api/documents/${document.id}/download`,
        },
      });
    } catch (err) {
      next(err);
    }
  }

  /**
   * POST /api/documents/merge
   * Merges multiple PDF files uploaded as multipart/form-data.
   */
  public static async merge(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      if (!req.user) {
        throw new AppError(401, "Unauthorized", "User is not authenticated");
      }

      const files = req.files as Express.Multer.File[] | undefined;
      if (!files || files.length === 0) {
        throw new AppError(400, "BadRequest", "No PDF files uploaded for merging.");
      }

      if (files.length < 2) {
        throw new AppError(400, "BadRequest", "At least 2 PDF files are required to merge.");
      }

      const title = typeof req.body.title === "string" ? req.body.title : undefined;

      const result = await DocumentService.mergeDocuments(req.user.id, files, title);

      res.status(201).json({
        message: "PDF documents merged successfully",
        document: {
          ...result.document,
          totalPages: result.totalPages,
          downloadUrl: `/api/documents/${result.document.id}/download`,
        },
      });
    } catch (err) {
      next(err);
    }
  }

  /**
   * GET /api/documents
   * Lists all documents belonging to the authenticated user.
   */
  public static async list(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      if (!req.user) {
        throw new AppError(401, "Unauthorized", "User is not authenticated");
      }

      const rawQuery = typeof req.query.q === "string" ? req.query.q : undefined;
      const documents = await DocumentService.getUserDocuments(
        req.user.id,
        rawQuery
      );

      res.status(200).json({
        documents,
      });
    } catch (err) {
      next(err);
    }
  }

  /**
   * GET /api/documents/:id
   * Retrieves single document metadata for the authenticated user.
   */
  public static async getById(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      if (!req.user) {
        throw new AppError(401, "Unauthorized", "User is not authenticated");
      }

      const id = Array.isArray(req.params.id) ? req.params.id[0] : req.params.id;
      const shareToken =
        typeof req.query.shareToken === "string" ? req.query.shareToken : undefined;
      const document = await DocumentService.getDocumentById(
        id,
        req.user.id,
        shareToken
      );

      res.status(200).json({
        document,
      });
    } catch (err) {
      next(err);
    }
  }

  /**
   * GET /api/documents/:id/download
   * Streams the document file securely with ownership verification from S3 or local storage.
   */
  public static async download(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      if (!req.user) {
        throw new AppError(401, "Unauthorized", "User is not authenticated");
      }

      const id = Array.isArray(req.params.id) ? req.params.id[0] : req.params.id;
      const shareToken =
        typeof req.query.shareToken === "string" ? req.query.shareToken : undefined;
      const result = await DocumentService.getDocumentForDownload(
        id,
        req.user.id,
        shareToken
      );

      res.setHeader("Content-Type", result.document.mimeType || "application/pdf");
      res.setHeader(
        "Content-Disposition",
        `attachment; filename="${encodeURIComponent(result.document.originalName)}"`
      );
      res.setHeader("Content-Length", result.document.fileSizeBytes.toString());

      if (result.isS3 && result.s3Key) {
        const { stream } = await S3Service.getObjectStream(result.s3Key);
        stream.pipe(res);
      } else if (result.absoluteFilePath) {
        res.sendFile(result.absoluteFilePath);
      }
    } catch (err) {
      next(err);
    }
  }

  /**
   * GET /api/documents/:id/presigned-url
   * Generates a temporary presigned download URL for direct private download from S3.
   */
  public static async getPresignedUrl(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      if (!req.user) {
        throw new AppError(401, "Unauthorized", "User is not authenticated");
      }

      const id = Array.isArray(req.params.id) ? req.params.id[0] : req.params.id;
      const shareToken =
        typeof req.query.shareToken === "string" ? req.query.shareToken : undefined;
      const result = await DocumentService.generatePresignedDownloadUrl(
        id,
        req.user.id,
        shareToken
      );

      res.status(200).json(result);
    } catch (err) {
      next(err);
    }
  }

  /**
   * DELETE /api/documents/:id
   * Deletes a document and its storage file.
   */
  public static async delete(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      if (!req.user) {
        throw new AppError(401, "Unauthorized", "User is not authenticated");
      }

      const id = Array.isArray(req.params.id) ? req.params.id[0] : req.params.id;
      await DocumentService.deleteDocument(id, req.user.id);

      res.status(200).json({
        message: "Document deleted successfully",
      });
    } catch (err) {
      next(err);
    }
  }

  /**
   * PUT /api/documents/:id/content
   * Replaces document bytes (requires OWNER or EDITOR permission).
   */
  public static async updateContent(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      if (!req.user) {
        throw new AppError(401, "Unauthorized", "User is not authenticated");
      }
      const id = Array.isArray(req.params.id) ? req.params.id[0] : req.params.id;
      const shareToken =
        typeof req.query.shareToken === "string" ? req.query.shareToken : undefined;
      if (!req.file) {
        throw new AppError(400, "BadRequest", "No file uploaded under 'file' key.");
      }

      const document = await DocumentService.updateDocumentContent(
        id,
        req.user.id,
        req.file,
        shareToken
      );
      res.status(200).json({
        message: "Document updated successfully",
        document,
      });
    } catch (err) {
      next(err);
    }
  }

  /**
   * GET /api/documents/:id/permissions
   */
  public static async getPermissions(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      if (!req.user) {
        throw new AppError(401, "Unauthorized", "User is not authenticated");
      }
      const id = Array.isArray(req.params.id) ? req.params.id[0] : req.params.id;
      const shareToken =
        typeof req.query.shareToken === "string" ? req.query.shareToken : undefined;
      const summary = await DocumentPermissionService.getPermissionsSummary(
        id,
        req.user.id,
        shareToken
      );
      res.status(200).json(summary);
    } catch (err) {
      next(err);
    }
  }

  /**
   * POST /api/documents/:id/permissions
   */
  public static async grantPermission(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      if (!req.user) {
        throw new AppError(401, "Unauthorized", "User is not authenticated");
      }
      const id = Array.isArray(req.params.id) ? req.params.id[0] : req.params.id;
      const email = typeof req.body.email === "string" ? req.body.email : "";
      const role =
        typeof req.body.permissionRole === "string"
          ? req.body.permissionRole
          : typeof req.body.role === "string"
          ? req.body.role
          : "VIEWER";
      const permission = await DocumentPermissionService.grantAccess(
        id,
        req.user.id,
        email,
        role
      );
      res.status(201).json({ permission });
    } catch (err) {
      next(err);
    }
  }

  /**
   * PATCH /api/documents/:id/permissions/:permissionId
   */
  public static async updatePermission(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      if (!req.user) {
        throw new AppError(401, "Unauthorized", "User is not authenticated");
      }
      const id = Array.isArray(req.params.id) ? req.params.id[0] : req.params.id;
      const permissionId = Array.isArray(req.params.permissionId)
        ? req.params.permissionId[0]
        : req.params.permissionId;
      const role =
        typeof req.body.permissionRole === "string"
          ? req.body.permissionRole
          : typeof req.body.role === "string"
          ? req.body.role
          : "VIEWER";
      const permission = await DocumentPermissionService.updatePermission(
        id,
        req.user.id,
        permissionId,
        role
      );
      res.status(200).json({ permission });
    } catch (err) {
      next(err);
    }
  }

  /**
   * DELETE /api/documents/:id/permissions/:permissionId
   */
  public static async revokePermission(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      if (!req.user) {
        throw new AppError(401, "Unauthorized", "User is not authenticated");
      }
      const id = Array.isArray(req.params.id) ? req.params.id[0] : req.params.id;
      const permissionId = Array.isArray(req.params.permissionId)
        ? req.params.permissionId[0]
        : req.params.permissionId;
      await DocumentPermissionService.revokePermission(
        id,
        req.user.id,
        permissionId
      );
      res.status(200).json({ message: "Access revoked" });
    } catch (err) {
      next(err);
    }
  }

  /**
   * PATCH /api/documents/:id/general-access
   */
  public static async updateGeneralAccess(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      if (!req.user) {
        throw new AppError(401, "Unauthorized", "User is not authenticated");
      }
      const id = Array.isArray(req.params.id) ? req.params.id[0] : req.params.id;
      const generalAccess =
        typeof req.body.generalAccess === "string"
          ? req.body.generalAccess
          : "RESTRICTED";
      const linkPermission =
        typeof req.body.linkPermission === "string"
          ? req.body.linkPermission
          : "VIEWER";
      const result = await DocumentPermissionService.updateGeneralAccess(
        id,
        req.user.id,
        generalAccess,
        linkPermission
      );
      res.status(200).json(result);
    } catch (err) {
      next(err);
    }
  }

  /**
   * GET /api/documents/shared/:shareToken
   */
  public static async resolveShareToken(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      if (!req.user) {
        throw new AppError(401, "Unauthorized", "User is not authenticated");
      }
      const shareToken = Array.isArray(req.params.shareToken)
        ? req.params.shareToken[0]
        : req.params.shareToken;
      const result = await DocumentPermissionService.resolveByShareToken(
        shareToken,
        req.user.id
      );
      res.status(200).json(result);
    } catch (err) {
      next(err);
    }
  }
}
