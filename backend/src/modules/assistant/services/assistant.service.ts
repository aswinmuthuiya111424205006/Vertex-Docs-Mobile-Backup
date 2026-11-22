import { prisma } from "../../../lib/prisma";
import { AppError } from "../../../errors/app-error";
import { AiProviderManager } from "../../../lib/ai-provider";
import { verifyUserCloudAiConsent } from "../../../middlewares/cloud-ai-consent.middleware";
import { FeatureRegistry } from "../feature-registry";
import { IntentMatcherService } from "./intent-matcher.service";
import { AssistantUsageService } from "./assistant-usage.service";
import {
  AssistantChatRequest,
  AssistantFeedbackRequest,
  FeatureDefinition,
  RecommendationResult,
} from "../types/assistant.types";

export class AssistantService {
  /**
   * Processes a chat query, determines user intent, saves conversation & message
   * to the database, and returns feature recommendations.
   */
  public static async processChat(
    userId: string,
    request: AssistantChatRequest
  ): Promise<RecommendationResult> {
    const messageText = request.message?.trim();
    if (!messageText) {
      throw new AppError(400, "BadRequest", "Message cannot be empty");
    }

    // 0. Centralized Quota Enforcement & Safety Validation
    await AssistantUsageService.validateQuotaBeforeExecution(userId, {
      voiceDurationSeconds: request.voiceDurationSeconds,
    });

    if (
      request.documentContext?.sizeBytes &&
      request.documentContext.sizeBytes > 25 * 1024 * 1024
    ) {
      throw new AppError(
        400,
        "BadRequest",
        "Document exceeds safety limit of 25MB for AI analysis"
      );
    }

    // 1. Resolve or Create Conversation
    let conversation: { id: string; userId: string; title: string };

    if (request.conversationId) {
      const existing = await prisma.assistantConversation.findFirst({
        where: {
          id: request.conversationId,
          userId,
        },
      });

      if (!existing) {
        throw new AppError(404, "NotFound", "Conversation not found");
      }
      conversation = existing;
    } else {
      // Create new conversation with auto-generated title
      const title =
        messageText.length > 40
          ? `${messageText.substring(0, 37)}...`
          : messageText;

      conversation = await prisma.assistantConversation.create({
        data: {
          userId,
          title,
        },
      });
    }

    // 2. Persist User Message
    await prisma.assistantMessage.create({
      data: {
        conversationId: conversation.id,
        sender: "USER",
        content: messageText,
      },
    });

    // 3. Dual-Engine Intent Matching: Heuristic Primary + Optional LLM Enhancement
    let recommendation = IntentMatcherService.matchIntent(
      messageText,
      conversation.id,
      request.documentContext
    );

    // If an AI provider is configured and user granted Cloud AI consent, attempt light refinement
    if (AiProviderManager.isConfigured() && recommendation.confidence >= 0.35) {
      const hasConsent = await verifyUserCloudAiConsent(userId);
      if (hasConsent) {
        try {
          const isLive = await this.checkAiAvailability();
          if (isLive) {
            recommendation = await this.enhanceWithAi(messageText, recommendation);
          }
        } catch (err: any) {
          // Log & gracefully continue with deterministic heuristic recommendation
          console.warn(
            "[AssistantService] AI enhancement skipped/failed, using heuristic recommendation:",
            err?.message || err
          );
        }
      }
    }

    // 4. Persist Assistant Response & Recommendation
    await prisma.assistantMessage.create({
      data: {
        conversationId: conversation.id,
        sender: "ASSISTANT",
        content: recommendation.explanation,
        detectedIntent: recommendation.detectedIntent,
        confidence: recommendation.confidence,
        recommendedFeatureId: recommendation.recommendedFeature?.id || null,
        navigationRoute: recommendation.navigationRoute || null,
        needsClarification: recommendation.needsClarification,
        metadata: {
          alternativeFeatures: recommendation.alternativeFeatures,
          requiredInputs: recommendation.requiredInputs,
          workflowSteps: recommendation.workflowSteps,
          clarificationQuestions: recommendation.clarificationQuestions || [],
        } as any,
      },
    });

    // Enforce safety cap on workflow steps
    if (recommendation.workflowSteps && recommendation.workflowSteps.length > 5) {
      recommendation.workflowSteps = recommendation.workflowSteps.slice(0, 5);
    }

    // Update conversation timestamp
    await prisma.assistantConversation.update({
      where: { id: conversation.id },
      data: { updatedAt: new Date() },
    });

    // 5. Atomically Record Consumed Usage & Attach Updated Entitlements
    const updatedUsage = await AssistantUsageService.recordConsumedUsage(userId, {
      messages: 1,
      voiceSeconds: request.voiceDurationSeconds || 0,
      recommendations: recommendation.recommendedFeature ? 1 : 0,
      workflows: recommendation.detectedIntent === "multi_step_workflow" ? 1 : 0,
      summaries: recommendation.detectedIntent === "summarize_document" ? 1 : 0,
      conversationId: conversation.id,
    });

    recommendation.usage = updatedUsage;

    return recommendation;
  }

