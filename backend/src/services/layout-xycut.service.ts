import { BoundingBox, TextRun, BlockNode, ParagraphBlockNode, HeadingBlockNode, HeaderFooterBlockNode } from "../types/document-ir.types";

export interface RawTextLine {
  text: string;
  bbox: BoundingBox;
  runs: TextRun[];
  fontSizePt: number;
  isBold: boolean;
  fontFamily: string;
}

export class LayoutXYCutService {
  /**
   * Sorts and segments text lines into hierarchical blocks using recursive XY-Cut.
   * Eliminates multi-column reading order interleaving and classifies blocks into
   * Headings, Paragraphs, and Headers/Footers.
   */
  public static segmentPageLines(
    rawLines: RawTextLine[],
    pageWidth: number,
    pageHeight: number,
    pageNum: number
  ): {
    blocks: BlockNode[];
    readingOrder: string[];
  } {
    if (rawLines.length === 0) {
      return { blocks: [], readingOrder: [] };
    }

    // 1. Separate Headers and Footers based on page margins
    const headerThreshold = 54.0; // Top 0.75 inch
    const footerThreshold = pageHeight - 54.0; // Bottom 0.75 inch

    const bodyLines: RawTextLine[] = [];
    const headerFooterBlocks: BlockNode[] = [];

    for (let i = 0; i < rawLines.length; i++) {
      const line = rawLines[i];
      // Running headers appear in the top margin with small font size (<= 11 pt).
      // Major document titles (e.g. 14+ pt) are classified as headings, not running headers.
      const isHeader = line.bbox.y1 <= headerThreshold && line.fontSizePt <= 11.0;
      const isFooter = line.bbox.y0 >= footerThreshold || /^(page|\d+(\s*\/\s*\d+)?)$/i.test(line.text.trim());

      if (isHeader) {
        headerFooterBlocks.push({
          id: `hdr-p${pageNum}-${i}`,
          type: "header",
          readingIndex: 0,
          confidence: 0.95,
          bbox: line.bbox,
          text: line.text,
          runs: line.runs,
        });
      } else if (isFooter) {
        headerFooterBlocks.push({
          id: `ftr-p${pageNum}-${i}`,
          type: "footer",
          readingIndex: 9999,
          confidence: 0.95,
          bbox: line.bbox,
          text: line.text,
          runs: line.runs,
        });
      } else {
        bodyLines.push(line);
      }
    }

    // 2. Compute Median Font Size for Heading Classification
    const fontSizes = bodyLines.map((l) => l.fontSizePt).filter((s) => s > 0);
    fontSizes.sort((a, b) => a - b);
    const medianFontSize = fontSizes.length > 0 ? fontSizes[Math.floor(fontSizes.length / 2)] : 11.0;

    // 3. Multi-Column Gutter Detection & Recursive XY-Cut
    const sortedLines = this.recursiveXYCut(bodyLines, {
      x0: 0,
      y0: 0,
      x1: pageWidth,
      y1: pageHeight,
    });

    // 4. Paragraph Grouping & Heading Classification
    const contentBlocks: BlockNode[] = [];
    let currentParagraphRuns: TextRun[] = [];
    let currentBbox: BoundingBox | null = null;
    let blockCounter = 1;

    const flushParagraph = () => {
      if (currentParagraphRuns.length > 0 && currentBbox) {
        contentBlocks.push({
          id: `para-p${pageNum}-${blockCounter++}`,
          type: "paragraph",
          readingIndex: 0, // will be assigned in readingOrder
          confidence: 0.98,
          bbox: { ...currentBbox },
          runs: [...currentParagraphRuns],
          alignment: "left",
          lineSpacingMultiplier: 1.15,
        });
        currentParagraphRuns = [];
        currentBbox = null;
      }
    };

    for (let i = 0; i < sortedLines.length; i++) {
      const line = sortedLines[i];
      const text = line.text.trim();
      if (!text) continue;

      const isLargeFont = line.fontSizePt >= medianFontSize * 1.25;
      const isHeadingText =
        (isLargeFont || (line.isBold && text.length < 80)) &&
        text.length < 100 &&
        !text.endsWith(".");

      if (isHeadingText) {
        flushParagraph();

        let headingLevel: 1 | 2 | 3 = 2;
        if (line.fontSizePt >= medianFontSize * 1.6) headingLevel = 1;
        else if (line.fontSizePt >= medianFontSize * 1.3) headingLevel = 2;
        else headingLevel = 3;

        contentBlocks.push({
          id: `head-p${pageNum}-${blockCounter++}`,
          type: "heading",
          level: headingLevel,
          readingIndex: 0,
          confidence: 0.96,
          bbox: line.bbox,
          runs: line.runs,
          alignment: line.bbox.x0 > pageWidth * 0.35 && line.bbox.x1 < pageWidth * 0.65 ? "center" : "left",
        });
      } else {
        // Check paragraph continuity: vertical gap and indentation
        if (currentBbox) {
          const deltaY = line.bbox.y0 - currentBbox.y1;
          const maxGap = line.fontSizePt * 1.8;

          if (deltaY > maxGap || deltaY < -2.0) {
            // New paragraph
            flushParagraph();
          }
        }

        if (!currentBbox) {
          currentBbox = { ...line.bbox };
        } else {
          currentBbox.x0 = Math.min(currentBbox.x0, line.bbox.x0);
          currentBbox.x1 = Math.max(currentBbox.x1, line.bbox.x1);
          currentBbox.y1 = Math.max(currentBbox.y1, line.bbox.y1);
        }
        currentParagraphRuns.push(...line.runs);
      }
    }
    flushParagraph();

    // 5. Build Final Ordered Block List
    const allBlocks: BlockNode[] = [...headerFooterBlocks.filter((b) => b.type === "header"), ...contentBlocks, ...headerFooterBlocks.filter((b) => b.type === "footer")];

    // Assign sequential reading indices
    const readingOrder: string[] = [];
    for (let i = 0; i < allBlocks.length; i++) {
      allBlocks[i].readingIndex = i;
      readingOrder.push(allBlocks[i].id);
    }

    return { blocks: allBlocks, readingOrder };
  }

