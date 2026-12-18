export type PdfFailureCategory =
  | "CORRUPTED_PDF"
  | "PASSWORD_PROTECTED"
  | "SCANNED_PDF"
  | "OCR_FAILED"
  | "EMPTY_PDF"
  | "UNSUPPORTED_ENCODING"
  | "FILE_TOO_LARGE"
  | "AI_PROVIDER_ERROR"
  | "NETWORK_ERROR"
  | "PARTIAL_EXTRACTION";

export interface PdfFailureDiagnosis {
  category: PdfFailureCategory;
  whatHappened: string;
  whyItHappened: string;
  affectedPages: number[];
  ocrAttempted: boolean;
  recommendedAction: string;
}

export interface ExtractedPageContent {
  pageNumber: number;
  text: string;
  charCount: number;
  wordCount: number;
  isScanned: boolean;
  usedOcr: boolean;
  encodingIssue: boolean;
  extractionFailed: boolean;
  confidence: number;
}

export interface ExtractionQualityReport {
  totalPages: number;
  extractedPages: number;
  ocrProcessedPages: number;
  emptyPages: number[];
  failedPages: number[];
  wordCount: number;
  confidence: number;
  isSufficient: boolean;
  isPartial: boolean;
  insufficientReason?: string;
}

export interface DocumentChunk {
  chunkIndex: number;
  startPage: number;
  endPage: number;
  pageNumbers: number[];
  text: string;
  estimatedTokens: number;
}

export function estimateTokens(text: string): number {
  if (!text) return 0;
  return Math.ceil(text.length / 4);
}

export function countWords(text: string): number {
  const trimmed = text.trim();
  if (!trimmed) return 0;
  return trimmed.split(/\s+/).filter(Boolean).length;
}

/**
 * Detects garbled/unsupported font encodings (high replacement char or control char ratio).
 */
export function hasUnsupportedEncoding(text: string): boolean {
  if (!text || text.trim().length === 0) return false;
  const nonSpace = text.replace(/\s+/g, "");
  if (nonSpace.length < 10) return false;

  let badChars = 0;
  for (let i = 0; i < nonSpace.length; i++) {
    const code = nonSpace.charCodeAt(i);
    // U+FFFD replacement character or C0 control characters
    if (code === 0xfffd || (code < 32 && code !== 9 && code !== 10 && code !== 13)) {
      badChars++;
    }
  }
  return badChars / nonSpace.length > 0.25;
}

