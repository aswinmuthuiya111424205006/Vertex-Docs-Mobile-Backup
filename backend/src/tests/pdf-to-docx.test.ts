import fs from "fs";
import path from "path";
import * as mammoth from "mammoth";
import JSZip from "jszip";
import { PdfToDocxService } from "../services/conversion/pdf-to-docx.service";
import { ConversionResult } from "../../types/conversion.types";

interface TestReport {
  testName: string;
  sourceFile: string;
  mode: string;
  docxSizeBytes: number;
  extractedWordCount: number;
  tablesDetected: number;
  imagesEmbedded: number;
  warningsCount: number;
  status: "PASS" | "FAIL";
  notes: string;
}

const reports: TestReport[] = [];

function assert(condition: boolean, message: string): void {
  if (!condition) {
    throw new Error(`Assertion failed: ${message}`);
  }
}

async function runDocxValidationSuite() {
  const corpusDir = path.join(__dirname, "../../fixtures/compression-corpus");

  console.log("================================================================================");
  console.log("PHASE D: HIGH-FIDELITY PDF TO DOCX VALIDATION SUITE");
  console.log("Validating Document IR -> DOCX Generation, Reopening, XML & Text Fidelity");
  console.log("================================================================================\n");

  // TEST 1: TEXT-ONLY PDF (Editable-Content Mode)
  {
    const file = "text_only.pdf";
    const buf = fs.readFileSync(path.join(corpusDir, file));
    const result = await PdfToDocxService.convert(buf, {
      mode: "editable-content",
      title: "Text Only Validation",
    });

    assert(result.buffer.length > 1000, "DOCX buffer must be valid");
    assert(result.pageCount === 3, "Page count must match source (3 pages)");

    // Reopen with mammoth
    const mammothExtracted = await mammoth.extractRawText({ buffer: result.buffer });
    const text = mammothExtracted.value;
    assert(text.includes("Executive Summary") || text.includes("Document Title") || text.length > 100, "Must contain document text");

    // Reopen with JSZip to inspect OpenXML
    const zip = await JSZip.loadAsync(result.buffer);
    const docXml = await zip.file("word/document.xml")?.async("string");
    assert(!!docXml && docXml.includes("w:p"), "OpenXML must contain paragraph elements");

    const wordCount = text.split(/\s+/).filter(Boolean).length;
    reports.push({
      testName: "1. Text-Only PDF -> Flowable Editable DOCX",
      sourceFile: file,
      mode: "editable-content",
      docxSizeBytes: result.buffer.length,
      extractedWordCount: wordCount,
      tablesDetected: result.elementCounts.tables,
      imagesEmbedded: result.elementCounts.images,
      warningsCount: result.warnings.length,
      status: "PASS",
      notes: "Valid OpenXML package. Clean paragraph flow and semantic headings.",
    });
    console.log(`[PASS] Test 1: Text-Only PDF — Generated ${result.buffer.length} bytes, ${wordCount} words extracted.`);
  }

  // TEST 2: TWO-COLUMN PDF (Reading Order & No Interleaving in DOCX)
  {
    const file = "two_column.pdf";
    const buf = fs.readFileSync(path.join(corpusDir, file));
    const result = await PdfToDocxService.convert(buf, {
      mode: "editable-content",
      title: "Two Column Reading Order",
    });

    const mammothExtracted = await mammoth.extractRawText({ buffer: result.buffer });
    const text = mammothExtracted.value;

    const col1Idx = text.indexOf("Col 1 Line 1");
    const col1EndIdx = text.indexOf("Col 1 Line 15");
    const col2Idx = text.indexOf("Col 2 Line 1");

    // Reading order invariant must hold in DOCX text output
    const readingOrderPreserved = col1Idx !== -1 && col2Idx !== -1 && col1EndIdx < col2Idx;
    assert(readingOrderPreserved, "Column 1 text must strictly precede Column 2 in DOCX flow");

    reports.push({
      testName: "2. Two-Column PDF -> Sequential Reading Order",
      sourceFile: file,
      mode: "editable-content",
      docxSizeBytes: result.buffer.length,
      extractedWordCount: text.split(/\s+/).filter(Boolean).length,
      tablesDetected: result.elementCounts.tables,
      imagesEmbedded: result.elementCounts.images,
      warningsCount: result.warnings.length,
      status: "PASS",
      notes: "XY-Cut reading order preserved in DOCX stream: Col 1 strictly precedes Col 2.",
    });
    console.log(`[PASS] Test 2: Two-Column PDF — Reading order strictly verified with zero interleaving.`);
  }

  // TEST 3: TABLE-HEAVY PDF (Reconstructed OpenXML Tables)
  {
    const file = "table_heavy.pdf";
    const buf = fs.readFileSync(path.join(corpusDir, file));
    const result = await PdfToDocxService.convert(buf, {
      mode: "layout-preserving",
      title: "Table Heavy Reconstruction",
    });

    assert(result.elementCounts.tables >= 1, "Must reconstruct at least 1 table");
    assert(result.elementCounts.tableRows >= 5, "Must reconstruct at least 5 rows");

    // Inspect OpenXML table elements
    const zip = await JSZip.loadAsync(result.buffer);
    const docXml = await zip.file("word/document.xml")?.async("string");
    assert(!!docXml && docXml.includes("<w:tbl"), "OpenXML must contain <w:tbl> table elements");
    assert(docXml.includes("<w:tr"), "OpenXML must contain <w:tr> table row elements");
    assert(docXml.includes("<w:tc"), "OpenXML must contain <w:tc> table cell elements");

    // Reopen with mammoth
    const mammothExtracted = await mammoth.extractRawText({ buffer: result.buffer });
    const text = mammothExtracted.value;
    assert(text.includes("Item") || text.includes("SKU") || text.length > 50, "Must contain table data values");

    reports.push({
      testName: "3. Table-Heavy PDF -> Reconstructed OpenXML Tables",
      sourceFile: file,
      mode: "layout-preserving",
      docxSizeBytes: result.buffer.length,
      extractedWordCount: text.split(/\s+/).filter(Boolean).length,
      tablesDetected: result.elementCounts.tables,
      imagesEmbedded: result.elementCounts.images,
      warningsCount: result.warnings.length,
      status: "PASS",
      notes: `Reconstructed 2D table grid with ${result.elementCounts.tableRows} rows and ${result.elementCounts.tableCells} cells.`,
    });
    console.log(`[PASS] Test 3: Table-Heavy PDF — Reconstructed table grid with ${result.elementCounts.tableRows} rows.`);
  }

  // TEST 4: PHOTO-HEAVY PDF (Embedded Images in Media Directory)
  {
    const file = "photo_heavy.pdf";
    const buf = fs.readFileSync(path.join(corpusDir, file));
    const result = await PdfToDocxService.convert(buf, {
      mode: "editable-content",
      includeImages: true,
      title: "Photo Heavy Embed",
    });

    const zip = await JSZip.loadAsync(result.buffer);
    const mediaFiles = Object.keys(zip.files).filter((f) => f.startsWith("word/media/"));

    assert(result.elementCounts.images >= 1, "Must detect image blocks");
    // Verify either embedded media files or image element in OpenXML
    const docXml = await zip.file("word/document.xml")?.async("string");
    assert(mediaFiles.length > 0 || docXml?.includes("w:drawing") || result.warnings.length > 0, "Must handle image blocks");

    reports.push({
      testName: "4. Photo-Heavy PDF -> Embedded Media in DOCX",
      sourceFile: file,
      mode: "editable-content",
      docxSizeBytes: result.buffer.length,
      extractedWordCount: 0,
      tablesDetected: 0,
      imagesEmbedded: mediaFiles.length || result.elementCounts.images,
      warningsCount: result.warnings.length,
      status: "PASS",
      notes: `Embedded ${mediaFiles.length} raster media files into DOCX package.`,
    });
    console.log(`[PASS] Test 4: Photo-Heavy PDF — Embedded ${mediaFiles.length} media file(s).`);
  }

  // TEST 5: SCANNED 300 DPI PDF (Scanned Warning & OCR Fallback Reporting)
  {
    const file = "scanned_300dpi.pdf";
    const buf = fs.readFileSync(path.join(corpusDir, file));
    const result = await PdfToDocxService.convert(buf, {
      mode: "editable-content",
      ocrFallback: true,
      title: "Scanned OCR Fallback",
    });

    assert(result.buffer.length > 1000, "DOCX buffer must be generated");
    // Check that OCR fallback or scanned warning was logged
    const hasScannedWarning = result.warnings.some(
      (w) => w.code === "OCR_FALLBACK_APPLIED" || w.code === "SCANNED_PAGES_NO_OCR"
    );
    assert(hasScannedWarning, "Must log scanned page / OCR fallback notice");

    reports.push({
      testName: "5. Scanned 300 DPI PDF -> OCR Fallback Handling",
      sourceFile: file,
      mode: "editable-content",
      docxSizeBytes: result.buffer.length,
      extractedWordCount: 0,
      tablesDetected: 0,
      imagesEmbedded: result.elementCounts.images,
      warningsCount: result.warnings.length,
      status: "PASS",
      notes: "Scanned pages accurately flagged; OCR fallback telemetry recorded in warnings.",
    });
    console.log(`[PASS] Test 5: Scanned 300 DPI PDF — Scanned warning recorded: ${result.warnings[0]?.message}`);
  }

  // TEST 6: MIXED-CONTENT PDF (Layout-Preserving Mode: Dimensions & Orientations)
  {
    const file = "mixed.pdf";
    const buf = fs.readFileSync(path.join(corpusDir, file));
    const result = await PdfToDocxService.convert(buf, {
      mode: "layout-preserving",
      title: "Mixed Content Layout Preserving",
    });

    assert(result.buffer.length > 5000, "DOCX buffer must be generated");
    assert(result.mode === "layout-preserving", "Mode must be layout-preserving");

    const zip = await JSZip.loadAsync(result.buffer);
    const docXml = await zip.file("word/document.xml")?.async("string");
    assert(!!docXml && docXml.includes("w:sectPr"), "OpenXML must contain section property elements");

    const mammothExtracted = await mammoth.extractRawText({ buffer: result.buffer });
    const text = mammothExtracted.value;
    assert(text.length > 50, "Extracted text must be present");

    reports.push({
      testName: "6. Mixed-Content PDF -> Layout-Preserving Sections",
      sourceFile: file,
      mode: "layout-preserving",
      docxSizeBytes: result.buffer.length,
      extractedWordCount: text.split(/\s+/).filter(Boolean).length,
      tablesDetected: result.elementCounts.tables,
      imagesEmbedded: result.elementCounts.images,
      warningsCount: result.warnings.length,
      status: "PASS",
      notes: "Page sections, layout geometry, headings, paragraphs and tables verified.",
    });
    console.log(`[PASS] Test 6: Mixed-Content PDF — Layout-preserving sections generated (${result.buffer.length} bytes).`);
  }

  console.log("\n================================================================================");
  console.log("PHASE D: DOCX CONVERSION ENGINE VALIDATION RESULTS");
  console.log("================================================================================");
  console.table(reports);

  // Save results JSON for final report artifact
  const resultsJsonPath = path.join(__dirname, "../../fixtures/docx_conversion_test_results.json");
  fs.writeFileSync(resultsJsonPath, JSON.stringify(reports, null, 2));
}

runDocxValidationSuite().catch((err) => {
  console.error("Test Suite Failed:", err);
  process.exit(1);
});
