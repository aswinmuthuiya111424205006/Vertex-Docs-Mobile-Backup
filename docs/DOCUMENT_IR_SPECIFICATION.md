# VERTEX DOCS — DOCUMENT INTERMEDIATE REPRESENTATION (DIR) SPECIFICATION
**Document ID:** VTX-SPEC-2026-004  
**Version:** 1.0.0-PROD  
**Status:** Approved Schema Baseline  
**Authors:** Principal Software Architect, Senior Backend Engineer, Lead ML Engineer  

---

## 1. Motivation and Architectural Purpose

The **Document Intermediate Representation (DIR)** serves as the canonical, language-agnostic data contract decoupling input ingestion formats (PDF, scanned images, office files) from downstream synthesis targets (DOCX, XLSX, PPTX, HTML, Searchable PDF, RAG Vector Embeddings).

By standardizing on a typed, coordinate-aware AST (Abstract Syntax Tree):
- Flutter (Dart), Node.js (TypeScript), and Python (FastAPI/ML) can independently ingest, transform, augment, and emit documents.
- OCR models (PaddleOCR, Surya, Tesseract) and geometric layout engines produce identical Document IR payloads.
- Output synthesizers (OpenXML generators) consume pure Document IR without knowing whether the source was a vector PDF, a scanned invoice, or a PowerPoint slide.

```mermaid
flowchart LR
    subgraph Ingestion ["Ingestion Sources"]
        VectorPDF[Vector PDF Engine]
        ScannedPDF[Scanned OCR Engine]
        VisionML[LayoutLM / Surya ML]
    end

    subgraph Core ["Canonical Representation"]
        DIR[Document IR JSON / Proto]
    end

    subgraph Targets ["Downstream Targets"]
        DOCX[DOCX OpenXML Synthesizer]
        XLSX[XLSX Spreadsheet Synthesizer]
        PPTX[PPTX Slide Synthesizer]
        Searchable[Searchable PDF Synthesizer]
        RAG[RAG Vector Indexer]
    end

    VectorPDF --> DIR
    ScannedPDF --> DIR
    VisionML --> DIR

    DIR --> DOCX
    DIR --> XLSX
    DIR --> PPTX
    DIR --> Searchable
    DIR --> RAG
```

---

## 2. Formal TypeScript Schema Specification

Below is the production TypeScript definition of the Document IR schema (`@vertex-docs/document-ir`):

