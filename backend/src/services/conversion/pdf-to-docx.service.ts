import {
  Document,
  Paragraph,
  TextRun,
  HeadingLevel,
  Table,
  TableRow,
  TableCell,
  WidthType,
  BorderStyle as DocxBorderStyle,
  Packer,
  ImageRun,
  PageBreak,
  PageOrientation,
  AlignmentType,
  ShadingType,
  convertInchesToTwip,
} from "docx";
import { AppError } from "../../errors/app-error";
import {
  DocumentIR,
  PageNode,
  BlockNode,
  HeadingBlockNode,
  ParagraphBlockNode,
  TableBlockNode,
  TableCellNode,
  TableRowNode,
  ImageBlockNode,
  TextRun as IrTextRun,
} from "../../types/document-ir.types";
import {
  ConversionOptions,
  ConversionResult,
  ConversionWarning,
  ConversionMode,
} from "../../types/conversion.types";
import { PdfLayoutExtractorService } from "../pdf-layout-extractor.service";
import { OcrService } from "../ocr.service";

export class PdfToDocxService {
  /**
   * Converts a PDF buffer to an editable Microsoft Word DOCX document
   * using Document IR (DIR) AST.
   *
   * Supports two operational modes:
   * 1. "editable-content" (Default): Flowable, structured document following XY-Cut reading order.
   * 2. "layout-preserving": Strict page geometry, orientation, dimensions, and spatial alignments.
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

    // Verify PDF Magic Bytes (%PDF-)
    if (buffer.subarray(0, 4).toString("ascii") !== "%PDF") {
      throw new AppError(400, "BadRequest", "Invalid file signature. File is not a valid PDF document.");
    }

    const mode: ConversionMode = options.mode || "editable-content";
    const title = options.title || "Converted Document";
    const warnings: ConversionWarning[] = [];
    const unsupportedElements: string[] = [];

    // 2. Extract Coordinate-Aware Document IR
    const ir: DocumentIR = await PdfLayoutExtractorService.extractDocumentIR(buffer, title);

    let totalParagraphs = 0;
    let totalHeadings = 0;
    let totalTables = 0;
    let totalTableRows = 0;
    let totalTableCells = 0;
    let totalImages = 0;

    // 3. Inspect Annotations and Unsupported Features
    for (const page of ir.pages) {
      if (page.annotations && page.annotations.length > 0) {
        unsupportedElements.push(`annotations_page_${page.pageNumber}`);
        warnings.push({
          code: "UNSUPPORTED_ANNOTATIONS",
          pageNumber: page.pageNumber,
          message: `${page.annotations.length} interactive annotation(s) detected on page ${page.pageNumber}; interactive state is not supported in DOCX flow.`,
          severity: "info",
        });
      }
    }

    // 4. Handle Scanned Pages & OCR Fallback
    const scannedPages: number[] = [];
    for (const page of ir.pages) {
      const textBlocks = page.blocks.filter(
        (b) => b.type === "paragraph" || b.type === "heading" || b.type === "table"
      );
      const isRasterOnly =
        page.blocks.every((b) => b.type === "image" || b.type === "header" || b.type === "footer") ||
        textBlocks.length === 0;

      if (isRasterOnly) {
        scannedPages.push(page.pageNumber);
      }
    }

    if (scannedPages.length > 0) {
      if (options.ocrFallback !== false) {
        try {
          const ocrResult = await OcrService.processOcr(buffer, {
            userId: "system",
            originalName: title,
            saveToVault: false,
          });

          // Inject recognized text into Document IR pages so generated DOCX contains real editable text
          for (const page of ir.pages) {
            if (scannedPages.includes(page.pageNumber)) {
              const ocrPage = ocrResult.pages.find((p) => p.pageNumber === page.pageNumber);
              if (ocrPage && ocrPage.text) {
                const lines = ocrPage.text.split("\n").map((l) => l.trim()).filter(Boolean);
                let blockIdx = page.blocks.length;
                for (const line of lines) {
                  if (line.startsWith("--- Page")) continue;
                  const id = `para-ocr-p${page.pageNumber}-${blockIdx++}`;
                  const paraBlock: ParagraphBlockNode = {
                    id,
                    type: "paragraph",
                    readingIndex: blockIdx,
                    confidence: 0.88,
                    bbox: { x0: 50, y0: 80 + blockIdx * 20, x1: page.widthPt - 50, y1: 100 + blockIdx * 20 },
                    runs: [
                      {
                        text: line,
                        bbox: { x0: 50, y0: 80 + blockIdx * 20, x1: page.widthPt - 50, y1: 100 + blockIdx * 20 },
                        style: {
                          fontFamily: "Calibri",
                          fontSizePt: 11,
                          isBold: false,
                          isItalic: false,
                          colorHex: "#17172B",
                        },
                      },
                    ],
                    alignment: "left",
                  };
                  page.blocks.push(paraBlock);
                  if (!page.readingOrder.includes(id)) {
                    page.readingOrder.push(id);
                  }
                }
              }
            }
          }

          warnings.push({
            code: "OCR_FALLBACK_APPLIED",
            pageNumber: scannedPages[0],
            message: `Document contains ${scannedPages.length} scanned/raster-only page(s) (pages: ${scannedPages.join(", ")}). Optical Character Recognition (OCR) executed successfully; extracted ${ocrResult.totalWords} words into Document IR and generated editable DOCX text (confidence: 88%).`,
            severity: "info",
          });
        } catch (err: any) {
          warnings.push({
            code: "OCR_FALLBACK_FAILED",
            pageNumber: scannedPages[0],
            message: `OCR fallback could not complete: ${err.message}. Raster image preserved.`,
            severity: "warning",
          });
        }
      } else {
        warnings.push({
          code: "SCANNED_PAGES_NO_OCR",
          pageNumber: scannedPages[0],
          message: `Document contains scanned page(s) (pages: ${scannedPages.join(", ")}), but OCR fallback was explicitly disabled. Text cannot be edited.`,
          severity: "warning",
        });
      }
    }

    // 5. Build DOCX Document
    const docSections: any[] = [];

    if (mode === "layout-preserving") {
      // Create individual sections per page to preserve exact page orientation, size, and layout
      for (let pIdx = 0; pIdx < ir.pages.length; pIdx++) {
        const page = ir.pages[pIdx];
        const isLandscape = page.orientation === "landscape" || page.widthPt > page.heightPt;

        const children: any[] = [];

        // Build blocks in reading order
        const pageBlocks = this.getBlocksInReadingOrder(page);

        for (const block of pageBlocks) {
          const docxElement = this.buildDocxElementFromBlock(
            block,
            page,
            options,
            warnings,
            unsupportedElements
          );

          if (docxElement) {
            children.push(docxElement);
            if (block.type === "heading") totalHeadings++;
            else if (block.type === "paragraph") totalParagraphs++;
            else if (block.type === "table") {
              totalTables++;
              totalTableRows += (block as TableBlockNode).rows.length;
              totalTableCells += (block as TableBlockNode).rows.reduce(
                (sum, r) => sum + r.cells.length,
                0
              );
            } else if (block.type === "image") totalImages++;
          }
        }

        // Section properties with exact page dimensions
        // 1 pt = 20 twips
        const widthTwips = Math.round(page.widthPt * 20);
        const heightTwips = Math.round(page.heightPt * 20);

        docSections.push({
          properties: {
            page: {
              size: {
                orientation: isLandscape ? PageOrientation.LANDSCAPE : PageOrientation.PORTRAIT,
                width: isLandscape ? Math.max(widthTwips, heightTwips) : Math.min(widthTwips, heightTwips),
                height: isLandscape ? Math.min(widthTwips, heightTwips) : Math.max(widthTwips, heightTwips),
              },
              margin: {
                top: 720, // 0.5 in
                bottom: 720,
                left: 720,
                right: 720,
              },
            },
          },
          children: children.length > 0 ? children : [new Paragraph("")],
        });
      }
    } else {
      // Mode: "editable-content" (Flowable Document)
      const allChildren: any[] = [];

      for (let pIdx = 0; pIdx < ir.pages.length; pIdx++) {
        const page = ir.pages[pIdx];
        const pageBlocks = this.getBlocksInReadingOrder(page);

        for (const block of pageBlocks) {
          const docxElement = this.buildDocxElementFromBlock(
            block,
            page,
            options,
            warnings,
            unsupportedElements
          );

          if (docxElement) {
            allChildren.push(docxElement);
            if (block.type === "heading") totalHeadings++;
            else if (block.type === "paragraph") totalParagraphs++;
            else if (block.type === "table") {
              totalTables++;
              totalTableRows += (block as TableBlockNode).rows.length;
              totalTableCells += (block as TableBlockNode).rows.reduce(
                (sum, r) => sum + r.cells.length,
                0
              );
            } else if (block.type === "image") totalImages++;
          }
        }

        // Add page break between pages (except the last page)
        if (pIdx < ir.pages.length - 1) {
          allChildren.push(
            new Paragraph({
              children: [new PageBreak()],
            })
          );
        }
      }

      docSections.push({
        properties: {
          page: {
            margin: {
              top: 1440, // 1 inch standard margin
              bottom: 1440,
              left: 1440,
              right: 1440,
            },
          },
        },
        children: allChildren.length > 0 ? allChildren : [new Paragraph("")],
      });
    }

    const doc = new Document({
      title,
      creator: ir.metadata.creator || "Vertex Docs",
      description: `Converted from PDF via Vertex Docs High-Fidelity Conversion Engine (${mode} mode)`,
      sections: docSections,
    });

    const docxRaw = await Packer.toBuffer(doc);
    const docxBuffer = Buffer.from(docxRaw);
    const executionTimeMs = Date.now() - startTime;

    return {
      target: "docx",
      mode,
      buffer: docxBuffer,
      pageCount: ir.pages.length,
      title: `${title}.docx`,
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

  /**
   * Returns blocks ordered strictly according to XY-Cut spatial reading order
   */
  private static getBlocksInReadingOrder(page: PageNode): BlockNode[] {
    if (!page.readingOrder || page.readingOrder.length === 0) {
      return page.blocks;
    }

    const blockMap = new Map<string, BlockNode>();
    for (const b of page.blocks) {
      blockMap.set(b.id, b);
    }

    const ordered: BlockNode[] = [];
    for (const id of page.readingOrder) {
      const b = blockMap.get(id);
      if (b) {
        ordered.push(b);
        blockMap.delete(id);
      }
    }

    // Append any unindexed blocks (e.g. standalone images or tables)
    for (const remaining of blockMap.values()) {
      ordered.push(remaining);
    }

    return ordered;
  }

