import { PDFParse } from "pdf-parse";
import { PDFDocument, StandardFonts, rgb } from "pdf-lib";
import { Document, Packer, Paragraph, HeadingLevel, TextRun } from "docx";
import { prisma } from "../lib/prisma";
import { AppError } from "../errors/app-error";
import { AiProviderManager } from "../lib/ai-provider";
import {
  ExtractedPageContent,
  ExtractionQualityReport,
  PdfFailureCategory,
  PdfFailureDiagnosis,
  buildFailureDiagnosis,
  chunkPagesWithOverlap,
  computeExtractionQuality,
  countWords,
  hasUnsupportedEncoding,
  selectRelevantChunks,
} from "./pdf-summarizer-chunking.service";

export type SummaryLength = "QUICK" | "DETAILED" | "BULLET";
export type SummaryType = "EXECUTIVE" | "CHAPTER" | "CUSTOM";
export type SummaryExportFormat = "PDF" | "DOCX" | "TXT";

const MAX_PDF_BYTES = 50 * 1024 * 1024; // 50 MB

export interface PdfExtractionResultDto {
  documentTitle: string;
  pages: ExtractedPageContent[];
  quality: ExtractionQualityReport;
  failureDiagnosis?: PdfFailureDiagnosis;
  warnings: string[];
}

export interface ChapterSummaryItem {
  chapterTitle: string;
  summary: string;
  pageRange: string;
}

export interface DefinitionItem {
  term: string;
  definition: string;
  page?: number;
}

export interface ImportantQuestionItem {
  question: string;
  answerHint?: string;
  page?: number;
}

export interface CompleteSummaryResultDto {
  jobId: string;
  documentTitle: string;
  totalPages: number;
  length: SummaryLength;
  summaryType: SummaryType;
  language: string;
  overview: string;
  executiveSummary: string;
  summary: string;
  keyFindings: string[];
  keyTopics: string[];
  importantFindings: string[];
  chapterSummaries: ChapterSummaryItem[];
  importantDefinitions: DefinitionItem[];
  importantQuestions: ImportantQuestionItem[];
  conclusion: string;
  pageReferences: Array<{ page: number; topic: string }>;
  extractionQuality: ExtractionQualityReport;
  partialDisclosure?: string;
  chunksProcessed: number;
  durationMs: number;
}

export interface SummarizePdfInput {
  fileBuffer?: Buffer;
  fileName: string;
  documentId?: string;
  password?: string;
  preExtractedPages?: Array<{
    pageNumber: number;
    text: string;
    usedOcr?: boolean;
    extractionFailed?: boolean;
    confidence?: number;
  }>;
  length?: SummaryLength;
  summaryType?: SummaryType;
  customInstruction?: string;
  language?: string;
  includeKeyDefinitions?: boolean;
  includeImportantQuestions?: boolean;
}

export interface AskDocumentInput {
  question: string;
  jobId?: string;
  documentTitle?: string;
  pages?: Array<{ pageNumber: number; text: string }>;
}

export interface AskDocumentResultDto {
  answer: string;
  citations: Array<{ page: number; excerpt: string }>;
  foundInDocument: boolean;
  durationMs: number;
}

function throwCategorizedError(
  statusCode: number,
  category: PdfFailureCategory,
  affectedPages: number[] = [],
  ocrAttempted = false,
  customDetail?: string
): never {
  const diagnosis = buildFailureDiagnosis(
    category,
    affectedPages,
    ocrAttempted,
    customDetail
  );
  const err = new AppError(
    statusCode,
    category,
    `${diagnosis.whatHappened} ${diagnosis.whyItHappened} ${diagnosis.recommendedAction}`
  );
  (err as any).code = category;
  (err as any).diagnosis = diagnosis;
  throw err;
}

function parseJsonSafe(rawText: string): Record<string, any> | null {
  const trimmed = (rawText || "").trim();
  if (!trimmed) return null;
  try {
    return JSON.parse(trimmed);
  } catch {
    const fenced = trimmed.match(/```(?:json)?\s*([\s\S]*?)```/i);
    if (fenced && fenced[1]) {
      try {
        return JSON.parse(fenced[1].trim());
      } catch {
        return null;
      }
    }
    const start = trimmed.indexOf("{");
    const end = trimmed.lastIndexOf("}");
    if (start !== -1 && end > start) {
      try {
        return JSON.parse(trimmed.slice(start, end + 1));
      } catch {
        return null;
      }
    }
    return null;
  }
}

