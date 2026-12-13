import crypto from "crypto";
import { Request, Response, NextFunction } from "express";
import fs from "fs";
import { AppError } from "../errors/app-error";
import { SignatureRequestService } from "../services/signature-request.service";
import { renderSignaturePortalHtml } from "../services/signature-portal.html";
import { DocumentService } from "../services/document.service";
import { S3Service } from "../services/s3.service";
import { prisma } from "../lib/prisma";
import { verifyAccessToken } from "../utils/token";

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

      const publicBaseUrl = `${req.protocol}://${req.get("host")}`;
      const input = {
        title: req.body.title || fileName,
        message: req.body.message,
        signingOrder: req.body.signingOrder,
        expiresInDays: req.body.expiresInDays ? parseInt(req.body.expiresInDays, 10) : undefined,
        expiresAt: typeof req.body.expiresAt === "string" ? req.body.expiresAt : undefined,
        documentId: req.body.documentId,
        allowGuestSigning:
          req.body.allowGuestSigning === undefined
            ? true
            : req.body.allowGuestSigning !== "false" && req.body.allowGuestSigning !== false,
        requireOtpVerification:
          req.body.requireOtpVerification === "true" || req.body.requireOtpVerification === true,
        recipients,
        fields,
        sendImmediately: req.body.sendImmediately !== "false" && req.body.sendImmediately !== false,
        publicBaseUrl,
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
      const user = (req as any).user;
      const status = req.query.status as string | undefined;
      const scopeRaw =
        typeof req.query.scope === "string" ? req.query.scope.toLowerCase() : "sent";
      const scope: "sent" | "received" | "all" =
        scopeRaw === "received" || scopeRaw === "all" ? scopeRaw : "sent";

      const requests = await SignatureRequestService.listRequests(
        user.id,
        status,
        scope,
        user.email
      );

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
      const user = (req as any).user;
      const requestId = String(req.params.id);

      const request = await SignatureRequestService.getRequestById(
        user.id,
        requestId,
        user.email
      );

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

      const publicBaseUrl = `${req.protocol}://${req.get("host")}`;
      const result = await SignatureRequestService.sendReminder(
        user.id,
        user.email,
        user.fullName || user.email,
        requestId,
        publicBaseUrl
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
   * GET /api/signature-requests/sign/:token (Public or authenticated recipient)
   */
  public static async getSigningContext(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const token = String(req.params.token);
      const ip = (req.headers["x-forwarded-for"] as string) || req.socket.remoteAddress;
      const ua = req.headers["user-agent"];

      let authenticatedUserEmail: string | undefined;
      const authHeader = req.headers.authorization;
      if (authHeader && authHeader.startsWith("Bearer ")) {
        try {
          const payload = verifyAccessToken(authHeader.substring(7).trim());
          authenticatedUserEmail = payload.email;
        } catch {
          authenticatedUserEmail = undefined;
        }
      }

      const context = await SignatureRequestService.getRecipientSigningContext(token, ip, ua, {
        authenticatedUserEmail,
      });

      if (req.headers.accept?.includes("text/html") && req.query.format !== "json") {
        const nonce = crypto.randomBytes(16).toString("base64");
        res.setHeader(
          "Content-Security-Policy",
          `default-src 'self'; script-src 'self' 'nonce-${nonce}'; style-src 'self' 'nonce-${nonce}'; img-src 'self' data: blob:; frame-src 'self' blob:; frame-ancestors 'self'; object-src 'self';`
        );
        res.setHeader("Content-Type", "text/html; charset=utf-8");
        res.send(renderSignaturePortalHtml(context, token, nonce));
        return;
      }

      res.json({
        success: true,
        data: context,
      });
    } catch (err) {
      next(err);
    }
  }

  /**
   * POST /api/signature-requests/:id/recipients (Authenticated sender)
   */
  public static async addRecipients(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const user = (req as any).user;
      const requestId = String(req.params.id);
      const { recipients, fields } = req.body;
      const publicBaseUrl = `${req.protocol}://${req.get("host")}`;

      const updated = await SignatureRequestService.addRecipients(
        user.id,
        user.email,
        user.fullName || user.email,
        requestId,
        recipients || [],
        fields || [],
        publicBaseUrl
      );

      res.status(201).json({
        success: true,
        data: updated,
      });
    } catch (err) {
      next(err);
    }
  }

  /**
   * POST /api/signature-requests/sign/:token/otp/request (Public)
   */
  public static async requestOtp(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const token = String(req.params.token);
      const ip = (req.headers["x-forwarded-for"] as string) || req.socket.remoteAddress;
      const result = await SignatureRequestService.requestRecipientOtp(token, ip);
      res.json({ success: true, data: result });
    } catch (err) {
      next(err);
    }
  }

  /**
   * POST /api/signature-requests/sign/:token/otp/verify (Public)
   */
  public static async verifyOtp(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const token = String(req.params.token);
      const otpCode = String(req.body?.otpCode || req.body?.otp || "");
      const ip = (req.headers["x-forwarded-for"] as string) || req.socket.remoteAddress;
      const result = await SignatureRequestService.verifyRecipientOtp(token, otpCode, ip);
      res.json({ success: true, data: result });
    } catch (err) {
      next(err);
    }
  }

  /**
   * POST /api/signature-requests/sign/:token (Public or authenticated recipient)
   */
  public static async submitSignature(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const token = String(req.params.token);
      const {
        fieldValues,
        fieldsData,
        signatureData,
        signatureBase64,
        consentAccepted,
        consentText,
      } = req.body || {};
      const ip = (req.headers["x-forwarded-for"] as string) || req.socket.remoteAddress;
      const ua = req.headers["user-agent"];
      const publicBaseUrl = `${req.protocol}://${req.get("host")}`;

      let authenticatedUserEmail: string | undefined;
      const authHeader = req.headers.authorization;
      if (authHeader && authHeader.startsWith("Bearer ")) {
        try {
          const payload = verifyAccessToken(authHeader.substring(7).trim());
          authenticatedUserEmail = payload.email;
        } catch {
          authenticatedUserEmail = undefined;
        }
      }

      const result = await SignatureRequestService.submitRecipientSignature(
        token,
        fieldValues || fieldsData || [],
        signatureData || signatureBase64,
        ip,
        ua,
        {
          consentAccepted: consentAccepted === true,
          consentText: typeof consentText === "string" ? consentText : undefined,
          enforceConsent: true,
          authenticatedUserEmail,
          publicBaseUrl,
        }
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
      const { reason } = req.body || {};
      const ip = (req.headers["x-forwarded-for"] as string) || req.socket.remoteAddress;

      let authenticatedUserEmail: string | undefined;
      const authHeader = req.headers.authorization;
      if (authHeader && authHeader.startsWith("Bearer ")) {
        try {
          const payload = verifyAccessToken(authHeader.substring(7).trim());
          authenticatedUserEmail = payload.email;
        } catch {
          authenticatedUserEmail = undefined;
        }
      }

      const result = await SignatureRequestService.declineRecipientSignature(
        token,
        reason || "No reason specified.",
        ip,
        { authenticatedUserEmail }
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
      const tokenHash = typeof req.query.token === "string" ? req.query.token.trim() : undefined;
      const inline = req.query.inline === "1" || req.query.inline === "true";

      let senderId: string | undefined;
      let authenticatedUserEmail: string | undefined;
      const authHeader = req.headers.authorization;
      if (authHeader && authHeader.startsWith("Bearer ")) {
        try {
          const payload = verifyAccessToken(authHeader.substring(7).trim());
          senderId = payload.sub;
          authenticatedUserEmail = payload.email;
        } catch {
          senderId = undefined;
          authenticatedUserEmail = undefined;
        }
      }

      const fileInfo = await SignatureRequestService.getDocumentFilePath(requestId, type, {
        senderId,
        authenticatedUserEmail,
        tokenHash,
      });

      if (inline) {
        res.setHeader("Content-Type", "application/pdf");
        res.setHeader(
          "Content-Disposition",
          `inline; filename="${fileInfo.fileName.replace(/"/g, "")}"`
        );
        res.sendFile(fileInfo.filePath);
        return;
      }

      res.download(fileInfo.filePath, fileInfo.fileName);
    } catch (err) {
      next(err);
    }
  }
}