```typescript
/**
 * Vertex Docs Intermediate Representation (DIR) v1.0
 */

export interface BoundingBox {
  /** Left horizontal coordinate in PDF Points (1/72 inch) */
  x0: number;
  /** Top vertical coordinate in PDF Points (1/72 inch, origin at top-left) */
  y0: number;
  /** Right horizontal coordinate in PDF Points */
  x1: number;
  /** Bottom vertical coordinate in PDF Points */
  y1: number;
  /** Normalized coordinates [0.0 - 1.0] relative to page width and height */
  normalized?: {
    x0: number;
    y0: number;
    x1: number;
    y1: number;
  };
}

export interface TextStyle {
  fontFamily: string;
  fontSizePt: number;
  isBold: boolean;
  isItalic: boolean;
  isUnderline?: boolean;
  isStrikeThrough?: boolean;
  colorHex: string; // e.g. "#17172B"
  backgroundColorHex?: string;
  baselineElevation?: number;
  letterSpacingPt?: number;
}

export interface TextRun {
  text: string;
  bbox: BoundingBox;
  style: TextStyle;
}

export type BlockType = 
  | "heading"
  | "paragraph"
  | "table"
  | "list_item"
  | "image"
  | "vector_shape"
  | "header"
  | "footer"
  | "footnote";

export interface BaseBlockNode {
  id: string;
  type: BlockType;
  bbox: BoundingBox;
  readingIndex: number;
  confidence: number; // 0.0 - 1.0 (1.0 for digital vector text, OCR confidence for scans)
  parentBlockId?: string;
}

export interface HeadingBlockNode extends BaseBlockNode {
  type: "heading";
  level: 1 | 2 | 3 | 4 | 5 | 6;
  runs: TextRun[];
  alignment: "left" | "center" | "right" | "justify";
}

export interface ParagraphBlockNode extends BaseBlockNode {
  type: "paragraph";
  runs: TextRun[];
  alignment: "left" | "center" | "right" | "justify";
  lineSpacingMultiplier?: number;
  spaceAfterPt?: number;
}

export interface ListItemBlockNode extends BaseBlockNode {
  type: "list_item";
  marker: string; // e.g. "•", "-", "1.", "a)"
  runs: TextRun[];
  indentationLevel: number;
}

export interface BorderStyle {
  widthPt: number;
  colorHex: string;
  style: "solid" | "dashed" | "dotted" | "none";
}

export interface TableCellNode {
  id: string;
  rowIndex: number;
  columnIndex: number;
  rowSpan: number;
  colSpan: number;
  bbox: BoundingBox;
  blocks: BlockNode[]; // Nested paragraphs or text runs within cell
  borders: {
    top?: BorderStyle;
    bottom?: BorderStyle;
    left?: BorderStyle;
    right?: BorderStyle;
  };
  backgroundColorHex?: string;
  verticalAlignment: "top" | "middle" | "bottom";
}

export interface TableRowNode {
  rowIndex: number;
  heightPt?: number;
  isHeaderRow: boolean;
  cells: TableCellNode[];
}

export interface TableBlockNode extends BaseBlockNode {
  type: "table";
  rowCount: number;
  columnCount: number;
  columnWidthsPt: number[];
  rows: TableRowNode[];
  hasExplicitBorders: boolean;
}

export interface ImageBlockNode extends BaseBlockNode {
  type: "image";
  imageId: string;
  mimeType: "image/jpeg" | "image/png" | "image/webp";
  pixelWidth: number;
  pixelHeight: number;
  dataBase64?: string;
  storageUrl?: string;
  caption?: string;
}

export type BlockNode = 
  | HeadingBlockNode 
  | ParagraphBlockNode 
  | ListItemBlockNode 
  | TableBlockNode 
  | ImageBlockNode;

export interface PageNode {
  pageNumber: number; // 1-indexed
  widthPt: number;
  heightPt: number;
  rotationDegrees: 0 | 90 | 180 | 270;
  dpi: number;
  blocks: BlockNode[];
  readingOrder: string[]; // Ordered array of Block IDs representing topological reading order
  margins: {
    topPt: number;
    bottomPt: number;
    leftPt: number;
    rightPt: number;
  };
}

export interface DocumentIR {
  schemaVersion: "1.0.0";
  documentId: string;
  title: string;
  metadata: {
    author?: string;
    creationDate?: string;
    producer?: string;
    pageCount: number;
    language: string;
    isScanned: boolean;
  };
  pages: PageNode[];
}
```

---

## 3. Concrete Example Payload

Below is an abbreviated snippet showing a multi-column document with a heading, two-column paragraphs, and a structured table:

```json
{
  "schemaVersion": "1.0.0",
  "documentId": "doc-8f72a49b-4392-4f9e",
  "title": "Quarterly Financial Analysis",
  "metadata": {
    "pageCount": 1,
    "language": "en",
    "isScanned": false
  },
  "pages": [
    {
      "pageNumber": 1,
      "widthPt": 612.0,
      "heightPt": 792.0,
      "rotationDegrees": 0,
      "dpi": 72,
      "margins": { "topPt": 54.0, "bottomPt": 54.0, "leftPt": 54.0, "rightPt": 54.0 },
      "readingOrder": ["blk-001", "blk-002", "blk-003", "blk-004"],
      "blocks": [
        {
          "id": "blk-001",
          "type": "heading",
          "level": 1,
          "bbox": { "x0": 54.0, "y0": 54.0, "x1": 558.0, "y1": 84.0 },
          "readingIndex": 0,
          "confidence": 1.0,
          "alignment": "left",
          "runs": [
            {
              "text": "Executive Financial Summary",
              "bbox": { "x0": 54.0, "y0": 54.0, "x1": 340.0, "y1": 84.0 },
              "style": {
                "fontFamily": "Inter",
                "fontSizePt": 22.0,
                "isBold": true,
                "isItalic": false,
                "colorHex": "#5425E8"
              }
            }
          ]
        },
        {
          "id": "blk-002",
          "type": "paragraph",
          "bbox": { "x0": 54.0, "y0": 96.0, "x1": 290.0, "y1": 180.0 },
          "readingIndex": 1,
          "confidence": 1.0,
          "alignment": "left",
          "runs": [
            {
              "text": "Net revenue increased by 24% year-over-year, driven by enterprise subscriptions.",
              "bbox": { "x0": 54.0, "y0": 96.0, "x1": 290.0, "y1": 180.0 },
              "style": { "fontFamily": "Inter", "fontSizePt": 10.5, "isBold": false, "isItalic": false, "colorHex": "#17172B" }
            }
          ]
        },
        {
          "id": "blk-003",
          "type": "paragraph",
          "bbox": { "x0": 322.0, "y0": 96.0, "x1": 558.0, "y1": 180.0 },
          "readingIndex": 2,
          "confidence": 1.0,
          "alignment": "left",
          "runs": [
            {
              "text": "Operating margins expanded to 31.5% with reduced infrastructure overhead.",
              "bbox": { "x0": 322.0, "y0": 96.0, "x1": 558.0, "y1": 180.0 },
              "style": { "fontFamily": "Inter", "fontSizePt": 10.5, "isBold": false, "isItalic": false, "colorHex": "#17172B" }
            }
          ]
        },
        {
          "id": "blk-004",
          "type": "table",
          "bbox": { "x0": 54.0, "y0": 200.0, "x1": 558.0, "y1": 320.0 },
          "readingIndex": 3,
          "confidence": 1.0,
          "rowCount": 2,
          "columnCount": 3,
          "columnWidthsPt": [200.0, 150.0, 154.0],
          "hasExplicitBorders": true,
          "rows": [
            {
              "rowIndex": 0,
              "isHeaderRow": true,
              "cells": [
                {
                  "id": "cell-0-0",
                  "rowIndex": 0,
                  "columnIndex": 0,
                  "rowSpan": 1,
                  "colSpan": 1,
                  "bbox": { "x0": 54.0, "y0": 200.0, "x1": 254.0, "y1": 224.0 },
                  "backgroundColorHex": "#F3F4F6",
                  "verticalAlignment": "middle",
                  "borders": { "bottom": { "widthPt": 1.0, "colorHex": "#D1D5DB", "style": "solid" } },
                  "blocks": [{
                    "id": "blk-c00", "type": "paragraph", "readingIndex": 0, "confidence": 1.0, "bbox": { "x0": 60.0, "y0": 205.0, "x1": 240.0, "y1": 220.0 },
                    "alignment": "left", "runs": [{ "text": "Segment", "bbox": { "x0": 60.0, "y0": 205.0, "x1": 120.0, "y1": 220.0 }, "style": { "fontFamily": "Inter", "fontSizePt": 10.0, "isBold": true, "isItalic": false, "colorHex": "#111827" } }]
                  }]
                },
                {
                  "id": "cell-0-1",
                  "rowIndex": 0,
                  "columnIndex": 1,
                  "rowSpan": 1,
                  "colSpan": 1,
                  "bbox": { "x0": 254.0, "y0": 200.0, "x1": 404.0, "y1": 224.0 },
                  "backgroundColorHex": "#F3F4F6",
                  "verticalAlignment": "middle",
                  "borders": { "bottom": { "widthPt": 1.0, "colorHex": "#D1D5DB", "style": "solid" } },
                  "blocks": [{
                    "id": "blk-c01", "type": "paragraph", "readingIndex": 0, "confidence": 1.0, "bbox": { "x0": 260.0, "y0": 205.0, "x1": 390.0, "y1": 220.0 },
                    "alignment": "right", "runs": [{ "text": "Q3 2025", "bbox": { "x0": 260.0, "y0": 205.0, "x1": 320.0, "y1": 220.0 }, "style": { "fontFamily": "Inter", "fontSizePt": 10.0, "isBold": true, "isItalic": false, "colorHex": "#111827" } }]
                  }]
                },
                {
                  "id": "cell-0-2",
                  "rowIndex": 0,
                  "columnIndex": 2,
                  "rowSpan": 1,
                  "colSpan": 1,
                  "bbox": { "x0": 404.0, "y0": 200.0, "x1": 558.0, "y1": 224.0 },
                  "backgroundColorHex": "#F3F4F6",
                  "verticalAlignment": "middle",
                  "borders": { "bottom": { "widthPt": 1.0, "colorHex": "#D1D5DB", "style": "solid" } },
                  "blocks": [{
                    "id": "blk-c02", "type": "paragraph", "readingIndex": 0, "confidence": 1.0, "bbox": { "x0": 410.0, "y0": 205.0, "x1": 540.0, "y1": 220.0 },
                    "alignment": "right", "runs": [{ "text": "Q3 2026", "bbox": { "x0": 410.0, "y0": 205.0, "x1": 470.0, "y1": 220.0 }, "style": { "fontFamily": "Inter", "fontSizePt": 10.0, "isBold": true, "isItalic": false, "colorHex": "#111827" } }]
                  }]
                }
              ]
            },
            {
              "rowIndex": 1,
              "isHeaderRow": false,
              "cells": [
                {
                  "id": "cell-1-0",
                  "rowIndex": 1,
                  "columnIndex": 0,
                  "rowSpan": 1,
                  "colSpan": 1,
                  "bbox": { "x0": 54.0, "y0": 224.0, "x1": 254.0, "y1": 248.0 },
                  "verticalAlignment": "middle",
                  "borders": { "bottom": { "widthPt": 0.5, "colorHex": "#E5E7EB", "style": "solid" } },
                  "blocks": [{
                    "id": "blk-c10", "type": "paragraph", "readingIndex": 0, "confidence": 1.0, "bbox": { "x0": 60.0, "y0": 228.0, "x1": 240.0, "y1": 244.0 },
                    "alignment": "left", "runs": [{ "text": "Enterprise Cloud", "bbox": { "x0": 60.0, "y0": 228.0, "x1": 160.0, "y1": 244.0 }, "style": { "fontFamily": "Inter", "fontSizePt": 9.5, "isBold": false, "isItalic": false, "colorHex": "#374151" } }]
                  }]
                },
                {
                  "id": "cell-1-1",
                  "rowIndex": 1,
                  "columnIndex": 1,
                  "rowSpan": 1,
                  "colSpan": 1,
                  "bbox": { "x0": 254.0, "y0": 224.0, "x1": 404.0, "y1": 248.0 },
                  "verticalAlignment": "middle",
                  "borders": { "bottom": { "widthPt": 0.5, "colorHex": "#E5E7EB", "style": "solid" } },
                  "blocks": [{
                    "id": "blk-c11", "type": "paragraph", "readingIndex": 0, "confidence": 1.0, "bbox": { "x0": 260.0, "y0": 228.0, "x1": 390.0, "y1": 244.0 },
                    "alignment": "right", "runs": [{ "text": "$42.8M", "bbox": { "x0": 340.0, "y0": 228.0, "x1": 390.0, "y1": 244.0 }, "style": { "fontFamily": "Inter", "fontSizePt": 9.5, "isBold": false, "isItalic": false, "colorHex": "#374151" } }]
                  }]
                },
                {
                  "id": "cell-1-2",
                  "rowIndex": 1,
                  "columnIndex": 2,
                  "rowSpan": 1,
                  "colSpan": 1,
                  "bbox": { "x0": 404.0, "y0": 224.0, "x1": 558.0, "y1": 248.0 },
                  "verticalAlignment": "middle",
                  "borders": { "bottom": { "widthPt": 0.5, "colorHex": "#E5E7EB", "style": "solid" } },
                  "blocks": [{
                    "id": "blk-c12", "type": "paragraph", "readingIndex": 0, "confidence": 1.0, "bbox": { "x0": 410.0, "y0": 228.0, "x1": 540.0, "y1": 244.0 },
                    "alignment": "right", "runs": [{ "text": "$56.2M", "bbox": { "x0": 490.0, "y0": 228.0, "x1": 540.0, "y1": 244.0 }, "style": { "fontFamily": "Inter", "fontSizePt": 9.5, "isBold": true, "isItalic": false, "colorHex": "#059669" } }]
                  }]
                }
              ]
            }
          ]
        }
      ]
    }
  ]
}
```
