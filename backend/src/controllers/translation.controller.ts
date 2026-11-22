import { Request, Response, NextFunction } from "express";
import fs from "fs";
import { AppError } from "../errors/app-error";
import {
  PdfIntelligenceService,
  TranslationMode,
  SUPPORTED_LANGUAGES_META,
} from "../services/pdf-intelligence.service";
import { DocumentService } from "../services/document.service";
import { S3Service } from "../services/s3.service";
import { prisma } from "../lib/prisma";

export class TranslationController {
  /**
   * Helper to resolve file buffer and filename from either multipart upload or cloud documentId.
   */
  private static async resolveFilePayload(
    req: Request,
    userId: string
  ): Promise<{ fileBuffer: Buffer; fileName: string; documentId?: string }> {
    if (req.file) {
      const fileBuffer = await fs.promises.readFile(req.file.path);
      await fs.promises.unlink(req.file.path).catch(() => {});
      return {
        fileBuffer,
        fileName: req.file.originalname,
      };
    }

    const documentId = req.body.documentId;
    if (documentId) {
      if (!req.user || userId === "guest-local-user" || req.user.id === "guest-local-user") {
        throw new AppError(
          401,
          "Unauthorized",
          "Authentication required to access saved cloud documents. Please sign in or upload a file directly."
        );
      }

      const doc = await prisma.document.findFirst({
        where: { id: documentId, userId: req.user.id },
      });
      if (!doc) {
        throw new AppError(
          404,
          "DocumentNotFound",
          "The specified cloud document was not found or access was denied."
        );
      }

      const downloadInfo = await DocumentService.getDocumentForDownload(
        documentId,
        req.user.id
      );
      let fileBuffer: Buffer;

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
        throw new AppError(
          404,
          "FileNotFound",
          "Document file could not be located on storage."
        );
      }

      return {
        fileBuffer,
        fileName: doc.fileName || doc.title,
        documentId,
      };
    }

