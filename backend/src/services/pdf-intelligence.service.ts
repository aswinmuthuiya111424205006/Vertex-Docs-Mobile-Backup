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

export interface PageExtractItem {
  pageNumber: number;
  text: string;
  charCount: number;
  isScanned: boolean;
}

export interface SummarizeOptions {
  fileBuffer: Buffer;
  fileName: string;
  mode: SummaryMode;
  customInstruction?: string;
  documentId?: string;
}

export interface SummaryResultDto {
  documentTitle: string;
  totalPages: number;
  summary: string;
  keyTopics: string[];
  importantFindings: string[];
  conclusion: string;
  pageReferences: Array<{ page: number; topic: string }>;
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
  /**
   * Extracts text, page structure, and scanned page detection from PDF buffer.
   */
  public static async extractDocumentContent(
    fileBuffer: Buffer,
    fileName: string
  ): Promise<{
    pages: PageExtractItem[];
    totalPages: number;
    fullText: string;
  }> {
    if (!fileBuffer || fileBuffer.length === 0) {
      throw new AppError(400, "EmptyPayload", "The uploaded file is empty.");
    }

    if (!fileBuffer.subarray(0, 5).toString("ascii").startsWith("%PDF-")) {
      throw new AppError(
        400,
        "InvalidPdf",
        `File '${fileName}' is not a valid PDF document.`
      );
    }

    const parser = new PDFParse({ data: fileBuffer });
    try {
      const textResult = await parser.getText({
        parseHyperlinks: true,
      });

      const pages: PageExtractItem[] = [];
      let fullText = "";

      for (let i = 0; i < textResult.pages.length; i++) {
        const pageObj = textResult.pages[i];
        const pageText = (pageObj.text || "").trim();
        const charCount = pageText.length;
        const isScanned = charCount < 25; // Heuristic for scanned/image-only pages

        pages.push({
          pageNumber: pageObj.num || i + 1,
          text: pageText,
          charCount,
          isScanned,
        });

        fullText += (i > 0 ? "\n\n" : "") + `<!-- Page ${pageObj.num || i + 1} -->\n${pageText}`;
      }

      return {
        pages,
        totalPages: textResult.total || pages.length,
        fullText: fullText.trim(),
      };
    } catch (err: any) {
      if (err instanceof AppError) throw err;
      throw new AppError(
        422,
        "PdfParseError",
        `Failed to parse PDF document content: ${err.message}`
      );
    } finally {
      await parser.destroy().catch(() => {});
    }
  }