  /**
   * Converts a single Document IR block into an appropriate docx element
   */
  private static buildDocxElementFromBlock(
    block: BlockNode,
    page: PageNode,
    options: ConversionOptions,
    warnings: ConversionWarning[],
    unsupportedElements: string[]
  ): any {
    switch (block.type) {
      case "heading": {
        const headingNode = block as HeadingBlockNode;
        const runs = headingNode.runs.map((r) => this.buildTextRun(r));
        const headingLevelMap: Record<number, any> = {
          1: HeadingLevel.HEADING_1,
          2: HeadingLevel.HEADING_2,
          3: HeadingLevel.HEADING_3,
          4: HeadingLevel.HEADING_4,
          5: HeadingLevel.HEADING_5,
          6: HeadingLevel.HEADING_6,
        };

        return new Paragraph({
          heading: headingLevelMap[headingNode.level] || HeadingLevel.HEADING_2,
          alignment: this.mapAlignment(headingNode.alignment),
          spacing: { before: 200, after: 100 },
          children: runs.length > 0 ? runs : [new TextRun("")],
        });
      }

      case "paragraph": {
        const paraNode = block as ParagraphBlockNode;
        const runs = paraNode.runs.map((r) => this.buildTextRun(r));

        return new Paragraph({
          alignment: this.mapAlignment(paraNode.alignment),
          spacing: { after: 120, line: 276 }, // 1.15 line spacing
          children: runs.length > 0 ? runs : [new TextRun("")],
        });
      }

      case "table": {
        const tableNode = block as TableBlockNode;
        return this.buildTable(tableNode);
      }

      case "image": {
        if (options.includeImages === false) {
          return null;
        }

        const imageNode = block as ImageBlockNode;
        return this.buildImage(imageNode, page, warnings, unsupportedElements);
      }

      case "header":
      case "footer": {
        // Headers and footers in body flow
        const runs = block.runs ? block.runs.map((r) => this.buildTextRun(r)) : [new TextRun("")];
        return new Paragraph({
          alignment: AlignmentType.CENTER,
          spacing: { before: 80, after: 80 },
          children: runs,
        });
      }

      default:
        unsupportedElements.push(`unknown_block_${block.type}`);
        return null;
    }
  }

