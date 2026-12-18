import { PDFParse } from "pdf-parse";
import { prisma } from "../lib/prisma";
import { AppError } from "../errors/app-error";
import { AiProviderManager } from "../lib/ai-provider";

export type SummaryMode =
  | "QUICK"
  | "DETAILED"
  | "BULLET"
  | "EXECUTIVE"
  | "CHAPTER"
  | "CUSTOM";

export type SummaryLength = "SHORT" | "MEDIUM" | "LONG";

export type TranslationMode =
  | "FULL"
  | "SELECTED_PAGES"
  | "SELECTED_TEXT"
  | "SECTION"
  | "SIDE_BY_SIDE"
  | "SIMPLIFIED";

export const SUPPORTED_LANGUAGES: Record<string, string> = {
  en: "English",
  ta: "Tamil",
  hi: "Hindi",
  te: "Telugu",
  ml: "Malayalam",
  kn: "Kannada",
  bn: "Bengali",
  mr: "Marathi",
  gu: "Gujarati",
  es: "Spanish",
  fr: "French",
  de: "German",
  ar: "Arabic",
  zh: "Chinese",
  ja: "Japanese",
};

export type QuestionType =
  | "MCQ"
  | "TRUE_FALSE"
  | "SHORT_ANSWER"
  | "LONG_ANSWER"
  | "INTERVIEW"
  | "EXAM_PREP";

export type QuestionDifficulty = "EASY" | "MEDIUM" | "HARD";

export interface GeneratedQuestionDto {
  id: string;
  question: string;
  type: QuestionType;
  difficulty: QuestionDifficulty;
  options: string[];
  correctAnswer: string;
  explanation: string;
  pageReference: number;
  groundedSnippet: string;
}

export interface QuestionGenerateOptions {
  fileBuffer: Buffer;
  fileName: string;
  questionTypes?: QuestionType[];
  difficulty?: QuestionDifficulty;
  count?: number;
  documentId?: string;
  pageRange?: string;
}

export interface QuestionGenerateResultDto {
  documentTitle: string;
  totalPages: number;
  questions: GeneratedQuestionDto[];
  durationMs: number;
  jobId: string;
}

export interface PageExtractItem {
  pageNumber: number;
  text: string;
  charCount: number;
  isScanned: boolean;
  isGarbled?: boolean;
  extractionError?: string;
}

export interface SummarizeOptions {
  fileBuffer: Buffer;
  fileName: string;
  mode: SummaryMode;
  length?: SummaryLength;
  language?: string;
  customInstruction?: string;
  documentId?: string;
  ocrText?: string;
  pageTexts?: Array<{ pageNumber: number; text: string }>;
  allowPartial?: boolean;
  password?: string;
}

export interface ChapterSummaryItem {
  chapterTitle: string;
  pageRange: string;
  summary: string;
}

export interface SummaryResultDto {
  documentTitle: string;
  totalPages: number;
  processedPages: number[];
  failedPages: number[];
  scannedPages: number[];
  usedOcr: boolean;
  isPartialExtraction: boolean;
  extractionWarning?: string;
  summary: string;
  keyTopics: string[];
  importantFindings: string[];
  importantDefinitions: string[];
  chapterBreakdown: ChapterSummaryItem[];
  conclusion: string;
  actionableRecommendations: string[];
  pageReferences: Array<{ page: number; topic: string }>;
  summaryLength: SummaryLength;
  language: string;
  durationMs: number;
  jobId: string;
}

export interface TranslateOptions {
  fileBuffer: Buffer;
  fileName: string;
  sourceLanguage: string;
  targetLanguage: string;
  mode: TranslationMode;
  selectedPages?: number[];
  selectedText?: string;
  documentId?: string;
}

export interface TranslateResultDto {
  documentTitle: string;
  sourceLanguage: string;
  targetLanguage: string;
  mode: TranslationMode;
  originalText: string;
  translatedText: string;
  sideBySideEntries: Array<{ original: string; translated: string; pageNumber?: number }>;
  pageReferences: number[];
  durationMs: number;
  jobId: string;
}

export interface MarkdownOptions {
  fileBuffer: Buffer;
  fileName: string;
  includePageBreaks?: boolean;
  detectTables?: boolean;
  documentId?: string;
}

export interface MarkdownResultDto {
  documentTitle: string;
  markdown: string;
  headingCount: number;
  tableCount: number;
  wordCount: number;
  pageCount: number;
  unprocessablePages: number[];
  durationMs: number;
  jobId: string;
}

export class PdfIntelligenceService {
  private static readonly MAX_SUMMARY_PAGES = 150;
  private static readonly MAX_SUMMARY_CHARS = 240000;
  private static readonly SUMMARY_CHUNK_CHARS = 10000;

  /**
   * Normalizes whitespace and detects garbled/unsupported encoding.
   */
  private static cleanPageText(raw: string): string {
    return (raw || "")
      .replace(/\r\n/g, "\n")
      .replace(/[ \t]+\n/g, "\n")
      .replace(/\n{3,}/g, "\n\n")
      .replace(/[ \t]{2,}/g, " ")
      .trim();
  }

  private static isGarbledText(text: string): boolean {
    if (!text || text.length < 10) return false;
    let badChars = 0;
    for (let i = 0; i < text.length; i++) {
      const code = text.charCodeAt(i);
      if (
        code === 0xfffd ||
        (code < 32 && code !== 9 && code !== 10 && code !== 13)
      ) {
        badChars++;
      }
    }
    return badChars / text.length > 0.25;
  }

  /**
   * Strips duplicate headers/footers repeated across >= 50% of pages (when >= 3 pages).
   */
  private static stripRepeatedHeadersAndFooters(pages: PageExtractItem[]): void {
    if (pages.length < 3) return;
    const firstLines = new Map<string, number>();
    const lastLines = new Map<string, number>();

    for (const p of pages) {
      if (!p.text) continue;
      const lines = p.text
        .split("\n")
        .map((l) => l.trim())
        .filter(Boolean);
      if (lines.length < 3) continue;
      const first = lines[0];
      const last = lines[lines.length - 1];
      if (first.length <= 100) {
        firstLines.set(first, (firstLines.get(first) || 0) + 1);
      }
      if (last.length <= 100) {
        lastLines.set(last, (lastLines.get(last) || 0) + 1);
      }
    }

    const threshold = Math.ceil(pages.length * 0.5);
    const repeatedHeaders = new Set(
      [...firstLines.entries()]
        .filter(([, count]) => count >= threshold)
        .map(([line]) => line)
    );
    const repeatedFooters = new Set(
      [...lastLines.entries()]
        .filter(([, count]) => count >= threshold)
        .map(([line]) => line)
    );

    if (repeatedHeaders.size === 0 && repeatedFooters.size === 0) return;

    for (const p of pages) {
      if (!p.text) continue;
      const lines = p.text.split("\n");
      if (lines.length >= 3 && repeatedHeaders.has(lines[0].trim())) {
        lines.shift();
      }
      if (
        lines.length >= 2 &&
        repeatedFooters.has(lines[lines.length - 1].trim())
      ) {
        lines.pop();
      }
      p.text = this.cleanPageText(lines.join("\n"));
      p.charCount = p.text.length;
      p.isScanned = p.charCount < 25;
    }
  }