  /**
   * Recursive XY-Cut Algorithm:
   * Alternates between horizontal and vertical projection profiles:
   * 1. Detects horizontal valleys (e.g. dividing title banners from two-column bodies).
   * 2. Detects vertical gutters (dividing adjacent columns).
   * 3. Recurses on partitions.
   * Traverses horizontal slices Top-to-Bottom, and column partitions Left-to-Right.
   */
  private static recursiveXYCut(lines: RawTextLine[], bounds: BoundingBox): RawTextLine[] {
    if (lines.length <= 1) return lines;

    // Step 1: Check for horizontal valleys (Top-to-Bottom partition)
    const hSlices = this.detectHorizontalSlices(lines, bounds);
    if (hSlices.length > 1) {
      const result: RawTextLine[] = [];
      for (const slice of hSlices) {
        const sliceLines = lines.filter(
          (l) => l.bbox.y0 >= slice.y0 - 2.0 && l.bbox.y1 <= slice.y1 + 2.0
        );
        result.push(...this.recursiveXYCut(sliceLines, slice));
      }
      return result;
    }

    // Step 2: Check for vertical gutters (Left-to-Right columns)
    const columns = this.detectVerticalColumns(lines, bounds);
    if (columns.length > 1) {
      const result: RawTextLine[] = [];
      for (const col of columns) {
        const colLines = lines.filter(
          (l) => l.bbox.x0 >= col.x0 - 5.0 && l.bbox.x1 <= col.x1 + 5.0
        );
        result.push(...this.recursiveXYCut(colLines, col));
      }
      return result;
    }

    // Step 3: Atomic region (no further cuts possible): sort Top-to-Bottom
    return [...lines].sort((a, b) => a.bbox.y0 - b.bbox.y0);
  }