export class PdfSummarizerService {
  /**
   * Step 1-4: Validates PDF, extracts page-by-page text, detects encoding/scanned issues,
   * and computes extraction quality metrics.
   */
  public static async extractPdf(options: {
    fileBuffer: Buffer;
    fileName: string;
    password?: string;
  }): Promise<PdfExtractionResultDto> {
    const { fileBuffer, fileName, password } = options;

    if (!fileBuffer || fileBuffer.length === 0) {
      throwCategorizedError(400, "EMPTY_PDF", [], false, "The uploaded file is 0 bytes.");
    }

    if (fileBuffer.length > MAX_PDF_BYTES) {
      throwCategorizedError(
        413,
        "FILE_TOO_LARGE",
        [],
        false,
        `File size (${(fileBuffer.length / (1024 * 1024)).toFixed(1)} MB) exceeds the 50 MB limit.`
      );
    }

    const headerStr = fileBuffer.subarray(0, Math.min(fileBuffer.length, 1024)).toString("latin1");
    if (!headerStr.includes("%PDF-")) {
      throwCategorizedError(
        400,
        "CORRUPTED_PDF",
        [],
        false,
        `File '${fileName}' does not contain a valid %PDF- header.`
      );
    }

    const parser = new PDFParse({
      data: fileBuffer,
      ...(password ? { password } : {}),
    });

    try {
      const textResult = await parser.getText({ parseHyperlinks: true });
      const rawPages = textResult.pages || [];
      if (rawPages.length === 0 && (textResult.total ?? 0) === 0) {
        throwCategorizedError(422, "EMPTY_PDF", [], false, "PDF contains 0 pages.");
      }

      const pages: ExtractedPageContent[] = [];
      const warnings: string[] = [];

      for (let i = 0; i < rawPages.length; i++) {
        const pageObj = rawPages[i];
        const pageNum = pageObj.num || i + 1;
        const rawText = (pageObj.text || "").replace(/\r\n/g, "\n").trim();
        const encodingIssue = hasUnsupportedEncoding(rawText);
        const words = countWords(rawText);
        const charCount = rawText.length;
        const isScanned = !encodingIssue && charCount < 25;

        pages.push({
          pageNumber: pageNum,
          text: encodingIssue ? "" : rawText,
          charCount,
          wordCount: encodingIssue ? 0 : words,
          isScanned,
          usedOcr: false,
          encodingIssue,
          extractionFailed: encodingIssue,
          confidence: encodingIssue ? 0 : isScanned ? 0.1 : 0.96,
        });
      }

      const quality = computeExtractionQuality(pages);
      const scannedPages = pages.filter((p) => p.isScanned).map((p) => p.pageNumber);
      const encodingPages = pages.filter((p) => p.encodingIssue).map((p) => p.pageNumber);

      if (scannedPages.length > 0) {
        warnings.push(
          `Detected ${scannedPages.length} scanned/image page(s): ${scannedPages.join(", ")}.`
        );
      }
      if (encodingPages.length > 0) {
        warnings.push(
          `Detected unsupported font encoding on page(s): ${encodingPages.join(", ")}.`
        );
      }

      let failureDiagnosis: PdfFailureDiagnosis | undefined;
      if (!quality.isSufficient) {
        if (encodingPages.length > 0 && quality.extractedPages === 0) {
          failureDiagnosis = buildFailureDiagnosis(
            "UNSUPPORTED_ENCODING",
            encodingPages,
            false
          );
        } else if (scannedPages.length > 0 && quality.extractedPages === 0) {
          failureDiagnosis = buildFailureDiagnosis(
            "SCANNED_PDF",
            scannedPages,
            false
          );
        } else {
          failureDiagnosis = buildFailureDiagnosis(
            "EMPTY_PDF",
            quality.emptyPages,
            false,
            quality.insufficientReason
          );
        }
      } else if (quality.isPartial) {
        const missing = [...quality.emptyPages, ...quality.failedPages];
        failureDiagnosis = buildFailureDiagnosis(
          "PARTIAL_EXTRACTION",
          missing,
          false,
          `Missing or unreadable content on page(s): ${missing.join(", ")}.`
        );
      }

      return {
        documentTitle: fileName,
        pages,
        quality,
        failureDiagnosis,
        warnings,
      };
    } catch (err: any) {
      if (err instanceof AppError) throw err;
      const msg = String(err?.message || err || "").toLowerCase();
      if (
        msg.includes("password") ||
        msg.includes("encrypted") ||
        msg.includes("need a password") ||
        msg.includes("incorrect password")
      ) {
        throwCategorizedError(422, "PASSWORD_PROTECTED");
      }
      throwCategorizedError(422, "CORRUPTED_PDF", [], false, err?.message);
    } finally {
      await parser.destroy().catch(() => {});
    }
  }

