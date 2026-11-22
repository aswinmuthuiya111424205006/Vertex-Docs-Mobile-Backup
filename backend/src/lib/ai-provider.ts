import { env } from "../config/environment";
import { AppError } from "../errors/app-error";

export interface AiCompletionOptions {
  systemPrompt?: string;
  temperature?: number;
  maxTokens?: number;
  responseFormat?: "text" | "json";
}

export interface AiCompletionResult {
  text: string;
  model: string;
  tokensUsed: number;
}

export class AiProviderManager {
  private static readonly TIMEOUT_MS = 90000;
  private static readonly MAX_RETRIES = 2;

  /**
   * Returns whether a valid AI provider is actively configured.
   */
  public static isConfigured(): boolean {
    if (env.AI_PROVIDER === "ollama") return true;
    if (env.OPENAI_API_KEY && env.OPENAI_API_KEY.trim().length > 0) return true;
    if (env.GEMINI_API_KEY && env.GEMINI_API_KEY.trim().length > 0) return true;
    if (env.OLLAMA_BASE_URL && env.OLLAMA_BASE_URL.trim().length > 0) return true;
    return false;
  }

  /**
   * Checks the health and availability of configured providers.
   */
  public static async getProviderStatus(): Promise<{
    configured: boolean;
    activeProvider: string;
    model: string;
  }> {
    if (env.AI_PROVIDER === "ollama") {
      return {
        configured: true,
        activeProvider: "ollama",
        model: "qwen2.5:1.5b",
      };
    }
    if (env.OPENAI_API_KEY && env.OPENAI_API_KEY.trim().length > 0) {
      return {
        configured: true,
        activeProvider: "openai",
        model: "gpt-4o-mini",
      };
    }
    if (env.GEMINI_API_KEY && env.GEMINI_API_KEY.trim().length > 0) {
      return {
        configured: true,
        activeProvider: "gemini",
        model: "gemini-1.5-flash",
      };
    }
    if (env.OLLAMA_BASE_URL && env.OLLAMA_BASE_URL.trim().length > 0) {
      return {
        configured: true,
        activeProvider: "ollama",
        model: "qwen2.5:1.5b",
      };
    }
    return {
      configured: false,
      activeProvider: "none",
      model: "none",
    };
  }

  /**
   * Executes an AI completion against the configured provider with retries and timeout.
   */
  public static async generateCompletion(
    prompt: string,
    options: AiCompletionOptions = {}
  ): Promise<AiCompletionResult> {
    if (!this.isConfigured()) {
      throw new AppError(
        503,
        "AiProviderUnavailable",
        "No AI provider is configured. Please configure an API key (e.g., OPENAI_API_KEY or GEMINI_API_KEY) in the backend environment."
      );
    }

    let lastError: any = null;
    for (let attempt = 0; attempt <= this.MAX_RETRIES; attempt++) {
      try {
        if (env.AI_PROVIDER === "ollama") {
          return await this.callOllama(prompt, options);
        } else if (env.OPENAI_API_KEY && env.OPENAI_API_KEY.trim().length > 0) {
          try {
            return await this.callOpenAi(prompt, options);
          } catch (openAiErr: any) {
            // If OpenAI quota is exhausted (429) or invalid, failover to Ollama if available
            if (openAiErr.message && (openAiErr.message.includes("429") || openAiErr.message.includes("quota") || openAiErr.message.includes("insufficient_quota"))) {
              if (env.OLLAMA_BASE_URL) {
                return await this.callOllama(prompt, options);
              }
            }
            throw openAiErr;
          }
        } else if (env.GEMINI_API_KEY && env.GEMINI_API_KEY.trim().length > 0) {
          try {
            return await this.callGemini(prompt, options);
          } catch (geminiErr: any) {
            if (env.OLLAMA_BASE_URL) {
              return await this.callOllama(prompt, options);
            }
            throw geminiErr;
          }
        } else if (env.OLLAMA_BASE_URL) {
          return await this.callOllama(prompt, options);
        }
      } catch (err: any) {
        lastError = err;
        if (err instanceof AppError && err.statusCode === 503) {
          throw err;
        }
        if (attempt < this.MAX_RETRIES) {
          await new Promise((res) => setTimeout(res, 500 * Math.pow(2, attempt)));
        }
      }
    }

    throw new AppError(
      502,
      "AiServiceError",
      `AI completion failed after ${this.MAX_RETRIES + 1} attempts: ${lastError?.message || "Unknown error"}`
    );
  }

