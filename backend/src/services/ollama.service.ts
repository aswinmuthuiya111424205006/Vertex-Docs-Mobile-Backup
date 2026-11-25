import { env } from "../config/environment";
import { AppError } from "../errors/app-error";

export interface OllamaChatMessage {
  role: "system" | "user" | "assistant";
  content: string;
}

export interface OllamaChatOptions {
  temperature?: number;
  topP?: number;
  maxTokens?: number;
  contextWindow?: number;
}

export interface OllamaChatParams {
  messages: OllamaChatMessage[];
  model?: string;
  baseUrl?: string;
  timeoutMs?: number;
  options?: OllamaChatOptions;
}

export interface OllamaChatResult {
  text: string;
  thinking?: string;
  model: string;
  role: "assistant";
  tokensUsed: number;
  promptTokens: number;
  totalDurationMs: number;
  processingLocation: "local" | "remote";
}

export interface OllamaStreamChunk {
  content: string;
  thinking?: string;
  done: boolean;
  model?: string;
  tokensUsed?: number;
}

export interface OllamaHealthStatus {
  status: "READY" | "DEGRADED" | "OFFLINE";
  isOnline: boolean;
  modelAvailable: boolean;
  configuredModel: string;
  baseUrl: string;
  availableModels: string[];
  processingLocation: "local" | "remote";
  latencyMs: number;
  version?: string;
  error?: string;
}

export class OllamaService {
  private static readonly DEFAULT_TIMEOUT_MS = env.OLLAMA_TIMEOUT_MS || 60000;
  private static activeRequests = 0;
  private static readonly MAX_CONCURRENT = 1;
  private static readonly requestQueue: Array<() => void> = [];

  /**
   * Identifies whether the target Ollama endpoint is local (loopback/private on-prem)
   * or remote (cloud egress), determining privacy and consent implications.
   */
  public static getProcessingLocation(rawUrl?: string): "local" | "remote" {
    const urlStr = rawUrl || env.OLLAMA_BASE_URL || "http://127.0.0.1:11434";
    try {
      const parsed = new URL(urlStr);
      const host = parsed.hostname.toLowerCase();
      if (
        host === "localhost" ||
        host === "127.0.0.1" ||
        host === "::1" ||
        host === "0.0.0.0" ||
        host.startsWith("127.")
      ) {
        return "local";
      }
      return "remote";
    } catch {
      return "remote";
    }
  }

  /**
   * Concurrency gate: enforces single-request concurrency against local inference
   * to protect host RAM/VRAM and CPU utilization from thrashing.
   */
  private static async acquireConcurrencyLock(): Promise<() => void> {
    if (this.activeRequests < this.MAX_CONCURRENT) {
      this.activeRequests++;
      return () => this.releaseConcurrencyLock();
    }

    return new Promise<() => void>((resolve) => {
      this.requestQueue.push(() => {
        this.activeRequests++;
        resolve(() => this.releaseConcurrencyLock());
      });
    });
  }

  private static releaseConcurrencyLock(): void {
    this.activeRequests--;
    if (this.requestQueue.length > 0 && this.activeRequests < this.MAX_CONCURRENT) {
      const next = this.requestQueue.shift();
      if (next) {
        next();
      }
    }
  }

  /**
   * Verifies connectivity to the Ollama server and lists installed models.
   */
  public static async getStatus(customBaseUrl?: string, customModel?: string): Promise<OllamaHealthStatus> {
    const baseUrl = (customBaseUrl || env.OLLAMA_BASE_URL || "http://127.0.0.1:11434").replace(/\/+$/, "");
    const targetModel = customModel || env.OLLAMA_MODEL || "qwen3:1.7b";
    const processingLocation = this.getProcessingLocation(baseUrl);

    const startTime = Date.now();
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 8000);