  /**
   * Complete hierarchical AI PDF Summarization pipeline.
   */
  public static async summarizePdf(
    userId: string,
    input: SummarizePdfInput
  ): Promise<CompleteSummaryResultDto> {
    const startTime = Date.now();
    const length: SummaryLength = input.length || "DETAILED";
    const summaryType: SummaryType = input.summaryType || "EXECUTIVE";
    const language = (input.language || "English").trim() || "English";
    const includeDefinitions = input.includeKeyDefinitions !== false;
    const includeQuestions = input.includeImportantQuestions !== false;

    let pages: ExtractedPageContent[];
    if (input.preExtractedPages && input.preExtractedPages.length > 0) {
      pages = input.preExtractedPages.map((p) => {
        const text = (p.text || "").trim();
        const encodingIssue = hasUnsupportedEncoding(text);
        const failed = Boolean(p.extractionFailed) || encodingIssue;
        const words = failed ? 0 : countWords(text);
        return {
          pageNumber: p.pageNumber,
          text: failed ? "" : text,
          charCount: text.length,
          wordCount: words,
          isScanned: Boolean(p.usedOcr) || text.length < 25,
          usedOcr: Boolean(p.usedOcr),
          encodingIssue,
          extractionFailed: failed,
          confidence: failed ? 0 : p.confidence ?? (p.usedOcr ? 0.85 : 0.96),
        };
      });
    } else if (input.fileBuffer) {
      const extracted = await this.extractPdf({
        fileBuffer: input.fileBuffer,
        fileName: input.fileName,
        password: input.password,
      });
      pages = extracted.pages;
    } else {
      throw new AppError(
        400,
        "MissingFile",
        "Provide either a PDF file, documentId, or preExtractedPages."
      );
    }

    const quality = computeExtractionQuality(pages);
    if (!quality.isSufficient) {
      const scannedPages = pages.filter((p) => p.isScanned).map((p) => p.pageNumber);
      const ocrAttempted = quality.ocrProcessedPages > 0;
      if (ocrAttempted) {
        throwCategorizedError(422, "OCR_FAILED", scannedPages, true);
      }
      if (scannedPages.length > 0) {
        throwCategorizedError(422, "SCANNED_PDF", scannedPages, false);
      }
      throwCategorizedError(
        422,
        "EMPTY_PDF",
        quality.emptyPages,
        ocrAttempted,
        quality.insufficientReason
      );
    }

    if (!AiProviderManager.isConfigured()) {
      throwCategorizedError(
        503,
        "AI_PROVIDER_ERROR",
        [],
        quality.ocrProcessedPages > 0,
        "No AI provider key is configured on the server."
      );
    }

    const chunks = chunkPagesWithOverlap(pages, {
      maxCharsPerChunk: 11000,
      overlapChars: 700,
    });

    const partialPages = [...quality.emptyPages, ...quality.failedPages].sort((a, b) => a - b);
    const partialDisclosure =
      partialPages.length > 0
        ? `Partial extraction: ${quality.extractedPages}/${quality.totalPages} pages extracted. Missing or unreadable page(s): ${partialPages.join(", ")}.`
        : undefined;

    const lengthDirective =
      length === "QUICK"
        ? "Keep the summary concise (2-3 crisp paragraphs + core bullets)."
        : length === "BULLET"
          ? "Format the main summary predominantly as well-organized, high-signal bullet points with [Page X] citations."
          : "Provide a thorough, detailed analysis with clear section headings, supporting facts, and [Page X] citations.";

    const typeDirective =
      summaryType === "CHAPTER"
        ? "Organize the analysis chapter-by-chapter or section-by-section, populating 'chapterSummaries' thoroughly."
        : summaryType === "CUSTOM"
          ? `Follow this custom instruction strictly while staying grounded in the text: "${(input.customInstruction || "Summarize key takeaways").trim()}"`
          : "Structure as an Executive Summary focusing on strategic context, key findings, risks/implications, and actionable conclusions.";

    const extrasDirective = [
      `Write the output in ${language}.`,
      includeDefinitions
        ? "Extract key domain terms and definitions into 'importantDefinitions'."
        : "Leave 'importantDefinitions' as [].",
      includeQuestions
        ? "Generate relevant study/review questions grounded in the text into 'importantQuestions'."
        : "Leave 'importantQuestions' as [].",
    ].join(" ");

    let contextForFinal = "";
    let totalTokensUsed = 0;
    let modelUsed = "";

    try {
      if (chunks.length === 1) {
        contextForFinal = chunks[0].text;
      } else {
        // Hierarchical map-reduce: summarize each chunk first preserving [Page X] citations
        const chunkSummaries: string[] = [];
        for (const chunk of chunks) {
          const chunkPrompt = `Summarize pages ${chunk.startPage}-${chunk.endPage} of "${input.fileName}".
Preserve all concrete facts, numbers, definitions, headings, and explicit [Page X] references.
Do not invent anything not present in the excerpt. Write in ${language}.

EXCERPT:
${chunk.text}`;

          const chunkResp = await AiProviderManager.generateCompletion(chunkPrompt, {
            systemPrompt:
              "You are a precise document analyst. Extract factual summaries preserving [Page X] citations.",
            temperature: 0.2,
            maxTokens: 1200,
          });
          totalTokensUsed += chunkResp.tokensUsed;
          modelUsed = chunkResp.model;
          chunkSummaries.push(
            `### Chunk ${chunk.chunkIndex + 1} (Pages ${chunk.startPage}-${chunk.endPage})\n${chunkResp.text.trim()}`
          );
        }
        contextForFinal = chunkSummaries.join("\n\n");
      }

      const finalSystemPrompt = `You are Vertex AI Document Summarizer.
Generate an accurate, hallucination-free summary strictly grounded in the provided document text.
Never invent facts, figures, or page numbers not present in the source.
Avoid duplicate paragraphs.
Respond ONLY in valid JSON matching this schema:
{
  "overview": "2-3 sentence document overview",
  "executiveSummary": "Cohesive narrative summary matching the requested length and style",
  "keyFindings": ["Finding 1 [Page X]", "Finding 2"],
  "chapterSummaries": [{"chapterTitle": "Section/Chapter Title", "summary": "Grounded summary", "pageRange": "Pages 1-3"}],
  "importantDefinitions": [{"term": "Term", "definition": "Definition from document", "page": 1}],
  "importantQuestions": [{"question": "Question from document?", "answerHint": "Brief answer", "page": 1}],
  "conclusion": "Clear synthesized conclusion",
  "pageReferences": [{"page": 1, "topic": "Topic covered on page 1"}]
}`;

      const finalUserPrompt = `Document: "${input.fileName}" (${quality.totalPages} pages, ${quality.wordCount} words extracted)
${lengthDirective}
${typeDirective}
${extrasDirective}

DOCUMENT CONTENT:
${contextForFinal.slice(0, 28000)}`;

      const finalResp = await AiProviderManager.generateCompletion(finalUserPrompt, {
        systemPrompt: finalSystemPrompt,
        responseFormat: "json",
        temperature: 0.2,
        maxTokens: 3200,
      });

      totalTokensUsed += finalResp.tokensUsed;
      modelUsed = finalResp.model || modelUsed;

      const parsed = parseJsonSafe(finalResp.text);
      const overview =
        (parsed?.overview && String(parsed.overview).trim()) ||
        "Document summary generated from extracted content.";
      const executiveSummary =
        (parsed?.executiveSummary && String(parsed.executiveSummary).trim()) ||
        (parsed?.summary && String(parsed.summary).trim()) ||
        finalResp.text.trim();
      const keyFindings: string[] = Array.isArray(parsed?.keyFindings)
        ? parsed!.keyFindings.map((x: any) => String(x)).filter(Boolean)
        : [];
      const chapterSummaries: ChapterSummaryItem[] = Array.isArray(parsed?.chapterSummaries)
        ? parsed!.chapterSummaries
            .filter((c: any) => c && (c.chapterTitle || c.summary))
            .map((c: any) => ({
              chapterTitle: String(c.chapterTitle || "Section"),
              summary: String(c.summary || ""),
              pageRange: String(c.pageRange || "Pages 1+"),
            }))
        : [];
      const importantDefinitions: DefinitionItem[] = includeDefinitions && Array.isArray(parsed?.importantDefinitions)
        ? parsed!.importantDefinitions
            .filter((d: any) => d && d.term)
            .map((d: any) => ({
              term: String(d.term),
              definition: String(d.definition || ""),
              page: typeof d.page === "number" ? d.page : undefined,
            }))
        : [];
      const importantQuestions: ImportantQuestionItem[] = includeQuestions && Array.isArray(parsed?.importantQuestions)
        ? parsed!.importantQuestions
            .filter((q: any) => q && q.question)
            .map((q: any) => ({
              question: String(q.question),
              answerHint: q.answerHint ? String(q.answerHint) : undefined,
              page: typeof q.page === "number" ? q.page : undefined,
            }))
        : [];
      const conclusion =
        (parsed?.conclusion && String(parsed.conclusion).trim()) ||
        "Summary synthesized from extracted document pages.";
      const pageReferences: Array<{ page: number; topic: string }> = Array.isArray(parsed?.pageReferences)
        ? parsed!.pageReferences
            .filter((r: any) => r && typeof r.page === "number")
            .map((r: any) => ({
              page: r.page,
              topic: String(r.topic || `Page ${r.page}`),
            }))
        : pages
            .filter((p) => p.wordCount >= 10)
            .slice(0, 8)
            .map((p) => ({ page: p.pageNumber, topic: `Page ${p.pageNumber}` }));

      const combinedMarkdown = [
        `## Document Overview\n${overview}`,
        `## Executive Summary\n${executiveSummary}`,
        keyFindings.length > 0
          ? `## Key Findings\n${keyFindings.map((f) => `- ${f}`).join("\n")}`
          : "",
        chapterSummaries.length > 0
          ? `## Chapter-Wise Summary\n${chapterSummaries.map((c) => `### ${c.chapterTitle} (${c.pageRange})\n${c.summary}`).join("\n\n")}`
          : "",
        importantDefinitions.length > 0
          ? `## Important Definitions\n${importantDefinitions.map((d) => `- **${d.term}**${d.page ? ` [Page ${d.page}]` : ""}: ${d.definition}`).join("\n")}`
          : "",
        importantQuestions.length > 0
          ? `## Important Questions\n${importantQuestions.map((q, i) => `${i + 1}. ${q.question}${q.page ? ` [Page ${q.page}]` : ""}${q.answerHint ? `\n   - *Answer:* ${q.answerHint}` : ""}`).join("\n")}`
          : "",
        `## Conclusions\n${conclusion}`,
      ]
        .filter(Boolean)
        .join("\n\n");

      const durationMs = Date.now() - startTime;

      // Persist compact page index (capped to keep DB JSON clean) for Ask AI by jobId
      const storedPageSnippets = pages
        .filter((p) => p.text.trim().length > 0)
        .map((p) => ({
          pageNumber: p.pageNumber,
          text: p.text.slice(0, 8000),
        }))
        .slice(0, 60);

      const aiJob = await prisma.aiJob.create({
        data: {
          userId,
          documentId: input.documentId || null,
          jobType: "SUMMARIZATION",
          status: "COMPLETED",
          progress: 100,
          metadata: {
            title: input.fileName,
            mode: `${length}_${summaryType}`,
            length,
            summaryType,
            language,
            durationMs,
            pageCount: quality.totalPages,
            overview,
            executiveSummary,
            summary: combinedMarkdown,
            keyTopics: keyFindings.slice(0, 6),
            keyFindings,
            importantFindings: keyFindings,
            chapterSummaries,
            importantDefinitions,
            importantQuestions,
            conclusion,
            pageReferences,
            extractionQuality: quality,
            partialDisclosure: partialDisclosure || null,
            chunksProcessed: chunks.length,
            extractedPages: storedPageSnippets,
            model: modelUsed,
            tokensUsed: totalTokensUsed,
          } as any,
        },
      });

      return {
        jobId: aiJob.id,
        documentTitle: input.fileName,
        totalPages: quality.totalPages,
        length,
        summaryType,
        language,
        overview,
        executiveSummary,
        summary: combinedMarkdown,
        keyFindings,
        keyTopics: keyFindings.slice(0, 6),
        importantFindings: keyFindings,
        chapterSummaries,
        importantDefinitions,
        importantQuestions,
        conclusion,
        pageReferences,
        extractionQuality: quality,
        partialDisclosure,
        chunksProcessed: chunks.length,
        durationMs,
      };
    } catch (err: any) {
      if (err instanceof AppError) throw err;
      throwCategorizedError(
        502,
        "AI_PROVIDER_ERROR",
        [],
        quality.ocrProcessedPages > 0,
        err?.message || "AI provider failed during summarization."
      );
    }
  }

