import { Request, Response, NextFunction } from "express";
import fs from "fs";
import { AppError } from "../errors/app-error";
import {
  PdfIntelligenceService,
  SummaryLength,
  SummaryMode,
  TranslationMode,
} from "../services/pdf-intelligence.service";
import { DocumentService } from "../services/document.service";
import { S3Service } from "../services/s3.service";
import { prisma } from "../lib/prisma";
import { LayoutTranslationService } from "../services/layout-translation.service";
import {
  QuestionExportVariant,
  QuestionGeneratorService,
} from "../services/question-generator.service";

export class PdfAiController {
  /**
   * Helper to resolve file buffer and filename from either multipart upload or cloud documentId.
   */
  private static async resolveFilePayload(
    req: Request,
    userId: string
  ): Promise<{ fileBuffer: Buffer; fileName: string; documentId?: string }> {
    if (req.file) {
      let fileBuffer: Buffer;
      try {
        fileBuffer = await fs.promises.readFile(req.file.path);
      } finally {
        await fs.promises.unlink(req.file.path).catch(() => {});
      }
      return {
        fileBuffer,
        fileName: req.file.originalname,
      };
    }

    const documentId = req.body.documentId;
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

    throw new AppError(
      400,
      "MissingFile",
      "Either a PDF file upload or a valid documentId is required."
    );
  }