export function buildFailureDiagnosis(
  category: PdfFailureCategory,
  affectedPages: number[] = [],
  ocrAttempted = false,
  customDetail?: string
): PdfFailureDiagnosis {
  switch (category) {
    case "CORRUPTED_PDF":
      return {
        category,
        whatHappened: "The PDF file could not be parsed.",
        whyItHappened: customDetail || "The PDF header or cross-reference structure appears damaged or incomplete.",
        affectedPages,
        ocrAttempted,
        recommendedAction: "Open the original document in a PDF viewer and save/print a fresh copy, then try again.",
      };
    case "PASSWORD_PROTECTED":
      return {
        category,
        whatHappened: "The PDF is encrypted and requires a password.",
        whyItHappened: "Document security restricts reading text without the opening password.",
        affectedPages,
        ocrAttempted: false,
        recommendedAction: "Enter the PDF password to unlock extraction, or unlock the file with the Unlock PDF tool.",
      };
    case "SCANNED_PDF":
      return {
        category,
        whatHappened: "The PDF pages contain images rather than selectable text.",
        whyItHappened: "Scanned or image-only PDFs require OCR to convert page images into text.",
        affectedPages,
        ocrAttempted,
        recommendedAction: ocrAttempted
          ? "OCR could not recover enough readable text. Try a clearer scan or higher resolution PDF."
          : "Run OCR fallback on the scanned pages to extract text.",
      };
    case "OCR_FAILED":
      return {
        category,
        whatHappened: "OCR processing failed to extract readable text.",
        whyItHappened: customDetail || "The page images were too blurry, low-contrast, or unreadable for OCR.",
        affectedPages,
        ocrAttempted: true,
        recommendedAction: "Retry OCR, or upload a clearer scan / higher-resolution PDF.",
      };
    case "EMPTY_PDF":
      return {
        category,
        whatHappened: "No meaningful text was found in the document.",
        whyItHappened: customDetail || "All pages were blank or contained fewer than 10 readable words.",
        affectedPages,
        ocrAttempted,
        recommendedAction: "Please select another PDF document with readable content.",
      };
    case "UNSUPPORTED_ENCODING":
      return {
        category,
        whatHappened: "The PDF uses an unsupported or custom font encoding.",
        whyItHappened: "Extracted characters decoded as invalid/replacement symbols rather than readable text.",
        affectedPages,
        ocrAttempted,
        recommendedAction: ocrAttempted
          ? "Attempted OCR fallback; verify the result or re-export the PDF with embedded standard fonts."
          : "Use OCR fallback or re-export the PDF with standard Unicode fonts.",
      };
    case "FILE_TOO_LARGE":
      return {
        category,
        whatHappened: "The PDF exceeds the maximum processing size limit.",
        whyItHappened: customDetail || "Large files exceed single-request upload and memory limits.",
        affectedPages,
        ocrAttempted: false,
        recommendedAction: "Split the PDF into smaller page ranges using Split PDF and summarize each part.",
      };
    case "AI_PROVIDER_ERROR":
      return {
        category,
        whatHappened: "The AI summarization provider could not complete the request.",
        whyItHappened: customDetail || "The AI service is temporarily unavailable, timed out, or rate-limited.",
        affectedPages,
        ocrAttempted,
        recommendedAction: "Your extracted text is preserved. Tap Retry to re-run AI summarization safely.",
      };
    case "NETWORK_ERROR":
      return {
        category,
        whatHappened: "Could not reach the Vertex Docs backend.",
        whyItHappened: "Internet connection or server is currently unreachable.",
        affectedPages,
        ocrAttempted,
        recommendedAction: "Check your internet connection and tap Retry without re-picking the file.",
      };
    case "PARTIAL_EXTRACTION":
      return {
        category,
        whatHappened: "Some pages could not be extracted.",
        whyItHappened: customDetail || "Certain pages were blank, scanned without OCR recovery, or had encoding errors.",
        affectedPages,
        ocrAttempted,
        recommendedAction: "Review the disclosed missing pages in the summary results.",
      };
  }
}

export function computeExtractionQuality(pages: ExtractedPageContent[]): ExtractionQualityReport {
  const totalPages = pages.length;
  const emptyPages: number[] = [];
  const failedPages: number[] = [];
  let extractedPages = 0;
  let ocrProcessedPages = 0;
  let totalWords = 0;
  let confidenceSum = 0;

  for (const p of pages) {
    if (p.extractionFailed || p.encodingIssue) {
      failedPages.push(p.pageNumber);
    } else if (p.wordCount < 3 && p.charCount < 15) {
      emptyPages.push(p.pageNumber);
    } else {
      extractedPages++;
      totalWords += p.wordCount;
      confidenceSum += p.confidence;
    }
    if (p.usedOcr) {
      ocrProcessedPages++;
    }
  }

  const avgConfidence =
    extractedPages > 0 ? Number((confidenceSum / extractedPages).toFixed(2)) : 0;
  const isSufficient = totalWords >= 10 && extractedPages >= 1;
  const isPartial =
    isSufficient && (emptyPages.length > 0 || failedPages.length > 0);

  let insufficientReason: string | undefined;
  if (!isSufficient) {
    if (failedPages.length > 0 && extractedPages === 0) {
      insufficientReason = "All pages failed text extraction or had unsupported encoding.";
    } else {
      insufficientReason = "Extracted fewer than 10 readable words across the document.";
    }
  }

  return {
    totalPages,
    extractedPages,
    ocrProcessedPages,
    emptyPages,
    failedPages,
    wordCount: totalWords,
    confidence: avgConfidence,
    isSufficient,
    isPartial,
    insufficientReason,
  };
}

/**
 * Splits extracted pages into token-aware chunks with page-boundary preservation
 * and configurable character overlap so large PDFs are summarized without silent truncation.
 */