  /**
   * Lists user-scoped summarization history.
   */
  public static async listHistory(userId: string, limit = 30) {
    const jobs = await prisma.aiJob.findMany({
      where: { userId, jobType: "SUMMARIZATION" },
      orderBy: { createdAt: "desc" },
      take: Math.min(Math.max(limit, 1), 100),
      select: {
        id: true,
        documentId: true,
        jobType: true,
        status: true,
        createdAt: true,
        metadata: true,
      },
    });

    return jobs.map((j) => {
      const meta = (j.metadata as Record<string, any>) || {};
      return {
        id: j.id,
        documentId: j.documentId,
        jobType: j.jobType,
        status: j.status,
        title: meta.title || "Untitled PDF",
        mode: meta.mode || "DETAILED_EXECUTIVE",
        length: meta.length || "DETAILED",
        summaryType: meta.summaryType || "EXECUTIVE",
        language: meta.language || "English",
        pageCount: meta.pageCount || 1,
        durationMs: meta.durationMs || 0,
        overview: meta.overview || "",
        createdAt: j.createdAt,
      };
    });
  }

  /**
   * Retrieves a single user-owned summarization record with full details.
   */
  public static async getHistoryById(userId: string, jobId: string) {
    const job = await prisma.aiJob.findFirst({
      where: { id: jobId, userId, jobType: "SUMMARIZATION" },
    });
    if (!job) {
      throw new AppError(
        404,
        "NotFound",
        "Summary record not found or access denied."
      );
    }
    const meta = (job.metadata as Record<string, any>) || {};
    return {
      jobId: job.id,
      documentId: job.documentId,
      documentTitle: meta.title || "Untitled PDF",
      totalPages: meta.pageCount || 1,
      length: meta.length || "DETAILED",
      summaryType: meta.summaryType || "EXECUTIVE",
      language: meta.language || "English",
      overview: meta.overview || "",
      executiveSummary: meta.executiveSummary || meta.summary || "",
      summary: meta.summary || "",
      keyFindings: meta.keyFindings || meta.importantFindings || [],
      keyTopics: meta.keyTopics || [],
      importantFindings: meta.importantFindings || [],
      chapterSummaries: meta.chapterSummaries || [],
      importantDefinitions: meta.importantDefinitions || [],
      importantQuestions: meta.importantQuestions || [],
      conclusion: meta.conclusion || "",
      pageReferences: meta.pageReferences || [],
      extractionQuality: meta.extractionQuality || null,
      partialDisclosure: meta.partialDisclosure || undefined,
      chunksProcessed: meta.chunksProcessed || 1,
      durationMs: meta.durationMs || 0,
      createdAt: job.createdAt,
    };
  }

