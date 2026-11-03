import { PDFDocument } from "pdf-lib";
import { AppError } from "../errors/app-error";

export interface MergeResult {
  mergedBytes: Uint8Array;
  totalPages: number;
}

export class PdfService {
  /**
   * Merges multiple PDF buffers into a single PDF document using pdf-lib.
   * Validates each document, checks encryption, and preserves page structure.
   */
  public static async mergePdfBuffers(
    buffers: { buffer: Buffer; originalName: string }[]
  ): Promise<MergeResult> {
    if (!buffers || buffers.length < 2) {
      throw new AppError(
        400,
        "BadRequest",
        "At least 2 PDF files are required for merging."
      );
    }

    const mergedPdf = await PDFDocument.create();
    let totalPages = 0;

    for (let i = 0; i < buffers.length; i++) {
      const { buffer, originalName } = buffers[i];

      let sourceDoc: PDFDocument;
      try {
        sourceDoc = await PDFDocument.load(buffer, { ignoreEncryption: false });
      } catch (err: any) {
        const errorMsg = err?.message || "";
        if (
          errorMsg.toLowerCase().includes("encrypted") ||
          errorMsg.toLowerCase().includes("password")
        ) {
          throw new AppError(
            400,
            "BadRequest",
            `File "${originalName}" is password-protected or encrypted. Please remove encryption before merging.`
          );
        }
        throw new AppError(
          400,
          "BadRequest",
          `File "${originalName}" could not be parsed. The file may be corrupted or not a valid PDF.`
        );
      }

      const pageCount = sourceDoc.getPageCount();
      if (pageCount === 0) {
        throw new AppError(
          400,
          "BadRequest",
          `File "${originalName}" contains 0 pages and cannot be merged.`
        );
      }

      const pageIndices = sourceDoc.getPageIndices();
      const copiedPages = await mergedPdf.copyPages(sourceDoc, pageIndices);
      for (const page of copiedPages) {
        mergedPdf.addPage(page);
      }

      totalPages += pageCount;
    }

    const mergedBytes = await mergedPdf.save();

    return {
      mergedBytes,
      totalPages,
    };
  }

  /**
   * Inspects a PDF buffer and returns its page count.
   */
  public static async inspectPdf(
    buffer: Buffer
  ): Promise<{ pageCount: number; isEncrypted: boolean }> {
    try {
      const doc = await PDFDocument.load(buffer, { ignoreEncryption: false });
      return {
        pageCount: doc.getPageCount(),
        isEncrypted: false,
      };
    } catch (err: any) {
      const msg = err?.message || "";
      if (msg.toLowerCase().includes("encrypted") || msg.toLowerCase().includes("password")) {
        return { pageCount: 0, isEncrypted: true };
      }
      throw new AppError(400, "BadRequest", "Failed to inspect PDF: file is corrupted or invalid.");
    }
  }
}