  /**
   * Extracts text, page structure, and scanned/garbled/encrypted detection from PDF buffer.
   */
  public static async extractDocumentContent(
    fileBuffer: Buffer,
    fileName: string,
    options?: { password?: string }
  ): Promise<{
    pages: PageExtractItem[];
    totalPages: number;
    fullText: string;
  }> {
    if (!fileBuffer || fileBuffer.length === 0) {
      throw new AppError(400, "EmptyPayload", "The uploaded file is empty.", {
        reason: "The selected PDF file contains 0 bytes.",
        recoveryAction: "Select a non-empty PDF document and try again.",
      });
    }

    if (!fileBuffer.subarray(0, 5).toString("ascii").startsWith("%PDF-")) {
      throw new AppError(
        400,
        "InvalidPdf",
        `File '${fileName}' is not a valid PDF document.`,
        {
          reason: `File '${fileName}' does not have a valid %PDF- header.`,
          recoveryAction: "Select a valid .pdf file and try again.",
        }
      );
    }

    const parser = new PDFParse({
      data: fileBuffer,
      ...(options?.password ? { password: options.password } : {}),
    });
    try {
      const textResult = await parser.getText({
        parseHyperlinks: true,
      });

      const pages: PageExtractItem[] = [];

      for (let i = 0; i < textResult.pages.length; i++) {
        const pageObj = textResult.pages[i];
        const pageText = this.cleanPageText(pageObj.text || "");
        const charCount = pageText.length;
        const isGarbled = this.isGarbledText(pageText);
        const isScanned = !isGarbled && charCount < 25;

        pages.push({
          pageNumber: pageObj.num || i + 1,
          text: isGarbled ? "" : pageText,
          charCount: isGarbled ? 0 : charCount,
          isScanned,
          isGarbled,
          ...(isGarbled
            ? { extractionError: "Unsupported font encoding or garbled characters" }
            : {}),
        });
      }

      this.stripRepeatedHeadersAndFooters(pages);

      const fullText = pages
        .map((p) => `<!-- Page ${p.pageNumber} -->\n${p.text}`)
        .join("\n\n")
        .trim();

      return {
        pages,
        totalPages: textResult.total || pages.length,
        fullText,
      };
    } catch (err: any) {
      if (err instanceof AppError) throw err;
      const msg = String(err?.message || "");
      const lower = msg.toLowerCase();

      if (
        lower.includes("password") ||
        lower.includes("encrypt") ||
        err?.name === "PasswordException"
      ) {
        throw new AppError(
          422,
          "EncryptedPdfError",
          "This PDF is password-protected or encrypted and cannot be read without unlocking.",
          {
            reason: "The PDF requires a password to decrypt its text streams.",
            recoveryAction:
              "Unlock the PDF using the Unlock PDF tool or provide the document password.",
          }
        );
      }

      if (
        lower.includes("invalid pdf") ||
        lower.includes("corrupt") ||
        lower.includes("xref") ||
        lower.includes("bad") ||
        lower.includes("stream") ||
        lower.includes("unexpected") ||
        lower.includes("format") ||
        err?.name === "InvalidPDFException"
      ) {
        throw new AppError(
          422,
          "CorruptedPdfError",
          `The PDF file '${fileName}' appears to be corrupted or structurally invalid.`,
          {
            reason: msg || "Invalid PDF cross-reference table or damaged stream.",
            recoveryAction:
              "Re-export the document as PDF or repair it before summarizing.",
          }
        );
      }

      throw new AppError(
        422,
        "PdfParseError",
        `Failed to parse PDF document content: ${msg}`,
        {
          reason: msg || "Unexpected PDF parsing failure.",
          recoveryAction:
            "Try re-exporting the PDF or running OCR if the document is scanned.",
        }
      );
    } finally {
      await parser.destroy().catch(() => {});
    }
  }

  private static resolveSummaryLanguage(rawLanguage?: string): {
    code: string;
    name: string;
  } {
    const candidate = (rawLanguage || "en").trim().toLowerCase();
    if (SUPPORTED_LANGUAGES[candidate]) {
      return { code: candidate, name: SUPPORTED_LANGUAGES[candidate] };
    }
    const foundEntry = Object.entries(SUPPORTED_LANGUAGES).find(
      ([, name]) => name.toLowerCase() === candidate
    );
    if (foundEntry) {
      return { code: foundEntry[0], name: foundEntry[1] };
    }
    throw new AppError(
      400,
      "UnsupportedLanguage",
      `Summary language '${rawLanguage}' is not supported. Supported languages: ${Object.values(SUPPORTED_LANGUAGES).join(", ")}.`,
      {
        reason: `Language '${rawLanguage}' is not in the supported language list.`,
        recoveryAction: "Select English or another supported output language.",
      }
    );
  }

  private static buildPageAwareChunks(pages: PageExtractItem[]): string[] {
    const chunks: string[] = [];
    let current = "";

    for (const page of pages) {
      if (!page.text) continue;
      const section = `<!-- Page ${page.pageNumber} -->\n${page.text}`;
      if (section.length > this.SUMMARY_CHUNK_CHARS) {
        if (current) {
          chunks.push(current);
          current = "";
        }
        // Split very dense single page along paragraph boundaries
        const paragraphs = page.text.split(/\n{2,}/);
        let sub = `<!-- Page ${page.pageNumber} -->\n`;
        for (const para of paragraphs) {
          if (
            sub.length + para.length + 2 > this.SUMMARY_CHUNK_CHARS &&
            sub.length > 30
          ) {
            chunks.push(sub.trim());
            sub = `<!-- Page ${page.pageNumber} (cont.) -->\n${para}`;
          } else {
            sub += (sub.endsWith("\n") ? "" : "\n\n") + para;
          }
        }
        if (sub.trim()) chunks.push(sub.trim());
        continue;
      }

      if (
        current.length + section.length + 2 > this.SUMMARY_CHUNK_CHARS &&
        current.length > 0
      ) {
        chunks.push(current);
        current = section;
      } else {
        current = current ? `${current}\n\n${section}` : section;
      }
    }

    if (current) chunks.push(current);
    return chunks;
  }