  /**
   * Grounded Q&A ("Ask AI about this document") using extracted document chunks.
   */
  public static async askAboutDocument(
    userId: string,
    input: AskDocumentInput
  ): Promise<AskDocumentResultDto> {
    const startTime = Date.now();
    const question = (input.question || "").trim();
    if (!question) {
      throw new AppError(400, "BadRequest", "Question is required.");
    }

    let rawPages = input.pages;
    let docTitle = input.documentTitle || "Document";

    if ((!rawPages || rawPages.length === 0) && input.jobId) {
      const job = await prisma.aiJob.findFirst({
        where: { id: input.jobId, userId, jobType: "SUMMARIZATION" },
      });
      if (!job) {
        throw new AppError(
          404,
          "NotFound",
          "Summary job not found or access denied."
        );
      }
      const meta = (job.metadata as Record<string, any>) || {};
      docTitle = meta.title || docTitle;
      rawPages = Array.isArray(meta.extractedPages) ? meta.extractedPages : [];
    }

    if (!rawPages || rawPages.length === 0) {
      throw new AppError(
        400,
        "MissingContext",
        "No extracted document pages were available to answer this question."
      );
    }

    if (!AiProviderManager.isConfigured()) {
      throwCategorizedError(503, "AI_PROVIDER_ERROR");
    }

    const normalizedPages: ExtractedPageContent[] = rawPages.map((p) => ({
      pageNumber: p.pageNumber,
      text: p.text || "",
      charCount: (p.text || "").length,
      wordCount: countWords(p.text || ""),
      isScanned: false,
      usedOcr: false,
      encodingIssue: false,
      extractionFailed: false,
      confidence: 1,
    }));

    const chunks = chunkPagesWithOverlap(normalizedPages, {
      maxCharsPerChunk: 7000,
      overlapChars: 400,
    });
    const relevant = selectRelevantChunks(chunks, question, 4);
    const contextText = relevant.map((c) => c.text).join("\n\n");

    try {
      const resp = await AiProviderManager.generateCompletion(
        `Document: "${docTitle}"
Question: ${question}

EXTRACTED DOCUMENT CONTEXT:
${contextText}`,
        {
          systemPrompt: `You are Vertex AI Document Q&A Assistant.
Answer the user's question strictly using ONLY the provided EXTRACTED DOCUMENT CONTEXT.
Always cite source page numbers in [Page X] format.
If the answer cannot be found in the provided context, set "foundInDocument": false and explicitly state that the information could not be found in the document.
Respond ONLY in valid JSON:
{
  "foundInDocument": true,
  "answer": "Clear grounded answer with [Page X] citations",
  "citations": [{"page": 1, "excerpt": "Short supporting quote or fact"}]
}`,
          responseFormat: "json",
          temperature: 0.15,
          maxTokens: 1200,
        }
      );

      const parsed = parseJsonSafe(resp.text);
      const answer =
        (parsed?.answer && String(parsed.answer).trim()) || resp.text.trim();
      const foundInDocument =
        typeof parsed?.foundInDocument === "boolean"
          ? parsed.foundInDocument
          : !answer.toLowerCase().includes("could not be found");
      const citations = Array.isArray(parsed?.citations)
        ? parsed!.citations
            .filter((c: any) => c && typeof c.page === "number")
            .map((c: any) => ({
              page: c.page,
              excerpt: String(c.excerpt || ""),
            }))
        : [];

      return {
        answer,
        citations,
        foundInDocument,
        durationMs: Date.now() - startTime,
      };
    } catch (err: any) {
      if (err instanceof AppError) throw err;
      throwCategorizedError(502, "AI_PROVIDER_ERROR", [], false, err?.message);
    }
  }

