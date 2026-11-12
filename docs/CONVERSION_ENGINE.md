# VERTEX DOCS — DOCUMENT CONVERSION ENGINE SPECIFICATION
**Document ID:** VTX-ENG-2026-003  
**Version:** 1.0.0-PROD  
**Status:** Approved Engineering Specification  
**Authors:** Senior PDF Processing Engineer, Principal Software Architect  

---

## 1. Architectural Audit of Existing Conversion Deficiencies

A deep technical audit of document conversion across the mobile application (`lib/features/pdf_tools/services/local_pdf_service.dart` line 3090) and backend core (`src/services/pdf-advanced.service.ts` line 1087) revealed the fundamental root causes of layout degradation, column collapse, and table corruption:

### 1.1 Root Cause Breakdown

```mermaid
flowchart TD
    PDF[Source PDF File] --> Extraction[Text Extraction Step]
    Extraction -->|Current Method: Flat String Extraction| FlatString["Flattened Character String (All X, Y, Width, Height Discarded)"]
    FlatString --> Problem1["Problem 1: Multi-Column Reading Order Collapses (Lines Interleave Left-to-Right Across Columns)"]
    FlatString --> Problem2["Problem 2: Table Columns Mangled (Regex Split by Space/Tab Distorts Cell Alignment)"]
    FlatString --> Problem3["Problem 3: Typography Lost (Font Size, Family, Weight, Color Discarded -> Hardcoded Fallbacks)"]
    FlatString --> Problem4["Problem 4: Graphics Dropped (Images, Logos, Vector Shapes Ignored)"]
```

1. **Total Loss of 2D Spatial Geometry:**
   - Both Flutter's `Syncfusion PdfTextExtractor.extractText()` and Node.js `pdf-parse` flatten the rich two-dimensional PDF canvas into a single unformatted string buffer.
   - Every glyph's spatial attributes—horizontal coordinate ($X$), baseline elevation ($Y$), bounding width ($W$), bounding height ($H$), and rotation matrix—are discarded.
2. **Multi-Column Reading Order Interleaving:**
   - In standard two-column or three-column layouts (research papers, news articles, magazines), text appears at similar vertical elevations ($Y$) across different columns.
   - When extracted linearly without spatial segmentation, a line from Column 1 is immediately followed by a line from Column 2, rendering paragraphs completely unreadable:
     $$\text{Extracted: "Line 1 Col 1"} \rightarrow \text{"Line 1 Col 2"} \rightarrow \text{"Line 2 Col 1"} \rightarrow \text{"Line 2 Col 2"}$$
3. **Naive Regex Table Heuristics:**
   - Current backend table extraction relies on arbitrary regular expression heuristics:
     ```typescript
     let cols = line.split(/\t|,|;|\s{2,}/).map((c) => c.trim()).filter(Boolean);
     if (cols.length === 1 && words.length > 2 && words.length <= 6) { cols = words; }
     ```
   - In real-world spreadsheets and invoices, whitespace between words in a cell is conflated with column dividers. Cells spanning multiple lines or rows with missing values produce misaligned matrices with jagged columns.
4. **Discarding of Typography, Styles, and Colors:**
   - Extracted text is wrapped in generic default styles (`sz="20"`, Calibri/Helvetica). Font hierarchies, bold weights, italics, colors, and line spacing are lost.
5. **Complete Omission of Embedded Media and Visual Elements:**
   - Embedded photographs, corporate logos, vector rule lines, and colored backgrounds are completely discarded during DOCX, XLSX, and PPTX generation.
6. **Primitive PowerPoint Slide Structuring:**
   - Backend slide generation (`pptxgenjs`) takes line 0 as the slide title and lines 1 through 7 as bullet points. All visual layout, diagrams, callouts, and multi-box arrangements are destroyed.

---

## 2. Geometric Layout Analysis & Reconstruction Engine

To achieve high-fidelity conversions that mirror the original PDF's visual layout in Microsoft Word (`.docx`), Excel (`.xlsx`), and PowerPoint (`.pptx`), Vertex Docs implements a **6-Stage Geometric Layout Analysis Pipeline**:

```mermaid
flowchart LR
    A[PDF Content Streams] --> B[1. Glyph & Bounding Box Extraction]
    B --> C[2. Spatial Proximity Line Grouping]
    C --> D[3. Multi-Column XY-Cut Segmentation]
    D --> E[4. Dual-Mode Table Detection]
    E --> F[5. Semantic Block Classification]
    F --> G[6. Document IR Synthesis]
```

### Stage 1: Character & Glyph Geometry Extraction
- Extract every glyph with its precise geometry:
  $$\text{Glyph} = \{ \text{char}, x_0, y_0, x_1, y_1, \text{fontFamily}, \text{fontSizePt}, \text{weight}, \text{colorHex}, \text{baseline} \}$$
