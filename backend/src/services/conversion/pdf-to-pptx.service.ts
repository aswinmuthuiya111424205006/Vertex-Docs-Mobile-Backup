import pptxgen from "pptxgenjs";
import { AppError } from "../../errors/app-error";
import {
  DocumentIR,
  PageNode,
  BlockNode,
  HeadingBlockNode,
  ParagraphBlockNode,
  TableBlockNode,
  ImageBlockNode,
} from "../../types/document-ir.types";
import {
  ConversionOptions,
  ConversionResult,
  ConversionWarning,
  ConversionMode,
} from "../../types/conversion.types";
import { PdfLayoutExtractorService } from "../pdf-layout-extractor.service";

export class PdfToPptxService {
  /**
   * Converts a PDF buffer to a PowerPoint presentation (PPTX)
   * preserving slide page layout and transforming Document IR blocks
   * into editable slide titles, text frames, tables, and images.
   *
   * Supports two operational modes:
   * 1. "layout-preserving" (Default): Maps coordinate positions proportionally onto 16:9 slides.
   * 2. "editable-content": Reconstructs semantic slide titles, bullet points, and tables.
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

    const mode: ConversionMode = options.mode || "layout-preserving";
    const title = options.title || "Presentation";
    const warnings: ConversionWarning[] = [];
    const unsupportedElements: string[] = [];

    // 2. Extract Document IR
    const ir: DocumentIR = await PdfLayoutExtractorService.extractDocumentIR(buffer, title);

    const pptx = new pptxgen();
    pptx.title = title;
    pptx.author = ir.metadata.author || "Vertex Docs";
    pptx.subject = ir.metadata.subject || "PDF Conversion";

    // Adaptive Aspect Ratio Layout Engine:
    // Avoids forcing portrait documents onto 16:9 widescreen slides.
    const firstPage = ir.pages[0];
    const pageW = firstPage?.widthPt || 595.28;
    const pageH = firstPage?.heightPt || 841.89;
    const pageAspectRatio = pageW / pageH;

    let slideWidthIn: number;
    let slideHeightIn: number;

    if (Math.abs(pageAspectRatio - 16 / 9) < 0.08) {
      // 16:9 Widescreen
      slideWidthIn = 10.0;
      slideHeightIn = 5.625;
      pptx.layout = "LAYOUT_16x9";
    } else if (Math.abs(pageAspectRatio - 4 / 3) < 0.08) {
      // 4:3 Standard
      slideWidthIn = 10.0;
      slideHeightIn = 7.5;
      pptx.layout = "LAYOUT_4x3";
    } else if (pageAspectRatio >= 1.0) {
      // Landscape (e.g. A4 Landscape: 841.89 x 595.28 pt -> 10.0 x 7.07 inches)
      slideWidthIn = 10.0;
      slideHeightIn = Number((10.0 / pageAspectRatio).toFixed(2));
      const layoutName = `ADAPTIVE_LANDSCAPE_${Math.round(slideWidthIn * 10)}x${Math.round(slideHeightIn * 10)}`;
      pptx.defineLayout({ name: layoutName, width: slideWidthIn, height: slideHeightIn });
      pptx.layout = layoutName;
    } else {
      // Portrait (e.g. A4 Portrait: 595.28 x 841.89 pt -> 7.07 x 10.0 inches; Letter: 7.73 x 10.0 inches)
      slideHeightIn = 10.0;
      slideWidthIn = Number((10.0 * pageAspectRatio).toFixed(2));
      const layoutName = `ADAPTIVE_PORTRAIT_${Math.round(slideWidthIn * 10)}x${Math.round(slideHeightIn * 10)}`;
      pptx.defineLayout({ name: layoutName, width: slideWidthIn, height: slideHeightIn });
      pptx.layout = layoutName;
    }

    let totalHeadings = 0;
    let totalParagraphs = 0;
    let totalTables = 0;
    let totalTableRows = 0;
    let totalTableCells = 0;
    let totalImages = 0;

    // 3. Build Presentation Slides (1 Slide per PDF Page)
    for (const page of ir.pages) {
      const slide = pptx.addSlide();

      // Proportional scaling factors from PDF Points (widthPt, heightPt) to PPTX Inches
      const scaleX = (slideWidthIn - 1.0) / (page.widthPt || 595.28);
      const scaleY = (slideHeightIn - 1.0) / (page.heightPt || 841.89);

      // Inspect page blocks
      const headings = page.blocks.filter((b) => b.type === "heading") as HeadingBlockNode[];
      const paragraphs = page.blocks.filter((b) => b.type === "paragraph") as ParagraphBlockNode[];
      const tables = page.blocks.filter((b) => b.type === "table") as TableBlockNode[];
      const images = page.blocks.filter((b) => b.type === "image") as ImageBlockNode[];

      totalHeadings += headings.length;
      totalParagraphs += paragraphs.length;
      totalTables += tables.length;

      let slideTitle = "";
      if (headings.length > 0) {
        slideTitle = headings[0].runs.map((r) => r.text).join(" ").trim();
      } else if (paragraphs.length > 0) {
        const firstLine = paragraphs[0].runs.map((r) => r.text).join(" ").trim();
        slideTitle = firstLine.length < 60 ? firstLine : `Page ${page.pageNumber}`;
      } else {
        slideTitle = `Slide ${page.pageNumber}`;
      }

      // Add Slide Title
      slide.addText(slideTitle.substring(0, 80), {
        x: 0.5,
        y: 0.35,
        w: Math.max(4.0, slideWidthIn - 1.0),
        h: 0.7,
        fontSize: 20,
        bold: true,
        color: "5425E8", // Vertex Docs Brand Primary
      });

      if (mode === "layout-preserving") {
        // Layout-Preserving: Position text and tables according to normalized coordinate boxes
        let currentY = 1.2;

        // Render Paragraphs / Content blocks
        const nonTitleParagraphs = headings.length > 0 ? paragraphs : paragraphs.slice(1);
        if (nonTitleParagraphs.length > 0) {
          const combinedLines: any[] = [];
          for (const p of nonTitleParagraphs.slice(0, 8)) {
            const lineText = p.runs.map((r) => r.text).join(" ").trim();
            if (lineText) {
              combinedLines.push({
                text: lineText,
                options: {
                  fontSize: 12,
                  bullet: true,
                  color: "17172B",
                },
              });
            }
          }

          if (combinedLines.length > 0) {
            slide.addText(combinedLines, {
              x: 0.6,
              y: currentY,
              w: Math.max(4.0, slideWidthIn - 1.2),
              h: Math.min(2.5, combinedLines.length * 0.35),
            });
            currentY += Math.min(2.5, combinedLines.length * 0.35) + 0.2;
          }
        }

        // Render Tables
        for (const table of tables) {
          totalTableRows += table.rowCount;
          const tableRowsData: any[] = [];

          for (const r of table.rows.slice(0, 8)) {
            const rowData: any[] = [];
            for (const c of r.cells.slice(0, 6)) {
              totalTableCells++;
              rowData.push({
                text: (c.text || "").trim(),
                options: {
                  bold: r.isHeaderRow,
                  fill: r.isHeaderRow ? { color: "F3F4F6" } : undefined,
                  fontSize: 10,
                },
              });
            }
            tableRowsData.push(rowData);
          }

          if (tableRowsData.length > 0) {
            slide.addTable(tableRowsData, {
              x: 0.6,
              y: Math.min(currentY, slideHeightIn - 2.5),
              w: Math.max(4.0, slideWidthIn - 1.2),
              h: Math.min(1.8, tableRowsData.length * 0.25),
              border: { type: "solid", pt: 1, color: "E5E7EB" },
            });
            currentY += 2.0;
          }
        }

        // Render Images
        if (options.includeImages !== false && images.length > 0) {
          for (const img of images) {
            if (img.dataBase64) {
              try {
                totalImages++;
                slide.addImage({
                  data: `data:${img.mimeType || "image/jpeg"};base64,${img.dataBase64}`,
                  x: Math.max(0.6, slideWidthIn - 3.8),
                  y: 1.2,
                  w: 3.2,
                  h: 2.4,
                });
              } catch (err: any) {
                warnings.push({
                  code: "PPTX_IMAGE_EMBED_FAILED",
                  pageNumber: page.pageNumber,
                  message: `Failed to embed image on slide ${page.pageNumber}: ${err.message}`,
                  severity: "warning",
                });
              }
            }
          }
        }
      } else {
        // Editable Content Mode: Structured slide body
        const bullets: any[] = [];
        for (const p of paragraphs.slice(0, 6)) {
          const text = p.runs.map((r) => r.text).join(" ").trim();
          if (text) {
            bullets.push({
              text,
              options: { fontSize: 13, bullet: true, color: "17172B" },
            });
          }
        }

        if (bullets.length > 0) {
          slide.addText(bullets, {
            x: 0.6,
            y: 1.3,
            w: Math.max(4.0, slideWidthIn - 1.2),
            h: Math.min(3.5, slideHeightIn - 2.0),
          });
        }
      }
    }

    const pptxRaw = await pptx.write({ outputType: "nodebuffer" });
    const pptxBuffer = Buffer.isBuffer(pptxRaw) ? pptxRaw : Buffer.from(pptxRaw as any);
    const executionTimeMs = Date.now() - startTime;

    return {
      target: "pptx",
      mode,
      buffer: pptxBuffer,
      pageCount: ir.pages.length,
      title: `${title}.pptx`,
      warnings,
      unsupportedElements: Array.from(new Set(unsupportedElements)),
      executionTimeMs,
      elementCounts: {
        paragraphs: totalParagraphs,
        headings: totalHeadings,
        tables: totalTables,
        tableRows: totalTableRows,
        tableCells: totalTableCells,
        images: totalImages,
        pages: ir.pages.length,
      },
    };
  }
}