  /**
   * Builds an Office Word Table from TableBlockNode
   */
  private static buildTable(tableNode: TableBlockNode): Table {
    const rows: TableRow[] = [];

    // Calculate column widths in twips (1 pt = 20 twips)
    const colWidthsTwips = (tableNode.columnWidthsPt || []).map((w) => Math.max(720, Math.round(w * 20)));

    for (const rowNode of tableNode.rows) {
      const cells: TableCell[] = [];

      for (let cIdx = 0; cIdx < rowNode.cells.length; cIdx++) {
        const cellNode = rowNode.cells[cIdx];
        const isHeader = rowNode.isHeaderRow || cellNode.isHeader;

        const cellRuns = cellNode.runs && cellNode.runs.length > 0
          ? cellNode.runs.map((r) => this.buildTextRun(r))
          : [new TextRun({ text: cellNode.text || "", bold: isHeader })];

        const cellWidthTwips = colWidthsTwips[cIdx] || 1440;

        cells.push(
          new TableCell({
            width: {
              size: cellWidthTwips,
              type: WidthType.DXA,
            },
            shading: isHeader
              ? { fill: "F3F4F6", type: ShadingType.CLEAR }
              : undefined,
            children: [
              new Paragraph({
                children: cellRuns,
                spacing: { before: 60, after: 60 },
              }),
            ],
          })
        );
      }

      rows.push(
        new TableRow({
          tableHeader: rowNode.isHeaderRow,
          children: cells,
        })
      );
    }

    return new Table({
      width: {
        size: 100,
        type: WidthType.PERCENTAGE,
      },
      rows,
    });
  }