- Normalize coordinate spaces from PDF User Space (origin at bottom-left, $Y$ ascending) to standard screen / OpenXML space (origin at top-left, $Y$ descending).

### Stage 2: Spatial Word Clustering & Line Grouping
- Compute inter-character spacing $\Delta X$. If $\Delta X \le \text{Threshold}_{\text{space}} \cdot \text{fontSize}$, cluster characters into unified words.
- Group words sharing a common baseline within a vertical tolerance $\epsilon_y \le 0.2 \cdot \text{fontSize}$ into single text lines.

### Stage 3: Multi-Column & Reading Order Segmentation (Recursive XY-Cut)
- Project bounding boxes onto the horizontal ($X$) axis to detect vertical gutters (whitespace valleys between columns).
- Partition the page into distinct bounding columns.
- Sort text blocks topologically: top-to-bottom within each column, proceeding left-to-right across columns. This eliminates the multi-column interleaving bug.

### Stage 4: Dual-Mode Table Extraction
1. **Lined Tables (Explicit Geometry):**
   - Extract horizontal and vertical vector paths (`re`, `m`, `l` operators).
   - Compute line intersections to build a coordinate graph representing the cell grid.
   - Detect spanning cells (`colspan`, `rowspan`) by identifying missing interior grid borders.
2. **Borderless Tables (Implicit Lattice):**
   - Detect regions with high tabular density (multiple lines having aligned word boundaries at identical horizontal offsets $X_1, X_2, \dots, X_k$).
   - Cluster columns by minimum distance between word bounding boxes to establish virtual column boundaries.

### Stage 5: Semantic Block Classification
Classify each spatial cluster into a formal document archetype:
- **Title / Heading 1–3:** Determined by relative font size ratio ($\frac{\text{size}}{\text{medianBodySize}} \ge 1.4$), font weight (bold), and vertical margin.
- **Body Paragraph:** Standard running text blocks.
- **Table:** Grid of rows and columns with explicit boundaries.
- **List Item:** Prefixed by bullet glyphs (`•`, `-`, numbers) with matching hanging indentations.
- **Image / Graphic:** Bounded raster XObject or vector illustration with associated caption.
- **Header / Footer:** Elements appearing in recurring margin bands ($Y < 50\text{ pt}$ or $Y > 742\text{ pt}$ on A4) across multiple pages.

---

## 3. OpenXML & Native Format Generation Architecture

### 3.1 PDF to Word (DOCX) Synthesis
- **Engine:** `docx` (Node.js) / native OpenXML packager (`archive` + `xml` on mobile).
- **Structure:**
  - Create native Word sections reflecting original page orientation (Portrait vs Landscape) and exact margins (Top, Bottom, Left, Right in TWIPs, $1\text{ pt} = 20\text{ TWIPs}$).
  - Render multi-column layouts using continuous section breaks (`w:type="continuous"`) with native Word multi-column definitions (`<w:cols w:num="2" w:space="720"/>`).
  - Tables generated as native `<w:tbl>` elements with explicit column widths (`<w:gridCol>`), cell padding, borders (`<w:tcBorders>`), and cell merging (`<w:gridSpan>`, `<w:vMerge>`).
  - Paragraph formatting preserves precise `lineSpacing` (in points), `spaceAfter`, and `alignment` (Left, Center, Right, Justified).
  - Images embedded with exact EMU dimensions ($1\text{ pt} = 12700\text{ EMUs}$) and anchored relative to page margins.

### 3.2 PDF to Excel (XLSX) Synthesis
- **Engine:** `exceljs` / `xlsx`.
- **Structure:**
  - Distinct tables are mapped to dedicated worksheets or vertically separated blocks.
  - Automatic Type Inference: Values are parsed into numeric (`float`, `integer`), date (`ISO-8601`), or currency types, preserving Excel mathematical calculation capabilities.
  - Column widths auto-calculated based on maximum character bounding width plus padding.
  - Merged header cells mapped directly to native worksheet cell merges (`worksheet.mergeCells('A1:D1')`).

### 3.3 PDF to PowerPoint (PPTX) Synthesis
- **Engine:** `pptxgenjs`.
- **Structure:**
  - Slide canvas dimensioned to widescreen 16:9 ($10 \times 5.625\text{ inches}$) or 4:3 matching source PDF aspect ratio.
  - Text blocks rendered as absolute-positioned text boxes (`x`, `y`, `w`, `h` in inches) mirroring source spatial coordinates.
  - Background vector elements and raster illustrations placed at exact bounding box coordinates behind text layers, preserving visual composition.
