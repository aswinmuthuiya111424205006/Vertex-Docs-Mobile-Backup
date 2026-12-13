# Phase 6A — File Conversion Architecture & Feasibility Analysis

**Repository:** `C:\Users\aswin\AndroidStudioProjects\Vertex-Docs-Mobile-App-Development`  
**Scope:** Analysis only (zero source, configuration, package, or database modifications)  
**Target Formats Evaluated:**
- `DOC / DOCX → PDF`
- `PPT / PPTX → PDF`
- `XLS / XLSX → PDF`
- `JPG / PNG / WEBP → PDF`
- `PDF → JPG / PNG`
- `PDF → DOCX`
- `PDF → PPTX`

---

## 1. Executive Summary

JM Vertex Docs already exposes conversion screens and API endpoints for most requested directions, **but current client and backend implementations suffer from critical fidelity gaps, broken image rasterization paths, and privacy/quota edge cases**:

1. **`PDF → JPG` is currently non-functional on both client and server:**
   - `LocalPdfService.pdfToJpg` (`mobile/lib/features/pdf_tools/services/local_pdf_service.dart`, lines 1971–2020) and `PdfAdvancedService.pdfToJpg` (`backend/src/services/pdf-advanced.service.ts`, lines 1003–1080) concatenate fake JPEG/PNG magic-byte headers onto raw PDF bytes instead of rasterizing PDF pages.
   - Meanwhile, **`ExtractionFormatEngine.pdfToPng`** (`mobile/lib/features/pdf_tools/services/extraction_format_engine.dart`, lines 957–1155) already performs **real native Android page rasterization** via `Printing.raster(...)`, and `backend/Dockerfile` (line 36) already installs `poppler-utils` (`pdftoppm`) without using it.
2. **Office ↔ PDF conversions are currently text-only XML/plain-text approximations:**
   - Flutter on-device helpers (`convertWordToPdfOnDevice`, `convertExcelToPdfOnDevice`, `convertPowerpointToPdfOnDevice`, `convertPdfToWordOnDevice`, `convertPdfToPowerpointOnDevice`) and backend Node services (`mammoth.extractRawText`, `xlsx` + `pdf-lib` with 8-column / 22-character truncation, regex `<a:t>` slide scraping, `pdf-parse` line splitting) discard images, slide layouts, charts, embedded fonts, multi-column formatting, and legacy binary `.doc` / `.xls` / `.ppt` structures.
3. **WEBP → PDF crashes or fails cleanly on current paths:**
   - `ImageToPdfScreen` (`mobile/lib/features/pdf_tools/screens/image_to_pdf_screen.dart`, line 54) permits `.webp` selection in `FilePicker`, then passes raw WebP bytes directly to `pw.MemoryImage(imageBytes)`, which only handles formats supported directly by `pdf` bitmap decoders rather than pre-decoding `.webp` via `package:image`.
   - `JpgToPdfScreen` / `LocalPdfService.jpgToPdf` restricts selection to `['jpg', 'jpeg', 'png']` and ignores its `fit` parameter (`contain` / `cover` / `original`), always stretching images to the page box (`Rect.fromLTWH(0, 0, drawWidth, drawHeight)`).
4. **Silent auto-upload & missing async endpoint in `PdfConversionApiService`:**
   - `PdfConversionApiService` (`mobile/lib/features/pdf_tools/services/pdf_conversion_api_service.dart`) automatically uploads user documents to `/api/pdf/*` whenever network requests succeed before falling back offline, and routes files `> 8 MB` to `POST /pdf/conversion-jobs` (line 295), which does not exist in `backend/src/routes/pdf.routes.ts`.
   - Furthermore, all `/api/pdf/*` routes sit behind `requireCloudAccess` (`backend/src/routes/pdf.routes.ts`, line 30), returning HTTP 403 `SUBSCRIPTION_REQUIRED` for all `FREE` plan users.

**Recommended Free Architecture:**
- **Tier 1 (100% Free, 100% Offline on Device):** Fix `JPG/PNG/WEBP → PDF` and `PDF → JPG/PNG` immediately using existing `mobile/pubspec.yaml` dependencies (`printing` + `image` + `syncfusion_flutter_pdf` or open-source `pdf` Apache-2.0) operating directly inside managed storage (`vault_documents/{userId}`), with zero backend dependency and zero external network upload.
- **Tier 2 (High-Fidelity Office → PDF):** Integrate headless **LibreOffice** (`soffice --headless --convert-to pdf`) or the existing **Collabora CODE** engine (`dev-office/collabora/docker-compose.yml`, exposing `/cool/convert-to/pdf`) behind explicit user-consented server conversion, with an explicit offline-only lightweight text preview/fallback option clearly labeled as layout-simplified.
- **Tier 3 (Complex Reconstruction & Scanned PDFs → DOCX / PPTX):** Support two explicit modes on `PDF → PPTX` (a 100% offline **Visual Slide Image Mode** via `Printing.raster` + PPTX ZIP packaging, and a server-side **Editable Content Mode** using Python `python-pptx` / `pdf2docx` + `PyMuPDF` + `tesseract-ocr` / on-device `google_mlkit_text_recognition` for scanned pages).

---

## 2. Existing Conversion Inventory & Capabilities

### 2.1 Flutter App (`mobile/`)

Verified packages in `mobile/pubspec.yaml`:
- `syncfusion_flutter_pdf: ^35.1.42` — PDF creation/parsing, `sf.PdfTextExtractor`, `sf.PdfBitmap` (JPEG/PNG). *(Note licensing terms in Section 4.1.)*
- `pdf: ^3.13.1` — Pure-Dart open-source (Apache-2.0) PDF writer (`pw.Document`, `pw.MemoryImage`).
- `printing: ^5.14.2` — Native Android/iOS PDF rasterization via `Printing.raster(bytes, pages: ..., dpi: ...)`.
- `image: ^4.12.0` — Pure-Dart MIT image decoder/encoder supporting WebP (`decodeWebP` / `decodeImage`), PNG (`encodePng`), JPEG (`encodeJpg`), orientation handling, resizing, grayscale.
- `archive: ^4.6.0` & `xml: ^7.0.1` — ZIP and XML read/write used for lightweight `.docx`, `.xlsx`, `.pptx`, `.odt`, `.ods`, `.epub` handling.
- `google_mlkit_text_recognition: ^0.15.0` — On-device OCR already integrated in `IntelligentOcrEngine` (`mobile/lib/features/pdf_intelligence/services/intelligent_ocr_engine.dart`).
- `webview_flutter: ^4.14.1` — Added in Phase 5B for `OfficeEditorScreen`.

Verified existing Flutter screens & services:

| Direction / Feature | Screen File | Service / Method Used | Current Actual Behavior & Gaps |
| :--- | :--- | :--- | :--- |
| **Tools Hub** | `mobile/lib/features/pdf_tools/screens/pdf_tools_screen.dart` | Routes into individual screens | Already organized under `CONVERT TO PDF` and `CONVERT FROM PDF` headings. |
| **JPG → PDF** | `jpg_to_pdf_screen.dart` | `LocalPdfService.jpgToPdf` (`sf.PdfDocument`) | Works offline for JPG/PNG only; ignores `fit` parameter (stretches to fill page width/height); blocks `.webp`. |
| **Images → PDF** | `image_to_pdf_screen.dart` | Direct `pw.Document` (`pdf` package) | Permits `jpg/jpeg/png/webp` in picker (`L54`), but feeds raw bytes to `pw.MemoryImage` (`L91`) without decoding WebP first. Writes directly with `LocalPdfService.getLocalVaultDirectory()`. |
| **Scan → PDF** | `scan_to_pdf_screen.dart` | `ScanToPdfEngine.process` → `LocalPdfService.scanToPdf` | Preserves aspect ratio properly on A4 or original dimensions for JPG/PNG; lacks `.webp` pre-decoding. |
| **PDF → PNG** | `pdf_to_png_screen.dart` | `ExtractionFormatEngine.pdfToPng` | **Working offline:** uses `Printing.raster` + `raster.toPng()` at 72/150/300 DPI (`L1007-1013`), writes individual PNGs + optional ZIP, registers outputs in `DocumentProvider`. Fallback rasterizer (used in `FLUTTER_TEST` or error) draws text lines onto white `img.Image`. |
| **PDF → JPG / PNG** | `pdf_to_jpg_screen.dart` | `LocalPdfService.pdfToJpg` | **BROKEN:** writes 12-byte JPEG marker + first 200 bytes of PDF (`L1995-1999`), creating corrupt non-renderable files. Does not call `Printing.raster` or `image` JPEG encoder. |
| **Word → PDF** | `word_to_pdf_screen.dart` | `PdfConversionApiService.convertWordToPdf` → fallback `LocalPdfService.convertWordToPdfOnDevice` | Auto-attempts upload when online; on failure or offline extracts paragraphs & basic `<w:tbl>` cells from `word/document.xml`. Drops images, shapes, headers/footers, custom styles, fonts, and legacy `.doc`. |
| **Excel → PDF** | `excel_to_pdf_screen.dart` | `PdfConversionApiService.convertExcelToPdf` → fallback `LocalPdfService.convertExcelToPdfOnDevice` | Reads only `xl/worksheets/sheet1.xml` (or first worksheet) offline; loses multi-sheet tabs on-device, formulas/charts/borders/column widths, and legacy `.xls`. |
| **PowerPoint → PDF** | `powerpoint_to_pdf_screen.dart` | `PdfConversionApiService.convertPowerpointToPdf` → fallback `LocalPdfService.convertPowerpointToPdfOnDevice` | Extracts `<a:p>`/`<a:t>` text runs from `slide*.xml` into generic synthetic purple cards; drops backgrounds, images, tables, charts, shapes, and `.ppt`. |
| **PDF → Word / Excel / PPT** | `pdf_to_word_screen.dart`, `pdf_to_powerpoint_screen.dart`, `pdf_to_excel_screen.dart` | `PdfConversionApiService.convertPdfTo*` → fallback `LocalPdfService.convertPdfTo*OnDevice` | Calls non-existent `POST /pdf/conversion-jobs` if file `> 8 MB`; online/offline both rely on plain text extraction; drops images/vectors/layout; caps PPTX bullets at 7 lines/slide (`sublist(1, clamp(1, 8))`); scanned PDFs output placeholder messages. |
| **Other Local Converters** | `txt_to_pdf`, `rtf_to_pdf`, `csv_to_pdf`, `html_to_pdf`, `epub_to_pdf`, `odt_to_pdf`, `ods_to_pdf`, `hwp_to_pdf`, `pages_to_pdf`, `zip_to_pdf` | `DocumentConversionEngine` | Pure-Dart text/XML-to-PDF utilities already implemented offline using `archive`, `xml`, and `syncfusion_flutter_pdf`. |

### 2.2 Backend (`backend/`) & AI Service (`ai-service/`)

Verified backend setup (`backend/package.json`, `backend/Dockerfile`, `backend/src/routes/pdf.routes.ts`, `backend/src/services/pdf-advanced.service.ts`, `backend/src/middlewares/upload.middleware.ts`):
- **Docker base (`backend/Dockerfile`):** `node:20-alpine` installing **`poppler-utils`**, **`tesseract-ocr`**, and **`curl`**. **LibreOffice is NOT installed.**
- **Node packages:** `pdf-lib`, `pdf-parse`, `mammoth`, `docx`, `xlsx`, `pptxgenjs`, `jszip`, `tesseract.js`.
- **Upload & Subscription Gates:**
  - `env.MAX_FILE_SIZE_BYTES`: `26214400` (25 MB) enforced in `upload.middleware.ts`.
  - Allowed extensions already include `.pdf`, `.docx`, `.doc`, `.pptx`, `.ppt`, `.xlsx`, `.xls`, `.html`, `.htm`, `.txt`, `.rtf`, `.png`, `.jpg`, `.jpeg` (note `.webp` is not listed in `upload.middleware.ts`).
  - `pdfRouter` applies `authenticateToken` and `requireCloudAccess` globally (`pdf.routes.ts:29-30`), blocking all `FREE` tier users with HTTP 403.
  - All `PdfController` conversion handlers auto-save converted results to Cloud Vault via `DocumentService.saveBufferAsDocument`.
- **Actual Backend Conversion Behavior (`PdfAdvancedService`):**
  - `jpgToPdf`: Real `pdf-lib` image embedding (`embedJpg` / `embedPng`) with `contain`/`cover`/`original`/`custom` page sizing. (No WebP.)
  - `wordToPdf`: `mammoth.extractRawText` + `pdf-lib` text drawing (same formatting loss as client; breaks on `.doc` binary).
  - `powerpointToPdf`: `JSZip` + regex `<a:t>` extraction onto hardcoded navy/purple cards.
  - `excelToPdf`: `xlsx.utils.sheet_to_json` drawn via `pdf-lib`, hardcoded cap `Math.min(8, ...)` columns and truncation after 22 chars (`substring(0, 20) + "..."`).
  - `pdfToJpg`: Concatenates fake PNG/JPG header bytes onto raw single-page PDF bytes — **does NOT call `pdftoppm` despite `poppler-utils` being installed in `Dockerfile`!**
  - `pdfToWord` / `pdfToPowerpoint` / `pdfToExcel`: `pdf-parse` plain text extraction packaged via `docx` / `pptxgenjs` / `xlsx`.
- **AI Microservice (`ai-service/`):**
  - FastAPI (`Python 3.12` target in Dockerfile) with `pymupdf==2.1`, `pymupdf4llm==2.1`, `pymupdf_layout==2.1` already installed (`ai-service/requirements.txt`), currently used only for RAG ingestion (`app/api/ingest.py`), chat, and jobs.
- **Collabora CODE (`dev-office/collabora/docker-compose.yml`):**
  - Prepared in Phase 5B (`collabora/code:latest`, `mem_limit: 2g`, `cpus: 2.0`, bound to `127.0.0.1:9980`). Internally bundles LibreOfficeKit and exposes a built-in HTTP conversion endpoint (`POST /cool/convert-to/<format>`). Currently configured for local development only (no Docker installed on current Windows host).

---

## 3. Classification of Conversions by Technical Feasibility