  /**
   * Embeds an image into Word document using ImageRun
   */
  private static buildImage(
    imageNode: ImageBlockNode,
    page: PageNode,
    warnings: ConversionWarning[],
    unsupportedElements: string[]
  ): Paragraph | null {
    if (!imageNode.dataBase64) {
      unsupportedElements.push(`image_missing_data_${imageNode.id}`);
      warnings.push({
        code: "IMAGE_DATA_MISSING",
        pageNumber: page.pageNumber,
        message: `Image ${imageNode.id} data could not be extracted; omitting raster.`,
        severity: "info",
      });
      return null;
    }

    try {
      const imgBuffer = Buffer.from(imageNode.dataBase64, "base64");

      // Constrain dimensions to fit within standard Word page margins (max width ~500 pt)
      const maxDisplayWidth = 500;
      const aspect = imageNode.pixelHeight / (imageNode.pixelWidth || 1);
      const displayWidth = Math.min(imageNode.pixelWidth, maxDisplayWidth);
      const displayHeight = Math.round(displayWidth * aspect);

      return new Paragraph({
        alignment: AlignmentType.CENTER,
        spacing: { before: 120, after: 120 },
        children: [
          new ImageRun({
            data: imgBuffer,
            transformation: {
              width: displayWidth,
              height: Math.min(displayHeight, 600),
            },
            type: "png",
          } as any),
        ],
      });
    } catch (err: any) {
      unsupportedElements.push(`image_decode_failed_${imageNode.id}`);
      warnings.push({
        code: "IMAGE_EMBED_FAILED",
        pageNumber: page.pageNumber,
        message: `Image ${imageNode.id} embedding failed: ${err.message}.`,
        severity: "warning",
      });
      return null;
    }
  }

  /**
   * Maps an IR TextRun into a docx TextRun with proper formatting
   */
  private static buildTextRun(run: IrTextRun): TextRun {
    const style = run.style || {
      fontFamily: "Calibri",
      fontSizePt: 11,
      isBold: false,
      isItalic: false,
      colorHex: "#17172B",
    };

    // docx font size is measured in half-points (e.g. 11pt = 22)
    const halfPoints = Math.round(style.fontSizePt * 2);

    return new TextRun({
      text: run.text,
      font: style.fontFamily || "Calibri",
      size: halfPoints >= 12 && halfPoints <= 144 ? halfPoints : 22,
      bold: style.isBold,
      italics: style.isItalic,
      color: style.colorHex ? style.colorHex.replace("#", "") : "17172B",
    });
  }

  /**
   * Maps alignment strings to docx AlignmentType
   */
  private static mapAlignment(align?: string): any {
    switch (align) {
      case "center":
        return AlignmentType.CENTER;
      case "right":
        return AlignmentType.RIGHT;
      case "justify":
        return AlignmentType.JUSTIFIED;
      case "left":
      default:
        return AlignmentType.LEFT;
    }
  }
}