  /**
   * OpenAI Chat Completions API
   */
  private static async callOpenAi(
    prompt: string,
    options: AiCompletionOptions
  ): Promise<AiCompletionResult> {
    const messages: Array<{ role: string; content: string }> = [];
    if (options.systemPrompt) {
      messages.push({ role: "system", content: options.systemPrompt });
    }
    messages.push({ role: "user", content: prompt });

    const model = "gpt-4o-mini";
    const body: any = {
      model,
      messages,
      temperature: options.temperature ?? 0.3,
      max_tokens: options.maxTokens ?? 2000,
    };

    if (options.responseFormat === "json") {
      body.response_format = { type: "json_object" };
    }

    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), this.TIMEOUT_MS);

    try {
      const response = await fetch("https://api.openai.com/v1/chat/completions", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${env.OPENAI_API_KEY}`,
        },
        body: JSON.stringify(body),
        signal: controller.signal,
      });

      if (!response.ok) {
        const errText = await response.text();
        throw new Error(`OpenAI HTTP ${response.status}: ${errText}`);
      }

      const json: any = await response.json();
      const text = json.choices?.[0]?.message?.content?.trim() || "";
      const tokensUsed = json.usage?.total_tokens || Math.ceil(prompt.length / 4);

      return {
        text,
        model,
        tokensUsed,
      };
    } finally {
      clearTimeout(timeout);
    }
  }

  /**
   * Google Gemini API
   */
  private static async callGemini(
    prompt: string,
    options: AiCompletionOptions
  ): Promise<AiCompletionResult> {
    const model = "gemini-1.5-flash";
    const url = `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`;

    const contents = [
      {
        role: "user",
        parts: [
          ...(options.systemPrompt ? [{ text: `${options.systemPrompt}\n\n` }] : []),
          { text: prompt },
        ],
      },
    ];

    const body: any = {
      contents,
      generationConfig: {
        temperature: options.temperature ?? 0.3,
        maxOutputTokens: options.maxTokens ?? 2000,
      },
    };

    if (options.responseFormat === "json") {
      body.generationConfig.responseMimeType = "application/json";
    }

    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), this.TIMEOUT_MS);

    try {
      const response = await fetch(url, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "x-goog-api-key": env.GEMINI_API_KEY,
        },
        body: JSON.stringify(body),
        signal: controller.signal,
      });

      if (!response.ok) {
        const errText = await response.text();
        const sanitizedErr = env.GEMINI_API_KEY
          ? errText.replace(new RegExp(env.GEMINI_API_KEY.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "g"), "[REDACTED]")
          : errText;
        throw new Error(`Gemini HTTP ${response.status}: ${sanitizedErr}`);
      }

      const json: any = await response.json();
      const text =
        json.candidates?.[0]?.content?.parts?.[0]?.text?.trim() || "";
      const tokensUsed =
        json.usageMetadata?.totalTokenCount || Math.ceil(prompt.length / 4);

      return {
        text,
        model,
        tokensUsed,
      };
    } finally {
      clearTimeout(timeout);
    }
  }

  /**
   * Local Ollama API (real LLM execution)
   */
  private static async callOllama(
    prompt: string,
    options: AiCompletionOptions
  ): Promise<AiCompletionResult> {
    const baseUrl = (env.OLLAMA_BASE_URL || "http://127.0.0.1:11434").replace(/\/+$/, "");
    const model = "qwen2.5:1.5b";
    const fullPrompt = options.systemPrompt
      ? `${options.systemPrompt}\n\n${prompt}`
      : prompt;

    const body: any = {
      model,
      prompt: fullPrompt,
      stream: false,
      options: {
        temperature: options.temperature ?? 0.2,
        num_predict: options.maxTokens ?? 2000,
      },
    };

    if (options.responseFormat === "json") {
      body.format = "json";
    }

    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), this.TIMEOUT_MS);

    try {
      const response = await fetch(`${baseUrl}/api/generate`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(body),
        signal: controller.signal,
      });

      if (!response.ok) {
        const errText = await response.text();
        throw new Error(`Ollama HTTP ${response.status}: ${errText}`);
      }

      const json: any = await response.json();
      const text = json.response?.trim() || "";
      const tokensUsed = json.eval_count || Math.ceil(fullPrompt.length / 4);

      return {
        text,
        model,
        tokensUsed,
      };
    } finally {
      clearTimeout(timeout);
    }
  }
}
