import { Request, Response, NextFunction } from "express";
import fs from "fs";
import { AppError } from "../errors/app-error";
import { SignatureRequestService } from "../services/signature-request.service";
import { DocumentService } from "../services/document.service";
import { S3Service } from "../services/s3.service";
import { prisma } from "../lib/prisma";

export class SignatureRequestController {
  /**
   * POST /api/signature-requests
   */
  public static async createRequest(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const user = (req as any).user;
      const senderId = user.id;
      const senderEmail = user.email;
      const senderName = user.fullName || user.email;

      let fileBuffer: Buffer;
      let fileName: string;

      if (req.file) {
        fileBuffer = await fs.promises.readFile(req.file.path);
        fileName = req.file.originalname;
        await fs.promises.unlink(req.file.path).catch(() => {});
      } else if (req.body.documentId) {
        const downloadInfo = await DocumentService.getDocumentForDownload(req.body.documentId, senderId);
        if (downloadInfo.isS3 && downloadInfo.s3Key) {
          const { stream } = await S3Service.getObjectStream(downloadInfo.s3Key);
          const chunks: Buffer[] = [];
          for await (const chunk of stream) {
            chunks.push(typeof chunk === "string" ? Buffer.from(chunk) : chunk);
          }
          fileBuffer = Buffer.concat(chunks);
        } else if (downloadInfo.absoluteFilePath) {
          fileBuffer = await fs.promises.readFile(downloadInfo.absoluteFilePath);
        } else {
          throw new AppError(404, "FileNotFound", "Document file could not be read.");
        }
        fileName = downloadInfo.document.fileName;
      } else {
        throw new AppError(400, "MissingFile", "Either a PDF file upload or a valid documentId is required.");
      }

      // Parse JSON fields if multipart form data was used
      let recipients = req.body.recipients;
      if (typeof recipients === "string") {
        try {
          recipients = JSON.parse(recipients);
        } catch {
          throw new AppError(400, "InvalidFormat", "recipients must be a valid JSON array.");
        }
      }

      let fields = req.body.fields;
      if (typeof fields === "string") {
        try {
          fields = JSON.parse(fields);
        } catch {
          fields = [];
        }
      }

      const input = {
        title: req.body.title || fileName,
        message: req.body.message,
        signingOrder: req.body.signingOrder,
        expiresInDays: req.body.expiresInDays ? parseInt(req.body.expiresInDays, 10) : undefined,
        documentId: req.body.documentId,
        recipients,
        fields,
        sendImmediately: req.body.sendImmediately !== "false" && req.body.sendImmediately !== false,
      };

      const result = await SignatureRequestService.createRequest(
        senderId,
        senderEmail,
        senderName,
        input,
        fileBuffer,
        fileName
      );

      res.status(201).json({
        success: true,
        data: result,
      });
    } catch (err) {
      next(err);
    }
  }

  /**
   * GET /api/signature-requests
   */
  public static async listRequests(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const userId = (req as any).user.id;
      const status = req.query.status as string | undefined;

      const requests = await SignatureRequestService.listRequests(userId, status);

      res.json({
        success: true,
        data: requests,
      });
    } catch (err) {
      next(err);
    }
  }

  /**
   * GET /api/signature-requests/:id
   */
  public static async getRequestById(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const userId = (req as any).user.id;
      const requestId = String(req.params.id);

      const request = await SignatureRequestService.getRequestById(userId, requestId);

      res.json({
        success: true,
        data: request,
      });
    } catch (err) {
      next(err);
    }
  }

  /**
   * POST /api/signature-requests/:id/cancel
   */
  public static async cancelRequest(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const user = (req as any).user;
      const requestId = String(req.params.id);

      const result = await SignatureRequestService.cancelRequest(
        user.id,
        user.email,
        user.fullName || user.email,
        requestId
      );

      res.json({
        success: true,
        data: result,
      });
    } catch (err) {
      next(err);
    }
  }

  /**
   * POST /api/signature-requests/:id/remind
   */
  public static async sendReminder(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const user = (req as any).user;
      const requestId = String(req.params.id);

      const result = await SignatureRequestService.sendReminder(
        user.id,
        user.email,
        user.fullName || user.email,
        requestId
      );

      res.json({
        success: true,
        data: result,
      });
    } catch (err) {
      next(err);
    }
  }

  /**
   * GET /api/signature-requests/sign/:token (Public)
   */
  public static async getSigningContext(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const token = String(req.params.token);
      const ip = (req.headers["x-forwarded-for"] as string) || req.socket.remoteAddress;
      const ua = req.headers["user-agent"];

      const context = await SignatureRequestService.getRecipientSigningContext(token, ip, ua);

      res.json({
        success: true,
        data: context,
      });
    } catch (err) {
      next(err);
    }
  }

  /**
   * POST /api/signature-requests/sign/:token (Public)
   */
  public static async submitSignature(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const token = String(req.params.token);
      const { fieldValues, signatureData } = req.body;
      const ip = (req.headers["x-forwarded-for"] as string) || req.socket.remoteAddress;
      const ua = req.headers["user-agent"];

      const result = await SignatureRequestService.submitRecipientSignature(
        token,
        fieldValues || [],
        signatureData,
        ip,
        ua
      );

      res.json({
        success: true,
        data: result,
      });
    } catch (err) {
      next(err);
    }
  }

  /**
   * POST /api/signature-requests/sign/:token/decline (Public)
   */
  public static async declineSignature(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const token = String(req.params.token);
      const { reason } = req.body;
      const ip = (req.headers["x-forwarded-for"] as string) || req.socket.remoteAddress;

      const result = await SignatureRequestService.declineRecipientSignature(
        token,
        reason || "No reason specified.",
        ip
      );

      res.json({
        success: true,
        data: result,
      });
    } catch (err) {
      next(err);
    }
  }

  /**
   * GET /api/signature-requests/:id/download
   */
  public static async downloadDocument(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const requestId = String(req.params.id);
      const type = (req.query.type as "original" | "completed") || "completed";

      const fileInfo = await SignatureRequestService.getDocumentFilePath(requestId, type);

      res.download(fileInfo.filePath, fileInfo.fileName);
    } catch (err) {
      next(err);
    }
  }
}