  private static safeParseAiJson(rawText: string, fallbackTitle: string): any {
    const cleaned = (rawText || "")
      .trim()
      .replace(/^```json\s*/i, "")
      .replace(/^```\s*/i, "")
      .replace(/```$/i, "")
      .trim();
    try {
      return JSON.parse(cleaned);
    } catch {
      return {
        summary: rawText,
        keyTopics: [fallbackTitle],
        importantFindings: [],
        importantDefinitions: [],
        chapterBreakdown: [],
        conclusion: "",
        actionableRecommendations: [],
        pageReferences: [],
      };
    }
  }

  /**
   * AI PDF Summarizer pipeline with OCR fallback support, page-based chunking, and rich failure reporting.
   */
  public static async summarize(
    userId: string,
    options: SummarizeOptions
  ): Promise<SummaryResultDto> {
    const startTime = Date.now();
    const length: SummaryLength = options.length || "MEDIUM";
    const { code: langCode, name: langName } = this.resolveSummaryLanguage(
      options.language
    );

    const { pages, totalPages } = await this.extractDocumentContent(
      options.fileBuffer,
      options.fileName,
      { password: options.password }
    );

    // Merge OCR text if supplied (e.g., from client-side OCR on scanned pages)
    let usedOcr = false;
    if (options.pageTexts && options.pageTexts.length > 0) {
      const byPage = new Map<number, string>(
        options.pageTexts
          .filter((p) => p.text && p.text.trim().length > 0)
          .map((p) => [p.pageNumber, this.cleanPageText(p.text)])
      );
      for (const page of pages) {
        if ((page.isScanned || page.isGarbled || page.charCount < 25) && byPage.has(page.pageNumber)) {
          const ocrPageText = byPage.get(page.pageNumber)!;
          page.text = ocrPageText;
          page.charCount = ocrPageText.length;
          page.isScanned = false;
          page.isGarbled = false;
          delete page.extractionError;
          usedOcr = true;
        }
      }
    } else if (options.ocrText && options.ocrText.trim().length > 0) {
      const cleanedOcr = this.cleanPageText(options.ocrText);
      const firstEmpty = pages.find((p) => p.isScanned || p.isGarbled || p.charCount < 25);
      if (firstEmpty) {
        firstEmpty.text = cleanedOcr;
        firstEmpty.charCount = cleanedOcr.length;
        firstEmpty.isScanned = false;
        firstEmpty.isGarbled = false;
        delete firstEmpty.extractionError;
        usedOcr = true;
      }
    }

    const processedPages = pages
      .filter((p) => !p.isScanned && !p.isGarbled && p.charCount >= 25)
      .map((p) => p.pageNumber);
    const scannedPages = pages
      .filter((p) => p.isScanned)
      .map((p) => p.pageNumber);
    const garbledPages = pages
      .filter((p) => p.isGarbled)
      .map((p) => p.pageNumber);
    const failedPages = pages
      .filter((p) => p.isScanned || p.isGarbled || p.charCount < 25)
      .map((p) => p.pageNumber);

    if (processedPages.length === 0) {
      if (garbledPages.length > 0) {
        throw new AppError(
          422,
          "UnsupportedEncodingError",
          "Text extraction failed due to unsupported fonts or garbled character encoding.",
          {
            reason: `Pages ${garbledPages.join(", ")} contain unreadable or unsupported font encodings.`,
            recoveryAction:
              "Run OCR on this PDF or re-export it with embedded standard fonts.",
            totalPages,
            failedPages: garbledPages,
            scannedPages,
          }
        );
      }

      if (scannedPages.length > 0) {
        throw new AppError(
          422,
          "ScannedPdfOcrRequired",
          "This PDF appears to be scanned or image-based. OCR is required before summarizing.",
          {
            reason: `All ${scannedPages.length} page(s) contain little or no selectable text.`,
            recoveryAction:
              "Tap 'Run OCR & Summarize' to extract text from the scanned pages.",
            totalPages,
            scannedPages,
            failedPages: scannedPages,
          }
        );
      }

      throw new AppError(
        422,
        "EmptyPdfError",
        "The provided PDF contains no extractable text to summarize.",
        {
          reason: "No readable text content was found on any page.",
          recoveryAction:
            "Verify the PDF has text content or run OCR if it contains scanned images.",
          totalPages,
          failedPages,
          scannedPages,
        }
      );
    }

    if (failedPages.length > 0 && options.allowPartial === false) {
      throw new AppError(
        422,
        "PartialExtractionError",
        `Incomplete extraction: pages ${failedPages.join(", ")} could not be extracted.`,
        {
          reason: `${failedPages.length} of ${totalPages} page(s) failed extraction (pages: ${failedPages.join(", ")}).`,
          recoveryAction:
            "Run OCR on the scanned pages or choose 'Summarize Extracted Pages' to continue with partial content.",
          totalPages,
          processedPages,
          failedPages,
          scannedPages,
        }
      );
    }

    if (totalPages > this.MAX_SUMMARY_PAGES) {
      throw new AppError(
        413,
        "DocumentTooLargeError",
        `Document has ${totalPages} pages, exceeding the ${this.MAX_SUMMARY_PAGES}-page summarization limit.`,
        {
          reason: `Processing limit of ${this.MAX_SUMMARY_PAGES} pages exceeded.`,
          recoveryAction:
            "Use Split PDF to divide the document into smaller sections and summarize each part.",
          totalPages,
        }
      );
    }

    const usablePages = pages.filter(
      (p) => !p.isScanned && !p.isGarbled && p.charCount >= 25
    );
    const totalUsableChars = usablePages.reduce((sum, p) => sum + p.charCount, 0);
    if (totalUsableChars > this.MAX_SUMMARY_CHARS) {
      throw new AppError(
        413,
        "DocumentTooLargeError",
        `Extracted text (${totalUsableChars.toLocaleString()} chars) exceeds the ${this.MAX_SUMMARY_CHARS.toLocaleString()}-character processing limit.`,
        {
          reason: "Document text volume exceeds single-job AI processing capacity.",
          recoveryAction:
            "Split the PDF into smaller page ranges and summarize each part.",
          totalPages,
        }
      );
    }

    if (!AiProviderManager.isConfigured()) {
      throw new AppError(
        503,
        "AiProviderUnavailable",
        "AI summarization service is currently unavailable or not configured.",
        {
          reason: "No AI provider key (OPENAI_API_KEY or GEMINI_API_KEY) is active on the server.",
          recoveryAction: "Retry later or contact support if this persists.",
        }
      );
    }

    const isPartialExtraction = failedPages.length > 0;
    const extractionWarning = isPartialExtraction
      ? `Partial extraction: summarized ${processedPages.length} of ${totalPages} pages. Pages ${failedPages.join(", ")} had no extractable text.`
      : undefined;

    // Build mode & length instructions
    let modeInstruction = "";
    switch (options.mode) {
      case "QUICK":
        modeInstruction =
          "Generate a QUICK SUMMARY. Provide a concise high-level overview of the document, the main topic, core key points, and a 2-sentence conclusion.";
        break;
      case "DETAILED":
        modeInstruction =
          "Generate a DETAILED SUMMARY. Provide an in-depth breakdown covering document context, major sections, comprehensive findings, important definitions, actionable implications, and an analytical conclusion.";
        break;
      case "BULLET":
        modeInstruction =
          "Generate a BULLET POINT SUMMARY. Synthesize all essential facts, figures, and data into a clearly categorized bulleted list. Highlight key facts and page numbers.";
        break;
      case "EXECUTIVE":
        modeInstruction =
          "Generate an EXECUTIVE SUMMARY. Structure precisely into: 1. Strategic Objectives, 2. Key Findings, 3. Critical Risks/Observations, 4. Conclusions & Actionable Recommendations.";
        break;
      case "CHAPTER":
        modeInstruction =
          "Generate a CHAPTER-WISE / SECTION-WISE SUMMARY. Identify distinct document chapters or thematic sections, populate chapterBreakdown with page ranges, and include explicit [Page X] citations.";
        break;
      case "CUSTOM":
        modeInstruction = `Follow this custom user instruction strictly:\n"${options.customInstruction || "Summarize the key takeaways."}"`;
        break;
    }

    const lengthInstruction =
      length === "SHORT"
        ? "Target summary length: SHORT (concise 1-2 paragraphs, max 3-5 key findings)."
        : length === "LONG"
          ? "Target summary length: LONG (comprehensive multi-section analysis with thorough evidence and page citations)."
          : "Target summary length: MEDIUM (balanced overview, clear key findings, and structured takeaways).";

    const languageInstruction = `Write the entire output (summary, topics, findings, definitions, chapters, conclusion, recommendations) in ${langName}.`;

    const systemPrompt = `You are Vertex AI Document Summarizer.
Analyze the provided document text and generate an accurate, hallucination-free summary strictly grounded in the source pages.
Do not invent facts not present in the document. Include [Page X] references wherever possible.
Respond in valid JSON format with this exact structure:
{
  "summary": "Full formatted markdown summary text with Document Overview and key sections",
  "keyTopics": ["Topic 1", "Topic 2", "Topic 3"],
  "importantFindings": ["Finding 1 with facts/data [Page X]", "Finding 2"],
  "importantDefinitions": ["Term: definition from document [Page X]"],
  "chapterBreakdown": [{"chapterTitle": "Section name", "pageRange": "Pages 1-3", "summary": "Section summary"}],
  "conclusion": "Clear synthesized conclusion",
  "actionableRecommendations": ["Recommendation 1", "Recommendation 2"],
  "pageReferences": [{"page": 1, "topic": "Brief topic"}]
}`;

    const chunks = this.buildPageAwareChunks(usablePages);
    let completionText = "";
    let completionModel = "";
    let totalTokensUsed = 0;

    try {
      if (chunks.length === 1) {
        const userPrompt = `${modeInstruction}\n${lengthInstruction}\n${languageInstruction}\n\nDOCUMENT TEXT:\n${chunks[0]}`;
        const completion = await AiProviderManager.generateCompletion(userPrompt, {
          systemPrompt,
          responseFormat: "json",
          temperature: 0.2,
          maxTokens: length === "LONG" ? 3200 : length === "SHORT" ? 1400 : 2400,
        });
        completionText = completion.text;
        completionModel = completion.model;
        totalTokensUsed = completion.tokensUsed;
      } else {
        // Page-based map-reduce chunking for large PDFs
        const chunkNotes: string[] = [];
        for (let i = 0; i < chunks.length; i++) {
          const chunkPrompt = `Extract all key topics, facts, definitions, findings, and page citations ([Page X]) from Chunk ${i + 1} of ${chunks.length} of "${options.fileName}". Output concise structured markdown notes in ${langName}:\n\n${chunks[i]}`;
          const part = await AiProviderManager.generateCompletion(chunkPrompt, {
            systemPrompt:
              "You are a precise document analyst. Extract factual notes with [Page X] references without inventing details.",
            responseFormat: "text",
            temperature: 0.15,
            maxTokens: 1200,
          });
          totalTokensUsed += part.tokensUsed;
          completionModel = part.model;
          chunkNotes.push(`=== CHUNK ${i + 1} ===\n${part.text}`);
        }

        const synthesisPrompt = `${modeInstruction}\n${lengthInstruction}\n${languageInstruction}\n\nSynthesize the following chunk-by-chunk notes from "${options.fileName}" (${totalPages} total pages) into the final structured JSON summary:\n\n${chunkNotes.join("\n\n").slice(0, 22000)}`;
        const finalCompletion = await AiProviderManager.generateCompletion(
          synthesisPrompt,
          {
            systemPrompt,
            responseFormat: "json",
            temperature: 0.2,
            maxTokens: length === "LONG" ? 3200 : 2500,
          }
        );
        completionText = finalCompletion.text;
        completionModel = finalCompletion.model;
        totalTokensUsed += finalCompletion.tokensUsed;
      }
    } catch (err: any) {
      if (err instanceof AppError) throw err;
      throw new AppError(
        503,
        "AiServiceError",
        `AI summarization failed: ${err?.message || "Service temporarily unavailable."}`,
        {
          reason: err?.message || "Upstream AI provider request failed or timed out.",
          recoveryAction: "Wait a moment and tap Retry, or switch to Quick summary mode.",
        }
      );
    }

    const parsedResponse = this.safeParseAiJson(completionText, options.fileName);
    const durationMs = Date.now() - startTime;

    const summaryText = parsedResponse.summary || completionText;
    const keyTopics = Array.isArray(parsedResponse.keyTopics) ? parsedResponse.keyTopics : [];
    const importantFindings = Array.isArray(parsedResponse.importantFindings)
      ? parsedResponse.importantFindings
      : [];
    const importantDefinitions = Array.isArray(parsedResponse.importantDefinitions)
      ? parsedResponse.importantDefinitions
      : [];
    const chapterBreakdown = Array.isArray(parsedResponse.chapterBreakdown)
      ? parsedResponse.chapterBreakdown
      : [];
    const conclusion = parsedResponse.conclusion || "";
    const actionableRecommendations = Array.isArray(
      parsedResponse.actionableRecommendations
    )
      ? parsedResponse.actionableRecommendations
      : [];
    const pageReferences = Array.isArray(parsedResponse.pageReferences)
      ? parsedResponse.pageReferences
      : [];

    // Persist in AiJob history
    const aiJob = await prisma.aiJob.create({
      data: {
        userId,
        documentId: options.documentId || null,
        jobType: "SUMMARIZATION",
        status: "COMPLETED",
        progress: 100,
        metadata: {
          title: options.fileName,
          mode: options.mode,
          summaryLength: length,
          language: langCode,
          durationMs,
          pageCount: totalPages,
          processedPages,
          failedPages,
          scannedPages,
          usedOcr,
          isPartialExtraction,
          extractionWarning,
          summary: summaryText,
          keyTopics,
          importantFindings,
          importantDefinitions,
          chapterBreakdown,
          conclusion,
          actionableRecommendations,
          pageReferences,
          model: completionModel,
          tokensUsed: totalTokensUsed,
        },
      },
    });

    return {
      documentTitle: options.fileName,
      totalPages,
      processedPages,
      failedPages,
      scannedPages,
      usedOcr,
      isPartialExtraction,
      ...(extractionWarning ? { extractionWarning } : {}),
      summary: summaryText,
      keyTopics,
      importantFindings,
      importantDefinitions,
      chapterBreakdown,
      conclusion,
      actionableRecommendations,
      pageReferences,
      summaryLength: length,
      language: langCode,
      durationMs,
      jobId: aiJob.id,
    };
  }

  /**
   * PDF Document Translation pipeline.
   */
  public static async translate(
    userId: string,
    options: TranslateOptions
  ): Promise<TranslateResultDto> {
    const startTime = Date.now();

    // Language validation
    const targetLangLower = options.targetLanguage.toLowerCase().trim();
    const targetLangName =
      SUPPORTED_LANGUAGES[targetLangLower] ||
      Object.values(SUPPORTED_LANGUAGES).find(
        (v) => v.toLowerCase() === targetLangLower
      );

    if (!targetLangName) {
      throw new AppError(
        400,
        "UnsupportedLanguage",
        `Target language '${options.targetLanguage}' is not supported. Supported languages: ${Object.values(SUPPORTED_LANGUAGES).join(", ")}`
      );
    }

    let sourceText = "";
    let pageRefs: number[] = [];

    if (options.mode === "SELECTED_TEXT") {
      if (!options.selectedText || options.selectedText.trim().length === 0) {
        throw new AppError(
          400,
          "InvalidInput",
          "Selected text mode requires non-empty selectedText input."
        );
      }
      sourceText = options.selectedText.trim();
      pageRefs = [1];
    } else {
      const { pages } = await this.extractDocumentContent(
        options.fileBuffer,
        options.fileName
      );

      let targetPages = pages;
      if (options.mode === "SELECTED_PAGES" && options.selectedPages?.length) {
        const filterSet = new Set(options.selectedPages);
        targetPages = pages.filter((p) => filterSet.has(p.pageNumber));
      }

      if (targetPages.length === 0) {
        throw new AppError(
          422,
          "NoPagesSelected",
          "No valid pages selected for translation."
        );
      }

      sourceText = targetPages
        .map((p) => `--- Page ${p.pageNumber} ---\n${p.text}`)
        .join("\n\n");
      pageRefs = targetPages.map((p) => p.pageNumber);
    }

    if (!sourceText.trim()) {
      throw new AppError(
        422,
        "EmptyTextError",
        "The selected document or text contains no content to translate."
      );
    }

    if (!AiProviderManager.isConfigured()) {
      throw new AppError(
        503,
        "AiProviderUnavailable",
        "No AI provider is configured. Please configure an API key (e.g., OPENAI_API_KEY or GEMINI_API_KEY) in the backend environment."
      );
    }

    const systemPrompt = `You are a professional multilingual document translator for Vertex Docs.
Translate accurately from ${options.sourceLanguage === "auto" ? "the detected source language" : options.sourceLanguage} into ${targetLangName}.
Rules:
1. Output ONLY the translated text in ${targetLangName} with natural grammar and proper Unicode script.
2. Preserve numbers, bullet formatting, and page marker lines (--- Page X ---).${options.mode === "SIMPLIFIED" ? `\n3. After the translation, add a brief simplified summary in ${targetLangName}.` : ""}
3. Do not repeat phrases or add meta commentary.`;

    const maxChunkChars = 9000;
    const chunks: string[] = [];
    if (sourceText.length <= maxChunkChars) {
      chunks.push(sourceText);
    } else {
      const paragraphs = sourceText.split(/\n{2,}/);
      let current = "";
      for (const para of paragraphs) {
        if (current.length + para.length + 2 > maxChunkChars && current.length > 0) {
          chunks.push(current);
          current = para;
        } else {
          current = current ? `${current}\n\n${para}` : para;
        }
      }
      if (current) {
        chunks.push(current);
      }
    }

    const translatedChunks: string[] = [];
    for (const chunk of chunks) {
      const userPrompt = `Translate the following document content into ${targetLangName}:\n\n${chunk}`;
      const scaledMaxTokens = Math.min(3000, Math.max(512, Math.ceil(chunk.length * 2)));
      const completion = await AiProviderManager.generateCompletion(userPrompt, {
        systemPrompt,
        temperature: 0.1,
        maxTokens: scaledMaxTokens,
      });
      if (completion.text && completion.text.trim().length > 0) {
        translatedChunks.push(completion.text.trim());
      }
    }

    const durationMs = Date.now() - startTime;
    const translatedText = translatedChunks.join("\n\n").trim();

    if (!translatedText) {
      throw new AppError(
        502,
        "EmptyTranslationResponse",
        "The translation provider returned an empty response. Please try again."
      );
    }

    // Generate side-by-side comparative entries
    const originalParas = sourceText
      .split(/\n{2,}/)
      .map((p) => p.trim())
      .filter(Boolean);
    const translatedParas = translatedText
      .split(/\n{2,}/)
      .map((p) => p.trim())
      .filter(Boolean);

    const sideBySideEntries: Array<{ original: string; translated: string; pageNumber?: number }> = [];
    const maxLen = Math.max(originalParas.length, translatedParas.length);

    for (let i = 0; i < maxLen; i++) {
      sideBySideEntries.push({
        original: originalParas[i] || "",
        translated: translatedParas[i] || "",
      });
    }

    // Persist in history
    const aiJob = await prisma.aiJob.create({
      data: {
        userId,
        documentId: options.documentId || null,
        jobType: "TRANSLATION",
        status: "COMPLETED",
        progress: 100,
        metadata: {
          title: options.fileName,
          sourceLanguage: options.sourceLanguage,
          targetLanguage: targetLangName,
          mode: options.mode,
          durationMs,
          pageReferences: pageRefs,
          originalPreview: sourceText.slice(0, 200),
          translatedPreview: translatedText.slice(0, 200),
          translatedText,
          originalText: sourceText,
        },
      },
    });

    return {
      documentTitle: options.fileName,
      sourceLanguage: options.sourceLanguage,
      targetLanguage: targetLangName,
      mode: options.mode,
      originalText: sourceText,
      translatedText,
      sideBySideEntries,
      pageReferences: pageRefs,
      durationMs,
      jobId: aiJob.id,
    };
  }

  /**
   * PDF to Markdown Converter (Structure-aware, works offline).
   */
  public static async convertToMarkdown(
    userId: string,
    options: MarkdownOptions
  ): Promise<MarkdownResultDto> {
    const startTime = Date.now();
    const { pages, totalPages } = await this.extractDocumentContent(
      options.fileBuffer,
      options.fileName
    );

    let markdown = `# ${options.fileName.replace(/\.pdf$/i, "")}\n\n`;
    let headingCount = 1;
    let tableCount = 0;
    const unprocessablePages: number[] = [];

    for (const page of pages) {
      if (page.isScanned && page.charCount < 10) {
        unprocessablePages.push(page.pageNumber);
      }

      if (options.includePageBreaks !== false) {
        markdown += `\n---\n\n### Page ${page.pageNumber}\n\n`;
        headingCount++;
      }

      const lines = page.text.split("\n");
      let inTable = false;
      let tableRows: string[][] = [];

      for (let i = 0; i < lines.length; i++) {
        const rawLine = lines[i];
        const trimmed = rawLine.trim();

        if (!trimmed) {
          if (inTable && tableRows.length > 0) {
            markdown += this.renderMarkdownTable(tableRows) + "\n\n";
            tableCount++;
            inTable = false;
            tableRows = [];
          }
          continue;
        }

        // Detect tabular columns (e.g. separated by multiple spaces or pipe)
        const columns = trimmed.split(/\s{2,}|\t|\|/).map((c) => c.trim()).filter(Boolean);
        if (options.detectTables !== false && columns.length >= 2 && columns.every((c) => c.length < 50)) {
          inTable = true;
          tableRows.push(columns);
          continue;
        } else if (inTable) {
          markdown += this.renderMarkdownTable(tableRows) + "\n\n";
          tableCount++;
          inTable = false;
          tableRows = [];
        }

        // Heading heuristic: Short uppercase or capitalised line without trailing period
        if (
          trimmed.length < 60 &&
          !trimmed.endsWith(".") &&
          !trimmed.startsWith("-") &&
          !trimmed.startsWith("*") &&
          /^[A-Z0-9\s:_-]+$/.test(trimmed) &&
          trimmed.length > 3
        ) {
          markdown += `## ${trimmed}\n\n`;
          headingCount++;
        } else if (trimmed.startsWith("•") || trimmed.startsWith("- ") || trimmed.startsWith("* ")) {
          // Bullet list
          markdown += `- ${trimmed.replace(/^[•\-\*]\s*/, "")}\n`;
        } else if (/^\d+[\.\)]\s+/.test(trimmed)) {
          // Numbered list
          markdown += `${trimmed}\n`;
        } else {
          // Normal paragraph
          markdown += `${trimmed}\n\n`;
        }
      }

      if (inTable && tableRows.length > 0) {
        markdown += this.renderMarkdownTable(tableRows) + "\n\n";
        tableCount++;
      }
    }

    const durationMs = Date.now() - startTime;
    const wordCount = markdown.split(/\s+/).filter(Boolean).length;

    // Persist in history
    const aiJob = await prisma.aiJob.create({
      data: {
        userId,
        documentId: options.documentId || null,
        jobType: "CONVERSION",
        status: "COMPLETED",
        progress: 100,
        metadata: {
          title: options.fileName,
          conversionType: "MARKDOWN",
          durationMs,
          pageCount: totalPages,
          headingCount,
          tableCount,
          wordCount,
          markdownPreview: markdown.slice(0, 300),
          markdown,
        },
      },
    });

    return {
      documentTitle: options.fileName,
      markdown: markdown.trim(),
      headingCount,
      tableCount,
      wordCount,
      pageCount: totalPages,
      unprocessablePages,
      durationMs,
      jobId: aiJob.id,
    };
  }