  /**
   * Exports a summary into PDF, DOCX, or TXT buffer.
   */
  public static async exportSummary(options: {
    documentTitle: string;
    summaryText: string;
    keyFindings?: string[];
    conclusion?: string;
    format: SummaryExportFormat;
  }): Promise<{ buffer: Buffer; mimeType: string; fileName: string }> {
    const safeBase =
      (options.documentTitle || "document")
        .replace(/\.pdf$/i, "")
        .replace(/[^a-zA-Z0-9._-]+/g, "_")
        .slice(0, 64) || "summary";

    const fullBody = [
      `${options.documentTitle} - AI Summary`,
      `Generated by Vertex Docs AI PDF Summarizer`,
      "",
      options.summaryText || "",
      options.keyFindings && options.keyFindings.length > 0
        ? `\nKey Findings:\n${options.keyFindings.map((f) => `- ${f}`).join("\n")}`
        : "",
      options.conclusion ? `\nConclusion:\n${options.conclusion}` : "",
    ]
      .filter((s) => s !== undefined)
      .join("\n");

    if (options.format === "TXT") {
      return {
        buffer: Buffer.from(fullBody, "utf8"),
        mimeType: "text/plain; charset=utf-8",
        fileName: `${safeBase}_summary.txt`,
      };
    }

    if (options.format === "DOCX") {
      const lines = fullBody.split("\n");
      const doc = new Document({
        sections: [
          {
            children: lines.map((line, idx) => {
              const trimmed = line.trim();
              if (idx === 0) {
                return new Paragraph({
                  text: trimmed,
                  heading: HeadingLevel.TITLE,
                });
              }
              if (trimmed.startsWith("## ")) {
                return new Paragraph({
                  text: trimmed.replace(/^##\s+/, ""),
                  heading: HeadingLevel.HEADING_2,
                });
              }
              if (trimmed.startsWith("### ")) {
                return new Paragraph({
                  text: trimmed.replace(/^###\s+/, ""),
                  heading: HeadingLevel.HEADING_3,
                });
              }
              return new Paragraph({
                children: [new TextRun(trimmed)],
              });
            }),
          },
        ],
      });
      const buf = await Packer.toBuffer(doc);
      return {
        buffer: Buffer.from(buf),
        mimeType:
          "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        fileName: `${safeBase}_summary.docx`,
      };
    }

    // PDF format via pdf-lib (sanitize non-WinAnsi chars cleanly)
    const pdfDoc = await PDFDocument.create();
    const font = await pdfDoc.embedFont(StandardFonts.Helvetica);
    const boldFont = await pdfDoc.embedFont(StandardFonts.HelveticaBold);
    const pageWidth = 595.28;
    const pageHeight = 841.89;
    const margin = 48;
    const maxWidth = pageWidth - margin * 2;
    let page = pdfDoc.addPage([pageWidth, pageHeight]);
    let y = pageHeight - margin;

    const sanitizeWinAnsi = (s: string) =>
      s.replace(/[^\x20-\x7E\xA0-\xFF]/g, " ");

    const writeWrapped = (text: string, size: number, useBold = false) => {
      const activeFont = useBold ? boldFont : font;
      const clean = sanitizeWinAnsi(text);
      const words = clean.split(/\s+/);
      let line = "";
      for (const word of words) {
        const test = line ? `${line} ${word}` : word;
        if (activeFont.widthOfTextAtSize(test, size) > maxWidth && line) {
          if (y < margin + 20) {
            page = pdfDoc.addPage([pageWidth, pageHeight]);
            y = pageHeight - margin;
          }
          page.drawText(line, {
            x: margin,
            y,
            size,
            font: activeFont,
            color: rgb(0.1, 0.12, 0.15),
          });
          y -= size + 5;
          line = word;
        } else {
          line = test;
        }
      }
      if (line) {
        if (y < margin + 20) {
          page = pdfDoc.addPage([pageWidth, pageHeight]);
          y = pageHeight - margin;
        }
        page.drawText(line, {
          x: margin,
          y,
          size,
          font: activeFont,
          color: rgb(0.1, 0.12, 0.15),
        });
        y -= size + 5;
      }
    };

    const rawLines = fullBody.split("\n");
    for (let i = 0; i < rawLines.length; i++) {
      const line = rawLines[i].trim();
      if (!line) {
        y -= 8;
        continue;
      }
      if (i === 0) {
        writeWrapped(line, 16, true);
        y -= 4;
      } else if (line.startsWith("## ") || line.startsWith("### ")) {
        y -= 4;
        writeWrapped(line.replace(/^#{2,3}\s+/, ""), 12, true);
      } else {
        writeWrapped(line.replace(/\*\*/g, ""), 10, false);
      }
    }

    const pdfBytes = await pdfDoc.save();
    return {
      buffer: Buffer.from(pdfBytes),
      mimeType: "application/pdf",
      fileName: `${safeBase}_summary.pdf`,
    };
  }
}
