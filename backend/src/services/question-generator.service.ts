import { PDFParse } from "pdf-parse";
import { PDFDocument, StandardFonts, rgb } from "pdf-lib";
import { Document, Packer, Paragraph, HeadingLevel, TextRun } from "docx";
import { prisma } from "../lib/prisma";
import { AppError } from "../errors/app-error";
import { AiProviderManager } from "../lib/ai-provider";

export type QuestionType =
  | "MCQ"
  | "TRUE_FALSE"
  | "FILL_IN_THE_BLANKS"
  | "SHORT_ANSWER"
  | "LONG_ANSWER"
  | "MATCH_THE_FOLLOWING"
  | "ASSERTION_REASON"
  | "NUMERICAL"
  | "CONCEPTUAL"
  | "INTERVIEW"
  | "EXAM_PREP";

export type QuestionDifficulty = "EASY" | "MEDIUM" | "HARD" | "MIXED";
export type QuestionExportVariant =
  | "WITH_EXPLANATIONS"
  | "QUESTIONS_ONLY"
  | "ANSWER_KEY_ONLY";

export interface CleanedPageContent {
  pageNumber: number;
  rawText: string;
  cleanedText: string;
  headings: string[];
  hasMathOrFormulas: boolean;
  usedOcr: boolean;
}

export interface GeneratedQuestionDto {
  id: string;
  question: string;
  type: QuestionType;
  difficulty: "EASY" | "MEDIUM" | "HARD";
  topic: string;
  options: string[];
  correctAnswer: string;
  explanation: string;
  pageReference: number;
  groundedSnippet: string;
  verified: boolean;
}

export interface QuestionGenerateInput {
  fileBuffer?: Buffer;
  fileName: string;
  documentId?: string;
  preExtractedPages?: Array<{
    pageNumber: number;
    text: string;
    usedOcr?: boolean;
  }>;
  questionTypes?: QuestionType[];
  difficulty?: QuestionDifficulty;
  count?: number;
  language?: string;
  topic?: string;
  pageRange?: string;
  multipleAnswers?: boolean;
}

export interface QuestionValidationSummary {
  totalGenerated: number;
  passedValidation: number;
  regeneratedCount: number;
  rejectedCount: number;
  warnings: string[];
}

export interface QuestionGenerateResultDto {
  documentTitle: string;
  totalPages: number;
  cleanedPagesCount: number;
  questions: GeneratedQuestionDto[];
  validation: QuestionValidationSummary;
  durationMs: number;
  jobId: string;
}

const PLACEHOLDER_PATTERNS = [
  "deprecated in the primary document",
  "auxiliary system modules not active",
  "explicitly negates this procedural claim",
  "none of the above",
  "all of the above",
  "option a",
  "option b",
  "placeholder",
];

