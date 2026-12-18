import { spawn } from "child_process";
import fs from "fs";
import path from "path";
import { AiProviderManager } from "../lib/ai-provider";
import { prisma } from "../lib/prisma";
import { AppError } from "../errors/app-error";
import { env } from "../config/environment";

export interface LayoutTextBlock {
  id: string;
  pageNumber: number;
  bbox: [number, number, number, number];
  text: string;
  fontSize: number;
  isBold: boolean;
  isItalic: boolean;
  colorHex: string;
  alignment: "left" | "center" | "right";
  bgRgb: [number, number, number];
  translatedText?: string;
}

export interface LayoutTranslateOptions {
  fileBuffer: Buffer;
  fileName: string;
  sourceLanguage: string;
  targetLanguage: string;
  selectedPages?: number[];
  documentId?: string;
  ocrBlocks?: LayoutTextBlock[];
  isRtl?: boolean;
}

export interface LayoutTranslateResultDto {
  documentTitle: string;
  sourceLanguage: string;
  targetLanguage: string;
  mode: string;
  originalText: string;
  translatedText: string;
  sideBySideEntries: Array<{
    original: string;
    translated: string;
    pageNumber: number;
  }>;
  pageReferences: number[];
  translatedPdfBase64: string;
  adjustments: Array<{ blockId: string; pageNumber: number; adjustment: string }>;
  validation: {
    pageCountMatch: boolean;
    originalPages: number;
    translatedPages: number;
    dimensionsMatch: boolean;
    missingGlyphPages: number[];
    emptyPages: number[];
    embeddedFonts: string[];
    passed: boolean;
  };
  durationMs: number;
  jobId: string;
}

function resolvePythonExecutable(): string {
  const candidates = [
    path.resolve(process.cwd(), "../ai-service/.venv/Scripts/python.exe"),
    path.resolve(process.cwd(), "../ai-service/.venv/bin/python"),
    path.resolve(process.cwd(), "ai-service/.venv/Scripts/python.exe"),
    path.resolve(process.cwd(), "ai-service/.venv/bin/python"),
  ];
  for (const c of candidates) {
    if (fs.existsSync(c)) return c;
  }
  return process.platform === "win32" ? "python" : "python3";
}

function resolveLayoutScriptPath(): string {
  const candidates = [
    path.resolve(process.cwd(), "../ai-service/app/services/layout_pdf_translator.py"),
    path.resolve(process.cwd(), "ai-service/app/services/layout_pdf_translator.py"),
  ];
  for (const c of candidates) {
    if (fs.existsSync(c)) return c;
  }
  throw new AppError(
    500,
    "LayoutEngineMissing",
    "Python layout_pdf_translator.py script was not found."
  );
}

async function runPythonLayoutAction<T>(payload: Record<string, any>): Promise<T> {
  // Prefer remote AI_SERVICE_URL if explicitly configured & reachable
  const aiServiceUrl = (process.env.AI_SERVICE_URL || "").trim();
  const internalSecret = (process.env.INTERNAL_SERVICE_SECRET || "").trim();
  if (aiServiceUrl && internalSecret) {
    const endpoint =
      payload.action === "extract"
        ? `${aiServiceUrl.replace(/\/$/, "")}/api/v1/pdf/translate-layout/extract`
        : `${aiServiceUrl.replace(/\/$/, "")}/api/v1/pdf/translate-layout/render`;
    try {
      const resp = await fetch(endpoint, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-Internal-Secret": internalSecret,
        },
        body: JSON.stringify(payload),
      });
      if (resp.ok) {
        return (await resp.json()) as T;
      }
    } catch {
      // Fall back to local Python process if remote AI service is not running
    }
  }

  const pyExe = resolvePythonExecutable();
  const scriptPath = resolveLayoutScriptPath();

  return new Promise<T>((resolve, reject) => {
    const proc = spawn(pyExe, [scriptPath], {
      stdio: ["pipe", "pipe", "pipe"],
      windowsHide: true,
    });
    const stdoutChunks: Buffer[] = [];
    const stderrChunks: Buffer[] = [];

    proc.stdout.on("data", (d) => stdoutChunks.push(Buffer.from(d)));
    proc.stderr.on("data", (d) => stderrChunks.push(Buffer.from(d)));
    proc.on("error", (err) => reject(err));
    proc.on("close", (code) => {
      const out = Buffer.concat(stdoutChunks).toString("utf8").trim();
      const errOut = Buffer.concat(stderrChunks).toString("utf8").trim();
      if (code !== 0) {
        return reject(
          new AppError(
            422,
            "LayoutEngineError",
            `Layout engine failed (exit ${code}): ${errOut || out}`
          )
        );
      }
      try {
        resolve(JSON.parse(out) as T);
      } catch (parseErr: any) {
        reject(
          new AppError(
            500,
            "LayoutEngineParseError",
            `Invalid JSON from layout engine: ${parseErr.message}`
          )
        );
      }
    });

    proc.stdin.write(JSON.stringify(payload));
    proc.stdin.end();
  });
}