  /**
   * POST /api/pdf/ai/summarize
   */
  public static async summarize(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      const userId = (req as any).user?.id;
      const { fileBuffer, fileName, documentId } =
        await PdfAiController.resolveFilePayload(req, userId);

      const rawMode = (req.body.mode || "QUICK").toUpperCase();
      const validModes: SummaryMode[] = [
        "QUICK",
        "DETAILED",
        "BULLET",
        "EXECUTIVE",
        "CHAPTER",
        "CUSTOM",
      ];
      const mode: SummaryMode = validModes.includes(rawMode as SummaryMode)
        ? (rawMode as SummaryMode)
        : "QUICK";

      const rawLength = (req.body.length || "MEDIUM").toUpperCase();
      const validLengths: SummaryLength[] = ["SHORT", "MEDIUM", "LONG"];
      const length: SummaryLength = validLengths.includes(rawLength as SummaryLength)
        ? (rawLength as SummaryLength)
        : "MEDIUM";

      const language =
        typeof req.body.language === "string" && req.body.language.trim()
          ? req.body.language.trim()
          : "en";

      const customInstruction = req.body.customInstruction;
      const ocrText =
        typeof req.body.ocrText === "string" ? req.body.ocrText : undefined;
      const password =
        typeof req.body.password === "string" ? req.body.password : undefined;
      const allowPartial =
        req.body.allowPartial === false || req.body.allowPartial === "false"
          ? false
          : true;

      let pageTexts: Array<{ pageNumber: number; text: string }> | undefined;
      if (typeof req.body.pageTexts === "string" && req.body.pageTexts.trim()) {
        try {
          const parsed = JSON.parse(req.body.pageTexts);
          if (Array.isArray(parsed)) pageTexts = parsed;
        } catch {
          // Ignore malformed pageTexts JSON; normal PDF extraction proceeds
        }
      } else if (Array.isArray(req.body.pageTexts)) {
        pageTexts = req.body.pageTexts;
      }

      const result = await PdfIntelligenceService.summarize(userId, {
        fileBuffer,
        fileName,
        mode,
        length,
        language,
        customInstruction,
        documentId,
        ocrText,
        pageTexts,
        allowPartial,
        password,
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
   * POST /api/ai/pdf/translate-layout & /api/pdf/ai/translate-layout
   * Coordinate-aware layout-preserving PDF translation with Tamil/Indic shaping.
   */
  public static async translateLayout(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      const userId = (req as any).user?.id;
      const { fileBuffer, fileName, documentId } =
        await PdfAiController.resolveFilePayload(req, userId);

      const targetLanguage = req.body.targetLanguage;
      if (!targetLanguage) {
        throw new AppError(
          400,
          "MissingTargetLanguage",
          "targetLanguage parameter is required (e.g. 'Tamil', 'Hindi')."
        );
      }

      const sourceLanguage = req.body.sourceLanguage || "auto";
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

      let ocrBlocks: any[] | undefined;
      if (req.body.ocrBlocks) {
        if (typeof req.body.ocrBlocks === "string") {
          try {
            ocrBlocks = JSON.parse(req.body.ocrBlocks);
          } catch {
            ocrBlocks = undefined;
          }
        } else if (Array.isArray(req.body.ocrBlocks)) {
          ocrBlocks = req.body.ocrBlocks;
        }
      }

      const isRtl =
        String(req.body.isRtl || "").toLowerCase() === "true" ||
        String(targetLanguage).toLowerCase() === "arabic";

      const result = await LayoutTranslationService.translatePdfPreservingLayout(
        userId,
        {
          fileBuffer,
          fileName,
          sourceLanguage,
          targetLanguage,
          selectedPages,
          documentId,
          ocrBlocks,
          isRtl,
        }
      );

      res.status(200).json({ success: true, data: result });
    } catch (err) {
      next(err);
    }
  }

  /**
   * POST /api/pdf/ai/translate
   */
  public static async translate(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      const userId = (req as any).user?.id;
      const { fileBuffer, fileName, documentId } =
        await PdfAiController.resolveFilePayload(req, userId);

      const targetLanguage = req.body.targetLanguage;
      if (!targetLanguage) {
        throw new AppError(
          400,
          "MissingTargetLanguage",
          "targetLanguage parameter is required (e.g. 'Tamil', 'Spanish', 'Hindi')."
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
   * POST /api/pdf/ai/markdown
   */
  public static async markdown(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      const userId = (req as any).user?.id;
      const { fileBuffer, fileName, documentId } =
        await PdfAiController.resolveFilePayload(req, userId);

      const includePageBreaks =
        req.body.includePageBreaks === true ||
        req.body.includePageBreaks === "true";
      const detectTables =
        req.body.detectTables !== false &&
        req.body.detectTables !== "false";

      const result = await PdfIntelligenceService.convertToMarkdown(userId, {
        fileBuffer,
        fileName,
        includePageBreaks,
        detectTables,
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
   * GET /api/pdf/ai/history
   */
  public static async listHistory(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      const userId = (req as any).user?.id;
      const filterType = req.query.type as string | undefined;

      const history = await PdfIntelligenceService.listHistory(
        userId,
        filterType
      );

      res.status(200).json({
        success: true,
        data: history,
      });
    } catch (err) {
      next(err);
    }
  }

  /**
   * DELETE /api/pdf/ai/history/:id
   */
  public static async deleteHistory(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      const userId = (req as any).user?.id;
      const historyId = String(req.params.id);

      const result = await PdfIntelligenceService.deleteHistory(
        userId,
        historyId
      );

      res.status(200).json({
        success: true,
        data: result,
      });
    } catch (err) {
      next(err);
    }
  }

  /**
   * GET /api/pdf/ai/jobs/:jobId
   */
  public static async getJob(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      const userId = (req as any).user?.id;
      const jobId = String(req.params.jobId);

      const job = await prisma.aiJob.findFirst({
        where: { id: jobId, userId },
      });

      if (!job) {
        throw new AppError(404, "JobNotFound", "AI job not found.");
      }

      res.status(200).json({
        success: true,
        data: job,
      });
    } catch (err) {
      next(err);
    }
  }

  /**
   * POST /api/ai/pdf/questions & POST /api/pdf/ai/questions (Tool 72)
   */
  public static async generateQuestions(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      const userId = (req as any).user?.id;
      let fileBuffer: Buffer | undefined;
      let fileName =
        typeof req.body?.fileName === "string" && req.body.fileName.trim()
          ? req.body.fileName.trim()
          : "document.pdf";
      let documentId: string | undefined;

      if (req.file || req.body?.documentId) {
        const resolved = await PdfAiController.resolveFilePayload(req, userId);
        fileBuffer = resolved.fileBuffer;
        fileName = resolved.fileName;
        documentId = resolved.documentId;
      }

      let preExtractedPages: any[] | undefined;
      if (req.body?.pages) {
        if (typeof req.body.pages === "string") {
          try {
            preExtractedPages = JSON.parse(req.body.pages);
          } catch {
            preExtractedPages = undefined;
          }
        } else if (Array.isArray(req.body.pages)) {
          preExtractedPages = req.body.pages;
        }
      }

      let questionTypes = req.body.questionTypes;
      if (typeof questionTypes === "string") {
        try {
          questionTypes = JSON.parse(questionTypes);
        } catch {
          questionTypes = questionTypes
            .split(",")
            .map((s: string) => s.trim().toUpperCase());
        }
      }

      const count = req.body.count ? parseInt(req.body.count, 10) : 5;
      const difficulty = (req.body.difficulty || "MEDIUM").toUpperCase();
      const pageRange = req.body.pageRange;
      const language =
        typeof req.body.language === "string" ? req.body.language : "English";
      const topic =
        typeof req.body.topic === "string" ? req.body.topic : undefined;

      const result = await QuestionGeneratorService.generateQuestions(userId, {
        fileBuffer,
        fileName,
        documentId,
        preExtractedPages,
        questionTypes,
        difficulty,
        count,
        language,
        topic,
        pageRange,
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
   * POST /api/ai/pdf/questions/export
   */
  public static async exportQuestions(
    req: Request,
    res: Response,
    next: NextFunction
  ): Promise<void> {
    try {
      const documentTitle = String(req.body?.documentTitle || "Questions");
      const questions = Array.isArray(req.body?.questions)
        ? req.body.questions
        : [];
      if (questions.length === 0) {
        throw new AppError(400, "BadRequest", "questions array is required.");
      }

      const rawFormat = String(req.body?.format || "PDF").toUpperCase();
      const format = rawFormat === "DOCX" ? "DOCX" : "PDF";

      const rawVariant = String(
        req.body?.variant || "WITH_EXPLANATIONS"
      ).toUpperCase();
      const variant: QuestionExportVariant = [
        "WITH_EXPLANATIONS",
        "QUESTIONS_ONLY",
        "ANSWER_KEY_ONLY",
      ].includes(rawVariant)
        ? (rawVariant as QuestionExportVariant)
        : "WITH_EXPLANATIONS";

      const exported = await QuestionGeneratorService.exportQuestions({
        documentTitle,
        questions,
        format,
        variant,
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