  /**
   * Enhances heuristic recommendation with LLM if available, strictly preserving
   * verified navigation routes and registered feature definitions.
   */
  private static async enhanceWithAi(
    prompt: string,
    base: RecommendationResult
  ): Promise<RecommendationResult> {
    const systemPrompt = `You are the Vertex Docs Feature Assistant on Android.
A user asked: "${prompt}".
The heuristic matcher determined:
- Recommended Feature: ${base.recommendedFeature?.name || "None"} (ID: ${base.recommendedFeature?.id || "none"})
- Intent: ${base.detectedIntent}
Provide a brief, encouraging 2-sentence explanation of why this feature is ideal for their task and what they can do next. Keep it concise, friendly, and professional. Return only the explanation text.`;

    const aiResult = await Promise.race([
      AiProviderManager.generateCompletion(systemPrompt, {
        temperature: 0.3,
        maxTokens: 120,
      }),
      new Promise<null>((_, reject) =>
        setTimeout(() => reject(new Error("AI timeout")), 4000)
      ),
    ]);

    if (aiResult && aiResult.text && aiResult.text.trim().length > 10) {
      return {
        ...base,
        explanation: aiResult.text.trim(),
      };
    }

    return base;
  }

  private static isAiReachable: boolean | null = null;
  private static lastAiCheckTime: number = 0;

  /**
   * Fast probe to verify if configured AI provider (e.g. local Ollama) is responsive.
   * Prevents long connection timeouts when operating offline or during local tests.
   */
  private static async checkAiAvailability(): Promise<boolean> {
    if (process.env.OPENAI_API_KEY || process.env.GEMINI_API_KEY) {
      return true;
    }

    const now = Date.now();
    if (this.isAiReachable !== null && now - this.lastAiCheckTime < 30000) {
      return this.isAiReachable;
    }

    try {
      const controller = new AbortController();
      const timeout = setTimeout(() => controller.abort(), 400);
      const baseUrl = process.env.OLLAMA_BASE_URL || "http://127.0.0.1:11434";
      const res = await fetch(`${baseUrl}/api/tags`, { signal: controller.signal });
      clearTimeout(timeout);
      this.isAiReachable = res.ok;
    } catch {
      this.isAiReachable = false;
    }
    this.lastAiCheckTime = now;
    return this.isAiReachable;
  }

  /**
   * Retrieves list of assistant conversations for the authenticated user.
   */
  public static async listConversations(userId: string) {
    const conversations = await prisma.assistantConversation.findMany({
      where: { userId },
      orderBy: { updatedAt: "desc" },
      include: {
        _count: {
          select: { messages: true },
        },
        messages: {
          orderBy: { createdAt: "desc" },
          take: 1,
          select: {
            content: true,
            createdAt: true,
            sender: true,
          },
        },
      },
    });

    return conversations.map((c) => ({
      id: c.id,
      title: c.title,
      messageCount: c._count.messages,
      lastMessage: c.messages[0] || null,
      createdAt: c.createdAt,
      updatedAt: c.updatedAt,
    }));
  }

  /**
   * Retrieves full conversation details including messages with user isolation.
   */
  public static async getConversationById(
    userId: string,
    conversationId: string
  ) {
    const conversation = await prisma.assistantConversation.findFirst({
      where: {
        id: conversationId,
        userId,
      },
      include: {
        messages: {
          orderBy: { createdAt: "asc" },
        },
        feedback: {
          orderBy: { createdAt: "desc" },
        },
      },
    });

    if (!conversation) {
      throw new AppError(404, "NotFound", "Conversation not found");
    }

    return conversation;
  }

  /**
   * Deletes a conversation and all associated messages/feedback.
   */
  public static async deleteConversation(
    userId: string,
    conversationId: string
  ) {
    const conversation = await prisma.assistantConversation.findFirst({
      where: {
        id: conversationId,
        userId,
      },
    });

    if (!conversation) {
      throw new AppError(404, "NotFound", "Conversation not found");
    }

    await prisma.assistantConversation.delete({
      where: { id: conversationId },
    });

    return { success: true, message: "Conversation deleted successfully" };
  }

  /**
   * Records user feedback on a recommendation or assistant conversation.
   */
  public static async recordFeedback(
    userId: string,
    request: AssistantFeedbackRequest
  ) {
    const conversation = await prisma.assistantConversation.findFirst({
      where: {
        id: request.conversationId,
        userId,
      },
    });

    if (!conversation) {
      throw new AppError(404, "NotFound", "Conversation not found");
    }

    const feedback = await prisma.assistantFeedback.create({
      data: {
        conversationId: request.conversationId,
        userId,
        messageId: request.messageId || null,
        rating: Math.max(1, Math.min(5, request.rating || 5)),
        helpful: request.helpful !== undefined ? request.helpful : true,
        comments: request.comments?.trim() || null,
      },
    });

    return feedback;
  }

  /**
   * Retrieves features from registry with optional filtering.
   */
  public static getFeatures(options?: {
    query?: string;
    category?: string;
    status?: string;
  }): FeatureDefinition[] {
    return FeatureRegistry.searchFeatures(options);
  }

  /**
   * Retrieves usage entitlements and remaining daily quotas for the user.
   */
  public static async getUsage(userId: string) {
    return await AssistantUsageService.getUsageStatus(userId);
  }
}
