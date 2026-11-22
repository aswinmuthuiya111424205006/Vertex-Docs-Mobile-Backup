import { Router } from "express";
import { optionalAuth, authenticateToken } from "../middlewares/auth.middleware";
import { requireCloudAiConsent } from "../middlewares/cloud-ai-consent.middleware";
import { pdfUpload } from "../middlewares/upload.middleware";
import { TranslationController } from "../controllers/translation.controller";

export const translationRouter = Router();

// 1. POST /api/translation/detect-language (deterministic script analysis, guest-friendly)
translationRouter.post(
  "/detect-language",
  optionalAuth,
  pdfUpload.single("file"),
  TranslationController.detectLanguage
);

// 2. POST /api/translation/translate-text (strictly requires authentication and Cloud AI consent)
translationRouter.post(
  "/translate-text",
  authenticateToken,
  requireCloudAiConsent,
  TranslationController.translateText
);

// 3. POST /api/translation/translate-pdf (strictly requires authentication and Cloud AI consent)
translationRouter.post(
  "/translate-pdf",
  authenticateToken,
  requireCloudAiConsent,
  pdfUpload.single("file"),
  TranslationController.translatePdf
);

// 4. GET /api/translation/languages (public language catalog)
translationRouter.get(
  "/languages",
  optionalAuth,
  TranslationController.getLanguages
);

// 5. GET /api/translation/jobs/:jobId
translationRouter.get(
  "/jobs/:jobId",
  optionalAuth,
  TranslationController.getJobStatus
);
