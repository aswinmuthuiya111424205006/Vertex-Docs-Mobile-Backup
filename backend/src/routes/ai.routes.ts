import { Router } from "express";
import { authenticateToken } from "../middlewares/auth.middleware";
import { requireCloudAiConsent } from "../middlewares/cloud-ai-consent.middleware";
import { validateBody, validateParams } from "../middlewares/validate.middleware";
import {
  createConversationSchema,
  sendMessageSchema,
  conversationIdParamSchema,
  documentIdParamSchema,
  jobIdParamSchema,
} from "../schemas/ai.schema";
import { AiController } from "../controllers/ai.controller";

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

// Messaging & Q&A (requires Cloud AI processing consent)
aiRouter.post(
  "/conversations/:id/messages",
  requireCloudAiConsent,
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

// Document ingestion for AI indexing (requires Cloud AI processing consent)
aiRouter.post(
  "/documents/:id/ingest",
  requireCloudAiConsent,
  validateParams(documentIdParamSchema),
  AiController.ingestDocument
);