function parseJsonArraySafe(raw: string): Array<{ id: string; translatedText: string }> | null {
  const cleaned = (raw || "")
    .trim()
    .replace(/^```json\s*/i, "")
    .replace(/^```\s*/i, "")
    .replace(/```$/i, "")
    .trim();
  try {
    const parsed = JSON.parse(cleaned);
    if (Array.isArray(parsed)) return parsed;
    if (parsed && Array.isArray(parsed.blocks)) return parsed.blocks;
    return null;
  } catch {
    return null;
  }
}

export class LayoutTranslationService {
  /**
   * Translates a batch of coordinate blocks via AiProviderManager with 1:1 ID preservation.
   */
  public static async translateBlocks(
    blocks: LayoutTextBlock[],
    sourceLanguage: string,
    targetLanguage: string
  ): Promise<LayoutTextBlock[]> {
    if (blocks.length === 0) return [];
    if (!AiProviderManager.isConfigured()) {
      throw new AppError(
        503,
        "AiProviderUnavailable",
        "No AI provider is configured for layout-aware translation."
      );
    }

    const translatedMap = new Map<string, string>();
    const BATCH_SIZE = 18;

    for (let i = 0; i < blocks.length; i += BATCH_SIZE) {
      const batch = blocks.slice(i, i + BATCH_SIZE);
      const compactInput = batch.map((b) => ({
        id: b.id,
        text: b.text,
      }));

      const prompt = `Translate each text block from ${sourceLanguage === "auto" ? "auto-detected source language" : sourceLanguage} to ${targetLanguage}.
RULES:
1. Preserve exact meaning, headings, numbering, equations, formulas, code snippets, and product/brand names where appropriate.
2. Keep consistent terminology across blocks.
3. Do NOT add extra numbering, commentary, or duplicate sentences.
4. Return ONLY a valid JSON object: {"blocks": [{"id": "<same id>", "translatedText": "<translated unicode text>"}]}

INPUT BLOCKS:
${JSON.stringify(compactInput)}`;

      const resp = await AiProviderManager.generateCompletion(prompt, {
        systemPrompt: `You are a professional ${targetLanguage} document translator. Output strictly valid UTF-8 Unicode JSON without any markdown or extra text.`,
        responseFormat: "json",
        temperature: 0.15,
        maxTokens: 3500,
      });

      const parsed = parseJsonArraySafe(resp.text);
      if (parsed) {
        for (const item of parsed) {
          if (item && item.id && typeof item.translatedText === "string") {
            translatedMap.set(String(item.id), item.translatedText);
          }
        }
      }
    }

    return blocks.map((b) => ({
      ...b,
      translatedText: translatedMap.get(b.id) ?? b.text,
    }));
  }

  /**
   * Complete layout-aware PDF translation pipeline:
   * 1. Extract coordinate blocks via PyMuPDF (merging OCR blocks on scanned pages if provided)
   * 2. Translate blocks 1:1 in batches
   * 3. Render translated blocks back onto original PDF preserving images, graphics, tables, and Tamil/Indic Unicode shaping
   * 4. Run visual/structural validation and persist AiJob history
   */
  public static async translatePdfPreservingLayout(
    userId: string,
    options: LayoutTranslateOptions
  ): Promise<LayoutTranslateResultDto> {
    const startTime = Date.now();
    if (!options.fileBuffer || options.fileBuffer.length === 0) {
      throw new AppError(400, "EmptyPayload", "PDF file is empty.");
    }

    const pdfBase64 = options.fileBuffer.toString("base64");
    const extracted = await runPythonLayoutAction<{
      totalPages: number;
      pages: Array<{
        pageNumber: number;
        width: number;
        height: number;
        blockCount: number;
        isScanned: boolean;
      }>;
      blocks: LayoutTextBlock[];
    }>({
      action: "extract",
      pdfBase64,
      selectedPages: options.selectedPages,
    });

    // Merge client OCR blocks for any scanned page that had 0 native text blocks
    let allBlocks: LayoutTextBlock[] = [...extracted.blocks];
    if (options.ocrBlocks && options.ocrBlocks.length > 0) {
      const scannedPageSet = new Set(
        extracted.pages.filter((p) => p.isScanned).map((p) => p.pageNumber)
      );
      for (const ocrBlk of options.ocrBlocks) {
        if (scannedPageSet.has(ocrBlk.pageNumber)) {
          allBlocks.push(ocrBlk);
        }
      }
    }

    if (allBlocks.length === 0) {
      throw new AppError(
        422,
        "EmptyPdfError",
        "No extractable text blocks found in the selected PDF pages. Please run OCR for scanned pages."
      );
    }

    const translatedBlocks = await this.translateBlocks(
      allBlocks,
      options.sourceLanguage,
      options.targetLanguage
    );

    const rendered = await runPythonLayoutAction<{
      pdfBase64: string;
      pageCount: number;
      adjustments: Array<{ blockId: string; pageNumber: number; adjustment: string }>;
      validation: LayoutTranslateResultDto["validation"];
    }>({
      action: "render",
      pdfBase64,
      translatedBlocks,
      isRtl: Boolean(options.isRtl),
    });

    const originalText = translatedBlocks.map((b) => b.text).join("\n\n");
    const translatedText = translatedBlocks
      .map((b) => b.translatedText || b.text)
      .join("\n\n");
    const sideBySideEntries = translatedBlocks.map((b) => ({
      original: b.text,
      translated: b.translatedText || b.text,
      pageNumber: b.pageNumber,
    }));
    const pageReferences = Array.from(
      new Set(translatedBlocks.map((b) => b.pageNumber))
    ).sort((a, b) => a - b);

    const durationMs = Date.now() - startTime;

    const aiJob = await prisma.aiJob.create({
      data: {
        userId,
        documentId: options.documentId || null,
        jobType: "TRANSLATION",
        status: "COMPLETED",
        progress: 100,
        metadata: {
          title: options.fileName,
          mode: "LAYOUT_PRESERVED",
          sourceLanguage: options.sourceLanguage,
          targetLanguage: options.targetLanguage,
          durationMs,
          pageReferences,
          adjustmentsCount: rendered.adjustments.length,
          validationPassed: rendered.validation.passed,
        } as any,
      },
    });

    return {
      documentTitle: options.fileName,
      sourceLanguage: options.sourceLanguage,
      targetLanguage: options.targetLanguage,
      mode: "LAYOUT_PRESERVED",
      originalText,
      translatedText,
      sideBySideEntries,
      pageReferences,
      translatedPdfBase64: rendered.pdfBase64,
      adjustments: rendered.adjustments,
      validation: rendered.validation,
      durationMs,
      jobId: aiJob.id,
    };
  }
}