  /**
   * AI PDF Summarizer pipeline.
   */
  public static async summarize(
    userId: string,
    options: SummarizeOptions
  ): Promise<SummaryResultDto> {
    const startTime = Date.now();
    const { pages, totalPages, fullText } = await this.extractDocumentContent(
      options.fileBuffer,
      options.fileName
    );

    if (!fullText || fullText.replace(/<!--.*?-->/g, "").trim().length === 0) {
      throw new AppError(
        422,
        "EmptyPdfError",
        "The provided PDF contains no extractable text or content to summarize. Please verify if it is an image-only scan."
      );
    }

    if (!AiProviderManager.isConfigured()) {
      throw new AppError(
        503,
        "AiProviderUnavailable",
        "No AI provider is configured. Please configure an API key (e.g., OPENAI_API_KEY or GEMINI_API_KEY) in the backend environment."
      );
    }

    // Build mode-specific instructions
    let modeInstruction = "";
    switch (options.mode) {
      case "QUICK":
        modeInstruction =
          "Generate a QUICK SUMMARY. Provide a concise high-level overview of the document, the single main topic, core key points, and a 2-sentence conclusion.";
        break;
      case "DETAILED":
        modeInstruction =
          "Generate a DETAILED SUMMARY. Provide an in-depth breakdown covering document context, major sections, comprehensive findings, actionable implications, and an analytical conclusion.";
        break;
      case "BULLET":
        modeInstruction =
          "Generate a BULLET POINT SUMMARY. Synthesize all essential facts, figures, and data into a clearly categorized bulleted list. Highlight key facts.";
        break;
      case "EXECUTIVE":
        modeInstruction =
          "Generate an EXECUTIVE SUMMARY. Structure precisely into: 1. Strategic Objectives, 2. Key Findings, 3. Critical Risks/Observations, 4. Conclusions & Strategic Recommendations.";
        break;
      case "CHAPTER":
        modeInstruction =
          "Generate a CHAPTER-WISE / SECTION-WISE SUMMARY. Identify distinct document chapters or thematic sections. Summarize each section individually and include explicit [Page X] citations.";
        break;
      case "CUSTOM":
        modeInstruction = `Follow this custom user instruction strictly:\n"${options.customInstruction || "Summarize the key takeaways."}"`;
        break;
    }

    const systemPrompt = `You are Vertex AI Document Summarizer.
Analyze the provided document text and generate an accurate, hallucination-free summary.
Do not invent facts not present in the document.
Respond in valid JSON format with this exact structure:
{
  "summary": "Full formatted markdown summary text",
  "keyTopics": ["Topic 1", "Topic 2", "Topic 3"],
  "importantFindings": ["Finding 1 with facts/data", "Finding 2", "Finding 3"],
  "conclusion": "Clear synthesized conclusion",
  "pageReferences": [{"page": 1, "topic": "Brief topic"}]
}`;

    // Limit context window if document is very large (first ~12,000 chars)
    const truncatedText = fullText.slice(0, 14000);
    const userPrompt = `${modeInstruction}\n\nDOCUMENT TEXT:\n${truncatedText}`;

    const completion = await AiProviderManager.generateCompletion(userPrompt, {
      systemPrompt,
      responseFormat: "json",
      temperature: 0.2,
      maxTokens: 2500,
    });

    let parsedResponse: any = {};
    try {
      parsedResponse = JSON.parse(completion.text);
    } catch {
      // Fallback if provider didn't return strict JSON
      parsedResponse = {
        summary: completion.text,
        keyTopics: [options.fileName, options.mode],
        importantFindings: ["Analysis completed from document text."],
        conclusion: "Document processed successfully.",
        pageReferences: [{ page: 1, topic: options.fileName }],
      };
    }

    const durationMs = Date.now() - startTime;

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
          durationMs,
          pageCount: totalPages,
          summary: parsedResponse.summary || completion.text,
          keyTopics: parsedResponse.keyTopics || [],
          importantFindings: parsedResponse.importantFindings || [],
          conclusion: parsedResponse.conclusion || "",
          pageReferences: parsedResponse.pageReferences || [],
          model: completion.model,
          tokensUsed: completion.tokensUsed,
        },
      },
    });

    return {
      documentTitle: options.fileName,
      totalPages,
      summary: parsedResponse.summary || completion.text,
      keyTopics: parsedResponse.keyTopics || [],
      importantFindings: parsedResponse.importantFindings || [],
      conclusion: parsedResponse.conclusion || "",
      pageReferences: parsedResponse.pageReferences || [],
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
Translate text accurately from ${options.sourceLanguage === "auto" ? "the detected source language" : options.sourceLanguage} into ${targetLangName}.
CRITICAL RULES:
1. Preserve all Unicode formatting, numbers, bullet points, and headings.
2. If translating to Indian languages (Tamil, Hindi, Telugu, etc.), use natural, grammatically correct script with zero character corruption.
3. Preserve page marker lines (e.g. --- Page X ---) intact.
4. If mode is SIMPLIFIED, provide the translation followed by a brief simplified explanatory summary in ${targetLangName}.
5. Do not omit text.`;

    const userPrompt = `Translate the following document content into ${targetLangName}:\n\n${sourceText.slice(0, 10000)}`;

    const completion = await AiProviderManager.generateCompletion(userPrompt, {
      systemPrompt,
      temperature: 0.1,
      maxTokens: 3000,
    });

    const durationMs = Date.now() - startTime;
    const translatedText = completion.text;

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
        in: ["SUMMARIZATION", "TRANSLATION", "CONVERSION", "MARKDOWN_CONVERSION"],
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
