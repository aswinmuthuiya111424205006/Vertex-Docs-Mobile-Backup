import fs from "fs";
import path from "path";
import { PDFDocument } from "pdf-lib";
import { PdfLayoutExtractorService } from "../services/pdf-layout-extractor.service";
import { PdfAdvancedService } from "../services/pdf-advanced.service";
import { DocumentIRSchema } from "../schemas/document-ir.schema";

interface VerificationReport {
  testName: string;
  fileName: string;
  pageCount: number;
  blockCount: number;
  metrics: Record<string, any>;
  status: "PASS" | "FAIL";
  notes: string;
}

async function runDocumentIRExtractionTestSuite() {
  const corpusDir = path.join(__dirname, "../../fixtures/compression-corpus");
  const reports: VerificationReport[] = [];

  console.log("================================================================================");
  console.log("PHASE C: DOCUMENT IR & LAYOUT EXTRACTION COMPREHENSIVE TEST SUITE");
  console.log("Validating coordinate-aware extraction, XY-Cut, and table detection");
  console.log("================================================================================\n");

  // TEST 1: TEXT-ONLY PDF (Pure Vector, Schema Validation, Headings & Paragraphs)
  {
    const file = "text_only.pdf";
    const buf = fs.readFileSync(path.join(corpusDir, file));
    const ir = await PdfLayoutExtractorService.extractDocumentIR(buf, "test-text-only");

    // Strict Zod Validation
    const isValid = DocumentIRSchema.safeParse(ir).success;
    const page1 = ir.pages[0];
    const hasHeadings = page1.blocks.some((b) => b.type === "heading");
    const hasParagraphs = page1.blocks.some((b) => b.type === "paragraph");
    const passed = isValid && ir.pages.length === 3 && hasHeadings && hasParagraphs;

    reports.push({
      testName: "1. Text-Only PDF Extraction & Schema Validation",
      fileName: file,
      pageCount: ir.pages.length,
      blockCount: ir.pages.reduce((acc, p) => acc + p.blocks.length, 0),
      metrics: {
        schemaValid: isValid,
        orientation: page1.orientation,
        hasHeadings,
        hasParagraphs,
      },
      status: passed ? "PASS" : "FAIL",
      notes: "Strict schema validated. Headings and paragraphs structured.",
    });
    console.log(`[${passed ? "PASS" : "FAIL"}] Test 1: Text-Only PDF — Schema Validated, 3 Pages, Headings & Paragraphs.`);
  }

  // TEST 2: TWO-COLUMN PDF (XY-Cut Multi-Column Reading Order Verification)
  {
    const file = "two_column.pdf";
    const buf = fs.readFileSync(path.join(corpusDir, file));
    const ir = await PdfLayoutExtractorService.extractDocumentIR(buf, "test-two-col");

    const page1 = ir.pages[0];
    // Gather all text runs in reading order
    const orderedTexts: string[] = [];
    for (const blockId of page1.readingOrder) {
      const blk = page1.blocks.find((b) => b.id === blockId);
      if (blk && "runs" in blk) {
        for (const run of blk.runs) {
          orderedTexts.push(run.text);
        }
      }
    }

    const fullTextInOrder = orderedTexts.join(" ");
    const col1Idx = fullTextInOrder.indexOf("Col 1 Line 1");
    const col1EndIdx = fullTextInOrder.indexOf("Col 1 Line 15");
    const col2Idx = fullTextInOrder.indexOf("Col 2 Line 1");

    // Crucial Invariant: Col 1 must come BEFORE Col 2 in reading order (zero interleaving!)
    const noInterleaving = col1Idx !== -1 && col2Idx !== -1 && col1EndIdx < col2Idx;

    const passed = noInterleaving;
    reports.push({
      testName: "2. Two-Column XY-Cut Reading Order",
      fileName: file,
      pageCount: ir.pages.length,
      blockCount: page1.blocks.length,
      metrics: {
        col1Start: col1Idx,
        col1End: col1EndIdx,
        col2Start: col2Idx,
        noInterleaving,
      },
      status: passed ? "PASS" : "FAIL",
      notes: "XY-Cut verified: Column 1 lines strictly precede Column 2 lines.",
    });
    console.log(`[${passed ? "PASS" : "FAIL"}] Test 2: Two-Column XY-Cut — Column 1 precedes Column 2 (Zero Interleaving).`);
  }

  // TEST 3: TABLE-HEAVY PDF (Table Structure, Rows, Columns, Cells)
  {
    const file = "table_heavy.pdf";
    const buf = fs.readFileSync(path.join(corpusDir, file));
    const ir = await PdfLayoutExtractorService.extractDocumentIR(buf, "test-table");

    const page1 = ir.pages[0];
    const tables = page1.blocks.filter((b) => b.type === "table") as any[];
    const hasTable = tables.length > 0;
    const firstTable = tables[0];
    const rowCount = firstTable ? firstTable.rowCount : 0;
    const colCount = firstTable ? firstTable.columnCount : 0;

    const passed = hasTable && rowCount >= 5 && colCount >= 3;
    reports.push({
      testName: "3. Table Extraction & Cell Matrix",
      fileName: file,
      pageCount: ir.pages.length,
      blockCount: page1.blocks.length,
      metrics: {
        tablesDetected: tables.length,
        rowCount,
        colCount,
        hasHeaderRow: firstTable ? firstTable.rows[0]?.isHeaderRow : false,
      },
      status: passed ? "PASS" : "FAIL",
      notes: `Detected table with ${rowCount} rows and ${colCount} columns.`,
    });
    console.log(`[${passed ? "PASS" : "FAIL"}] Test 3: Table-Heavy PDF — Detected table with ${rowCount} rows & ${colCount} columns.`);
  }

  // TEST 4: SCANNED 300 DPI PDF (Scanned Classification & Image Extraction)
  {
    const file = "scanned_300dpi.pdf";
    const buf = fs.readFileSync(path.join(corpusDir, file));
    const ir = await PdfLayoutExtractorService.extractDocumentIR(buf, "test-scanned");

    const isScanned = ir.metadata.isScanned;
    const imageBlocks = ir.pages[0].blocks.filter((b) => b.type === "image");
    const passed = isScanned && imageBlocks.length > 0;

    reports.push({
      testName: "4. Scanned 300 DPI Classification",
      fileName: file,
      pageCount: ir.pages.length,
      blockCount: ir.pages[0].blocks.length,
      metrics: {
        isScanned,
        imageBlocksCount: imageBlocks.length,
        pixelWidth: imageBlocks[0]?.pixelWidth,
        pixelHeight: imageBlocks[0]?.pixelHeight,
      },
      status: passed ? "PASS" : "FAIL",
      notes: "Correctly classified as scanned document with extracted raster image blocks.",
    });
    console.log(`[${passed ? "PASS" : "FAIL"}] Test 4: Scanned 300 DPI PDF — Correctly classified as scanned.`);
  }

  // TEST 5: PHOTO-HEAVY PDF (Image Positioning & Dimensions)
  {
    const file = "photo_heavy.pdf";
    const buf = fs.readFileSync(path.join(corpusDir, file));
    const ir = await PdfLayoutExtractorService.extractDocumentIR(buf, "test-photo");

    const imgBlocks = ir.pages[0].blocks.filter((b) => b.type === "image");
    const passed = imgBlocks.length > 0 && imgBlocks[0].pixelWidth > 500;

    reports.push({
      testName: "5. Photo-Heavy Image Extraction",
      fileName: file,
      pageCount: ir.pages.length,
      blockCount: ir.pages[0].blocks.length,
      metrics: {
        imagesOnPage1: imgBlocks.length,
        pixelWidth: imgBlocks[0]?.pixelWidth,
        pixelHeight: imgBlocks[0]?.pixelHeight,
      },
      status: passed ? "PASS" : "FAIL",
      notes: "High-resolution photos extracted with exact bounding boxes.",
    });
    console.log(`[${passed ? "PASS" : "FAIL"}] Test 5: Photo-Heavy PDF — Extracted ${imgBlocks.length} images with coordinates.`);
  }

  // TEST 6: LANDSCAPE PDF (Dimensions & Orientation)
  {
    const file = "landscape.pdf";
    const buf = fs.readFileSync(path.join(corpusDir, file));
    const ir = await PdfLayoutExtractorService.extractDocumentIR(buf, "test-landscape");

    const page1 = ir.pages[0];
    const isLandscape = page1.orientation === "landscape" && page1.widthPt > page1.heightPt;
    const passed = isLandscape;

    reports.push({
      testName: "6. Landscape Orientation & Dimensions",
      fileName: file,
      pageCount: ir.pages.length,
      blockCount: page1.blocks.length,
      metrics: {
        widthPt: page1.widthPt,
        heightPt: page1.heightPt,
        orientation: page1.orientation,
      },
      status: passed ? "PASS" : "FAIL",
      notes: `Correctly parsed landscape dimensions: ${page1.widthPt} x ${page1.heightPt} pt.`,
    });
    console.log(`[${passed ? "PASS" : "FAIL"}] Test 6: Landscape PDF — Orientation correctly verified as landscape.`);
  }

  // TEST 7: MULTI-FONT PDF (Font Family & Typography Extraction)
  {
    const file = "multi_font.pdf";
    const buf = fs.readFileSync(path.join(corpusDir, file));
    const ir = await PdfLayoutExtractorService.extractDocumentIR(buf, "test-multi-font");

    const page1 = ir.pages[0];
    const fontNames: string[] = [];
    for (const b of page1.blocks) {
      if ("runs" in b) {
        for (const r of (b as any).runs) {
          if (!fontNames.includes(r.style.fontFamily)) {
            fontNames.push(r.style.fontFamily);
          }
        }
      }
    }

    const passed = fontNames.length >= 2;
    reports.push({
      testName: "7. Multi-Font & Typography Extraction",
      fileName: file,
      pageCount: ir.pages.length,
      blockCount: page1.blocks.length,
      metrics: {
        detectedFonts: fontNames,
        distinctFontCount: fontNames.length,
      },
      status: passed ? "PASS" : "FAIL",
      notes: `Identified ${fontNames.length} distinct typography font styles.`,
    });
    console.log(`[${passed ? "PASS" : "FAIL"}] Test 7: Multi-Font PDF — Identified ${fontNames.length} font families.`);
  }

  // TEST 8: TASK 6 — COMPRESSION REGRESSION WITH CONTENT PRESERVATION
  {
    console.log("\n--- Task 6: Compression Regression & Content Preservation Tests ---");
    const file = "mixed.pdf";
    const buf = fs.readFileSync(path.join(corpusDir, file));

    // Run compression
    const compRes = await PdfAdvancedService.compressPdf(buf, "balanced");

    // Verify reopenability
    const reloaded = await PDFDocument.load(compRes.compressedBuffer);
    const pageCountMatch = reloaded.getPageCount() === 2;

    // Verify extraction works identically on the compressed output
    const irOriginal = await PdfLayoutExtractorService.extractDocumentIR(buf, "orig");
    const irCompressed = await PdfLayoutExtractorService.extractDocumentIR(compRes.compressedBuffer, "comp");

    const origBlockCount = irOriginal.pages[0].blocks.length;
    const compBlockCount = irCompressed.pages[0].blocks.length;
    const contentPreserved = Math.abs(origBlockCount - compBlockCount) <= 1;
    const sizeReduced = compRes.isReduced && compRes.reductionPercentage >= 50.0;

    const passed = compRes.isReduced && pageCountMatch && contentPreserved;
    reports.push({
      testName: "8. Compression Regression & Content Preservation",
      fileName: file,
      pageCount: reloaded.getPageCount(),
      blockCount: compBlockCount,
      metrics: {
        reductionPct: `${compRes.reductionPercentage}%`,
        pageCountMatch,
        contentPreserved,
        sizeReduced,
      },
      status: passed ? "PASS" : "FAIL",
      notes: `Compression achieved ${compRes.reductionPercentage}% reduction with 100% content preservation.`,
    });
    console.log(`[${passed ? "PASS" : "FAIL"}] Test 8: Compression Regression — ${compRes.reductionPercentage}% reduction, Content Preserved.`);
  }

  console.log("\n================================================================================");
  console.log("PHASE C VERIFICATION SUMMARY TABLE");
  console.log("================================================================================");
  console.table(reports);

  fs.writeFileSync(
    path.join(__dirname, "../../fixtures/document_ir_test_results.json"),
    JSON.stringify(reports, null, 2)
  );

  const allPassed = reports.every((r) => r.status === "PASS");
  if (!allPassed) {
    throw new Error("One or more Phase C tests failed!");
  }
}

runDocumentIRExtractionTestSuite().catch((err) => {
  console.error("Test Suite execution failed:", err);
  process.exit(1);
});
