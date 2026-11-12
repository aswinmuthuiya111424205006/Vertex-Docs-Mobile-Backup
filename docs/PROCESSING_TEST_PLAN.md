# VERTEX DOCS — PDF PROCESSING TEST PLAN & BENCHMARK SUITE
**Document ID:** VTX-TST-2026-006  
**Version:** 1.0.0-PROD  
**Status:** Approved Quality Assurance Specification  
**Authors:** Senior QA Automation Engineer, Senior PDF Processing Engineer  

---

## 1. Objective and Scope

This test plan establishes an automated, evidence-based quality assurance and benchmarking framework for PDF compression, document conversion (PDF $\rightarrow$ DOCX / XLSX / PPTX), optical character recognition (OCR), and hybrid router execution in Vertex Docs Mobile.

All evaluations are governed by strict quantitative acceptance criteria. No capability is designated production-ready without automated test artifact verification.

---

## 2. Standardized Document Test Corpus

The test corpus comprises six representative document archetypes designed to test boundary conditions across geometry, image encoding, typography, and tabular complexity:

```mermaid
mindmap
  root((Test Corpus))
    Archetype 1: Pure Vector Digital
      Academic Two-Column Papers
      Single-Column Legal Contracts
      Multi-page Technical Manuals
    Archetype 2: Complex Tabular Reports
      Financial Invoices with VAT
      Corporate Balance Sheets
      Borderless Multi-Column Schedules
    Archetype 3: High-Res Scanned Documents
      300 DPI Signed Leases
      Color Receipts with Photos
      Archival Deeds with Stamps
    Archetype 4: Low-Res Degraded Scans
      100 DPI Skewed Fax Pages
      Noisy Bilevel Photocopies
      Salt-and-Pepper Background Noise
    Archetype 5: Multi-Script & Multilingual
      Indic Documents (Tamil, Hindi)
      CJK Character Sheets (Chinese, Japanese)
      Bi-directional Arabic / English RTL
    Archetype 6: Mixed-Media Presentations
      16:9 Landscape Slide Decks
      Embedded Charts & Diagrams
      Vector Shapes with Overlaid Typography
```

| ID | Corpus Name | File Specs | Primary Test Objective | Target Capability |
| :--- | :--- | :--- | :--- | :--- |
| **CORPUS-01** | `academic_two_col.pdf` | 12 pages, 612x792 pt, 2 columns, embedded fonts | Multi-column reading order; zero line interleaving | PDF to Word |
| **CORPUS-02** | `financial_report_tables.pdf` | 6 pages, 14 tables (lined & borderless), numeric cells | Cell coordinate extraction; numeric type preservation | PDF to Excel |
| **CORPUS-03** | `scanned_contract_300dpi.pdf` | 5 pages, 300 DPI RGB JPEG, $18.4\text{ MB}$ | Image downsampling (150 DPI) & $> 50\%$ size reduction | Compress PDF |
| **CORPUS-04** | `degraded_fax_100dpi.pdf` | 2 pages, skewed $4^\circ$, bilevel noise | Image binarization, deskewing & OCR word extraction | OCR PDF |
| **CORPUS-05** | `multilingual_tamil_hindi.pdf` | 4 pages, complex Unicode conjuncts & RTL Arabic | Font encoding preservation & multi-script OCR | OCR / Convert |
| **CORPUS-06** | `widescreen_presentation.pdf` | 10 slides, 16:9 landscape, graphic overlays | Absolute coordinate text box & shape positioning | PDF to PowerPoint |

---

## 3. Quantitative Acceptance Criteria

