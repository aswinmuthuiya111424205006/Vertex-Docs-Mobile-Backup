import { z } from "zod";

export const BoundingBoxSchema = z.object({
  x0: z.number(),
  y0: z.number(),
  x1: z.number(),
  y1: z.number(),
});

export const TextStyleSchema = z.object({
  fontFamily: z.string(),
  fontSizePt: z.number(),
  isBold: z.boolean(),
  isItalic: z.boolean(),
  isUnderline: z.boolean().optional(),
  colorHex: z.string(),
  baselineElevation: z.number().optional(),
});

export const TextRunSchema = z.object({
  text: z.string(),
  bbox: BoundingBoxSchema,
  style: TextStyleSchema,
});

export const BorderStyleSchema = z.object({
  widthPt: z.number(),
  colorHex: z.string(),
  style: z.enum(["solid", "dashed", "dotted", "none"]),
});

export const TableCellSchema = z.object({
  id: z.string(),
  rowIndex: z.number(),
  columnIndex: z.number(),
  rowSpan: z.number(),
  colSpan: z.number(),
  bbox: BoundingBoxSchema,
  text: z.string(),
  runs: z.array(TextRunSchema),
  isHeader: z.boolean().optional(),
  backgroundColorHex: z.string().optional(),
  borders: z
    .object({
      top: BorderStyleSchema.optional(),
      bottom: BorderStyleSchema.optional(),
      left: BorderStyleSchema.optional(),
      right: BorderStyleSchema.optional(),
    })
    .optional(),
});

export const TableRowSchema = z.object({
  rowIndex: z.number(),
  isHeaderRow: z.boolean(),
  cells: z.array(TableCellSchema),
});

export const BaseBlockSchema = z.object({
  id: z.string(),
  readingIndex: z.number(),
  confidence: z.number().min(0).max(1),
  bbox: BoundingBoxSchema,
});

export const HeadingBlockSchema = BaseBlockSchema.extend({
  type: z.literal("heading"),
  level: z.union([
    z.literal(1),
    z.literal(2),
    z.literal(3),
    z.literal(4),
    z.literal(5),
    z.literal(6),
  ]),
  runs: z.array(TextRunSchema),
  alignment: z.enum(["left", "center", "right", "justify"]),
});

export const ParagraphBlockSchema = BaseBlockSchema.extend({
  type: z.literal("paragraph"),
  runs: z.array(TextRunSchema),
  alignment: z.enum(["left", "center", "right", "justify"]),
  lineSpacingMultiplier: z.number().optional(),
});

export const ListItemBlockSchema = BaseBlockSchema.extend({
  type: z.literal("list_item"),
  marker: z.string(),
  runs: z.array(TextRunSchema),
  indentationLevel: z.number(),
});

export const TableBlockSchema = BaseBlockSchema.extend({
  type: z.literal("table"),
  rowCount: z.number(),
  columnCount: z.number(),
  columnWidthsPt: z.array(z.number()),
  rows: z.array(TableRowSchema),
  hasExplicitBorders: z.boolean(),
});

export const ImageBlockSchema = BaseBlockSchema.extend({
  type: z.literal("image"),
  imageId: z.string(),
  mimeType: z.string(),
  pixelWidth: z.number(),
  pixelHeight: z.number(),
  caption: z.string().optional(),
  dataBase64: z.string().optional(),
});

export const HeaderFooterBlockSchema = BaseBlockSchema.extend({
  type: z.enum(["header", "footer"]),
  text: z.string(),
  runs: z.array(TextRunSchema),
});

export const BlockNodeSchema = z.union([
  HeadingBlockSchema,
  ParagraphBlockSchema,
  ListItemBlockSchema,
  TableBlockSchema,
  ImageBlockSchema,
  HeaderFooterBlockSchema,
]);

export const HyperlinkItemSchema = z.object({
  url: z.string(),
  bbox: BoundingBoxSchema,
  pageNumber: z.number(),
});

export const AnnotationItemSchema = z.object({
  type: z.string(),
  bbox: BoundingBoxSchema,
  pageNumber: z.number(),
  contents: z.string().optional(),
  author: z.string().optional(),
});

export const PageNodeSchema = z.object({
  pageNumber: z.number(),
  widthPt: z.number(),
  heightPt: z.number(),
  orientation: z.enum(["portrait", "landscape"]),
  rotationDegrees: z.number(),
  blocks: z.array(BlockNodeSchema),
  readingOrder: z.array(z.string()),
  hyperlinks: z.array(HyperlinkItemSchema),
  annotations: z.array(AnnotationItemSchema),
});

export const DocumentMetadataSchema = z.object({
  title: z.string().optional(),
  author: z.string().optional(),
  subject: z.string().optional(),
  creator: z.string().optional(),
  producer: z.string().optional(),
  creationDate: z.string().optional(),
  modificationDate: z.string().optional(),
  pageCount: z.number(),
  isScanned: z.boolean(),
});

export const DocumentIRSchema = z.object({
  schemaVersion: z.literal("1.0.0"),
  documentId: z.string(),
  metadata: DocumentMetadataSchema,
  pages: z.array(PageNodeSchema),
});
