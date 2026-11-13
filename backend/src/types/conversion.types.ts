/**
 * Vertex Docs — Conversion Engine Type Definitions
 * Phase D: High-Fidelity PDF Conversion Architecture
 */

export type ConversionMode = "layout-preserving" | "editable-content";
export type ConversionTarget = "docx" | "xlsx" | "pptx";

export interface ConversionWarning {
  code: string;
  pageNumber: number;
  message: string;
  severity: "info" | "warning" | "error";
}

export interface ConversionOptions {
  mode?: ConversionMode;
  includeImages?: boolean;
  ocrFallback?: boolean;
  maxFileSizeMb?: number;
  timeoutMs?: number;
  extractTablesOnly?: boolean; // For XLSX target
  title?: string;
}

export interface ConversionElementCounts {
  paragraphs: number;
  headings: number;
  tables: number;
  tableRows: number;
  tableCells: number;
  images: number;
  pages: number;
}

export interface ConversionResult {
  target: ConversionTarget;
  mode: ConversionMode;
  buffer: Buffer;
  pageCount: number;
  title: string;
  warnings: ConversionWarning[];
  unsupportedElements: string[];
  executionTimeMs: number;
  elementCounts: ConversionElementCounts;
}