  /**
   * Helper to format extracted table rows as standard GitHub Flavored Markdown.
   */
  private static renderMarkdownTable(rows: string[][]): string {
    if (rows.length === 0) return "";
    const colCount = Math.max(...rows.map((r) => r.length));
    if (colCount < 2) return rows.map((r) => r.join(" ")).join("\n");

    const header = rows[0];
    while (header.length < colCount) header.push("");
    const separator = Array(colCount).fill("---");

    let md = `| ${header.join(" | ")} |\n| ${separator.join(" | ")} |\n`;
    for (let i = 1; i < rows.length; i++) {
      const row = rows[i];
      while (row.length < colCount) row.push("");
      md += `| ${row.join(" | ")} |\n`;
    }
    return md;
  }

  /**
   * AI-powered grounded Question & Answer Generator (Tool 72).
   */
  public static async generateQuestions(
    options: QuestionGenerateOptions,
    userId: string
  ): Promise<QuestionGenerateResultDto> {
    const startTime = Date.now();
    const { pages, totalPages, fullText } = await this.extractDocumentContent(
      options.fileBuffer,
      options.fileName
    );

    if (!fullText || fullText.trim().length === 0) {
      throw new AppError(
        422,
        "NoTextExtracted",
        "The PDF contains no extractable text. Please run OCR before generating questions."
      );
    }

    // Determine target page subset if pageRange is specified
    let targetPages = pages.filter((p: PageExtractItem) => !p.isScanned && p.text.length > 30);
    if (options.pageRange && options.pageRange.trim().length > 0) {
      const allowedPages = new Set<number>();
      for (const part of options.pageRange.split(",")) {
        const trimmed = part.trim();
        if (trimmed.includes("-")) {
          const [startStr, endStr] = trimmed.split("-");
          const start = parseInt(startStr, 10);
          const end = parseInt(endStr, 10);
          if (!isNaN(start) && !isNaN(end)) {
            for (let p = start; p <= end; p++) allowedPages.add(p);
          }
        } else {
          const p = parseInt(trimmed, 10);
          if (!isNaN(p)) allowedPages.add(p);
        }
      }
      if (allowedPages.size > 0) {
        targetPages = targetPages.filter((p: PageExtractItem) => allowedPages.has(p.pageNumber));
      }
    }

    if (targetPages.length === 0) {
      targetPages = pages;
    }

    const count = Math.min(Math.max(options.count || 5, 3), 20);
    const difficulty: QuestionDifficulty = options.difficulty || "MEDIUM";
    const requestedTypes: QuestionType[] =
      options.questionTypes && options.questionTypes.length > 0
        ? options.questionTypes
        : ["MCQ", "TRUE_FALSE", "SHORT_ANSWER"];

    let questions: GeneratedQuestionDto[] = [];

    // Attempt AI provider completion if configured
    if (AiProviderManager.isConfigured()) {
      try {
        const textPayload = targetPages
          .map((p: PageExtractItem) => `--- [Page ${p.pageNumber}] ---\n${p.text}`)
          .join("\n\n");

        const prompt = `You are an expert educational examiner and document comprehension specialist.
Analyze the following document text and generate exactly ${count} grounded questions at ${difficulty} difficulty level.
Only generate question types from this list: ${requestedTypes.join(", ")}.

CRITICAL GROUNDING RULES:
1. Every question MUST be strictly grounded in the document text provided below.
2. Provide the exact page number ('pageReference') where the question content is found.
3. Provide a verbatim excerpt ('groundedSnippet') of 1-3 sentences from that page proving the answer.
4. For MCQ questions, provide 4 options where exactly one is correct.
5. For TRUE_FALSE questions, provide 2 options: ["True", "False"].
6. For other types (SHORT_ANSWER, LONG_ANSWER, INTERVIEW, EXAM_PREP), options must be an empty array [].
7. Provide an informative 'explanation' explaining why the answer is correct based on the text.

Respond ONLY with a JSON object in this exact schema:
{
  "questions": [
    {
      "id": "q1",
      "question": "Clear question text?",
      "type": "MCQ",
      "difficulty": "${difficulty}",
      "options": ["A", "B", "C", "D"],
      "correctAnswer": "A",
      "explanation": "Clear explanation citing the facts.",
      "pageReference": 1,
      "groundedSnippet": "Verbatim quote from page 1."
    }
  ]
}

DOCUMENT CONTENT:
${textPayload.slice(0, 24000)}`;

        const completion = await AiProviderManager.generateCompletion(prompt, {
          responseFormat: "json",
          temperature: 0.3,
        });

        const parsed = JSON.parse(completion.text);
        if (parsed.questions && Array.isArray(parsed.questions) && parsed.questions.length > 0) {
          questions = parsed.questions.map((q: any, idx: number) => ({
            id: q.id || `q_${Date.now()}_${idx + 1}`,
            question: String(q.question || "").trim(),
            type: (q.type as QuestionType) || "MCQ",
            difficulty: (q.difficulty as QuestionDifficulty) || difficulty,
            options: Array.isArray(q.options) ? q.options.map(String) : [],
            correctAnswer: String(q.correctAnswer || "").trim(),
            explanation: String(q.explanation || "").trim(),
            pageReference: typeof q.pageReference === "number" ? q.pageReference : 1,
            groundedSnippet: String(q.groundedSnippet || "").trim(),
          }));
        }
      } catch (err) {
        console.warn("[PdfIntelligenceService] LLM question generation fallback to deterministic NLP:", err);
      }
    }

    // Fallback deterministic grounded question generation
    if (questions.length === 0) {
      questions = this.generateDeterministicQuestions(targetPages, requestedTypes, difficulty, count);
    }

    const durationMs = Date.now() - startTime;

    // Persist in AI Job History
    const aiJob = await prisma.aiJob.create({
      data: {
        userId,
        documentId: options.documentId || null,
        jobType: "QUESTION_GENERATION",
        status: "COMPLETED",
        progress: 100,
        metadata: {
          title: options.fileName,
          questionCount: questions.length,
          difficulty,
          requestedTypes,
          durationMs,
          questions: questions as any,
        },
      },
    });

    return {
      documentTitle: options.fileName,
      totalPages,
      questions,
      durationMs,
      jobId: aiJob.id,
    };
  }

