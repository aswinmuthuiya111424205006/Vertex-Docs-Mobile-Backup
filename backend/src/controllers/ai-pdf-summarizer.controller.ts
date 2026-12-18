import { Request, Response, NextFunction } from "express";
import fs from "fs";
import { AppError } from "../errors/app-error";
import { prisma } from "../lib/prisma";
import { DocumentService } from "../services/document.service";
import { S3Service } from "../services/s3.service";
import {
  PdfSummarizerService,
  SummaryExportFormat,
  SummaryLength,
  SummaryType,
} from "../services/pdf-summarizer.service";

export class AiPdfSummarizerController {
  private static async resolveOptionalFileOrDoc(
    req: Request,
    userId: string
  ): Promise<{ fileBuffer?: Buffer; fileName: string; documentId?: string }> {
    if (req.file) {
      try {
        const fileBuffer = await fs.promises.readFile(req.file.path);
        return {
          fileBuffer,
          fileName: req.file.originalname || "document.pdf",
        };
      } finally {
        await fs.promises.unlink(req.file.path).catch(() => {});
      }
    }

    const documentId =
      typeof req.body?.documentId === "string" && req.body.documentId.trim()
        ? req.body.documentId.trim()
        : undefined;

    if (documentId) {
      const doc = await prisma.document.findFirst({
        where: { id: documentId, userId },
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
        userId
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

    return {
      fileName:
        typeof req.body?.fileName === "string" && req.body.fileName.trim()
          ? req.body.fileName.trim()
          : "document.pdf",
    };
  }

  /**
   * POST /api/ai/pdf/extract
   */
  public static async extract(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      const userId = req.user!.id;
      const { fileBuffer, fileName } =
        await AiPdfSummarizerController.resolveOptionalFileOrDoc(req, userId);

      if (!fileBuffer) {
        throw new AppError(
          400,
          "MissingFile",
          "Either a PDF file upload or a valid documentId is required."
        );
      }

      const password =
        typeof req.body?.password === "string" && req.body.password.length > 0
          ? req.body.password
          : undefined;

      const result = await PdfSummarizerService.extractPdf({
        fileBuffer,
        fileName,
        password,
      });

      res.status(200).json({ success: true, data: result });
    } catch (err) {
      next(err);
    }
  }

  /**
   * POST /api/ai/pdf/summarize
   */
  public static async summarize(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      const userId = req.user!.id;
      const { fileBuffer, fileName, documentId } =
        await AiPdfSummarizerController.resolveOptionalFileOrDoc(req, userId);

      let preExtractedPages: any[] | undefined;
      if (req.body?.pages) {
        if (typeof req.body.pages === "string") {
          try {
            preExtractedPages = JSON.parse(req.body.pages);
          } catch {
            throw new AppError(400, "BadRequest", "Invalid pages JSON payload.");
          }
        } else if (Array.isArray(req.body.pages)) {
          preExtractedPages = req.body.pages;
        }
      }

      const rawLength = String(req.body?.length || "DETAILED").toUpperCase();
      const length: SummaryLength = ["QUICK", "DETAILED", "BULLET"].includes(
        rawLength
      )
        ? (rawLength as SummaryLength)
        : "DETAILED";

      const rawType = String(
        req.body?.summaryType || req.body?.mode || "EXECUTIVE"
      ).toUpperCase();
      const summaryType: SummaryType = ["EXECUTIVE", "CHAPTER", "CUSTOM"].includes(
        rawType
      )
        ? (rawType as SummaryType)
        : "EXECUTIVE";

      const parseBool = (val: any, fallback: boolean) => {
        if (typeof val === "boolean") return val;
        if (typeof val === "string") return val.toLowerCase() !== "false";
        return fallback;
      };

      const result = await PdfSummarizerService.summarizePdf(userId, {
        fileBuffer,
        fileName,
        documentId,
        password:
          typeof req.body?.password === "string" ? req.body.password : undefined,
        preExtractedPages,
        length,
        summaryType,
        customInstruction:
          typeof req.body?.customInstruction === "string"
            ? req.body.customInstruction
            : undefined,
        language:
          typeof req.body?.language === "string"
            ? req.body.language
            : "English",
        includeKeyDefinitions: parseBool(req.body?.includeKeyDefinitions, true),
        includeImportantQuestions: parseBool(
          req.body?.includeImportantQuestions,
          true
        ),
      });

      res.status(200).json({ success: true, data: result });
    } catch (err) {
      next(err);
    }
  }

  /**
   * GET /api/ai/pdf/history
   */
  public static async listHistory(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      const userId = req.user!.id;
      const limit = Number.parseInt(String(req.query.limit || "30"), 10);
      const history = await PdfSummarizerService.listHistory(
        userId,
        Number.isFinite(limit) ? limit : 30
      );
      res.status(200).json({ success: true, data: history });
    } catch (err) {
      next(err);
    }
  }

  /**
   * GET /api/ai/pdf/history/:id
   */
  public static async getHistoryById(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      const userId = req.user!.id;
      const id = String(req.params.id);
      const item = await PdfSummarizerService.getHistoryById(userId, id);
      res.status(200).json({ success: true, data: item });
    } catch (err) {
      next(err);
    }
  }

  /**
   * DELETE /api/ai/pdf/history/:id
   */
  public static async deleteHistory(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      const userId = req.user!.id;
      const id = String(req.params.id);
      const deleted = await prisma.aiJob.deleteMany({
        where: { id, userId, jobType: "SUMMARIZATION" },
      });
      if (deleted.count === 0) {
        throw new AppError(
          404,
          "NotFound",
          "Summary record not found or access denied."
        );
      }
      res.status(200).json({ success: true, message: "Summary deleted." });
    } catch (err) {
      next(err);
    }
  }

  /**
   * POST /api/ai/pdf/ask
   */
  public static async ask(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      const userId = req.user!.id;
      const result = await PdfSummarizerService.askAboutDocument(userId, {
        question: String(req.body?.question || ""),
        jobId:
          typeof req.body?.jobId === "string" ? req.body.jobId : undefined,
        documentTitle:
          typeof req.body?.documentTitle === "string"
            ? req.body.documentTitle
            : undefined,
        pages: Array.isArray(req.body?.pages) ? req.body.pages : undefined,
      });
      res.status(200).json({ success: true, data: result });
    } catch (err) {
      next(err);
    }
  }

  /**
   * POST /api/ai/pdf/export
   */
  public static async exportSummary(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      const rawFormat = String(req.body?.format || "PDF").toUpperCase();
      const format: SummaryExportFormat = ["PDF", "DOCX", "TXT"].includes(
        rawFormat
      )
        ? (rawFormat as SummaryExportFormat)
        : "PDF";

      const documentTitle = String(req.body?.documentTitle || "Document");
      const summaryText = String(req.body?.summaryText || req.body?.summary || "");
      if (!summaryText.trim()) {
        throw new AppError(400, "BadRequest", "summaryText is required for export.");
      }

      const exported = await PdfSummarizerService.exportSummary({
        documentTitle,
        summaryText,
        keyFindings: Array.isArray(req.body?.keyFindings)
          ? req.body.keyFindings.map(String)
          : undefined,
        conclusion:
          typeof req.body?.conclusion === "string"
            ? req.body.conclusion
            : undefined,
        format,
      });

      res.setHeader("Content-Type", exported.mimeType);
      res.setHeader(
        "Content-Disposition",
        `attachment; filename="${exported.fileName}"`
      );
      res.status(200).send(exported.buffer);
    } catch (err) {
      next(err);
    }
  }
}