    try {
      const response = await fetch(`${baseUrl}/api/tags`, {
        method: "GET",
        headers: { Accept: "application/json" },
        signal: controller.signal,
      });

      const latencyMs = Date.now() - startTime;

      if (!response.ok) {
        return {
          status: "DEGRADED",
          isOnline: true,
          modelAvailable: false,
          configuredModel: targetModel,
          baseUrl,
          availableModels: [],
          processingLocation,
          latencyMs,
          error: `Ollama returned HTTP ${response.status}`,
        };
      }

      const data = (await response.json()) as { models?: Array<{ name: string; model: string }> };
      const availableModels = (data.models || []).map((m) => m.name || m.model);
      const modelAvailable = availableModels.some(
        (m) => m.toLowerCase() === targetModel.toLowerCase() || m.startsWith(`${targetModel.toLowerCase()}:`)
      );

      return {
        status: modelAvailable ? "READY" : "DEGRADED",
        isOnline: true,
        modelAvailable,
        configuredModel: targetModel,
        baseUrl,
        availableModels,
        processingLocation,
        latencyMs,
      };
    } catch (err: any) {
      const latencyMs = Date.now() - startTime;
      const isTimeout = err?.name === "AbortError";
      return {
        status: "OFFLINE",
        isOnline: false,
        modelAvailable: false,
        configuredModel: targetModel,
        baseUrl,
        availableModels: [],
        processingLocation,
        latencyMs,
        error: isTimeout
          ? "Connection to Ollama timed out (8000ms)"
          : err?.message || "Ollama service unreachable",
      };
    } finally {
      clearTimeout(timeout);
    }
  }

  /**
   * Multi-turn chat completion using Ollama's native POST /api/chat endpoint.
   */
  public static async chat(params: OllamaChatParams): Promise<OllamaChatResult> {
    const baseUrl = (params.baseUrl || env.OLLAMA_BASE_URL || "http://127.0.0.1:11434").replace(/\/+$/, "");
    const model = params.model || env.OLLAMA_MODEL || "qwen3:1.7b";
    const timeoutMs = params.timeoutMs || this.DEFAULT_TIMEOUT_MS;
    const processingLocation = this.getProcessingLocation(baseUrl);

    if (!params.messages || !Array.isArray(params.messages) || params.messages.length === 0) {
      throw new AppError(400, "BAD_REQUEST", "Messages array is required and must contain at least one message.");
    }

    const releaseLock = await this.acquireConcurrencyLock();
    const startTime = Date.now();
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), timeoutMs);

    try {
      const payload: any = {
        model,
        messages: params.messages,
        stream: false,
        options: {
          temperature: params.options?.temperature ?? 0.3,
          top_p: params.options?.topP ?? 0.9,
          num_predict: params.options?.maxTokens ?? 2048,
        },
      };

      if (params.options?.contextWindow) {
        payload.options.num_ctx = params.options.contextWindow;
      }

      let response: globalThis.Response;
      try {
        response = await fetch(`${baseUrl}/api/chat`, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(payload),
          signal: controller.signal,
        });
      } catch (fetchErr: any) {
        if (fetchErr.name === "AbortError") {
          throw new AppError(504, "OLLAMA_TIMEOUT", `Ollama request timed out after ${timeoutMs}ms.`);
        }
        throw new AppError(
          503,
          "OLLAMA_UNAVAILABLE",
          `Ollama service is unreachable at ${baseUrl}. Ensure Ollama daemon is running.`
        );
      }

      if (!response.ok) {
        const errorText = await response.text();
        if (response.status === 404 || errorText.toLowerCase().includes("not found")) {
          throw new AppError(
            404,
            "OLLAMA_MODEL_NOT_FOUND",
            `Model '${model}' not found on Ollama server at ${baseUrl}. Run 'ollama pull ${model}' first.`
          );
        }
        throw new AppError(
          502,
          "OLLAMA_BAD_GATEWAY",
          `Ollama server returned error (${response.status}): ${errorText}`
        );
      }

      const json = (await response.json()) as any;
      const totalDurationMs = Date.now() - startTime;
      const text = json.message?.content?.trim() || "";
      const thinking = json.message?.thinking?.trim() || undefined;
      const tokensUsed = json.eval_count || Math.ceil(text.length / 4);
      const promptTokens = json.prompt_eval_count || 0;

      return {
        text,
        thinking,
        model,
        role: "assistant",
        tokensUsed,
        promptTokens,
        totalDurationMs,
        processingLocation,
      };
    } finally {
      clearTimeout(timeout);
      releaseLock();
    }
  }

  /**
   * Multi-turn chat streaming generator yielding token chunks in real-time.
   */
  public static async *chatStream(
    params: OllamaChatParams
  ): AsyncGenerator<OllamaStreamChunk, void, unknown> {
    const baseUrl = (params.baseUrl || env.OLLAMA_BASE_URL || "http://127.0.0.1:11434").replace(/\/+$/, "");
    const model = params.model || env.OLLAMA_MODEL || "qwen3:1.7b";
    const timeoutMs = params.timeoutMs || this.DEFAULT_TIMEOUT_MS;

    if (!params.messages || !Array.isArray(params.messages) || params.messages.length === 0) {
      throw new AppError(400, "BAD_REQUEST", "Messages array is required for streaming chat.");
    }

    const releaseLock = await this.acquireConcurrencyLock();
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), timeoutMs);

    try {
      const payload: any = {
        model,
        messages: params.messages,
        stream: true,
        options: {
          temperature: params.options?.temperature ?? 0.3,
          top_p: params.options?.topP ?? 0.9,
          num_predict: params.options?.maxTokens ?? 2048,
        },
      };

      if (params.options?.contextWindow) {
        payload.options.num_ctx = params.options.contextWindow;
      }

      let response: globalThis.Response;
      try {
        response = await fetch(`${baseUrl}/api/chat`, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(payload),
          signal: controller.signal,
        });
      } catch (fetchErr: any) {
        if (fetchErr.name === "AbortError") {
          throw new AppError(504, "OLLAMA_TIMEOUT", `Ollama streaming request timed out after ${timeoutMs}ms.`);
        }
        throw new AppError(
          503,
          "OLLAMA_UNAVAILABLE",
          `Ollama service is unreachable at ${baseUrl}. Ensure Ollama daemon is running.`
        );
      }

      if (!response.ok) {
        const errorText = await response.text();
        if (response.status === 404 || errorText.toLowerCase().includes("not found")) {
          throw new AppError(
            404,
            "OLLAMA_MODEL_NOT_FOUND",
            `Model '${model}' not found on Ollama server at ${baseUrl}.`
          );
        }
        throw new AppError(
          502,
          "OLLAMA_BAD_GATEWAY",
          `Ollama streaming error (${response.status}): ${errorText}`
        );
      }

      const body = response.body;
      if (!body) {
        throw new AppError(500, "STREAM_ERROR", "Response body is empty.");
      }

      // Stream lines from the body
      const reader = body.getReader();
      const decoder = new TextDecoder("utf-8");
      let buffer = "";

      while (true) {
        const { value, done } = await reader.read();
        if (done) break;

        buffer += decoder.decode(value, { stream: true });
        const lines = buffer.split("\n");
        buffer = lines.pop() || "";

        for (const line of lines) {
          const trimmed = line.trim();
          if (!trimmed) continue;
          try {
            const parsed = JSON.parse(trimmed);
            const isDone = Boolean(parsed.done);
            yield {
              content: parsed.message?.content || "",
              thinking: parsed.message?.thinking || undefined,
              done: isDone,
              model: parsed.model,
              tokensUsed: parsed.eval_count,
            };
            if (isDone) {
              return;
            }
          } catch {
            // Ignore corrupted ndjson line
          }
        }
      }

      if (buffer.trim()) {
        try {
          const parsed = JSON.parse(buffer.trim());
          yield {
            content: parsed.message?.content || "",
            thinking: parsed.message?.thinking || undefined,
            done: Boolean(parsed.done),
            model: parsed.model,
            tokensUsed: parsed.eval_count,
          };
        } catch {}
      }
    } finally {
      clearTimeout(timeout);
      releaseLock();
    }
  }
}