### Category A — Fully Achievable Conversions (Zero / Negligible Quality Loss, 100% Free & Offline)
1. **`JPG / PNG / WEBP → PDF`**
2. **`PDF → JPG / PNG`**

These rely on deterministic raster decoding/encoding and native OS PDF page rendering (`Printing.raster` on Android / `pdftoppm` on Linux) rather than heuristic document reconstruction. Page geometry, vector curves, embedded fonts, charts, and scanned pages render accurately.

### Category B — Conversions with Possible Formatting Loss (Structured Renderers / Server LibreOffice Recommended)
1. **`DOC / DOCX → PDF`**
2. **`PPT / PPTX → PDF`**
3. **`XLS / XLSX → PDF`**
4. **`PDF → PPTX` (Visual Slide-Image Mode only)** — rendering pages as crisp images placed onto 16:9 slides preserves visual layout identically, though slide text/shapes inside each slide frame are rasterized rather than native PowerPoint vector shapes.

Why formatting loss can still happen in Office → PDF even with LibreOffice:
- Windows proprietary font substitution (Calibri, Cambria, Segoe UI, Arial Narrow, Aptos) unless metric-compatible fonts (Carlito, Caladea, Liberation, Noto) are installed in the conversion container.
- Complex SmartArt / PowerPoint 3D animations flatten to static graphics; wide Excel sheets may wrap across pages without custom print-fit settings; embedded VBA macros/external links are not executed for security.

### Category C — Conversions Requiring OCR or Complex Reconstruction (Semantic Loss Risk)
1. **`PDF → DOCX`** (especially multi-column layouts, tables, headers/footers, vector graphics, RTL/complex scripts, and **all scanned PDFs**)
2. **`PDF → PPTX` (Editable Object Mode)**

PDF is a fixed-coordinate display stream (glyph positions, paths, clip regions), not a semantic markup format containing paragraphs, styles, lists, slides, or table objects. Recovering editable DOCX/PPTX structure requires spatial layout heuristics (paragraph merging, column detection, table ruling line inference) and **mandatory OCR (`tesseract-ocr` or ML Kit) whenever a page is scanned or lacks a clean Unicode CMap**.

---

## 4. Detailed Evaluation by Conversion Pair

### 4.1 `JPG / PNG / WEBP → PDF`

| Criterion | Evaluation |
| :--- | :--- |
| **Recommended Engine / Library** | **Mobile (Primary):** Existing `image` (`^4.12.0`, MIT) + `pdf` (`^3.13.1`, Apache-2.0) or `syncfusion_flutter_pdf` (`^35.1.42`). Decode all inputs via `img.decodeImage` (handles JPG, PNG, and WEBP uniformly), call `img.bakeOrientation` for camera EXIF rotation, normalize WebP/alpha-heavy PNG cleanly, then embed into PDF pages (`BoxFit.contain` / `cover` / `original`).<br>**Server (Optional, for Cloud Vault docs):** `pdf-lib` + **`sharp`** (Apache-2.0, supports JPEG/PNG/WebP/TIFF + EXIF auto-orient) or Python `Pillow` + `img2pdf`. |
| **Offline vs. Server** | **100% Offline** on-device. Server support optional only when explicitly converting cloud-only documents. |
| **Free for Intended Use** | **Yes.** `image` (MIT) and `pdf` (Apache-2.0) are 100% permissive and already in `pubspec.yaml`. *(Note on `syncfusion_flutter_pdf`: already installed across all PDF tools in the repo, requires complying with Syncfusion Community License revenue eligibility or Commercial license in production distribution; migrating image embedding to `pdf` Apache-2.0 eliminates any Syncfusion ambiguity for this specific pipeline if desired, though `LocalPdfService` already embeds `sf.PdfBitmap`.)* |
| **Formatting Limitations** | Minimal. Lossless or high-quality embedding preserves visual appearance. Animated WebP must take frame 0 cleanly. Very large camera photos (e.g., 4000×6000 px × 20 pages) must be downscaled cleanly (e.g., max 2400 px on long edge) to prevent Out-Of-Memory (OOM) crashes and huge PDFs. |
| **Security & File-Size Considerations** | Enforce `AppConstants.maxFileSizeBytes` (25 MB) per input / batch; decode bitmaps sequentially inside a background isolate (`compute`) and avoid holding all decoded `img.Image` buffers in RAM simultaneously; validate magic bytes (`FF D8 FF`, `89 50 4E 47`, `RIFF....WEBP`) rather than trusting file extension alone. Strip unnecessary EXIF GPS metadata when embedding camera images if privacy mode is enabled. |

---

### 4.2 `PDF → JPG / PNG`

| Criterion | Evaluation |
| :--- | :--- |
| **Recommended Engine / Library** | **Mobile (Primary):** **Existing `printing` (`^5.14.2` `Printing.raster`) + `image` (`^4.12.0` `img.encodeJpg` / `img.encodePng`)**. Render each requested page via `Printing.raster(bytes, pages: [i], dpi: dpi)`. For PNG, use `raster.toPng()`. For JPG, convert `raster.pixels` (RGBA) with `img.Image.fromBytes(...)` → `img.encodeJpg(quality: quality)` inside an isolate.<br>**Server (Optional):** Existing **`poppler-utils` (`pdftoppm -png` / `pdftoppm -jpeg`)** already installed in `backend/Dockerfile` (`execFile` with fixed args, **no shell interpolation**), paired with ZIP packaging via `jszip`. |
| **Offline vs. Server** | **100% Offline** on Android via `Printing.raster` (backed by Android native `PdfRenderer`). Fix `LocalPdfService.pdfToJpg` immediately so `PdfToJpgScreen` stops producing fake unrenderable files. |
| **Free for Intended Use** | **Yes.** `printing` (MIT), `image` (MIT). On backend, `poppler-utils` CLI binary (`pdftoppm`) is GPLv2+ invoked as an isolated CLI subprocess (no dynamic/static library linking into Node proprietary code). |
| **Formatting Limitations** | None — pixel-accurate rasterization of text, vectors, transparency, annotations, and scans. Non-embedded PDF fonts rely on Android system/Poppler fallback fonts (`fontconfig`). Password-protected PDFs must prompt/fail clearly with an `EncryptedPdf` message unless unlocked first. *(Note: On headless `FLUTTER_TEST` where native platform plugins are unavailable, `Printing.raster` throws cleanly — preserve fallback/mock abstraction for widget tests without corrupting production Android behavior.)* |
| **Security & File-Size Considerations** | A 200-page PDF rendered at 300 DPI produces huge bitmap memory (~25 MB RGBA per page) and large disk archives. **Mitigations:** (a) enforce sequential single-page streaming (`await for` / page-by-page loop) so peak RAM stays ~1 page instead of N pages, (b) expose DPI cap (72 / 150 / 300) and clamp max pixel dimension (e.g. max 3500 px), (c) run pre-flight `LocalStorageService.checkCanFitOperation(...)` before writing multi-page output into `vault_documents/`, (d) if using `pdftoppm` on backend, use `execFile` (never `exec`), set a hard timeout & page cap, and write inside a per-request temp dir cleaned in `finally`. |