  /**
   * Deterministic rule-based NLP question generator for offline/unconfigured environments.
   * Extracts factual assertions, definitions, and data points directly from document text.
   */
  private static generateDeterministicQuestions(
    pages: PageExtractItem[],
    requestedTypes: QuestionType[],
    difficulty: QuestionDifficulty,
    targetCount: number
  ): GeneratedQuestionDto[] {
    const questions: GeneratedQuestionDto[] = [];
    const sentenceCandidates: Array<{
      sentence: string;
      pageNumber: number;
      isDefinition: boolean;
      term?: string;
      definition?: string;
    }> = [];

    // Extract sentences across target pages
    for (const page of pages) {
      const rawSentences = page.text
        .replace(/\r\n/g, "\n")
        .split(/(?<=[.?!])\s+/)
        .map((s) => s.trim())
        .filter((s) => s.length >= 35 && s.length <= 250);

      for (const sent of rawSentences) {
        // Detect definitions like "X is defined as Y", "X refers to Y", "X is a Y"
        const defMatch = sent.match(/^([A-Z][A-Za-z0-9\s]{2,30})\s+(is defined as|refers to|means|is a|represents)\s+(.+)$/i);
        if (defMatch) {
          sentenceCandidates.push({
            sentence: sent,
            pageNumber: page.pageNumber,
            isDefinition: true,
            term: defMatch[1].trim(),
            definition: defMatch[3].trim(),
          });
        } else {
          sentenceCandidates.push({
            sentence: sent,
            pageNumber: page.pageNumber,
            isDefinition: false,
          });
        }
      }
    }

    if (sentenceCandidates.length === 0) {
      // Fallback if no clean sentences found
      sentenceCandidates.push({
        sentence: pages[0]?.text.slice(0, 150) || "Document overview and key details.",
        pageNumber: pages[0]?.pageNumber || 1,
        isDefinition: false,
      });
    }

    let candIdx = 0;
    while (questions.length < targetCount) {
      const type = requestedTypes[questions.length % requestedTypes.length];
      const cand = sentenceCandidates[candIdx % sentenceCandidates.length];
      candIdx++;

      const qId = `gen_q_${questions.length + 1}`;
      const pageRef = cand.pageNumber;
      const snippet = cand.sentence;

      if (type === "MCQ") {
        if (cand.isDefinition && cand.term && cand.definition) {
          const correct = cand.definition.replace(/[.?!]$/, "");
          const distractors = [
            "A legacy protocol replaced by modern cloud architectures",
            "An optional configuration parameter with no operational impact",
            "A temporary cache mechanism cleared during system reboot",
          ];
          const allOptions = [correct, ...distractors].sort(() => Math.random() - 0.5);
          questions.push({
            id: qId,
            question: `According to the document, what does "${cand.term}" refer to?`,
            type: "MCQ",
            difficulty,
            options: allOptions,
            correctAnswer: correct,
            explanation: `The document defines "${cand.term}" on page ${pageRef}: "${snippet}"`,
            pageReference: pageRef,
            groundedSnippet: snippet,
          });
        } else {
          // General assertion MCQ
          const words = cand.sentence.split(/\s+/);
          const keyPhrase = words.slice(0, Math.min(6, words.length)).join(" ");
          const correct = cand.sentence;
          const distractors = [
            `The document explicitly rejects the assertion regarding ${keyPhrase}.`,
            `This guideline applies solely to deprecated versions of the specification.`,
            `None of the provided system conditions satisfy this requirement.`,
          ];
          const allOptions = [correct, ...distractors].sort(() => Math.random() - 0.5);
          questions.push({
            id: qId,
            question: `Which statement accurately reflects the document's findings regarding "${keyPhrase}"?`,
            type: "MCQ",
            difficulty,
            options: allOptions,
            correctAnswer: correct,
            explanation: `Confirmed by verbatim statement on page ${pageRef}.`,
            pageReference: pageRef,
            groundedSnippet: snippet,
          });
        }
      } else if (type === "TRUE_FALSE") {
        questions.push({
          id: qId,
          question: `True or False: "${cand.sentence}"`,
          type: "TRUE_FALSE",
          difficulty,
          options: ["True", "False"],
          correctAnswer: "True",
          explanation: `This statement is directly affirmed on page ${pageRef} of the document.`,
          pageReference: pageRef,
          groundedSnippet: snippet,
        });
      } else if (type === "SHORT_ANSWER") {
        const term = cand.term || cand.sentence.split(/\s+/).slice(0, 4).join(" ");
        questions.push({
          id: qId,
          question: `Briefly summarize the document's stance regarding "${term}".`,
          type: "SHORT_ANSWER",
          difficulty,
          options: [],
          correctAnswer: cand.sentence,
          explanation: `Reference details are established on page ${pageRef}.`,
          pageReference: pageRef,
          groundedSnippet: snippet,
        });
      } else if (type === "INTERVIEW") {
        questions.push({
          id: qId,
          question: `How would you explain the principle illustrated by this excerpt in a technical interview?\nContext: "${cand.sentence}"`,
          type: "INTERVIEW",
          difficulty,
          options: [],
          correctAnswer: `Explain how the document utilizes this principle: "${cand.sentence}" and its broader practical implications.`,
          explanation: `Refer to page ${pageRef} for the architectural context.`,
          pageReference: pageRef,
          groundedSnippet: snippet,
        });
      } else {
        // LONG_ANSWER or EXAM_PREP
        questions.push({
          id: qId,
          question: `Analyze and elaborate on the following statement from the text:\n"${cand.sentence}"`,
          type: type,
          difficulty,
          options: [],
          correctAnswer: `A thorough analysis must discuss the factual claim ("${cand.sentence}"), its contextual constraints, and implications described on page ${pageRef}.`,
          explanation: `Grounded in the context on page ${pageRef}.`,
          pageReference: pageRef,
          groundedSnippet: snippet,
        });
      }
    }

    return questions;
  }


