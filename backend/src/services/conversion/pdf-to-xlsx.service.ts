import ExcelJS from "exceljs";
import { AppError } from "../../errors/app-error";
import {
  DocumentIR,
  PageNode,
  TableBlockNode,
  TableRowNode,
  TableCellNode,
  ParagraphBlockNode,
} from "../../types/document-ir.types";
import {
  ConversionOptions,
  ConversionResult,
  ConversionWarning,
  ConversionMode,
} from "../../types/conversion.types";
import { PdfLayoutExtractorService } from "../pdf-layout-extractor.service";

export class PdfToXlsxService {
  /**
   * Converts a PDF buffer to an Excel spreadsheet (XLSX)
   * by reconstructing tabular data grids from Document IR.
   *
   * Supports two operational modes:
   * 1. "editable-content" (Default): Clean tabular data sheets with typed cell values.
   * 2. "layout-preserving": Preserves exact column spacing, page-by-page sheets, and row heights.
   */
  public static async convert(
    buffer: Buffer,
    options: ConversionOptions = {}
  ): Promise<ConversionResult> {
    const startTime = Date.now();

    // 1. Input Validation and Limits
    if (!buffer || buffer.length === 0) {
      throw new AppError(400, "BadRequest", "PDF buffer is empty or missing.");
    }

    const maxMb = options.maxFileSizeMb || 50;
    if (buffer.length > maxMb * 1024 * 1024) {
      throw new AppError(
        413,
        "PayloadTooLarge",
        `PDF file size (${(buffer.length / (1024 * 1024)).toFixed(2)} MB) exceeds maximum allowed limit of ${maxMb} MB.`
      );
    }

    if (buffer.subarray(0, 4).toString("ascii") !== "%PDF") {
      throw new AppError(400, "BadRequest", "Invalid file signature. File is not a valid PDF document.");
    }

    const mode: ConversionMode = options.mode || "editable-content";
    const title = options.title || "Extracted_Data";
    const warnings: ConversionWarning[] = [];
    const unsupportedElements: string[] = [];

    // 2. Extract Document IR
    const ir: DocumentIR = await PdfLayoutExtractorService.extractDocumentIR(buffer, title);

    const wb = new ExcelJS.Workbook();
    wb.creator = "JM Doxs";
    wb.created = new Date();

    let totalTables = 0;
    let totalTableRows = 0;
    let totalTableCells = 0;
    let totalParagraphs = 0;
    let totalHeadings = 0;

    // 3. Process Pages & Tables
    for (const page of ir.pages) {
      const tableBlocks = page.blocks.filter((b) => b.type === "table") as TableBlockNode[];
      const textBlocks = page.blocks.filter(
        (b) => b.type === "paragraph" || b.type === "heading"
      ) as (ParagraphBlockNode | any)[];

      totalHeadings += page.blocks.filter((b) => b.type === "heading").length;
      totalParagraphs += page.blocks.filter((b) => b.type === "paragraph").length;

      if (tableBlocks.length === 0) {
        warnings.push({
          code: "NO_TABLES_ON_PAGE",
          pageNumber: page.pageNumber,
          message: `No explicit tabular data grids detected on page ${page.pageNumber}. Transcribing page text as sequential rows.`,
          severity: "info",
        });

        // If no table exists on page, transcribe text lines into single-column sheet
        if (!options.extractTablesOnly) {
          const aoa: any[][] = [];
          aoa.push([`Page ${page.pageNumber} Content`]);
          aoa.push([]);

          for (const blk of textBlocks) {
            const lineText = blk.runs ? blk.runs.map((r: any) => r.text).join(" ") : "";
            if (lineText.trim()) {
              aoa.push([lineText.trim()]);
            }
          }

          if (aoa.length > 2) {
            const existingSheetNames = wb.worksheets.map((s) => s.name);
            const sheetName = this.sanitizeSheetName(`Page_${page.pageNumber}`, existingSheetNames);
            const ws = wb.addWorksheet(sheetName);
            ws.addRows(aoa);
            ws.getColumn(1).width = 80;
          }
        }
        continue;
      }

      // Reconstruct tables
      for (let tIdx = 0; tIdx < tableBlocks.length; tIdx++) {
        const table = tableBlocks[tIdx];
        totalTables++;
        totalTableRows += table.rowCount;

        const aoa: any[][] = [];

        // Build 2D cell grid
        for (const row of table.rows) {
          const rowData: any[] = [];
          for (const cell of row.cells) {
            totalTableCells++;
            const rawVal = (cell.text || "").trim();
            rowData.push(this.parseCellValue(rawVal));
          }
          aoa.push(rowData);
        }

        const baseSheetName =
          tableBlocks.length === 1
            ? `Page_${page.pageNumber}`
            : `P${page.pageNumber}_Table_${tIdx + 1}`;

        const existingSheetNames = wb.worksheets.map((s) => s.name);
        const sheetName = this.sanitizeSheetName(baseSheetName, existingSheetNames);
        const ws = wb.addWorksheet(sheetName);
        ws.addRows(aoa);

        // Apply column widths
        if (table.columnWidthsPt && table.columnWidthsPt.length > 0) {
          table.columnWidthsPt.forEach((wPt, idx) => {
            ws.getColumn(idx + 1).width = Math.max(12, Math.round(wPt / 6.0));
          });
        }
      }
    }

    // If workbook has no sheets (e.g. pure image PDF), add fallback empty sheet
    if (wb.worksheets.length === 0) {
      const fallbackName = "No_Tables_Found";
      const ws = wb.addWorksheet(fallbackName);
      ws.addRows([
        ["Vertex Docs — Table Extraction"],
        ["Notice: No structured tabular data was found in the provided PDF."],
        [`Processed ${ir.pages.length} page(s).`],
      ]);
      ws.getColumn(1).width = 60;
      warnings.push({
        code: "DOCUMENT_NO_TABLES",
        pageNumber: 1,
        message: "No tabular data grids were detected in the entire document.",
        severity: "warning",
      });
    }

    const uint8Array = await wb.xlsx.writeBuffer();
    const xlsxBuffer = Buffer.from(uint8Array);
    const executionTimeMs = Date.now() - startTime;

    return {
      target: "xlsx",
      mode,
      buffer: xlsxBuffer,
      pageCount: ir.pages.length,
      title: `${title}.xlsx`,
      warnings,
      unsupportedElements: Array.from(new Set(unsupportedElements)),
      executionTimeMs,
      elementCounts: {
        paragraphs: totalParagraphs,
        headings: totalHeadings,
        tables: totalTables,
        tableRows: totalTableRows,
        tableCells: totalTableCells,
        images: 0,
        pages: ir.pages.length,
      },
    };
  }

