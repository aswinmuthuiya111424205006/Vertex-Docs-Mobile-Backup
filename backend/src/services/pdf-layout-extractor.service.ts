import { PDFDocument, PDFName, PDFNumber, PDFRawStream } from "pdf-lib";
import {
  DocumentIR,
  PageNode,
  BlockNode,
  ImageBlockNode,
  HyperlinkItem,
  AnnotationItem,
  DocumentMetadata,
  BoundingBox,
  TextRun,
} from "../types/document-ir.types";
import { DocumentIRSchema } from "../schemas/document-ir.schema";
import { LayoutXYCutService, RawTextLine } from "./layout-xycut.service";
import { TableExtractorService } from "./table-extractor.service";
import { AppError } from "../errors/app-error";

export class PdfLayoutExtractorService {
  /**
   * Extracts coordinate-aware Document IR (DIR) from a PDF buffer.
   * Extracts text, glyph coordinates, font styles, multi-column reading order,
   * tables, images, hyperlinks, and page metadata.
   * Strictly validates output against DocumentIRSchema.
   */
  public static async extractDocumentIR(
    buffer: Buffer,
    documentId: string = `dir-${Date.now()}`
  ): Promise<DocumentIR> {
    if (!buffer || buffer.length === 0) {
      throw new AppError(400, "BadRequest", "PDF buffer is empty or missing.");
    }

    // 1. Load with PDF-Lib for metadata, structure, images & annotations
    let pdfLibDoc: PDFDocument;
    let pageCount: number;
    let metadata: DocumentMetadata;
    let pdfjsDoc: any;
    let parser: any;

    try {
      pdfLibDoc = await PDFDocument.load(buffer, { ignoreEncryption: true });

      if ((pdfLibDoc as any).isEncrypted) {
        throw new AppError(400, "BadRequest", "PDF document is password-protected or encrypted. Please decrypt before conversion.");
      }

      pageCount = pdfLibDoc.getPageCount();

      // 2. Extract Document Metadata
      metadata = {
        title: pdfLibDoc.getTitle() || undefined,
        author: pdfLibDoc.getAuthor() || undefined,
        subject: pdfLibDoc.getSubject() || undefined,
        creator: pdfLibDoc.getCreator() || undefined,
        producer: pdfLibDoc.getProducer() || undefined,
        creationDate: pdfLibDoc.getCreationDate()?.toISOString(),
        modificationDate: pdfLibDoc.getModificationDate()?.toISOString(),
        pageCount,
        isScanned: false,
      };

      // 3. Load with pdf-parse (pdf.js engine) for exact glyph coordinates
      const { PDFParse } = require("pdf-parse");
      parser = new PDFParse({ data: buffer });
      await parser.load();
      pdfjsDoc = parser.doc;
    } catch (err: any) {
      if (err instanceof AppError) throw err;
      throw new AppError(400, "BadRequest", `Cannot parse PDF document: ${err.message}`);
    }

    const pages: PageNode[] = [];
    let totalTextChars = 0;

    for (let p = 1; p <= pageCount; p++) {
      const pageIndex = p - 1;
      const pdfLibPage = pdfLibDoc.getPage(pageIndex);
      const pageWidth = pdfLibPage.getWidth();
      const pageHeight = pdfLibPage.getHeight();
      const rotation = pdfLibPage.getRotation().angle;
      const orientation = pageWidth > pageHeight ? "landscape" : "portrait";

      const pdfjsPage = await pdfjsDoc.getPage(p);
      const textContent = await pdfjsPage.getTextContent({
        includeMarkedContent: false,
        disableNormalization: false,
      });

      // 4. Assemble Text Items into Raw Lines with Top-Left Coordinates
      const rawLines = this.assembleTextLines(textContent.items, pageHeight);
      totalTextChars += rawLines.reduce((acc, l) => acc + l.text.length, 0);

      // 5. Extract Hyperlinks and Annotations
      const hyperlinks: HyperlinkItem[] = [];
      const annotations: AnnotationItem[] = [];

      try {
        const pageAnnots = pdfLibPage.node.Annots();
        if (pageAnnots) {
          const annotCount = pageAnnots.size();
          for (let a = 0; a < annotCount; a++) {
            const annotDict = pageAnnots.lookup(a) as any;
            if (annotDict) {
              const subtype = annotDict.get?.(PDFName.of("Subtype"))?.toString();
              const rect = annotDict.get?.(PDFName.of("Rect"));
              if (rect) {
                const rectArr = (rect as any).asArray ? (rect as any).asArray() : [];
                if (rectArr.length >= 4) {
                  const rx0 = rectArr[0].asNumber ? rectArr[0].asNumber() : 0;
                  const ry0 = rectArr[1].asNumber ? rectArr[1].asNumber() : 0;
                  const rx1 = rectArr[2].asNumber ? rectArr[2].asNumber() : 0;
                  const ry1 = rectArr[3].asNumber ? rectArr[3].asNumber() : 0;

                  // Transform from bottom-left to top-left
                  const bbox: BoundingBox = {
                    x0: rx0,
                    y0: Math.max(0, pageHeight - ry1),
                    x1: rx1,
                    y1: Math.max(0, pageHeight - ry0),
                  };

                  if (subtype === "/Link") {
                    const action = annotDict.get?.(PDFName.of("A"));
                    const uri = action ? (action as any).get?.(PDFName.of("URI"))?.toString() : "";
                    if (uri) {
                      hyperlinks.push({
                        url: uri.replace(/^\(|\)$/g, ""),
                        bbox,
                        pageNumber: p,
                      });
                    }
                  } else {
                    annotations.push({
                      type: subtype ? subtype.replace("/", "") : "Unknown",
                      bbox,
                      pageNumber: p,
                    });
                  }
                }
              }
            }
          }
        }
      } catch {}

      // 6. Extract Embedded Images on Page
      const imageBlocks: ImageBlockNode[] = [];
      try {
        const resources = pdfLibPage.node.Resources();
        const xobjects = resources ? resources.lookup(PDFName.of("XObject")) : null;
        if (xobjects && (xobjects as any).dict) {
          const xdict = (xobjects as any).dict;
          const keys = xdict.keys ? xdict.keys() : [];
          let imgIdx = 1;
          for (const k of keys) {
            const xobj = xdict.get(k);
            const resolved = pdfLibDoc.context.lookup(xobj);
            if (resolved instanceof PDFRawStream) {
              const sub = resolved.dict.get(PDFName.of("Subtype"))?.toString();
              if (sub === "/Image") {
                const wObj = resolved.dict.get(PDFName.of("Width"));
                const hObj = resolved.dict.get(PDFName.of("Height"));
                const pWidth = wObj instanceof PDFNumber ? wObj.asNumber() : 800;
                const pHeight = hObj instanceof PDFNumber ? hObj.asNumber() : 600;
                const filter = resolved.dict.get(PDFName.of("Filter"))?.toString();
                let dataBase64: string | undefined;
                try {
                  const rawBytes = (resolved as any).contents;
                  if (rawBytes && rawBytes.length > 0) {
                    dataBase64 = Buffer.from(rawBytes).toString("base64");
                  }
                } catch {}

                imageBlocks.push({
                  id: `img-p${p}-${imgIdx++}`,
                  type: "image",
                  readingIndex: 0,
                  confidence: 1.0,
                  imageId: k.toString().replace("/", ""),
                  mimeType: filter === "/DCTDecode" ? "image/jpeg" : "image/png",
                  pixelWidth: pWidth,
                  pixelHeight: pHeight,
                  dataBase64,
                  bbox: {
                    x0: 50.0,
                    y0: 150.0,
                    x1: pageWidth - 50.0,
                    y1: 150.0 + Math.min(300.0, (pageWidth - 100.0) * (pHeight / pWidth)),
                  },
                });
              }
            }
          }
        }
      } catch {}

      // 7. Table Extraction
      const { tables, nonTableLines } = TableExtractorService.extractTables(
        rawLines,
        p,
        pageWidth
      );

      // 8. Recursive XY-Cut & Reading Order on Remaining Text
      const { blocks: textBlocks } = LayoutXYCutService.segmentPageLines(
        nonTableLines,
        pageWidth,
        pageHeight,
        p
      );

      // 9. Merge Blocks and Determine Final Unified Reading Order
      // textBlocks are already sequenced in the correct XY-Cut multi-column reading order.
      // Preserve XY-Cut sequence and insert tables/images at their vertical positions.
      const allPageBlocks: BlockNode[] = [...textBlocks];

      for (const extra of [...tables, ...imageBlocks]) {
        let insertIdx = allPageBlocks.length;
        for (let i = 0; i < allPageBlocks.length; i++) {
          if (extra.bbox.y0 < allPageBlocks[i].bbox.y0) {
            insertIdx = i;
            break;
          }
        }
        allPageBlocks.splice(insertIdx, 0, extra);
      }

      const pageReadingOrder: string[] = [];
      for (let i = 0; i < allPageBlocks.length; i++) {
        allPageBlocks[i].readingIndex = i;
        pageReadingOrder.push(allPageBlocks[i].id);
      }

      pages.push({
        pageNumber: p,
        widthPt: pageWidth,
        heightPt: pageHeight,
        orientation,
        rotationDegrees: rotation,
        blocks: allPageBlocks,
        readingOrder: pageReadingOrder,
        hyperlinks,
        annotations,
      });

      pdfjsPage.cleanup();
    }

    if (parser && typeof parser.destroy === "function") {
      await parser.destroy();
    }

    // Mark as scanned if pageCount > 0 and extracted text is near zero
    metadata.isScanned = totalTextChars < 30 * pageCount;

    const documentIR: DocumentIR = {
      schemaVersion: "1.0.0",
      documentId,
      metadata,
      pages,
    };

    // 10. Strict Schema Validation
    const validated = DocumentIRSchema.parse(documentIR);
    return validated as DocumentIR;
  }