    throw new AppError(
      400,
      "MissingFile",
      "Either a PDF file upload or a valid documentId is required."
    );
  }

  /**
   * POST /api/translation/detect-language
   * Detects the language of input text or uploaded document.
   */
  public static async detectLanguage(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      let text = req.body.text as string | undefined;

      if ((!text || text.trim().length === 0) && req.file) {
        const fileBuffer = await fs.promises.readFile(req.file.path);
        await fs.promises.unlink(req.file.path).catch(() => {});
        const extracted = await PdfIntelligenceService.extractDocumentContent(
          fileBuffer,
          req.file.originalname
        );
        text = extracted.fullText;
      }

      if (!text || text.trim().length === 0) {
        throw new AppError(400, "MissingText", "Text or document is required for language detection.");
      }

      const detection = PdfIntelligenceService.detectLanguage(text);

      res.status(200).json({
        success: true,
        data: detection,
      });
    } catch (err) {
      next(err);
    }
  }

  /**
   * POST /api/translation/translate-text
   * Fast translation of raw text excerpts or paragraphs.
   */
  public static async translateText(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      const userId = (req as any).user?.id || "guest-local-user";
      const { text, targetLanguage, sourceLanguage = "auto", mode = "FULL" } = req.body;

      if (!text || typeof text !== "string" || text.trim().length === 0) {
        throw new AppError(400, "MissingText", "Text parameter is required.");
      }

      if (!targetLanguage) {
        throw new AppError(400, "MissingTargetLanguage", "targetLanguage is required (e.g. 'Tamil', 'Hindi', 'Arabic').");
      }

      // Wrap text in minimal pseudo-PDF or route to intelligence service
      const dummyBuffer = Buffer.from(
        `%PDF-1.4\n1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n3 0 obj\n<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>\nendobj\n4 0 obj\n<< /Length 0 >>\nstream\nendstream\nendobj\nxref\n0 5\n0000000000 65535 f \n0000000009 00000 n \n0000000058 00000 n \n0000000115 00000 n \n0000000187 00000 n \ntrailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n236\n%%EOF`
      );

      const result = await PdfIntelligenceService.translate(userId, {
        fileBuffer: dummyBuffer,
        fileName: "text_translation.txt",
        sourceLanguage,
        targetLanguage,
        mode: "SELECTED_TEXT",
        selectedText: text.trim(),
      });

      res.status(200).json({
        success: true,
        data: result,
      });
    } catch (err) {
      next(err);
    }
  }

  /**
   * POST /api/translation/translate-pdf
   * Full document translation supporting all 6 modes without requiring a Cloud Vault subscription.
   */
  public static async translatePdf(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      const userId = (req as any).user?.id || "guest-local-user";
      const { fileBuffer, fileName, documentId } =
        await TranslationController.resolveFilePayload(req, userId);

      const targetLanguage = req.body.targetLanguage;
      if (!targetLanguage) {
        throw new AppError(
          400,
          "MissingTargetLanguage",
          "targetLanguage parameter is required (e.g. 'Tamil', 'Hindi', 'Arabic', 'French')."
        );
      }

      const sourceLanguage = req.body.sourceLanguage || "auto";

      const rawMode = (req.body.mode || "FULL").toUpperCase();
      const validModes: TranslationMode[] = [
        "FULL",
        "SELECTED_PAGES",
        "SELECTED_TEXT",
        "SECTION",
        "SIDE_BY_SIDE",
        "SIMPLIFIED",
      ];
      const mode: TranslationMode = validModes.includes(rawMode as TranslationMode)
        ? (rawMode as TranslationMode)
        : "FULL";

      let selectedPages: number[] | undefined;
      if (req.body.selectedPages) {
        if (Array.isArray(req.body.selectedPages)) {
          selectedPages = req.body.selectedPages.map((p: any) => Number(p));
        } else if (typeof req.body.selectedPages === "string") {
          selectedPages = req.body.selectedPages
            .split(",")
            .map((s: string) => Number(s.trim()))
            .filter((n: number) => !isNaN(n));
        }
      }

      const selectedText = req.body.selectedText;

      const result = await PdfIntelligenceService.translate(userId, {
        fileBuffer,
        fileName,
        sourceLanguage,
        targetLanguage,
        mode,
        selectedPages,
        selectedText,
        documentId,
      });

      res.status(200).json({
        success: true,
        data: result,
      });
    } catch (err) {
      next(err);
    }
  }

  /**
   * GET /api/translation/languages
   * Returns list of all 10+ supported languages with native names and RTL indicators.
   */
  public static async getLanguages(
    _req: Request,
    res: Response
  ): Promise<void> {
    res.status(200).json({
      success: true,
      data: SUPPORTED_LANGUAGES_META,
    });
  }

  /**
   * GET /api/translation/jobs/:jobId
   * Checks the progress or result of an asynchronous translation job.
   */
  public static async getJobStatus(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      const jobId = Array.isArray(req.params.jobId) ? req.params.jobId[0] : req.params.jobId;
      if (!jobId) {
        throw new AppError(400, "MissingJobId", "Job ID is required.");
      }
      const job = await prisma.aiJob.findUnique({
        where: { id: jobId },
      });

      if (!job) {
        throw new AppError(404, "JobNotFound", "Translation job was not found.");
      }

      const effectiveUserId = req.user?.id || "guest-local-user";
      if (job.userId !== effectiveUserId) {
        throw new AppError(
          403,
          "Forbidden",
          "You do not have permission to view this translation job."
        );
      }

      res.status(200).json({
        success: true,
        data: {
          id: job.id,
          status: job.status,
          progress: job.progress,
          metadata: job.metadata,
          createdAt: job.createdAt,
          updatedAt: job.updatedAt,
        },
      });
    } catch (err) {
      next(err);
    }
  }
}