---

### 4.3 `DOC / DOCX → PDF`

| Criterion | Evaluation |
| :--- | :--- |
| **Recommended Engine / Library** | **Primary (High Fidelity):** **Headless LibreOffice (`soffice --headless --convert-to pdf`)** — either via a dedicated **LibreOffice worker / Gotenberg (Apache-2.0) service** or the existing **Collabora CODE container** (`POST /cool/convert-to/pdf`, already in `dev-office/collabora/docker-compose.yml`). Also install free metric-compatible font packages (`fonts-liberation`, `fonts-crosextra-carlito`, `fonts-crosextra-caladea`, `fonts-noto-core`).<br>**Offline Lightweight Fallback (Existing, Explicitly Labeled):** Keep `LocalPdfService.convertWordToPdfOnDevice` ONLY as an explicit offline "Text-Only Quick Export" fallback for `.docx` (or improve its XML parser for `w:tbl`, lists, hyperlinks, and embedded `word/media/*` raster images), rather than presenting it as full Word fidelity. Android WebView + `mammoth.js` + print-to-PDF is an optional middle ground for `.docx`, though it still loses headers/footers, page breaks, and `.doc` binary support. |
| **Offline vs. Server** | **Server required** for genuine layout/font/image/table/`.doc` fidelity (shipping LibreOfficeKit native `.so` binaries inside Android APK adds ~150–300 MB+ across ABIs and introduces heavy native build maintenance). |
| **Free for Intended Use** | **Yes.** LibreOffice is MPL-2.0 (free to self-host and commercialize with zero per-user or per-conversion fees). Gotenberg is MIT/Apache-2.0 (free Docker wrapper over LibreOffice + Chromium). Collabora CODE is MPL-2.0 free for development and self-hosted small deployments (with CODE support limits vs COOL enterprise licensing). |
| **Formatting Limitations** | Legacy `.doc` binary files, complex tables, footnotes, Track Changes, multi-column sections, embedded EMF/WMF graphics, and exact Windows font metrics (Calibri/Cambria) may shift pagination slightly without Microsoft fonts installed, though Carlito/Caladea reduce reflow drastically. Offline `.docx` XML parsing cannot render complex floating shapes, headers/footers, SmartArt, or `.doc` binaries. |
| **Security & File-Size Considerations** | **Critical Risks on Server:** LibreOffice XML/DOC parsers have historically experienced XXE, macro/external-link SSRF, and path traversal risks. **Mandatory mitigations:** run `soffice` inside an unprivileged non-root container with `--norestore --nofirststartwizard --nodefault --nolockcheck`, isolate per-job temp profile (`-env:UserInstallation=file:///tmp/lo-<uuid>`), disable external network access from the LibreOffice worker, strip/disable macro execution, enforce strict 25 MB input ceiling (`MAX_FILE_SIZE_BYTES`), enforce a 60s–90s timeout, and do NOT auto-upload local user files silently without explicit consent. |

---

### 4.4 `PPT / PPTX → PDF`

| Criterion | Evaluation |
| :--- | :--- |
| **Recommended Engine / Library** | **Primary (High Fidelity):** **Headless LibreOffice Impress (`soffice --headless --convert-to pdf`)** or **Collabora CODE (`POST /cool/convert-to/pdf`)**.<br>**Offline Lightweight Fallback:** Keep `LocalPdfService.convertPowerpointToPdfOnDevice` strictly as an offline "Text Outline to PDF" fallback with clear UI disclaimer, optionally enriched to read embedded `ppt/media/*` images where simple shapes reference them, while recognizing full DrawingML fidelity requires LibreOffice. |
| **Offline vs. Server** | **Server required** for real slide layouts, master themes, charts, tables, SmartArt, gradients, and legacy `.ppt` files. |
| **Free for Intended Use** | **Yes** (LibreOffice MPL-2.0; zero paid dependencies). |
| **Formatting Limitations** | Animations, transitions, and embedded audio/video cannot transfer into static PDF frames (only slide resting state exports). Complex SmartArt shadows/glows, WordArt, and custom corporate fonts may substitute slightly on Linux if fonts aren't installed. |
| **Security & File-Size Considerations** | Embedded high-res PNG/TIFF media and videos can inflate PPTX files past 25 MB and consume high RAM during Impress rendering (`mem_limit` >= 1.5–2 GB in Docker). Same sandboxed `soffice` user-profile isolation, disabled external resource fetching, size limits, and explicit user-triggered upload rules apply. |

---

### 4.5 `XLS / XLSX → PDF`

| Criterion | Evaluation |
| :--- | :--- |
| **Recommended Engine / Library** | **Primary (High Fidelity):** **Headless LibreOffice Calc (`soffice --headless --convert-to pdf`)** or **Collabora CODE (`POST /cool/convert-to/pdf`)**.<br>**Note on Existing Bug:** If backend Node `PdfAdvancedService.excelToPdf` remains as an emergency lightweight fallback when LibreOffice isn't deployed, remove its hardcoded 8-column and 22-character truncation and loop all sheets cleanly — or replace it outright with LibreOffice Calc. |
| **Offline vs. Server** | **Server required** for formulas, number/currency/date formatting, merged cells, conditional formatting, multi-sheet export, print areas, charts, and binary `.xls`. (Simple offline CSV/XLSX raw cell grid works offline, already partially present for `sheet1` and CSV in `DocumentConversionEngine`.) |
| **Free for Intended Use** | **Yes** (LibreOffice MPL-2.0). |
| **Formatting Limitations** | Wide tables split into horizontal continuation pages unless workbook print settings or Calc `FitToPagesX=1` PDF export filter options are configured. Volatile/external workbook links (`[Book2.xlsx]`) should be blocked and displayed as cached values rather than refreshed over network. Macro-backed Excel 4.0/VBA functions won't compute. |
| **Security & File-Size Considerations** | Spreadsheet formula DoS ("billion cells" sparse `XFD1048576` sheets) or bloated pivot caches can hang workers and produce 10,000+ blank PDF pages! **Mitigations:** pre-inspect sheet used-range / size before invoking LibreOffice, enforce `Calc` PDF export timeouts, disable external link updates, block CSV/formula injection when later exporting tabular data, and run inside an isolated non-root container with memory limits. |

---

### 4.6 `PDF → DOCX`