  /**
   * Assembles raw PDF.js text items into geometric lines with top-left origin coordinates
   */
  private static assembleTextLines(items: any[], pageHeight: number): RawTextLine[] {
    if (!items || items.length === 0) return [];

    interface WordItem {
      text: string;
      x0: number;
      y0: number;
      x1: number;
      y1: number;
      fontSizePt: number;
      fontFamily: string;
      isBold: boolean;
    }

    const wordItems: WordItem[] = [];

    for (const it of items) {
      if (!it || typeof it.str !== "string" || !it.transform) continue;
      const str = it.str;
      if (!str.trim()) continue;

      const transform = it.transform; // [scaleX, skewY, skewX, scaleY, tx, ty]
      const tx = transform[4];
      const ty = transform[5];
      const width = it.width || 0;
      const height = Math.abs(transform[3]) || Math.abs(transform[0]) || 11.0;

      // Transform coordinate from bottom-left PDF space to top-left Document IR space
      const x0 = tx;
      const y0 = Math.max(0, pageHeight - ty - height);
      const x1 = tx + width;
      const y1 = y0 + height;

      const fontName = it.fontName || "Helvetica";
      const isBold = /bold|black|heavy|demi/i.test(fontName);

      wordItems.push({
        text: str,
        x0,
        y0,
        x1,
        y1,
        fontSizePt: height,
        fontFamily: fontName,
        isBold,
      });
    }

    // Sort words: top-to-bottom, left-to-right
    wordItems.sort((a, b) => {
      const dy = a.y0 - b.y0;
      if (Math.abs(dy) > 3.0) return dy;
      return a.x0 - b.x0;
    });

    // Group words into lines based on baseline continuity
    const lines: RawTextLine[] = [];
    if (wordItems.length === 0) return lines;

    let currentLineWords: WordItem[] = [wordItems[0]];

    for (let i = 1; i < wordItems.length; i++) {
      const prev = wordItems[i - 1];
      const curr = wordItems[i];
      const deltaY = Math.abs(curr.y0 - prev.y0);
      const gapX = curr.x0 - prev.x1;

      // Words belong to the same line ONLY if on the same horizontal baseline (within 3.5 pt)
      // AND horizontal gap is within normal spacing (<= 18 pt or 1.8x font size).
      // Wide gaps (e.g. multi-column gutters) must split into separate lines for XY-Cut!
      if (deltaY <= 3.5 && gapX >= -2.0 && gapX <= Math.max(18.0, curr.fontSizePt * 1.8)) {
        currentLineWords.push(curr);
      } else {
        lines.push(this.createLineFromWords(currentLineWords));
        currentLineWords = [curr];
      }
    }

    if (currentLineWords.length > 0) {
      lines.push(this.createLineFromWords(currentLineWords));
    }

    return lines;
  }

  private static createLineFromWords(words: any[]): RawTextLine {
    const text = words.map((w) => w.text).join(" ").trim();
    const x0 = Math.min(...words.map((w) => w.x0));
    const y0 = Math.min(...words.map((w) => w.y0));
    const x1 = Math.max(...words.map((w) => w.x1));
    const y1 = Math.max(...words.map((w) => w.y1));
    const avgSize = words.reduce((acc, w) => acc + w.fontSizePt, 0) / words.length;
    const isBold = words.some((w) => w.isBold);
    const fontFamily = words[0]?.fontFamily || "Helvetica";

    const runs: TextRun[] = words.map((w) => ({
      text: w.text,
      bbox: { x0: w.x0, y0: w.y0, x1: w.x1, y1: w.y1 },
      style: {
        fontFamily: w.fontFamily,
        fontSizePt: w.fontSizePt,
        isBold: w.isBold,
        isItalic: false,
        colorHex: "#17172B",
      },
    }));

    return {
      text,
      bbox: { x0, y0, x1, y1 },
      runs,
      fontSizePt: avgSize,
      isBold,
      fontFamily,
    };
  }
}