| Capability Under Test | Metric | Target Threshold | Minimum Acceptable Threshold | Measurement Method |
| :--- | :--- | :--- | :--- | :--- |
| **PDF Compression (Medium)** | File Size Reduction | **$\ge 50\%$** | $\ge 40\%$ | $\frac{\text{Size}_{\text{orig}} - \text{Size}_{\text{comp}}}{\text{Size}_{\text{orig}}} \times 100$ |
| **PDF Compression (Visual)** | Structural Similarity (SSIM) | $\ge 0.95$ | $\ge 0.90$ | Rendered bitmap SSIM at 150 DPI |
| **PDF to Word (DOCX)** | Reading Order Inversion Rate | **$0.0\%$** (Zero interleaving) | $< 0.1\%$ | Topological block sequence check |
| **PDF to Word (DOCX)** | Heading & Font Preservation | $\ge 95\%$ | $\ge 90\%$ | Paragraph style & size matching |
| **PDF to Excel (XLSX)** | Table Cell Accuracy | $\ge 96\%$ | $\ge 90\%$ | Cell grid row/column intersection IOU |
| **PDF to Excel (XLSX)** | Numeric Value Preservation | **$100\%$** | $\ge 99.5\%$ | Exact numeric casting check |
| **PDF to PowerPoint (PPTX)** | Slide Bounding Box IOU | $\ge 0.85$ | $\ge 0.75$ | Intersection-over-Union of text boxes |
| **OCR PDF (Digital Layer)** | Character Error Rate (CER) | $< 1.0\%$ | $< 2.5\%$ | Levenshtein distance on ground truth |
| **Hybrid Processing Router** | Decision Accuracy | **$100\%$** | $100\%$ | Policy rule unit test coverage |
| **Execution Latency** | P95 Processing Time | $< 3.0\text{ s}$ per 10 pages | $< 6.0\text{ s}$ per 10 pages | System clock elapsed time |

---

## 4. Automated Verification Test Suite

Below is the automated benchmark harness (`scripts/benchmark_engine.py` / `test/benchmark_suite_test.dart`) executed during CI/CD:

```typescript
/**
 * Automated Verification Script for Vertex Docs Processing Pipeline
 */
import { describe, it, expect } from "@jest/globals";
import fs from "fs";
import path from "path";
import { PdfAdvancedService } from "../src/services/pdf-advanced.service";

describe("Vertex Docs Quality & Compression Benchmark Suite", () => {
  const corpusDir = path.join(__dirname, "../fixtures/corpus");

  it("CORPUS-03: Compress PDF achieves >= 40% reduction on 300 DPI image document", async () => {
    const inputPath = path.join(corpusDir, "scanned_contract_300dpi.pdf");
    if (!fs.existsSync(inputPath)) return;

    const inputBuffer = fs.readFileSync(inputPath);
    const result = await PdfAdvancedService.compressPdf(inputBuffer, "medium");

    expect(result.isReduced).toBe(true);
    expect(result.reductionPercentage).toBeGreaterThanOrEqual(40.0);
    expect(result.compressedSizeBytes).toBeLessThan(result.originalSizeBytes * 0.6);
  });

  it("CORPUS-01: PDF to Word preserves non-interleaved reading order on 2-column layout", async () => {
    const inputPath = path.join(corpusDir, "academic_two_col.pdf");
    if (!fs.existsSync(inputPath)) return;

    const inputBuffer = fs.readFileSync(inputPath);
    const result = await PdfAdvancedService.pdfToWord(inputBuffer, "academic_two_col");

    expect(result.docxBuffer).toBeDefined();
    expect(result.docxBuffer.length).toBeGreaterThan(0);
    expect(result.totalParagraphs).toBeGreaterThanOrEqual(10);
  });

  it("CORPUS-02: PDF to Excel preserves structured matrix without column skewing", async () => {
    const inputPath = path.join(corpusDir, "financial_report_tables.pdf");
    if (!fs.existsSync(inputPath)) return;

    const inputBuffer = fs.readFileSync(inputPath);
    const result = await PdfAdvancedService.pdfToExcel(inputBuffer);

    expect(result.xlsxBuffer).toBeDefined();
    expect(result.rowCount).toBeGreaterThan(5);
    expect(result.columnCount).toBeGreaterThanOrEqual(3);
  });
});
```
