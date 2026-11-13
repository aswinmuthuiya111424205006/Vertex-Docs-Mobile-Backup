/**
 * Vertex Docs — Document Intermediate Representation (DIR) Type Definitions
 * Canonical AST specification for layout extraction, document conversion, and OCR
 */

export interface BoundingBox {
  /** Left coordinate in PDF Points (1/72 inch, origin at top-left) */
  x0: number;
  /** Top coordinate in PDF Points */
  y0: number;
  /** Right coordinate in PDF Points */
  x1: number;
  /** Bottom coordinate in PDF Points */
  y1: number;
}

export interface TextStyle {
  fontFamily: string;
  fontSizePt: number;
  isBold: boolean;
  isItalic: boolean;
  isUnderline?: boolean;
  colorHex: string;
  baselineElevation?: number;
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
  | "header"
  | "footer";

export interface BaseBlockNode {
  id: string;
  type: BlockType;
  bbox: BoundingBox;
  readingIndex: number;
  confidence: number; // 0.0 - 1.0 (grounded in extraction clarity)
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
}

export interface ListItemBlockNode extends BaseBlockNode {
  type: "list_item";
  marker: string;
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
  text: string;
  runs: TextRun[];
  isHeader?: boolean;
  backgroundColorHex?: string;
  borders?: {
    top?: BorderStyle;
    bottom?: BorderStyle;
    left?: BorderStyle;
    right?: BorderStyle;
  };
}

export interface TableRowNode {
  rowIndex: number;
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
  mimeType: string;
  pixelWidth: number;
  pixelHeight: number;
  caption?: string;
  dataBase64?: string;
}

export interface HeaderFooterBlockNode extends BaseBlockNode {
  type: "header" | "footer";
  text: string;
  runs: TextRun[];
}

export type BlockNode =
  | HeadingBlockNode
  | ParagraphBlockNode
  | ListItemBlockNode
  | TableBlockNode
  | ImageBlockNode
  | HeaderFooterBlockNode;

export interface HyperlinkItem {
  url: string;
  bbox: BoundingBox;
  pageNumber: number;
}

export interface AnnotationItem {
  type: string;
  bbox: BoundingBox;
  pageNumber: number;
  contents?: string;
  author?: string;
}

export interface PageNode {
  pageNumber: number;
  widthPt: number;
  heightPt: number;
  orientation: "portrait" | "landscape";
  rotationDegrees: number;
  blocks: BlockNode[];
  readingOrder: string[]; // Ordered block IDs matching XY-Cut reading flow
  hyperlinks: HyperlinkItem[];
  annotations: AnnotationItem[];
}

export interface DocumentMetadata {
  title?: string;
  author?: string;
  subject?: string;
  creator?: string;
  producer?: string;
  creationDate?: string;
  modificationDate?: string;
  pageCount: number;
  isScanned: boolean;
}

export interface DocumentIR {
  schemaVersion: "1.0.0";
  documentId: string;
  metadata: DocumentMetadata;
  pages: PageNode[];
}