function parseJsonSafe(rawText: string): any {
  const cleaned = (rawText || "")
    .trim()
    .replace(/^```json\s*/i, "")
    .replace(/^```\s*/i, "")
    .replace(/```$/i, "")
    .trim();
  try {
    return JSON.parse(cleaned);
  } catch {
    const start = cleaned.indexOf("{");
    const end = cleaned.lastIndexOf("}");
    if (start !== -1 && end > start) {
      try {
        return JSON.parse(cleaned.slice(start, end + 1));
      } catch {
        return null;
      }
    }
    return null;
  }
}

export class QuestionGeneratorService {
  /**
   * Phase 1: Cleans extracted pages by removing repeated headers/footers,
   * standalone page numbers, and broken line breaks while preserving headings,
   * definitions, theorems, and mathematical expressions.
   */
  public static cleanExtractedPages(
    rawPages: Array<{ pageNumber: number; text: string; usedOcr?: boolean }>
  ): CleanedPageContent[] {
    if (rawPages.length === 0) return [];

    // 1. Detect repeated header/footer lines appearing across >= 40% of pages
    const lineFrequency = new Map<string, number>();
    if (rawPages.length >= 3) {
      for (const p of rawPages) {
        const lines = (p.text || "")
          .split(/\r?\n/)
          .map((l) => l.trim())
          .filter(Boolean);
        const edgeLines = new Set<string>([
          ...lines.slice(0, 2),
          ...lines.slice(-2),
        ]);
        for (const l of edgeLines) {
          const normalized = l.replace(/\d+/g, "#").toLowerCase();
          if (normalized.length >= 4 && normalized.length <= 90) {
            lineFrequency.set(normalized, (lineFrequency.get(normalized) || 0) + 1);
          }
        }
      }
    }

    const threshold = Math.max(2, Math.ceil(rawPages.length * 0.4));
    const repeatedEdges = new Set<string>();
    for (const [norm, freq] of lineFrequency.entries()) {
      if (freq >= threshold) repeatedEdges.add(norm);
    }

    return rawPages.map((p) => {
      const raw = (p.text || "").replace(/\r\n/g, "\n");
      const rawLines = raw.split("\n");
      const filteredLines: string[] = [];
      const headings: string[] = [];

      for (const line of rawLines) {
        const trimmed = line.trim();
        if (!trimmed) {
          filteredLines.push("");
          continue;
        }
        // Strip standalone page numbers like "Page 3", "- 3 -", "3 / 12", or bare "14"
        if (
          /^(?:page\s*\d+(?:\s*of\s*\d+)?|[-–—]?\s*\d{1,4}\s*[-–—]?|\d+\s*\/\s*\d+)$/i.test(
            trimmed
          )
        ) {
          continue;
        }
        const norm = trimmed.replace(/\d+/g, "#").toLowerCase();
        if (repeatedEdges.has(norm)) {
          continue;
        }
        filteredLines.push(trimmed);
      }

      // Reconstruct paragraphs: join broken mid-sentence line wraps while preserving
      // headings, bullet/numbered items, equations, and blank-line paragraph breaks.
      const paragraphs: string[] = [];
      let currentPara = "";
      const flushPara = () => {
        if (currentPara.trim()) {
          paragraphs.push(currentPara.trim());
          currentPara = "";
        }
      };

      for (const line of filteredLines) {
        if (!line) {
          flushPara();
          continue;
        }
        const isHeading =
          (/^[A-Z0-9\s.:-]{4,70}$/.test(line) && /[A-Z]{3,}/.test(line)) ||
          /^(?:chapter|module|unit|section|theorem|lemma|corollary|definition|example|proof)\b/i.test(
            line
          );
        const isListOrFormula =
          /^(?:[-•*]|\d+[.)]|[a-z][.)])\s+/i.test(line) ||
          /[=≡≤≥±×÷∑∏∫√]/.test(line);

        if (isHeading) {
          flushPara();
          headings.push(line);
          paragraphs.push(`## ${line}`);
          continue;
        }
        if (isListOrFormula && currentPara) {
          flushPara();
        }
        if (!currentPara) {
          currentPara = line;
        } else if (/[-–]$/.test(currentPara)) {
          // Rejoin hyphenated line wrap
          currentPara = currentPara.slice(0, -1) + line;
        } else {
          currentPara += " " + line;
        }
      }
      flushPara();

      const cleanedText = paragraphs.join("\n\n").trim();
      const hasMathOrFormulas = /[=≡≤≥±∑∏∫√]|mod\s*\d+|gcd\s*\(/i.test(
        cleanedText
      );

      return {
        pageNumber: p.pageNumber,
        rawText: raw,
        cleanedText,
        headings,
        hasMathOrFormulas,
        usedOcr: Boolean(p.usedOcr),
      };
    });
  }

  private static filterByPageRange(
    pages: CleanedPageContent[],
    pageRange?: string
  ): CleanedPageContent[] {
    if (!pageRange || !pageRange.trim()) return pages;
    const allowed = new Set<number>();
    for (const part of pageRange.split(",")) {
      const trimmed = part.trim();
      if (trimmed.includes("-")) {
        const [a, b] = trimmed.split("-").map((s) => Number.parseInt(s.trim(), 10));
        if (Number.isFinite(a) && Number.isFinite(b)) {
          for (let p = Math.min(a, b); p <= Math.max(a, b); p++) allowed.add(p);
        }
      } else {
        const n = Number.parseInt(trimmed, 10);
        if (Number.isFinite(n)) allowed.add(n);
      }
    }
    if (allowed.size === 0) return pages;
    const filtered = pages.filter((p) => allowed.has(p.pageNumber));
    return filtered.length > 0 ? filtered : pages;
  }

  /**
   * Phase 3 & 4: Validates each generated question against source pages,
   * option completeness, answer consistency, and deduplication.
   */
  public static validateQuestion(
    q: GeneratedQuestionDto,
    pagesByNumber: Map<number, CleanedPageContent>,
    documentTitle: string,
    seenQuestions: Set<string>
  ): { valid: boolean; reason?: string } {
    const qText = q.question.trim();
    if (qText.length < 12) {
      return { valid: false, reason: "Question text too short or incomplete." };
    }

    // Reject questions that merely repeat the document title/filename
    const cleanTitle = documentTitle
      .replace(/\.pdf$/i, "")
      .replace(/[_-]+/g, " ")
      .trim()
      .toLowerCase();
    if (
      cleanTitle.length > 5 &&
      qText.toLowerCase().includes(`title of the document`)
    ) {
      return { valid: false, reason: "Question trivially asks about document title." };
    }

    const normQ = qText.toLowerCase().replace(/[^a-z0-9\u0B80-\u0BFF\u0900-\u097F]+/g, " ").trim();
    if (seenQuestions.has(normQ)) {
      return { valid: false, reason: "Duplicate question." };
    }

    if (!q.correctAnswer || q.correctAnswer.trim().length === 0) {
      return { valid: false, reason: "Missing correct answer." };
    }
    if (!q.explanation || q.explanation.trim().length < 10) {
      return { valid: false, reason: "Missing detailed explanation." };
    }

    // Validate MCQ & Assertion/Reason options
    if (q.type === "MCQ" || q.type === "ASSERTION_REASON") {
      if (q.options.length !== 4) {
        return { valid: false, reason: `Expected 4 options, got ${q.options.length}.` };
      }
      const uniqueOpts = new Set(q.options.map((o) => o.trim().toLowerCase()));
      if (uniqueOpts.size !== 4 || [...uniqueOpts].some((o) => o.length === 0)) {
        return { valid: false, reason: "Options contain duplicates or empty items." };
      }
      for (const opt of q.options) {
        const lower = opt.toLowerCase();
        if (PLACEHOLDER_PATTERNS.some((pat) => lower.includes(pat))) {
          return { valid: false, reason: `Placeholder option detected: ${opt}` };
        }
      }
      const ansLower = q.correctAnswer.trim().toLowerCase();
      const matchesOption = q.options.some(
        (o) => o.trim().toLowerCase() === ansLower
      );
      if (!matchesOption) {
        return {
          valid: false,
          reason: "MCQ correctAnswer does not match any of the 4 options.",
        };
      }
    }

    if (q.type === "TRUE_FALSE") {
      const ans = q.correctAnswer.trim().toLowerCase();
      if (ans !== "true" && ans !== "false") {
        return { valid: false, reason: "TRUE_FALSE answer must be True or False." };
      }
    }

    // Validate source page & evidence grounding
    const pageObj = pagesByNumber.get(q.pageReference);
    if (!pageObj) {
      return { valid: false, reason: `Cited page ${q.pageReference} does not exist in target pages.` };
    }
    if (!q.groundedSnippet || q.groundedSnippet.trim().length < 8) {
      return { valid: false, reason: "Missing groundedSnippet source evidence." };
    }

    // Verify at least some meaningful token overlap between groundedSnippet/question and cited page
    const pageLower = pageObj.cleanedText.toLowerCase();
    const evidenceTokens = q.groundedSnippet
      .toLowerCase()
      .replace(/[^a-z0-9\u0B80-\u0BFF\u0900-\u097F\s]/g, " ")
      .split(/\s+/)
      .filter((t) => t.length >= 4);

    if (evidenceTokens.length > 0) {
      const matched = evidenceTokens.filter((t) => pageLower.includes(t)).length;
      if (matched / evidenceTokens.length < 0.25) {
        return {
          valid: false,
          reason: `Source evidence does not match page ${q.pageReference}.`,
        };
      }
    }

    seenQuestions.add(normQ);
    return { valid: true };
  }

  private static normalizeGeneratedItem(
    raw: any,
    idx: number,
    defaultDifficulty: QuestionDifficulty,
    validPages: number[]
  ): GeneratedQuestionDto {
    const rawDiff = String(raw?.difficulty || defaultDifficulty).toUpperCase();
    const difficulty: "EASY" | "MEDIUM" | "HARD" =
      rawDiff === "EASY" || rawDiff === "HARD" ? rawDiff : "MEDIUM";
    const type = (String(raw?.type || "MCQ").toUpperCase() as QuestionType) || "MCQ";

    let options: string[] = Array.isArray(raw?.options)
      ? raw.options.map((x: any) => String(x).trim()).filter(Boolean)
      : [];
    if (type === "TRUE_FALSE") {
      options = ["True", "False"];
    } else if (
      type === "SHORT_ANSWER" ||
      type === "LONG_ANSWER" ||
      type === "FILL_IN_THE_BLANKS" ||
      type === "NUMERICAL" ||
      type === "CONCEPTUAL"
    ) {
      options = [];
    }

    const pageRefNum =
      typeof raw?.pageReference === "number" && validPages.includes(raw.pageReference)
        ? raw.pageReference
        : validPages[0] || 1;

    return {
      id: String(raw?.id || `q_${Date.now()}_${idx + 1}`),
      question: String(raw?.question || "").trim(),
      type,
      difficulty,
      topic: String(raw?.topic || "Core Concept").trim(),
      options,
      correctAnswer: String(raw?.correctAnswer || "").trim(),
      explanation: String(raw?.explanation || "").trim(),
      pageReference: pageRefNum,
      groundedSnippet: String(raw?.groundedSnippet || "").trim(),
      verified: true,
    };
  }

  /**
   * Phases 1–4: Complete Intelligent Question Generation + AI Quality Control.
   */
  public static async generateQuestions(
    userId: string,
    input: QuestionGenerateInput
  ): Promise<QuestionGenerateResultDto> {
    const startTime = Date.now();
    let rawPages: Array<{ pageNumber: number; text: string; usedOcr?: boolean }> = [];

    if (input.preExtractedPages && input.preExtractedPages.length > 0) {
      rawPages = input.preExtractedPages;
    } else if (input.fileBuffer) {
      const parser = new PDFParse({ data: input.fileBuffer });
      try {
        const parsed = await parser.getText({ parseHyperlinks: true });
        rawPages = (parsed.pages || []).map((p: any, idx: number) => ({
          pageNumber: p.num || idx + 1,
          text: p.text || "",
          usedOcr: false,
        }));
      } finally {
        await parser.destroy().catch(() => {});
      }
    } else {
      throw new AppError(400, "MissingFile", "Provide a PDF file, documentId, or preExtractedPages.");
    }

    const cleanedAll = this.cleanExtractedPages(rawPages);
    const nonEmptyPages = cleanedAll.filter((p) => p.cleanedText.length >= 30);
    if (nonEmptyPages.length === 0) {
      throw new AppError(
        422,
        "NoTextExtracted",
        "No usable text could be extracted from this PDF. Please run OCR for scanned/image-only pages."
      );
    }

    const targetPages = this.filterByPageRange(nonEmptyPages, input.pageRange);
    const pagesByNumber = new Map<number, CleanedPageContent>(
      targetPages.map((p) => [p.pageNumber, p])
    );
    const validPageNums = targetPages.map((p) => p.pageNumber);

    if (!AiProviderManager.isConfigured()) {
      throw new AppError(
        503,
        "AiProviderUnavailable",
        "AI provider is not configured on the backend. Cannot generate verified AI questions."
      );
    }

    const requestedCount = Math.min(Math.max(input.count || 5, 1), 25);
    const difficulty: QuestionDifficulty = input.difficulty || "MEDIUM";
    const language = (input.language || "English").trim() || "English";
    const topicFilter = (input.topic || "").trim();
    const requestedTypes: QuestionType[] =
      input.questionTypes && input.questionTypes.length > 0
        ? input.questionTypes
        : ["MCQ", "TRUE_FALSE", "SHORT_ANSWER"];

    const contextPayload = targetPages
      .map(
        (p) =>
          `--- [Page ${p.pageNumber}]${p.headings.length ? ` (Headings: ${p.headings.join(" | ")})` : ""} ---\n${p.cleanedText}`
      )
      .join("\n\n")
      .slice(0, 26000);

    const buildGenerationPrompt = (
      neededCount: number,
      avoidQuestions: string[],
      rejectionNotes: string[]
    ) => `You are an expert educational assessment author and university examiner.
Generate up to ${neededCount} high-quality, conceptually meaningful questions strictly grounded in the cleaned document below.
Target Language: ${language}
Difficulty: ${difficulty}
Allowed Question Types: ${requestedTypes.join(", ")}
${topicFilter ? `Focus Topic/Chapter: ${topicFilter}` : ""}
${avoidQuestions.length > 0 ? `DO NOT repeat these existing questions:\n- ${avoidQuestions.join("\n- ")}` : ""}
${rejectionNotes.length > 0 ? `Fix these previous quality issues:\n- ${rejectionNotes.join("\n- ")}` : ""}

STRICT RULES:
1. Test actual concepts, definitions, theorems, formulas, numerical steps, or cause-effect — NEVER ask trivial questions about the document title or filename.
2. Preserve mathematical expressions, equations, congruences, and symbols accurately.
3. Every question MUST cite the exact 'pageReference' (one of: ${validPageNums.join(", ")}) and include a verbatim 1-2 sentence 'groundedSnippet' from that page.
4. For MCQ: provide EXACTLY 4 plausible, grammatically complete, domain-relevant options. NEVER use generic placeholders like "None of the above" or "deprecated in primary specification". 'correctAnswer' MUST match one of the 4 options verbatim.
5. For TRUE_FALSE: options MUST be ["True", "False"], 'correctAnswer' MUST be "True" or "False", and explanation must state why based on the text.
6. For FILL_IN_THE_BLANKS: use "_____" in 'question' and put the exact missing term in 'correctAnswer'.
7. For MATCH_THE_FOLLOWING: format the pairs clearly in 'question' (Column A vs Column B) and options as ["A-1, B-2, C-3, D-4", ...] or empty [] with exact mapping in 'correctAnswer'.
8. For ASSERTION_REASON: include "Assertion (A): ... Reason (R): ..." in 'question' and 4 standard A/R options.
9. If the document lacks enough distinct concepts for ${neededCount} questions, return fewer verified questions rather than inventing facts.

Return ONLY valid JSON:
{
  "questions": [
    {
      "id": "q1",
      "question": "Clear conceptual or numerical question?",
      "type": "MCQ",
      "difficulty": "MEDIUM",
      "topic": "Topic or Theorem Name",
      "options": ["Option 1", "Option 2", "Option 3", "Option 4"],
      "correctAnswer": "Option 1",
      "explanation": "Detailed step-by-step explanation citing the concept.",
      "pageReference": ${validPageNums[0] || 1},
      "groundedSnippet": "Verbatim quote from that page supporting the answer."
    }
  ]
}

CLEANED DOCUMENT CONTENT:
${contextPayload}`;

    const verifiedQuestions: GeneratedQuestionDto[] = [];
    const seenQuestions = new Set<string>();
    const warnings: string[] = [];
    let totalGenerated = 0;
    let regeneratedCount = 0;
    let rejectedCount = 0;
    let rejectionNotes: string[] = [];

    const MAX_ATTEMPTS = 2; // Initial generation + 1 targeted quality-control retry
    for (let attempt = 0; attempt < MAX_ATTEMPTS; attempt++) {
      const needed = requestedCount - verifiedQuestions.length;
      if (needed <= 0) break;

      const completion = await AiProviderManager.generateCompletion(
        buildGenerationPrompt(
          needed,
          verifiedQuestions.map((q) => q.question),
          rejectionNotes
        ),
        {
          systemPrompt:
            "You are a strict academic examiner. Output ONLY valid JSON grounded in the provided document.",
          responseFormat: "json",
          temperature: 0.2,
          maxTokens: 3500,
        }
      );

      const parsed = parseJsonSafe(completion.text);
      const rawList: any[] = Array.isArray(parsed?.questions) ? parsed.questions : [];
      rejectionNotes = [];

      for (let i = 0; i < rawList.length; i++) {
        if (verifiedQuestions.length >= requestedCount) break;
        totalGenerated++;
        const candidate = this.normalizeGeneratedItem(
          rawList[i],
          verifiedQuestions.length + i,
          difficulty,
          validPageNums
        );
        const check = this.validateQuestion(
          candidate,
          pagesByNumber,
          input.fileName,
          seenQuestions
        );
        if (check.valid) {
          verifiedQuestions.push(candidate);
          if (attempt > 0) regeneratedCount++;
        } else {
          rejectedCount++;
          if (check.reason) rejectionNotes.push(check.reason);
        }
      }
    }

    if (verifiedQuestions.length < requestedCount) {
      warnings.push(
        `Generated ${verifiedQuestions.length} verified question(s) out of ${requestedCount} requested based on available document concepts.`
      );
    }

    const durationMs = Date.now() - startTime;
    const aiJob = await prisma.aiJob.create({
      data: {
        userId,
        documentId: input.documentId || null,
        jobType: "QUESTION_GENERATION",
        status: "COMPLETED",
        progress: 100,
        metadata: {
          title: input.fileName,
          questionCount: verifiedQuestions.length,
          difficulty,
          language,
          durationMs,
        } as any,
      },
    });

    return {
      documentTitle: input.fileName,
      totalPages: cleanedAll.length,
      cleanedPagesCount: targetPages.length,
      questions: verifiedQuestions,
      validation: {
        totalGenerated,
        passedValidation: verifiedQuestions.length,
        regeneratedCount,
        rejectedCount,
        warnings,
      },
      durationMs,
      jobId: aiJob.id,
    };
  }

  /**
   * Phase 8: Exports selected questions as PDF or DOCX in 3 variants:
   * WITH_EXPLANATIONS, QUESTIONS_ONLY, or ANSWER_KEY_ONLY.
   */
  public static async exportQuestions(options: {
    documentTitle: string;
    questions: GeneratedQuestionDto[];
    format: "PDF" | "DOCX";
    variant: QuestionExportVariant;
  }): Promise<{ buffer: Buffer; mimeType: string; fileName: string }> {
    const safeBase =
      (options.documentTitle || "questions")
        .replace(/\.pdf$/i, "")
        .replace(/[^a-zA-Z0-9._-]+/g, "_")
        .slice(0, 60) || "questions";

    const lines: string[] = [
      `${options.documentTitle} - Question Bank (${options.variant.replace(/_/g, " ")})`,
      `Generated by Vertex Docs AI Question Generator`,
      "",
    ];

    options.questions.forEach((q, idx) => {
      const num = idx + 1;
      if (options.variant === "ANSWER_KEY_ONLY") {
        lines.push(`${num}. [${q.type} | Page ${q.pageReference}] Answer: ${q.correctAnswer}`);
        if (q.explanation) lines.push(`   Explanation: ${q.explanation}`);
        lines.push("");
        return;
      }

      lines.push(`Q${num}. [${q.type} | ${q.difficulty} | Page ${q.pageReference}] ${q.question}`);
      if (q.options.length > 0) {
        q.options.forEach((opt, oi) => {
          lines.push(`   ${String.fromCharCode(65 + oi)}. ${opt}`);
        });
      }
      if (options.variant === "WITH_EXPLANATIONS") {
        lines.push(`   Answer: ${q.correctAnswer}`);
        if (q.explanation) lines.push(`   Explanation: ${q.explanation}`);
      }
      lines.push("");
    });

    if (options.format === "DOCX") {
      const doc = new Document({
        sections: [
          {
            children: lines.map((l, idx) =>
              idx === 0
                ? new Paragraph({ text: l, heading: HeadingLevel.TITLE })
                : new Paragraph({ children: [new TextRun(l)] })
            ),
          },
        ],
      });
      const buf = await Packer.toBuffer(doc);
      return {
        buffer: Buffer.from(buf),
        mimeType:
          "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        fileName: `${safeBase}_questions.docx`,
      };
    }

    const pdfDoc = await PDFDocument.create();
    const font = await pdfDoc.embedFont(StandardFonts.Helvetica);
    const bold = await pdfDoc.embedFont(StandardFonts.HelveticaBold);
    const pageW = 595.28;
    const pageH = 841.89;
    const margin = 46;
    const maxW = pageW - margin * 2;
    let page = pdfDoc.addPage([pageW, pageH]);
    let y = pageH - margin;

    const sanitize = (s: string) => s.replace(/[^\x20-\x7E\xA0-\xFF]/g, " ");
    const writeLine = (text: string, size: number, isBold = false) => {
      const f = isBold ? bold : font;
      const words = sanitize(text).split(/\s+/);
      let cur = "";
      for (const w of words) {
        const test = cur ? `${cur} ${w}` : w;
        if (f.widthOfTextAtSize(test, size) > maxW && cur) {
          if (y < margin + 20) {
            page = pdfDoc.addPage([pageW, pageH]);
            y = pageH - margin;
          }
          page.drawText(cur, { x: margin, y, size, font: f, color: rgb(0.1, 0.12, 0.14) });
          y -= size + 5;
          cur = w;
        } else {
          cur = test;
        }
      }
      if (cur) {
        if (y < margin + 20) {
          page = pdfDoc.addPage([pageW, pageH]);
          y = pageH - margin;
        }
        page.drawText(cur, { x: margin, y, size, font: f, color: rgb(0.1, 0.12, 0.14) });
        y -= size + 5;
      }
    };

    for (let i = 0; i < lines.length; i++) {
      const l = lines[i];
      if (!l.trim()) {
        y -= 6;
        continue;
      }
      writeLine(l, i === 0 ? 15 : 10, i === 0 || /^Q\d+\./.test(l));
    }

    const pdfBytes = await pdfDoc.save();
    return {
      buffer: Buffer.from(pdfBytes),
      mimeType: "application/pdf",
      fileName: `${safeBase}_questions.pdf`,
    };
  }
}