| Criterion | Evaluation |
| :--- | :--- |
| **Recommended Engine / Library** | **Born-Digital PDFs (Best Free Structural Reconstruction):** Python **`pdf2docx`** (MIT, built atop `PyMuPDF`) inside a Python conversion worker or `ai-service`, **OR** open-source MIT-only stack **`pdfplumber` + `python-docx`** (for clean text/tables without `PyMuPDF` AGPL dependency), **OR LibreOffice Writer (`writer_pdf_import`)**.<br>**Scanned / Image-Only PDFs (Mandatory OCR Path):** Check extracted character count per page first (reusing logic from `IntelligentOcrEngine.analyzeDocument` at `intelligent_ocr_engine.dart:52`). If scanned (`< 25` chars):<br>- **Offline Mobile:** `Printing.raster` → `google_mlkit_text_recognition` (already in `pubspec.yaml`!) → spatial line/block sorting → `DocxBuilder` / `archive` DOCX.<br>- **Server:** `pdftoppm` (already in `backend/Dockerfile`) → `tesseract-ocr` (already in `backend/Dockerfile`) → HOCR / TSV bounding-box layout reconstruction → `python-docx` / `docx`. |
| **Offline vs. Server** | **Hybrid:** Text-only + ML Kit scanned OCR → basic DOCX works **100% offline** in Flutter (and can be enhanced immediately with spatial paragraph/table clustering from `PdfTextExtractor.extractTextLines()`). Complex multi-column + embedded image + bordered-table reconstruction (`pdf2docx`) requires **Server**. |
| **Free for Intended Use** | **Important Licensing Nuance:**<br>- `pdf2docx` is MIT, `python-docx` is MIT, `pdfplumber` is MIT, `tesseract-ocr` is Apache-2.0, `LibreOffice` is MPL-2.0, `google_mlkit_text_recognition` is Google APIs ToS / free on-device APK SDK.<br>- However, `pdf2docx` depends on **`PyMuPDF`**, which is licensed under **AGPL-3.0** (`pymupdf==2.1` is already listed in `ai-service/requirements.txt`). If the backend/AI service distributes or operates strictly as a closed-source network SaaS over AGPL-3.0 without purchasing an Artifex commercial license, **AGPL-3.0 triggers network source-disclosure obligations**. Pure permissive alternatives (`pdfplumber` + `pypdfium2` Apache-2.0/BSD + `python-docx` MIT + `tesseract` Apache-2.0, or `LibreOffice` MPL-2.0) avoid AGPL-3.0 completely! |
| **Formatting Limitations** | **High reconstruction risk:** PDF stores glyphs and vector lines rather than paragraphs, columns, headers, or margins. Expect: multi-column newsletters merging across columns unless bounding-box XY-cut segmentation is used; custom mathematical/diagram glyphs garbling; text boxes instead of true flowing paragraphs in strict layout mode; and inaccurate OCR on skewed/low-DPI scans (< 150 DPI), handwriting, or tables without visible borders. |
| **Security & File-Size Considerations** | Zip-bomb / deeply nested PDF object decompression exhaustion (cap page count e.g. `<= 100` pages per job or paginate in worker), strip/sanitize XML control characters (`_xmlEscape`, plus filter invalid XML 1.0 chars `0x00–0x08, 0x0B–0x0C, 0x0E–0x1F`) so Word doesn't reject generated `word/document.xml` as corrupt. Also enforce strict temp file cleanup so sensitive PDFs don't linger on server disks. |

---

### 4.7 `PDF → PPTX`

| Criterion | Evaluation |
| :--- | :--- |
| **Recommended Engine / Library** | **Two Complementary Modes (leveraging `ConversionMode` already in `pdf_conversion_api_service.dart`):**<br>1. **`layoutPreserving` Mode (100% Free & Offline):** Native `Printing.raster` → PNG/JPEG slide images embedded full-bleed onto 16:9 / matching aspect-ratio slides in OOXML `.pptx` via `archive` (matching exact PDF page aspect ratio `cx`/`cy` dynamically rather than always forcing 16:9!) + extracted PDF text/OCR stored cleanly in slide notes (`ppt/notesSlides/`) for searchability.<br>2. **`editableContent` Mode (Server / Hybrid):** **`python-pptx`** (MIT) + layout extractor (`pypdfium2`/`pdfplumber` + `tesseract-ocr` for scanned pages) OR LibreOffice `impress_pdf_import` → `--convert-to pptx` (MPL-2.0) grouping spatial text blocks into editable PowerPoint shapes + extracted raster images (`pdfimages`). |
| **Offline vs. Server** | **Mode 1 (Visual Slide Deck):** **100% Offline** in Flutter cleanly! **Mode 2 (Editable Text/Image Shapes):** Best on **Server** (LibreOffice / Python `python-pptx`), with clean offline text-box outline fallback when network is absent. |
| **Free for Intended Use** | **Yes:** `printing` (MIT), `archive` (MIT), `python-pptx` (MIT), `pdfplumber` (MIT), `pypdfium2` (Apache-2.0/BSD), `LibreOffice` (MPL-2.0), `tesseract-ocr` (Apache-2.0). Avoids proprietary SDK costs completely. |
| **Formatting Limitations** | Existing Flutter/Backend `pdfToPowerpoint` silently truncates every page after 7 lines (`lines.sublist(1, clamp(1, 8))`) and skips embedded slide images completely. Mode 1 (Raster Slide) eliminates visual loss entirely at the cost of non-editable slide graphics; Mode 2 (Editable Shapes) loses complex vector illustrations, custom gradients, embedded fonts, and SmartArt, and requires OCR on scanned slide decks. |
| **Security & File-Size Considerations** | Embedding 100 high-DPI slide PNGs into a single `.pptx` ZIP can exceed 50–100 MB cleanly; cap slide rasterization DPI (e.g., 150 DPI JPEG at quality 85 for slides) and check `LocalStorageService.checkCanFitOperation(...)` before writing to managed storage. |

---

## 5. Compatibility with Existing Managed Document Storage (`vault_documents/`)

Audited files: `mobile/lib/core/storage/local_storage_service.dart`, `mobile/lib/features/documents/providers/document_provider.dart`, `mobile/lib/core/services/external_document_import_service.dart`, `mobile/lib/core/constants/file_type_registry.dart`.

### What Already Works Well
- `LocalPdfService.getLocalVaultDirectory([userId])` (`local_pdf_service.dart:619-620`) delegates directly to `LocalStorageService.getLocalVaultDirectory(userId)`, which writes cleanly into user-isolated managed storage: `ApplicationDocumentsDirectory/vault_documents/{userId}`.
- `LocalStorageService` already provides:
  - `checkCanFitOperation(...)` enforcing the 100 MB local vault quota (`L139-157`).
  - `calculateSha256(File)` (`L267`) for integrity verification.
- `DocumentProvider.addDocument(DocumentModel)` (`document_provider.dart:672`) inserts into provider state, attaches `_currentUserId`, persists metadata JSON, refreshes storage metrics, and notifies listeners cleanly.
- `ExternalPdfIntentService.instance.openFileInTab(...)` and `UniversalDocumentOpener` already open `.pdf`, `.docx`/`.doc`, and `.jpg`/`.png`/`.webp` outputs directly from `vault_documents/`.