export function chunkPagesWithOverlap(
  pages: ExtractedPageContent[],
  options: { maxCharsPerChunk?: number; overlapChars?: number } = {}
): DocumentChunk[] {
  const maxChars = options.maxCharsPerChunk ?? 11000;
  const overlapChars = options.overlapChars ?? 700;

  const usablePages = pages.filter(
    (p) => !p.extractionFailed && !p.encodingIssue && p.text.trim().length > 0
  );
  if (usablePages.length === 0) return [];

  const pageBlocks = usablePages.map((p) => ({
    pageNumber: p.pageNumber,
    block: `[Page ${p.pageNumber}]\n${p.text.trim()}`,
  }));

  const chunks: DocumentChunk[] = [];
  let currentText = "";
  let currentPages: number[] = [];

  const flushChunk = () => {
    const trimmed = currentText.trim();
    if (!trimmed || currentPages.length === 0) return;
    chunks.push({
      chunkIndex: chunks.length,
      startPage: currentPages[0],
      endPage: currentPages[currentPages.length - 1],
      pageNumbers: [...currentPages],
      text: trimmed,
      estimatedTokens: estimateTokens(trimmed),
    });
  };

  for (const item of pageBlocks) {
    // If a single page exceeds maxChars, split it into sub-segments with overlap
    if (item.block.length > maxChars) {
      if (currentText.trim().length > 0) {
        flushChunk();
        currentText = "";
        currentPages = [];
      }

      let offset = 0;
      while (offset < item.block.length) {
        const end = Math.min(item.block.length, offset + maxChars);
        const slice = item.block.slice(offset, end);
        const labeled =
          offset === 0 ? slice : `[Page ${item.pageNumber} (cont.)]\n${slice}`;
        chunks.push({
          chunkIndex: chunks.length,
          startPage: item.pageNumber,
          endPage: item.pageNumber,
          pageNumbers: [item.pageNumber],
          text: labeled,
          estimatedTokens: estimateTokens(labeled),
        });
        if (end >= item.block.length) break;
        offset = Math.max(offset + 1, end - overlapChars);
      }
      continue;
    }

    const separator = currentText.length > 0 ? "\n\n" : "";
    if (currentText.length + separator.length + item.block.length > maxChars) {
      const previousTail =
        overlapChars > 0 && currentText.length > overlapChars
          ? currentText.slice(-overlapChars)
          : "";
      const lastPage = currentPages[currentPages.length - 1];
      flushChunk();
      currentText = previousTail
        ? `[Context from Page ${lastPage}]\n${previousTail}\n\n${item.block}`
        : item.block;
      currentPages = previousTail ? [lastPage, item.pageNumber] : [item.pageNumber];
    } else {
      currentText += separator + item.block;
      if (!currentPages.includes(item.pageNumber)) {
        currentPages.push(item.pageNumber);
      }
    }
  }

  flushChunk();
  return chunks;
}

/**
 * Selects the most relevant chunks for grounded "Ask AI about this document" Q&A.
 */
export function selectRelevantChunks(
  chunks: DocumentChunk[],
  question: string,
  maxChunks = 4
): DocumentChunk[] {
  if (chunks.length <= maxChunks) return chunks;

  const qLower = question.toLowerCase();
  const explicitPages = new Set<number>();
  const pageMatches = qLower.matchAll(/\b(?:page|p\.?|chapter)\s*(\d+)\b/g);
  for (const m of pageMatches) {
    const num = Number.parseInt(m[1], 10);
    if (Number.isFinite(num)) explicitPages.add(num);
  }

  const terms = qLower
    .replace(/[^a-z0-9\s]/g, " ")
    .split(/\s+/)
    .filter((w) => w.length >= 3);

  const scored = chunks.map((chunk) => {
    const textLower = chunk.text.toLowerCase();
    let score = 0;

    for (const p of explicitPages) {
      if (chunk.pageNumbers.includes(p)) {
        score += 20;
      }
    }
    for (const term of terms) {
      if (textLower.includes(term)) {
        score += 2;
      }
    }
    // Slight preference for earlier chunks if tie (overview/TOC)
    score += Math.max(0, 1 - chunk.chunkIndex * 0.05);
    return { chunk, score };
  });

  scored.sort((a, b) => b.score - a.score);
  const selected = scored.slice(0, maxChunks).map((s) => s.chunk);
  selected.sort((a, b) => a.chunkIndex - b.chunkIndex);
  return selected;
}
