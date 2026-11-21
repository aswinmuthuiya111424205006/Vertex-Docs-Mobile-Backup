import { Router } from "express";
import { optionalAuth } from "../middlewares/auth.middleware";
import { pdfUpload } from "../middlewares/upload.middleware";
import { TranslationController } from "../controllers/translation.controller";

export const translationRouter = Router();

// Apply optional authentication so both logged-in users and local/guest users can translate
translationRouter.use(optionalAuth);

// 1. POST /api/translation/detect-language
translationRouter.post(
  "/detect-language",
  pdfUpload.single("file"),
  TranslationController.detectLanguage
);

// 2. POST /api/translation/translate-text
translationRouter.post(
  "/translate-text",
  TranslationController.translateText
);

// 3. POST /api/translation/translate-pdf
translationRouter.post(
  "/translate-pdf",
  pdfUpload.single("file"),
  TranslationController.translatePdf
);

// 4. GET /api/translation/languages
translationRouter.get(
  "/languages",
  TranslationController.getLanguages
);

// 5. GET /api/translation/jobs/:jobId
translationRouter.get(
  "/jobs/:jobId",
  TranslationController.getJobStatus
);
