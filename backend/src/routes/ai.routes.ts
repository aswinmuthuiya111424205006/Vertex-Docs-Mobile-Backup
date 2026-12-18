import { Router } from "express";
import { authenticateToken } from "../middlewares/auth.middleware";
import { validateBody, validateParams } from "../middlewares/validate.middleware";
import {
  createConversationSchema,
  sendMessageSchema,
  conversationIdParamSchema,
  documentIdParamSchema,
  jobIdParamSchema,
} from "../schemas/ai.schema";
import { AiController } from "../controllers/ai.controller";
import { AiPdfSummarizerController } from "../controllers/ai-pdf-summarizer.controller";
import { PdfAiController } from "../controllers/pdf-ai.controller";
import { pdfUpload } from "../middlewares/upload.middleware";

export const aiRouter = Router();

// All AI assistant routes strictly require authentication
aiRouter.use(authenticateToken);

// Conversation management
aiRouter.post(
  "/conversations",
  validateBody(createConversationSchema),
  AiController.createConversation
);

aiRouter.get("/conversations", AiController.listConversations);

aiRouter.get(
  "/conversations/:id",
  validateParams(conversationIdParamSchema),
  AiController.getConversation
);

aiRouter.delete(
  "/conversations/:id",
  validateParams(conversationIdParamSchema),
  AiController.deleteConversation
);

// Messaging & Q&A
aiRouter.post(
  "/conversations/:id/messages",
  validateParams(conversationIdParamSchema),
  validateBody(sendMessageSchema),
  AiController.sendMessage
);

// Background job status polling
aiRouter.get(
  "/jobs/:id",
  validateParams(jobIdParamSchema),
  AiController.getJobStatus
);

// Document ingestion for AI indexing
aiRouter.post(
  "/documents/:id/ingest",
  validateParams(documentIdParamSchema),
  AiController.ingestDocument
);

// AI PDF Summarizer (no Cloud Vault subscription gate for local PDF extraction & summarization)
aiRouter.post(
  "/pdf/extract",
  pdfUpload.single("file"),
  AiPdfSummarizerController.extract
);

aiRouter.post(
  "/pdf/summarize",
  pdfUpload.single("file"),
  AiPdfSummarizerController.summarize
);

aiRouter.get("/pdf/history", AiPdfSummarizerController.listHistory);

aiRouter.get("/pdf/history/:id", AiPdfSummarizerController.getHistoryById);

aiRouter.delete("/pdf/history/:id", AiPdfSummarizerController.deleteHistory);

aiRouter.post("/pdf/ask", AiPdfSummarizerController.ask);

aiRouter.post("/pdf/export", AiPdfSummarizerController.exportSummary);

aiRouter.post(
  "/pdf/translate-layout",
  pdfUpload.single("file"),
  PdfAiController.translateLayout
);

aiRouter.post(
  "/pdf/questions",
  pdfUpload.single("file"),
  PdfAiController.generateQuestions
);

aiRouter.post("/pdf/questions/export", PdfAiController.exportQuestions);