  /**
   * Finds horizontal whitespace valleys dividing sections
   */
  private static detectHorizontalSlices(lines: RawTextLine[], bounds: BoundingBox): BoundingBox[] {
    const height = bounds.y1 - bounds.y0;
    if (height < 60 || lines.length < 3) return [bounds];

    const binSize = 4.0;
    const numBins = Math.ceil(height / binSize);
    const histogram = new Array(numBins).fill(0);

    for (const line of lines) {
      const startBin = Math.max(0, Math.floor((line.bbox.y0 - bounds.y0) / binSize));
      const endBin = Math.min(numBins - 1, Math.floor((line.bbox.y1 - bounds.y0) / binSize));
      for (let b = startBin; b <= endBin; b++) {
        histogram[b]++;
      }
    }

    const minValleyBins = Math.ceil(12.0 / binSize);
    const cutsY: number[] = [];
    let inValley = false;
    let valleyStart = 0;

    for (let b = 1; b < numBins - 1; b++) {
      if (histogram[b] === 0) {
        if (!inValley) {
          inValley = true;
          valleyStart = b;
        }
      } else {
        if (inValley) {
          const valleyLen = b - valleyStart;
          if (valleyLen >= minValleyBins) {
            cutsY.push(bounds.y0 + (valleyStart + Math.floor(valleyLen / 2)) * binSize);
          }
          inValley = false;
        }
      }
    }

    if (cutsY.length === 0) return [bounds];

    const slices: BoundingBox[] = [];
    let currentY = bounds.y0;
    for (const cy of cutsY) {
      slices.push({
        x0: bounds.x0,
        y0: currentY,
        x1: bounds.x1,
        y1: cy,
      });
      currentY = cy;
    }
    slices.push({
      x0: bounds.x0,
      y0: currentY,
      x1: bounds.x1,
      y1: bounds.y1,
    });

    return slices;
  }

  /**
   * Finds vertical whitespace gutters between columns
   */
  private static detectVerticalColumns(lines: RawTextLine[], bounds: BoundingBox): BoundingBox[] {
    const width = bounds.x1 - bounds.x0;
    if (width < 200 || lines.length < 4) {
      return [bounds];
    }

    // Discretize horizontal span into 2-point bins
    const binSize = 4.0;
    const numBins = Math.ceil(width / binSize);
    const histogram = new Array(numBins).fill(0);

    for (const line of lines) {
      const startBin = Math.max(0, Math.floor((line.bbox.x0 - bounds.x0) / binSize));
      const endBin = Math.min(numBins - 1, Math.floor((line.bbox.x1 - bounds.x0) / binSize));
      for (let b = startBin; b <= endBin; b++) {
        histogram[b]++;
      }
    }

    // Look for clear gutters: valley of zero or near-zero coverage of width >= 14 pt
    const minGutterBins = Math.ceil(14.0 / binSize);
    const gutters: Array<{ startX: number; endX: number }> = [];

    let inGutter = false;
    let gutterStart = 0;

    for (let b = Math.floor(numBins * 0.15); b < Math.floor(numBins * 0.85); b++) {
      if (histogram[b] === 0) {
        if (!inGutter) {
          inGutter = true;
          gutterStart = b;
        }
      } else {
        if (inGutter) {
          const gutterLen = b - gutterStart;
          if (gutterLen >= minGutterBins) {
            gutters.push({
              startX: bounds.x0 + gutterStart * binSize,
              endX: bounds.x0 + b * binSize,
            });
          }
          inGutter = false;
        }
      }
    }

    if (gutters.length === 0) {
      return [bounds];
    }

    // Partition bounds by gutters
    const columns: BoundingBox[] = [];
    let currentX = bounds.x0;

    for (const g of gutters) {
      columns.push({
        x0: currentX,
        y0: bounds.y0,
        x1: g.startX,
        y1: bounds.y1,
      });
      currentX = g.endX;
    }
    columns.push({
      x0: currentX,
      y0: bounds.y0,
      x1: bounds.x1,
      y1: bounds.y1,
    });

    return columns;
  }
}