  /**
   * Retrieves user's AI document history.
   */
  public static async listHistory(
    userId: string,
    filterType?: string
  ) {
    const whereClause: any = { userId };
    if (filterType && filterType !== "ALL") {
      whereClause.jobType = filterType.toUpperCase();
    } else {
      whereClause.jobType = {
        in: [
          "SUMMARIZATION",
          "TRANSLATION",
          "CONVERSION",
          "MARKDOWN_CONVERSION",
          "QUESTION_GENERATION",
        ],
      };
    }

    const jobs = await prisma.aiJob.findMany({
      where: whereClause,
      orderBy: { createdAt: "desc" },
      take: 50,
    });

    return jobs.map((job) => ({
      id: job.id,
      jobType: job.jobType,
      status: job.status,
      documentId: job.documentId,
      createdAt: job.createdAt,
      metadata: job.metadata,
    }));
  }

  /**
   * Deletes a specific history record verifying ownership.
   */
  public static async deleteHistory(userId: string, historyId: string) {
    const job = await prisma.aiJob.findFirst({
      where: { id: historyId, userId },
    });

    if (!job) {
      throw new AppError(
        404,
        "HistoryNotFound",
        "The requested history entry was not found or does not belong to your account."
      );
    }

    await prisma.aiJob.delete({
      where: { id: historyId },
    });

    return { success: true, message: "History record successfully deleted." };
  }
}