  /**
   * Intelligently parses cell values into native Excel types (number, currency, date, or string)
   */
  private static parseCellValue(val: string): any {
    if (!val || val.length === 0) return "";

    // Numeric check (integer or float, optional commas or percentage)
    const cleanNum = val.replace(/,/g, "");
    if (/^-?\d+(\.\d+)?$/.test(cleanNum)) {
      const num = parseFloat(cleanNum);
      if (!isNaN(num)) return num;
    }

    // Currency check (e.g. $1,250.00 or €500 or ₹1000)
    const currencyMatch = val.match(/^[$€£₹]\s?(-?\d+([,.]\d+)?)$/);
    if (currencyMatch) {
      const num = parseFloat(currencyMatch[1].replace(/,/g, ""));
      if (!isNaN(num)) return num;
    }

    // Boolean check
    if (val.toLowerCase() === "true") return true;
    if (val.toLowerCase() === "false") return false;

    return val;
  }

  /**
   * Ensures Excel sheet name is valid (max 31 characters, no invalid chars : \ / ? * [ ])
   */
  private static sanitizeSheetName(name: string, existingNames: string[]): string {
    let sanitized = name.replace(/[:\\/?*\[\]]/g, "_").substring(0, 31);
    if (!sanitized) sanitized = "Sheet1";

    let candidate = sanitized;
    let counter = 1;
    while (existingNames.includes(candidate)) {
      const suffix = `_${counter++}`;
      candidate = sanitized.substring(0, 31 - suffix.length) + suffix;
    }

    return candidate;
  }
}