### Critical Managed-Storage Gaps That Phase 6 Must Address
1. **Silent Overwrite on Filename Collisions:**
   - Currently, `PdfConversionApiService.convertPdfToWord` (`L66`), `wordToPdf` (`L404`), `convertWordToPdfOnDevice` (`local_pdf_service.dart`), `convertPowerpointToPdfOnDevice` (`L4272`), and `LocalPdfService.jpgToPdf` (`L1865`) write directly to `${vaultDir.path}/$title.<ext>` without checking `File(...).existsSync()`. Converting the same file twice or converting `Report.docx → Report.pdf` when `Report.pdf` already exists **silently overwrites user files on disk**!
   - **Fix needed:** Use a shared collision-safe filename allocator (e.g., `Report (Converted).pdf`, `Report (Converted 2).pdf`, reusing `ExternalDocumentImportService`'s collision pattern) before writing any converted output.
2. **Missing Pre-Flight Quota Check & SHA-256 Metadata:**
   - Current conversion screens skip `LocalStorageService.checkCanFitOperation(...)` and create `DocumentModel` entries with `checksum: null`. Pre-checking estimated size (`estimateOutputSizeBytes`) and storing `sha256` ensures full parity with Phase 4 managed storage guarantees.
3. **Orphaned Multi-Image Files (`PDF → JPG/PNG`):**
   - `PdfToJpgScreen` (`pdf_to_jpg_screen.dart:165-195`) writes N individual page image files AND a `.zip` file into `vault_documents/`, then **only registers `primaryFile` (`res.zipFile`) in `DocumentProvider`**, leaving orphaned unregistered `.jpg`/`.png` files consuming hidden space inside `vault_documents/{userId}`! (`PdfToPngScreen` registers every file, or deletes temps).
   - **Fix needed:** Either register all extracted images inside a tracked subfolder (`vault_documents/{userId}/exports/<batch>/`) or delete intermediate raw page files cleanly after ZIP creation when the user chooses "ZIP Archive Only".
4. **`SyncStatus.cloudOnly` Source Documents:**
   - Documents present in `DocumentProvider` as `cloudOnly` have `storagePath == null`. Conversion UI must detect `doc.syncStatus == SyncStatus.cloudOnly` and prompt the user to download locally first (`DocumentProvider.downloadToDevice`) before running offline conversions.
5. **Original File Preservation & Automatic Upload Restriction:**
   - Every conversion must preserve the source document untouched in `vault_documents/` and save the converted output as a **new derived `DocumentModel`**.
   - Local documents must **never** be automatically uploaded to `/api/pdf/*` without explicit user consent (fix `PdfConversionApiService`'s silent upload-first `try/catch`).

---

## 6. Proposed Non-Disruptive Flutter UI Integration

Instead of redesigning `DocumentsScreen`, `PdfToolsScreen`, or existing viewers, integrate file conversion via **minimal contextual triggers** that reuse and pass `initialFile` into upgraded existing screens:

1. **In-Library Trigger — `DocumentDetailSheet` (`mobile/lib/features/documents/widgets/document_detail_sheet.dart`):**
   - Add one compact `ListTile` (`Icons.transform_rounded` / **"Convert Document"**) inside the existing Common Actions section (`L772+`), dynamically offering valid target formats based on `FileTypeRegistry` / extension:
     - If `.pdf` → *"Convert to JPG"*, *"Convert to PNG"*, *"Convert to Word (DOCX)"*, *"Convert to PowerPoint (PPTX)"* (and existing *"Extract Text (OCR)"*).
     - If `.docx` / `.doc` → *"Convert to PDF"*.
     - If `.xlsx` / `.xls` → *"Convert to PDF"*.
     - If `.pptx` / `.ppt` → *"Convert to PDF"*.
     - If `.jpg` / `.jpeg` / `.png` / `.webp` → *"Convert to PDF"*.
   - Selecting a target navigates directly to the corresponding existing conversion screen (`WordToPdfScreen`, `ExcelToPdfScreen`, `PowerpointToPdfScreen`, `JpgToPdfScreen` / `ImageToPdfScreen`, `PdfToJpgScreen`, `PdfToPngScreen`, `PdfToWordScreen`, `PdfToPowerpointScreen`) pre-populated with `initialFile` and `initialFileName` (no re-picking needed!).
2. **Inside Active Document Previews / Tabs (Minimal Overflow Menu Additions):**
   - `WordPreviewScreen` (`mobile/lib/features/preview/screens/word_preview_screen.dart:189`): Add one `PopupMenuItem(value: 'convert_pdf', ...)` inside the existing 3-dot `PopupMenuButton` → pushes `WordToPdfScreen(initialFile: _file, initialFileName: title)`.
   - `MultiPdfViewerScreen` / `EditPdfScreen` overflow menu or `InAppImageViewerScreen` (`universal_document_opener.dart:318`): Add a subtle icon/menu item (`Convert to PDF` for image preview; `Export / Convert` sheet for active PDF tab).
3. **Unified Vault Picker Option on Existing Conversion Screens:**
   - Ensure all 8 conversion screens (`WordToPdfScreen`, `ExcelToPdfScreen`, `PowerpointToPdfScreen`, `PdfToJpgScreen`, `PdfToPngScreen`, `PdfToWordScreen`, `PdfToPowerpointScreen`, `JpgToPdfScreen` / `ImageToPdfScreen`) offer **"Pick from Vertex Docs Vault"** alongside device `FilePicker` (only `PdfToPngScreen` and a few tools offer vault picking today).
4. **Explicit Offline vs. Cloud Processing Clarity (No Silent Uploads):**
   - On Office ↔ PDF and `PDF → DOCX/PPTX` screens, replace silent upload-with-fallback with an explicit badge/selector:
     - **"Offline on Device"** (Private, Free — shows honest accuracy note when converting Office ↔ PDF offline).
     - **"Cloud High-Fidelity"** (Explicit user opt-in upload; gated cleanly on network & subscription/server engine availability, showing 25 MB limit and exact behavior).
5. **Post-Conversion Flow:**
   - Reuse existing `PdfSuccessResultSheet` / `UniversalOperationSuccessScreen` with *"Open Document"* (routes through `UniversalDocumentOpener` into `MultiPdfViewerScreen` / `WordPreviewScreen` / `PngGalleryViewerScreen`), *"Share"*, and guaranteed registration in `DocumentProvider`.

---

## 7. Required Backend & AI Service Changes (If Cloud High-Fidelity Is Enabled)

Currently, `backend/Dockerfile` runs Node 20 Alpine + `poppler-utils` + `tesseract-ocr` without LibreOffice or Python conversion workers, and `/api/pdf/*` routes block Free users via `requireCloudAccess`. If JM Vertex Docs enables high-fidelity cloud conversions cleanly at ₹0 licensing cost:

1. **Immediate Zero-Cost Fix in Existing Backend (`backend/src/services/pdf-advanced.service.ts`):**
   - Rewrite `PdfAdvancedService.pdfToJpg` (L1003) to invoke **`pdftoppm`** (already installed via `poppler-utils` in `backend/Dockerfile`) using `child_process.execFile` (never `exec`), per-request temp dir cleanup in `finally`, page-count cap, and optional `asZip`, returning genuine JPEG/PNG images.
   - Allow `.webp` in `upload.middleware.ts` & add WebP decoding if image-to-PDF stays on backend.
   - Fix `PdfConversionApiService` (`mobile/`) client mismatch: remove calls to non-existent `POST /pdf/conversion-jobs` (or implement real async job routes matching `PdfAiController`'s job pattern if > 8 MB uploads are ever enabled).
2. **LibreOffice Conversion Engine for Office → PDF (`DOC/DOCX`, `PPT/PPTX`, `XLS/XLSX → PDF`):**
   - Add headless **LibreOffice** (`libreoffice` + `fonts-liberation`, `fonts-crosextra-carlito`, `fonts-crosextra-caladea`, `fonts-noto-core`) either:
     - **Option A (Simplest for Render Docker):** Add `libreoffice-writer`, `libreoffice-calc`, `libreoffice-impress`, and font packages to `backend/Dockerfile` *(verify Render RAM tier: 512 MB Starter instances can OOM on heavy XLSX/PPTX unless concurrency is serialized with a semaphore `concurrency = 1` and swap/RAM >= 1–2 GB!)*; OR
     - **Option B (Recommended Architecture — Decoupled Sidecar / Local CODE):** Route backend Office → PDF calls to a dedicated internal LibreOffice/Gotenberg container (`POST /forms/libreoffice/convert`) or Collabora CODE (`POST /cool/convert-to/pdf`, reusing `dev-office/collabora/docker-compose.yml` for local testing).
   - Remove the 8-column / 22-character truncation in Node `PdfAdvancedService.excelToPdf` or retire Node-only mock Office renderers whenever LibreOffice is configured.
3. **High-Fidelity `PDF → DOCX / PPTX` & Scanned OCR Worker (`ai-service/` or Dedicated Python Worker):**
   - `ai-service` (`FastAPI`) already runs Python 3.12 cleanly with `uvicorn`. Add internal authenticated endpoints (guarded by `X-Internal-Service-Token`, invoked only by Node backend):
     - `POST /convert/pdf-to-docx` using permissive MIT/Apache stack **`pdfplumber` + `pypdfium2` + `python-docx` + `tesseract-ocr`** *(or `pdf2docx` ONLY if `PyMuPDF`'s AGPL-3.0 licensing obligation is explicitly reviewed and accepted)*, running automatic page-level OCR fallback for scanned pages.
     - `POST /convert/pdf-to-pptx` using **`python-pptx` + `pypdfium2` + `pdfplumber` + `tesseract-ocr`** supporting both `layout-preserving` (slide raster + speaker notes) and `editable-content` (text blocks + extracted images).
4. **Access & Privacy Policy Alignment:**
   - Decide whether `/api/pdf/word-to-pdf` etc. remain gated behind `requireCloudAccess` (paid storage tier) while `/api/pdf/*` local equivalents handle free users on-device, OR create dedicated rate-limited conversion endpoints that convert-and-stream outputs directly to mobile without permanently persisting private documents in Cloud Vault (`DocumentService.saveBufferAsDocument`) unless the user taps Cloud Save.

---

## 8. Risks & Mitigation Matrix

| Risk | Severity | Impact | Mitigation |
| :--- | :--- | :--- | :--- |
| **APK Size Bloat & Native Build Breakage** | **High** | Bundling LibreOffice/Poppler native `.so` C++ binaries inside Android APK adds 150–350 MB. | Keep heavy Office rendering (`DOC/PPT/XLS → PDF`) & deep `pdf2docx` server-side; use already-bundled Android `Printing.raster` (`PdfRenderer`) + pure-Dart `image` + `google_mlkit_text_recognition` on mobile (0 KB APK bloat). |
| **OOM Crashes on Android (Large PDFs / 50 MP Photos)** | **High** | Decoding multiple camera images or high-DPI 100-page PDFs exhausts mobile heap (~256–512 MB). | Stream page-by-page (`await for` / sequential loop), force downscale on images > 2400 px, cap PDF raster DPI at 300 with max pixel bounds, run encoding in Dart `Isolate`. |
| **Vault Overwrites & Quota Exhaustion** | **High** | Existing converters overwrite `$title.<ext>` and ignore the 100 MB vault limit or orphan multi-page PNG/JPG exports. | Introduce shared collision-safe naming (`FileUtils` helper), pre-flight `LocalStorageService.checkCanFitOperation(...)`, SHA-256 hashing, and tracked export cleanup. |
| **LibreOffice Security / Formula / SSRF Exposure** | **High** | Malformed DOCX/XLSX/PPTX files can trigger XXE, external HTTP fetches, macro prompts, or Calc million-row hangs. | Run LibreOffice unprivileged (`--norestore --nodefault`), isolated per-job user installation dir, outbound network blocked, timeouts (60s), and 25 MB upload limit. |
| **AGPL-3.0 License Contamination (`PyMuPDF` / `pdf2docx`)** | **Medium** | `PyMuPDF` (`ai-service/requirements.txt`) is AGPL-3.0; running closed-source network conversion triggers AGPL source disclosure requirements unless commercially licensed. | Prefer MIT/Apache-2.0 stack (`pypdfium2` Apache-2.0 + `pdfplumber` MIT + `python-docx` / `python-pptx` MIT + `tesseract` Apache-2.0) and MPL-2.0 LibreOffice, or explicitly obtain Artifex license / comply with AGPL. |
| **Syncfusion Community License Compliance** | **Medium** | `syncfusion_flutter_pdf` requires validating eligibility under Syncfusion's Community License thresholds in production releases. | Evaluate progressively standardizing pure offline PDF creation (`JPG/PNG/WEBP → PDF`) on `pdf: ^3.13.1` (Apache-2.0, already installed in `pubspec.yaml`), keeping Apache/MIT core clean. |
| **Silent Cloud Uploads Violating User Privacy** | **Medium** | `PdfConversionApiService` silently uploads local docs when online. | Remove silent online-first fallback; convert locally by default for offline tools and require explicit user opt-in before sending any file to the server. |
| **Render Free/Starter Container RAM Limits** | **Medium** | Running LibreOffice inside a 512 MB Render Node instance crashes container with OOM (`SIGKILL`). | Serialize conversions (`max 1 concurrent`), enforce 25 MB max file / page cap, or offload heavy Office worker to Docker host / VPS with ≥ 2 GB RAM (`dev-office/collabora` already sets `mem_limit: 2g`). |

---

## 9. Recommended Phased Implementation Order

### Phase 6B — High-Impact Offline Fixes, Storage Safety & Privacy Alignment (Mobile Only, Quick Win)
**Goal:** Make `JPG/PNG/WEBP → PDF`, `PDF → JPG/PNG`, and Visual `PDF → PPTX` 100% genuine, offline, crash-free, and safe with managed storage.
1. **Fix `LocalPdfService.pdfToJpg` & `PdfToJpgScreen`:** Replace fake magic-byte header concatenation with real `Printing.raster` + `image` (`img.encodeJpg(quality: ...)` / `img.encodePng`) running sequentially per page in a worker isolate; remove orphaned intermediate files when exporting ZIP-only.
2. **Fix `JPG/PNG/WEBP → PDF` (`JpgToPdfScreen`, `ImageToPdfScreen`, `LocalPdfService.jpgToPdf`):** Add universal pre-decoding with `package:image` (`img.decodeImage` + `img.bakeOrientation` + large-photo downscaling) so `.webp` works reliably and `fit` (`contain` / `cover` / `original`) is honored accurately. Consider consolidating duplicate `JpgToPdfScreen` and `ImageToPdfScreen` under shared conversion logic while preserving routes.
3. **Add Visual Slide Mode (`layoutPreserving`) to `LocalPdfService.convertPdfToPowerpointOnDevice`:** Rasterize each PDF page via `Printing.raster`, embed onto aspect-matched `.pptx` slides via `archive`, attach extracted text/OCR to slide notes, and remove the 7-line truncation bug on text mode.
4. **Harden Managed Storage & Remove Silent Uploads:** Create a shared `VaultOutputHelper` providing collision-safe filenames, pre-flight `LocalStorageService.checkCanFitOperation(...)`, SHA-256 calculation, and clean `DocumentProvider.addDocument`. Ensure `PdfConversionApiService` never uploads local documents without explicit opt-in.
5. **Non-Disruptive UI Triggers:** Add *"Convert Document"* action to `DocumentDetailSheet`, *"Convert to PDF"* to `WordPreviewScreen` overflow menu, and *"Pick from Vault"* button to conversion screens.

### Phase 6C — Backend Poppler PDF→Image & High-Fidelity Office → PDF (`DOC/DOCX`, `PPT/PPTX`, `XLS/XLSX → PDF`)
**Goal:** Upgrade Office → PDF fidelity from text-only approximations to true visual document rendering using free open-source tools.
1. **Wire existing `pdftoppm` (`poppler-utils`)** into `PdfAdvancedService.pdfToJpg` (`execFile` + sandboxed temp dir) so backend cloud conversion also generates valid JPG/PNG pages.
2. **Integrate Headless LibreOffice / Collabora CODE (`/cool/convert-to/pdf`):**
   - For local dev/staging: wire backend `wordToPdf`, `powerpointToPdf`, and `excelToPdf` behind a configurable `OFFICE_CONVERTER_URL` (supporting Collabora CODE `/cool/convert-to/pdf` or Gotenberg) or local `soffice` subprocess with metric-compatible fonts.
   - Expose explicit `"Cloud High-Fidelity"` vs `"Offline Quick Text Export"` toggle in Flutter Office→PDF screens with transparent formatting disclaimers and 25 MB checks.

### Phase 6D — Editable `PDF → DOCX`, Editable `PDF → PPTX` & Scanned OCR Pipeline
**Goal:** Deliver high-accuracy editable reconstruction for both born-digital and scanned PDFs.
1. **Offline Scanned PDF → DOCX Upgrade:** Reuse `IntelligentOcrEngine` (`Printing.raster` + `google_mlkit_text_recognition`) as automatic per-page fallback inside `LocalPdfService.convertPdfToWordOnDevice` whenever `PdfTextExtractor` detects `< 25` chars on a page (replacing the current hardcoded `[Scanned / Image Page]` placeholder string!).
2. **Server Reconstruction Service:** Add authenticated internal `/convert/pdf-to-docx` and `/convert/pdf-to-pptx` endpoints (MIT/Apache stack: `pypdfium2` + `pdfplumber` + `python-docx` + `python-pptx` + `tesseract-ocr`, or LibreOffice `writer_pdf_import`) and align async large-file job routing between Flutter and Node backend.

---

## 10. Prospective Files Requiring Modification (Future Implementation Reference)

*(No files below have been modified during this Phase 6A analysis.)*

### Mobile (`mobile/`)
- **Core Conversion Services & Storage Safety:**
  - `mobile/lib/features/pdf_tools/services/local_pdf_service.dart` — Replace fake `pdfToJpg`, add WebP decoding + fix `fit` in `jpgToPdf`, upgrade `convertPdfToPowerpointOnDevice` (visual slide mode + remove 7-line cap), add ML Kit OCR fallback to `convertPdfToWordOnDevice`, apply collision-safe vault naming & quota checks.
  - `mobile/lib/features/pdf_tools/services/extraction_format_engine.dart` — Share fast sequential `Printing.raster` helper cleanly with JPG & PPTX exporters.
  - `mobile/lib/features/pdf_tools/services/pdf_conversion_api_service.dart` — Gate server uploads behind explicit opt-in consent (`allowCloudUpload`), fix `/pdf/conversion-jobs` route mismatch, add collision-safe saving + SHA-256 metadata.
  - `mobile/lib/core/storage/local_storage_service.dart` — Extract shared unique-filename & post-conversion `DocumentModel` factory helper (`createDerivedVaultDocument`) for consistent SHA-256 + collision-safe writes inside `vault_documents/{userId}`.
- **UI & Non-Disruptive Entry Points:**
  - `mobile/lib/features/documents/widgets/document_detail_sheet.dart` — Add contextual *"Convert Document"* action per file extension.
  - `mobile/lib/features/preview/screens/word_preview_screen.dart` — Add *"Convert to PDF"* item in 3-dot `PopupMenuButton`.
  - `mobile/lib/core/navigation/universal_document_opener.dart` — Add *"Convert to PDF"* action in `InAppImageViewerScreen`.
  - `mobile/lib/features/pdf_tools/screens/image_to_pdf_screen.dart` — Pre-decode WebP/all images via `package:image` before `pw.MemoryImage`.
  - `mobile/lib/features/pdf_tools/screens/jpg_to_pdf_screen.dart` — Enable `'webp'` in picker & pass vault picker support.
  - `mobile/lib/features/pdf_tools/screens/pdf_to_jpg_screen.dart` — Fix ZIP/orphan registration behavior & expose DPI + real JPG/PNG preview.
  - `mobile/lib/features/pdf_tools/screens/word_to_pdf_screen.dart`, `excel_to_pdf_screen.dart`, `powerpoint_to_pdf_screen.dart`, `pdf_to_word_screen.dart`, `pdf_to_powerpoint_screen.dart` — Add "Pick from Vault", explicit Offline vs. Cloud Fidelity toggle, and offline limitation banners.

### Backend (`backend/`)
- `backend/src/services/pdf-advanced.service.ts` — Fix `pdfToJpg` using `pdftoppm` (`execFile`), remove 8-col/22-char Excel truncation, integrate LibreOffice / Collabora CODE conversion runner (`OFFICE_CONVERTER_URL` or `soffice`).
- `backend/src/services/pdf-conversion-worker.service.ts` *(prospective new service)* — Sandboxed LibreOffice / CODE / AI-service conversion client with semaphore concurrency guard, timeouts, and temp cleanup.
- `backend/src/middlewares/upload.middleware.ts` — Add `.webp` support if image-to-PDF routes accept WebP on backend.
- `backend/src/routes/pdf.routes.ts` & `backend/src/controllers/pdf.controller.ts` — Decide direct stream vs auto-Cloud-Vault save policy and align any async conversion job status endpoints (`POST /conversion-jobs`, `GET /conversion-jobs/:id`) + conversion-tier access policy.
- `backend/Dockerfile` & `backend/src/config/environment.ts` — Add `OFFICE_CONVERTER_URL` env var; optionally install headless LibreOffice + metric fonts when scaling container memory.

### AI Service (`ai-service/`) *(Only in Phase 6D)*
- `ai-service/requirements.txt` — Add permissive MIT/Apache packages (`python-docx`, `python-pptx`, `pdfplumber`, `pypdfium2`, `Pillow`) alongside `tesseract` integration.
- `ai-service/app/api/convert.py` *(prospective new router)* & `ai-service/app/main.py` — Authenticated internal endpoints for layout-aware `PDF → DOCX` / `PDF → PPTX` + scanned OCR fallback.
