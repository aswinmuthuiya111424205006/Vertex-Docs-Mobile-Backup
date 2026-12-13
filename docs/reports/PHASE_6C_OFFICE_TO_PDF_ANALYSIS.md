# Phase 6C — Office Documents to PDF Conversion Analysis

**Repository:** `C:\Users\aswin\AndroidStudioProjects\Vertex-Docs-Mobile-App-Development`  
**Scope:** Analysis & architecture plan only (zero source files edited, zero packages/services installed, no Docker required, zero production/branch modifications)  
**Target Conversions Evaluated:**
1. `DOC / DOCX -> PDF`
2. `XLS / XLSX -> PDF`
3. `PPT / PPTX -> PDF`

**Prerequisites Reviewed:**
- `docs/reports/PHASE_6A_FILE_CONVERSION_ANALYSIS.md`
- `docs/reports/PHASE_6B_OFFLINE_CONVERSION_IMPLEMENTATION_REPORT.md`

---

## 1. Go / No-Go Executive Verdict

| Decision Area | Recommendation | Summary Rationale |
| :--- | :--- | :--- |
| **Co-locating LibreOffice inside existing Render Free (512 MB RAM) Node backend** | **NO-GO** | `backend/Dockerfile` (`node:20-alpine`) lacks LibreOffice; Render's free web service has a strict **512 MB RAM** limit, sleeps on inactivity, and Express enforces a global `60s` `requestTimeout`. LibreOffice + Node/Prisma will hit `OOMKilled (SIGKILL)` on realistic XLSX/PPTX inputs. |
| **Pure-Dart / Node XML parsers as a high-fidelity solution** | **NO-GO** | Existing Flutter `LocalPdfService` (`archive` + `xml` + `syncfusion_flutter_pdf`) and backend `PdfAdvancedService` (`mammoth` / `xlsx` / `JSZip` + `pdf-lib`) strip images, charts, headers/footers, slide themes, formulas layout, and fail on binary `.doc` / `.ppt` files. |
| **Decoupled Dockerless LibreOffice Headless Worker (`systemd` Linux host >= 2 GB RAM / native `soffice` in dev) + Explicit Consent + Honest Offline Text Fallback** | **GO (Conditional)** | Achieves genuine layout fidelity across `DOC/DOCX`, `XLS/XLSX`, and `PPT/PPTX` at **Rs. 0 / $0 software license cost** without requiring Docker, while preserving Phase 1–6B behavior and keeping user documents local unless explicitly consented. |

**Condition for Go:** Provision a standalone non-Docker Linux worker environment with at least **1.5–2 GB RAM** (for example, an Oracle Cloud Always Free VM or dedicated Linux VPS managed via `systemd` running `libreoffice` + FastAPI/Node over TLS + `X-Internal-Secret`), plus mandatory ZIP-bomb, process-isolation, timeout, and consent safeguards defined in Sections 4–6.

---

## 2. Task 1 — Existing Implementation Audit

### 2.1 Flutter Mobile App (`mobile/`)

| Component | File & Observed Symbols | Current Behavior & Confirmed Gaps |
| :--- | :--- | :--- |
| **Word -> PDF Screen** | `mobile/lib/features/pdf_tools/screens/word_to_pdf_screen.dart` | Supports `initialFile` / `initialFileName`; picker restricts to `['docx', 'doc']` (device `FilePicker` only, no Vault picker). Displays a misleading **`"100% On-Device"`** badge and **`"Full formatting preservation with on-device rendering"`** copy. Calls `PdfConversionApiService.convertWordToPdf` (which defaults to `allowCloudUpload: false`, forcing offline fallback). Calls `DocumentProvider.addDocument(...)` without `await`. |
| **Excel -> PDF Screen** | `mobile/lib/features/pdf_tools/screens/excel_to_pdf_screen.dart` (`L34`, `L95-99`, `L382`) | Supports `initialFile` / `initialFileName`; picker restricts to `['xlsx', 'xls']` (no Vault picker). Exposes UI controls for `_orientation` (`portrait`/`landscape`) and `bool _fitToPage = true` (`L34`, `SwitchListTile` at `L366-385`), **but `_fitToPage` is never passed to `PdfConversionApiService.convertExcelToPdf` or `LocalPdfService.convertExcelToPdfOnDevice`**. Calls `addDocument` without `await`. |
| **PowerPoint -> PDF Screen** | `mobile/lib/features/pdf_tools/screens/powerpoint_to_pdf_screen.dart` | Supports `initialFile` / `initialFileName`; picker restricts to `['pptx', 'ppt']` (no Vault picker). Calls `PdfConversionApiService.convertPowerpointToPdf` and `addDocument` without `await`. |
| **API Client (`PdfConversionApiService`)** | `mobile/lib/features/pdf_tools/services/pdf_conversion_api_service.dart` | Phase 6B hardened `convertWordToPdf`, `convertExcelToPdf`, and `convertPowerpointToPdf` to default `allowCloudUpload = false`. When `allowCloudUpload == true`, enforces **25 MB max file size**, POSTs multipart to `/pdf/word-to-pdf`, `/pdf/excel-to-pdf`, `/pdf/powerpoint-to-pdf`, then downloads from `/documents/$docId/download` and writes locally via `LocalStorageService.writeBytesToManagedVault` (collision-safe + quota-checked + SHA-256). |
| **On-Device Word Converter** | `mobile/lib/features/pdf_tools/services/local_pdf_service.dart` (`convertWordToPdfOnDevice`, `L4985-5095`) | Parses `word/document.xml` `<w:p>` and `<w:tbl>` elements via `archive` + `xml`. **Critical defects:** (1) All `<w:tbl>` tables are rendered in a separate loop *after* all text paragraphs, scrambling document reading order; (2) Drops headers/footers, images (`word/media/*`), floating objects, fonts, lists/styles formatting; (3) Fails/scrambles legacy binary `.doc` files via raw UTF-8/ASCII fallback; (4) Writes directly to `${vaultDir.path}/${title}_$timestamp.pdf` bypassing `LocalStorageService.writeBytesToManagedVault` (no pre-flight quota check, no atomic temp write, no SHA-256 checksum). |
| **On-Device Excel Converter** | `mobile/lib/features/pdf_tools/services/local_pdf_service.dart` (`convertExcelToPdfOnDevice`, `L5255-5339`) | Reads **only `xl/worksheets/sheet1.xml`**, silently dropping all additional worksheets (`sheet2.xml`, etc.). Ignores shared/styled number formats, charts, merged cells, formulas beyond cached XML text, print areas, and `_fitToPage`. Skips/fails legacy binary `.xls` (non-ZIP). Bypasses `LocalStorageService.writeBytesToManagedVault` (no quota check or SHA-256). |
| **On-Device PPT Converter** | `mobile/lib/features/pdf_tools/services/local_pdf_service.dart` (`convertPowerpointToPdfOnDevice`, `L5340-5543`) | Scrapes `<a:p>`/`<a:t>` text runs from `ppt/slides/slide*.xml` onto generic synthetic dark/purple-accented landscape cards. Drops master themes, images (`ppt/media/*`), shapes, SmartArt, charts, tables, and legacy binary `.ppt`. Bypasses `LocalStorageService.writeBytesToManagedVault`. |
| **Vault Picker & Contextual UI** | `mobile/lib/features/pdf_tools/widgets/local_vault_pdf_picker_modal.dart`, `document_detail_sheet.dart`, `word_preview_screen.dart` | `LocalVaultPdfPickerModal` hardcodes `if (!doc.isPdf) return false` (`L64`), preventing selection of stored `.docx`/`.xlsx`/`.pptx` files. `DocumentDetailSheet` and `WordPreviewScreen` overflow menu (`L211-242`) currently expose `"Edit in Word-Style Editor"` / `"Edit in Collabora (CODE)"` / `"Open with another app"`, with no contextual `"Convert to PDF"` trigger. |

### 2.2 Backend (`backend/`) & AI Service (`ai-service/`)

| Component | File & Observed Symbols | Current Behavior & Confirmed Gaps |
| :--- | :--- | :--- |
| **PDF Routes & Access Gates** | `backend/src/routes/pdf.routes.ts` (`L29-30`, `L118-136`), `backend/src/app.ts` (`L40`, `L115`) | Exposes `POST /api/pdf/word-to-pdf`, `POST /api/pdf/powerpoint-to-pdf`, and `POST /api/pdf/excel-to-pdf` with `documentUpload.single("file")`. Globally applies: (1) `requestTimeout(60000)` (`backend/src/middlewares/timeout.middleware.ts`), returning HTTP `504 GatewayTimeout` after 60s; (2) `conversionRateLimiter` (`15 * 60 * 1000` ms window, max `200` requests for `ACTIVE` subscribers / `40` for free users in `backend/src/middlewares/rate-limiter.ts:331-343`); (3) `authenticateToken`; (4) **`requireCloudAccess`** (`backend/src/middlewares/subscription.middleware.ts:25-87`), which blocks `FREE`/`INACTIVE` users with HTTP `403 SUBSCRIPTION_REQUIRED` and blocks `EXPIRED`/`CANCELLED` `POST` calls with HTTP `403 SUBSCRIPTION_EXPIRED`. |
| **Upload Limits & Temp Handling** | `backend/src/middlewares/upload.middleware.ts` (`L50-90`) | `allowedExtensions` includes `.docx`, `.doc`, `.pptx`, `.ppt`, `.xlsx`, `.xls`. Enforces `MAX_FILE_SIZE_BYTES = 26214400` (**25 MB**). Writes multipart temp files to `${STORAGE_LOCAL_PATH}/temp`. |
| **PDF Controller Save-Back Behavior** | `backend/src/controllers/pdf.controller.ts` (`wordToPdf`, `powerpointToPdf`, `excelToPdf`, `L580-680`), `backend/src/services/document.service.ts` | Resolves buffer from upload or `documentId`, invokes `PdfAdvancedService.*`, and **unconditionally saves output permanently to Cloud Vault** via `DocumentService.saveBufferAsDocument(req.user.id, ...)`, consuming the user's cloud quota (`user.storageUsedBytes + fileSizeBytes > user.storageQuotaBytes` -> `QuotaExceeded`). Calls `cleanupFiles(req.file)` in `finally`. |
| **Backend Office Converters** | `backend/src/services/pdf-advanced.service.ts` (`L441-865`) | **Word (`L441-575`):** `mammoth.extractRawText({ buffer })` -> plain `StandardFonts.Helvetica` / `HelveticaBold` text on `pdf-lib` A4 pages (drops images, tables, styles, headers/footers; falls back on error to printable-ASCII extraction, mangling binary `.doc`).<br>**PowerPoint (`L571-715`):** `JSZip` + regex `<a:t[^>]*>(.*?)</a:t>` drawn on fixed `960x540` dark cards; binary `.ppt` fails/renders blank summary slide.<br>**Excel (`L716-865`):** `xlsx.read` + `sheet_to_json({ header: 1 })`, hardcoded `Math.min(8, maxCols)` column cap and **22-character cell truncation** (`substring(0, 20) + "..."`), drops charts, styles, and print scaling. |
| **Existing Container & Packages** | `backend/Dockerfile`, `backend/package.json`, `ai-service/Dockerfile`, `ai-service/requirements.txt` | `backend/Dockerfile` (`node:20-alpine`) installs only `poppler-utils`, `tesseract-ocr`, and `curl`. `ai-service/Dockerfile` (`python:3.12-slim-bookworm`) installs `build-essential` and `curl` with `pymupdf==2.1`, `pymupdf4llm==2.1`, `pymupdf_layout==2.1`, `fastapi`, `httpx`, `uvicorn`. **Neither container installs LibreOffice.** |

### 2.3 Summary of Legacy Format Support Today

| Format | Mobile On-Device | Current Backend Node | Gap |
| :--- | :--- | :--- | :--- |
| **`.doc` (Word 97–2003 OLE2 binary)** | **Broken / Unsupported** | **Broken** (raw printable-ASCII strip) | Requires OLE2 parser (`LibreOffice Writer` / `antiword`). |
| **`.xls` (Excel 97–2003 BIFF8 binary)** | **Unsupported** (non-ZIP throws/skips) | **Text-only, truncated** (`xlsx` reads cells, caps 8 cols / 22 chars, no charts/formatting) | Requires `LibreOffice Calc` for visual layout + charts. |
| **`.ppt` (PowerPoint 97–2003 binary)** | **Unsupported** | **Broken** (`JSZip` fails, outputs empty summary card) | Requires `LibreOffice Impress`. |

---

## 3. Task 2 — Free Conversion Engine Evaluation (Without Requiring Docker)

> **Important Technical Rule:** Libraries that read XML/OOXML containers (`xml`, `archive`, `python-docx`, `openpyxl`, `python-pptx`, `JSZip`, `SheetJS xlsx`) **cannot faithfully convert Office documents to PDF**. Rendering requires a full pagination, typography/font-shaping, chart-drawing, table-splitting, and DrawingML graphics engine.

| Engine / Library Option | License & Commercial Terms | Supported Formats (`DOC/X`, `XLS/X`, `PPT/X`) | Runs on Current Render Backend? | Needs Separate Worker / Server? | Resource Footprint (RAM / CPU / Disk) | Fidelity (Tables, Charts, Images, Fonts, Layout) | Security & Isolation Needs | Free Hosting Limitations |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **1. Headless LibreOffice (`soffice --headless --convert-to pdf`) installed directly via OS `apt`/`apk` (Recommended)** | **MPL-2.0** (free, open-source, commercial self-hosting permitted with zero royalties or seat fees). | **All 6:** `.doc`, `.docx`, `.xls`, `.xlsx`, `.ppt`, `.pptx` (+ `.rtf`, `.odt`, `.ods`, `.odp`). | **Not on Render Free Node native runtime** (`512 MB` RAM limit & no `soffice`). Works natively on Debian/Ubuntu/Alpine Linux **without Docker** via `apt-get install libreoffice-*` + fonts. | **Yes (recommended):** Isolated Linux worker daemon (`systemd`) or native HTTP worker (`FastAPI`/`Node`) communicating via `X-Internal-Secret`. | **Disk:** ~700 MB–1.1 GB (`libreoffice-writer/calc/impress` + fonts, excluding Java).<br>**RAM:** ~150–250 MB baseline + ~200–700 MB burst per active document.<br>**CPU:** 1–2 vCPU recommended. | **High:** Renders multi-page tables, headers/footers, embedded raster & vector graphics, Excel sheets/formulas/charts/print scaling, and PPTX/PPT slide layouts/shapes. Minor font metrics differences solved via `fonts-crosextra-carlito`/`caladea`/`liberation`/`noto-core`. | **High risk if unsandboxed:** Isolate per-job `-env:UserInstallation`, unprivileged user, disable macros (`NEVER_EXECUTE`), block outbound worker egress (anti-SSRF/XXE), ZIP-bomb check, strict timeout (`45–60s`) + `SIGKILL`. | Will **OOM** on 512 MB free containers; viable for free on **>= 1–2 GB free-tier Linux VMs** (e.g., Oracle Cloud Always Free ARM/AMD + `systemd`) or local dev hosts. |
| **2. Existing `backend` / `ai-service` packages (`poppler-utils`, `tesseract-ocr`, `PyMuPDF`, `mammoth`, `xlsx`, `pdf-lib`)** | Mixed: `mammoth` (`BSD-2`), `xlsx`/`pdf-lib` (`Apache-2.0`/`MIT`), `poppler-utils` (`GPLv2+` CLI), `PyMuPDF` (**AGPL-3.0**). | **None faithfully.** `PyMuPDF` does *not* render `.docx`/`.xlsx`/`.pptx`; `poppler`/`tesseract` only read PDF/images. | Already installed in `backend`/`ai-service`. | N/A | Low (~100–250 MB). | **Very Poor for Office -> PDF:** Text-only extraction; strips charts, themes, headers/footers, binary `.doc`/`.ppt`. (`PyMuPDF` AGPL-3.0 also carries network disclosure obligations if used for commercial closed SaaS conversion.) | Low risk for `mammoth`/`xlsx`, but `.doc`/`.ppt` fail outright. | Insufficient fidelity; unusable as Phase 6C target engine. |
| **3. `mammoth` (`DOCX -> HTML`) + `WeasyPrint` (`BSD-3`) or Native OS Headless Chromium (`BSD`)** | `mammoth` (`BSD-2`), `WeasyPrint` (`BSD-3`, requires GLib/Pango/Cairo via OS `apt`). | **`.docx` only** (zero `.doc`, `.xls`, `.xlsx`, `.ppt`, `.pptx`). | `WeasyPrint` requires Linux native Pango/Cairo libs; headless Chromium needs ~300–600 MB RAM + system libs (won't fit Render 512 MB cleanly). | Yes for Chromium; `WeasyPrint` still heavy. | **WeasyPrint:** ~150–300 MB RAM, ~150 MB disk.<br>**Chromium:** ~350–700 MB RAM, ~400 MB disk. | **Partial (`.docx` body only):** Loses Word page numbers, headers/footers, multi-column pagination, footnotes, SmartArt, and supports **0%** of Excel/PowerPoint/legacy `.doc`. | HTML/CSS XSS / local `file://` SSRF inside Chromium/WeasyPrint unless external fetches (`--allow-file-access-from-files` off, custom URL fetcher disabled) are blocked. | Covers only 1 of 6 target extensions; cannot deliver Phase 6C goals. |
| **4. Pandoc (`GPLv2+`) + Typst / LaTeX / WeasyPrint** | **GPLv2+** (standalone CLI subprocess avoids library linking, still needs external PDF engine). | **`.docx` only** (plus `.odt`/`.rtf`; no `.doc`, `.xls`, `.xlsx`, `.ppt`, `.pptx`). | Not installed; TeX Live adds **1.5–4 GB** disk. | Yes. | **Typst engine:** ~80–200 MB RAM.<br>**LaTeX:** > 2 GB disk, slow cold builds. | **Re-typesets rather than preserves layout:** Breaks fixed Word forms, custom spacing, tables sizing, floating images, and omits Excel/PPT completely. | Disable `--extract-media` path traversal and raw LaTeX/HTML injection flags (`--sandbox`). | Cannot convert Excel, PowerPoint, or binary `.doc`. |
| **5. Python/Node Pure OOXML Parsers (`python-docx`, `openpyxl`, `python-pptx`, `odfpy`, `docx4j`/POI)** | MIT (`python-*`), Apache-2.0 (`POI`, `docx4j`). | Read/write XML only (`*x`). Note `Apache POI` / `docx4j` also require a full JVM and still do *not* include native PDF layout engines for PPTX/DOCX/XLSX without external renderers (XSL-FO / broken slide painters). | Python ones trivially; JVM needs extra runtime & heap. | No, unless rendering. | Small (50–150 MB Python) or Heavy (JVM 512 MB+). | **Cannot paginate or draw charts/themes cleanly.** Reading XML nodes does not solve font shaping, line-wrapping, cell overflow, DrawingML geometry, or Excel chart plotting. | Same XML zip-bomb risks. | Not a conversion rendering engine. |
| **6. Calibre (`ebook-convert`)** | **GPLv3** CLI binary. | `.docx`, `.odt`, `.rtf` (very weak/broken for `.xlsx`, `.pptx`, binary Office). | No; installs huge Qt WebEngine stack (~500 MB+ disk/libs). | Yes. | 300–600 MB RAM, > 500 MB disk. | Designed for EPUB reflow, not faithful business documents, multi-sheet Excel, or 16:9 slides. | Qt WebEngine sandbox disabled under root containers if misconfigured. | Overweight and wrong tool domain. |
| **7. Android On-Device `WebView` + `mammoth.js` + Android Print-to-PDF** | Apache/BSD (`mammoth.js`) + Android OS `WebView`. | **`.docx` only** (zero `.doc`, `.xls`, `.xlsx`, `.ppt`, `.pptx`). | Runs on Android device (0 server cost). | No. | ~50–150 MB mobile RAM. | **Medium for `.docx` body; 0% for headers/footers/pagination & other formats.** Better than existing `LocalPdfService` paragraph-before-table bug for simple `.docx` memos, still unsuitable for Excel/PPT/`.doc`. | Untrusted HTML in `WebView` must disable JS execution / content access during print capture. | Good optional future enhancement for offline `.docx`, **not** a complete Phase 6C engine. |

**Conclusion from Evaluation:** **Headless LibreOffice (`soffice --headless --convert-to pdf`) installed natively via OS packages (no Docker required)** is the **only free (`MPL-2.0`), comprehensive engine** capable of converting all six formats (`DOC`, `DOCX`, `XLS`, `XLSX`, `PPT`, `PPTX`) cleanly with real layout, table, chart, formula-value, image, and pagination fidelity.

---

## 4. Task 3 — Conversion Quality Expectations by Format

Even with headless LibreOffice + open-source metric-compatible fonts, PDF export is deterministic only within the limits of Linux font metrics and Office binary reverse-engineering. The table and subsections below define realistic expectations for users and QA.

### 4.1 Word (`DOC / DOCX -> PDF`)

- **Preserved accurately by LibreOffice Writer:**
  - Page geometry (A4/Letter, margins, landscape/portrait sections, headers, footers, page numbering fields).
  - Inline flow, multi-level bullet/numbered lists, paragraph spacing, alignment, tables (merged cells, column widths, borders, cell fills, repeating header rows).
  - Embedded raster images (`PNG`, `JPEG`) and basic vector shapes (`DrawingML`), hyperlinks (clickable annotations in PDF), and explicit manual page breaks.
- **Expected minor shifts / limitations:**
  - **Proprietary Windows font reflow:** Documents authored in `Calibri`, `Cambria`, `Aptos`, `Segoe UI`, `Arial`, or `Times New Roman` will subtly wrap lines or shift page counts by ±1 page unless metric-compatible packages (`fonts-crosextra-carlito` for Calibri, `fonts-crosextra-caladea` for Cambria, `fonts-liberation` for Arial/Times/Courier, plus `fonts-noto-core` for Unicode/Indic/CJK) are installed on the worker host.
  - **Advanced Word constructs:** WordArt 3D effects, `SmartArt` shadows, active Form/ActiveX controls, and legacy `.doc` OLE2 binary objects (`WMF`/`EMF` clip art) may rasterize slightly differently. Tracked changes (`w:ins`/`w:del`) render visibly if saved with markup visible.
- **Offline fallback (`LocalPdfService.convertWordToPdfOnDevice`):** Text paragraphs + reordered plain tables only; strips images, headers/footers, styling, and fails on `.doc`.

### 4.2 Excel (`XLS / XLSX -> PDF`)

- **Preserved accurately by LibreOffice Calc:**
  - **All non-empty worksheets** rendered in workbook tab order (fixing the current mobile bug that only reads `sheet1.xml`).
  - Cached formula values & standard Excel formula recalculations, currency/date/percentage number formatting, cell borders, fills, font weights, conditional formatting colors, merged cells, and **embedded Excel charts** (bar, line, pie, scatter).
  - Print orientation (Landscape/Portrait) and page scaling (`FitToPagesWide=1` / `FitToPagesTall=0`) when applied before/during export (connecting the currently dead `_orientation` and `_fitToPage` switches in `ExcelToPdfScreen`!).
- **Expected minor shifts / limitations:**
  - **Wide tables without `Fit to Page Width`:** Unconfigured multi-column workbooks split horizontally across continuation pages (`Page 1`, `Page 2` for columns `H–P`). Setting LibreOffice PDF filter property `SinglePageSheets` or workbook `fitToWidth = 1, fitToHeight = 0` via filter data/UNO or pre-export sheet XML/filter flags solves horizontal clipping when `_fitToPage` is toggled ON.
  - **External workbook links & VBA UDFs:** Cross-file links (`[Budget2025.xlsx]Sheet1!A1`), `WEBSERVICE`, and macro-driven cells must **not** fetch network resources; LibreOffice falls back to cached cell values (`#REF!`/`#NAME?` if uncached).
  - **Blank huge used-range spreadsheets:** Worksheets accidentally formatted to `XFD1048576` can generate thousands of empty pages unless a max-page/used-range guard (`<= 200` sheets/pages or `EmptyPages=false` Calc filter option `IsSkipEmptyPages=true`) is enforced.

### 4.3 PowerPoint (`PPT / PPTX -> PDF`)

- **Preserved accurately by LibreOffice Impress:**
  - Native slide aspect ratios (`16:9` widescreen `13.33x7.5 in`, `4:3`, custom sizes) per deck without cropping or letterbox distortion.
  - Slide master layouts, background fills/solid colors/gradients, embedded PNG/JPEG graphics, multi-column text alignment, bullet hierarchies, slide order, and embedded tables/charts.
  - Both modern `.pptx` and legacy binary `.ppt`.
- **Expected minor shifts / limitations:**
  - **Non-static media:** Transitions, slide animations, audio clips, and embedded MP4/WMV video frames flatten to the slide's resting/poster frame.
  - **Complex DrawingML & custom fonts:** Custom embedded proprietary fonts (unless font-embedded in PPTX and supported by LibreOffice) substitute cleanly to `Liberation`/`Carlito`/`Noto`, occasionally causing tight text boxes to overflow by a few pixels. Complex 3D SmartArt reflections simplify to clean 2D equivalents.
  - **Hidden slides:** By default, LibreOffice exports hidden slides unless `ExportHiddenSlides=false` is passed in PDF filter data.

---

## 5. Task 4 — Recommended Dockerless Architecture

### 5.1 Core Design Principles

1. **Preserve Phase 6B Offline Privacy Guarantees:** `JPG/PNG/WEBP -> PDF` and `PDF -> JPG/PNG` remain 100% offline in `OfflineImagePdfService`.
2. **No Silent Uploads:** `PdfConversionApiService` preserves `allowCloudUpload = false` as the strict default. Sending any local Office file to the backend requires an explicit user action (tapping *"High-Fidelity Server Conversion"* and confirming an upload/privacy notice).
3. **Zero Docker Requirement:** The conversion engine runs as a native OS service (`libreoffice` binaries installed via `apt`/`dnf`/`apk`, wrapped by a lightweight native Python FastAPI or Node worker managed by `systemd`, or `soffice.exe`/CLI in local Windows/macOS development).
4. **Ephemeral Convert-and-Stream (Quota & Privacy Protection):** Replace `PdfController`'s current forced `DocumentService.saveBufferAsDocument` behavior for local-file conversions with an **ephemeral conversion flow**: convert -> stream PDF bytes directly back to the mobile client -> write cleanly into `LocalStorageService.writeBytesToManagedVault` (collision-safe filename, quota check, SHA-256) -> delete all server temp files in `finally`. Users only consume their 100 MB Cloud Vault quota if the source is already a Cloud Vault `documentId` and they choose Cloud Save, or if they explicitly sync the PDF later.

### 5.2 High-Level Component Flow

```text
[Flutter App (WordToPdfScreen / ExcelToPdfScreen / PowerpointToPdfScreen)]
   |
   |-- Option A (Default / Offline): LocalPdfService.convert*ToPdfOnDevice
   |      -> Plain-text quick export (.docx/.xlsx sheet1/.pptx text)
   |      -> Write via LocalStorageService.writeBytesToManagedVault (SHA-256 + quota)
   |
   |-- Option B (Explicit User Consent): "High-Fidelity Conversion (Server)"
          | (Enforces <= 25 MB; if cloud doc, passes documentId; else multipart upload)
          v
[Node.js API Gateway (/api/pdf/office-to-pdf*)]  (Render / Primary API)
   |  1. authenticateToken + conversionRateLimiter + ownership check (documentId)
   |  2. Magic-byte + ZIP-bomb pre-validation (entry size/ratio, <= 150 MB unpacked)
   |  3. Enqueue / forward to LibreOffice Worker with:
   |       - HTTPS + X-Internal-Secret (constant-time) + X-User-Id
   |       - Format options (orientation, fitToPageWidth, skipEmptyPages)
          v
[Isolated LibreOffice Worker (Non-Docker Linux systemd VM or Local Native CLI)]
   |  1. Concurrency Semaphore (maxConcurrent = 1 per 1-2 GB RAM, bounded queue)
   |  2. Ephemeral dir /tmp/lo-job-<uuid> & -env:UserInstallation=file:///tmp/lo-prof-<uuid>
   |  3. Unprivileged OS user (no outbound internet) + spawn(soffice, args, {shell: false})
   |  4. Hard 45s timeout -> SIGKILL process group
   |  5. Return application/pdf bytes -> rm -rf /tmp/lo-*-<uuid> in finally
          v
[Node Gateway streams PDF -> Flutter saves via LocalStorageService.writeBytesToManagedVault]
```

### 5.3 Resolving Render `60s` Request Timeout & Async Job Alignment

- **Current gap:** `backend/src/app.ts:40` enforces `app.use(requestTimeout(60000))` across all routes, and Phase 6A confirmed `PdfConversionApiService` used to reference a non-existent `/pdf/conversion-jobs` route.
- **Recommended API pattern:**
  - Support a unified async job lifecycle for Office -> PDF (or bypass the global `60s` timer cleanly on `/api/pdf/office-to-pdf/*` up to `90s`, **plus** an async job endpoint for slow mobile uploads):
    1. `POST /api/pdf/office-to-pdf` (fast stream mode with `90s` worker budget for small files, or returns `202 Accepted` `{ jobId }` if queued/async requested).
    2. `GET /api/pdf/office-to-pdf/jobs/:jobId` (polls `queued | processing | completed | failed` owned strictly by `req.user.id`).
    3. `GET /api/pdf/office-to-pdf/jobs/:jobId/download` (streams ephemeral result PDF once, then deletes the temp result file or expires after 5 minutes).
- **Access Control Policy Recommendation:** Currently `pdfRouter.use(requireCloudAccess)` (`backend/src/routes/pdf.routes.ts:30`) rejects all `FREE` users with HTTP `403 SUBSCRIPTION_REQUIRED`. Because Office -> PDF via ephemeral stream-back does **not** use paid S3 Cloud Vault storage, JM Technologies should either:
  - Grant `FREE` users a low rate-limited daily/15-min conversion allowance (e.g., `5–10` ephemeral conversions/day enforced per `userId`, higher limits for Pro) without consuming Cloud Vault quota, OR
  - If strictly reserved for Pro subscribers, update the Flutter UI (`WordToPdfScreen` etc.) **before** upload so Free users see an honest `"Pro High-Fidelity Server Conversion (Upgrade) vs Free Offline Quick Text Export"` banner rather than attempting a call and hitting a generic `403`.

### 5.4 Storage, Naming & Quota Consistency

- **Fix offline bypass in `LocalPdfService`:** Refactor `convertWordToPdfOnDevice`, `convertExcelToPdfOnDevice`, and `convertPowerpointToPdfOnDevice` to return/delegate writes through `LocalStorageService.writeBytesToManagedVault(...)` (identical to `PdfConversionApiService` and Phase 6B `OfflineImagePdfService`).
- This ensures every converted PDF (online or offline):
  - Checks `LocalStorageService.checkCanFitOperation(...)` before writing.
  - Uses collision-safe filenames (`report.pdf`, `report (1).pdf`), never overwriting existing files or source documents.
  - Computes real `checksumSha256` and `fileSizeBytes`.
  - Cleans up staging temp files on failure or cancellation.
  - Awaits `DocumentProvider.addDocument(...)` before showing success navigation.

---

## 6. Task 5 — Hosting Feasibility, Security Risks, UI Integration & Modified Files

### 6.1 Hosting Feasibility (No Docker Required)

| Environment | Feasibility | Specific Technical Constraints & Realities |
| :--- | :--- | :--- |
| **Render Free Web Service (`512 MB` RAM, Node native runtime)** | **Infeasible (OOM / Runtime Mismatch)** | 1. Native Node buildpack does not provide LibreOffice binaries.<br>2. Even with custom packages, **512 MB RAM** cannot hold Node + Prisma (~180 MB) + LibreOffice (~200–600 MB burst) simultaneously.<br>3. Service sleeps after 15 min idle; LibreOffice cold start + download risks exceeding Render's HTTP response timeout and Express's `60s` `requestTimeout`. |
| **Dedicated Free-Tier Linux VM Worker (`systemd`, Ubuntu/Debian, No Docker)** | **Feasible & Recommended** | Services like **Oracle Cloud Always Free** (AMD Micro `1 GB` + `2 GB` swap, or ARM64 Ampere A1 up to `4 OCPUs / 24 GB RAM` free tier) or any Linux VPS host `apt-get install --no-install-recommends libreoffice-writer libreoffice-calc libreoffice-impress fonts-liberation fonts-crosextra-carlito fonts-crosextra-caladea fonts-noto-core` natively with `systemd`, running a tiny HTTP wrapper on TLS + `X-Internal-Secret`. Zero Docker required. |
| **Local Development / Windows Staging Host (`localhost:5000`)** | **Feasible & Zero Cost** | Install LibreOffice for Windows (`C:\Program Files\LibreOffice\program\soffice.exe`) or run the worker natively on `http://127.0.0.1:8001` pointed to via `OFFICE_CONVERTER_URL` / `LIBREOFFICE_BIN`. Solves the Docker Desktop blocker encountered on this Windows host during Phase 5B. |
| **Paid Render Standard (`2 GB` RAM, `$25/mo`)** | **Not Needed on ₹0 Budget** | Avoid paid hosting tiers while a standalone Linux worker / native install meets ₹0 criteria. |

### 6.2 Security Risk Matrix & Required Mitigations

| Risk | Attack / Failure Vector | Mandatory Mitigation |
| :--- | :--- | :--- |
| **XXE & External Resource SSRF** | Malicious `.docx`/`.xlsx`/`.pptx` XML contains `<!ENTITY ... SYSTEM "http://169.254.169.254/...">`, external workbook links, or `HYPERLINK` / OLE objects trying to probe internal cloud metadata or backend DB. | Run LibreOffice worker under unprivileged OS user (`lo-worker`) with **outbound network access blocked** at OS/firewall level (egress denied except return HTTP response), disable macro execution (`MacroExecutionMode = NEVER_EXECUTE`), omit Java (`--no-install-recommends`, no `default-jre`) where unnecessary. |
| **ZIP Bomb / Formula DoS ("Billion Cells")** | Tiny `.xlsx`/`.docx` (< 2 MB compressed) expands to 2 GB XML or formats `XFD1048576` to generate 50,000 blank PDF pages, locking CPU and filling `/tmp`. | Pre-inspect OOXML ZIP headers **before** invoking `soffice`: reject compressed files `> 25 MB`, decompressed total `> 150 MB`, compression ratio `> 100:1`, or workbook `sheet` dimensions with unreasonable row/col extents without print ranges; enforce `IsSkipEmptyPages=true`, `45s` wall timeout, and process-group `SIGKILL`. |
| **Command Injection & Path Traversal** | Crafted `originalname` like `"; rm -rf /"` or `../../etc/passwd.docx` passed to CLI. | Use `execFile` / `subprocess.run(..., shell=False)` exclusively; never trust `originalname` on disk — write inputs strictly as `/tmp/lo-job-<uuid>/input.<validatedExt>` and derive output path as `input.pdf`. |
| **Unauthorized Access / Cross-Tenant IDOR** | Caller passes another user's `documentId` or accesses the LibreOffice worker directly bypassing auth. | Node gateway verifies JWT (`authenticateToken`) and filters `prisma.document.findFirst({ where: { id: documentId, userId } })`. Worker rejects requests lacking valid constant-time `X-Internal-Secret` (reusing `ai-service/app/security/auth.py` pattern) and non-empty `X-User-Id`. |
| **Orphaned Temp Files & Residual User Data** | Worker crash or `SIGKILL` leaves user `.docx`/`.pdf` files in `/tmp` or user profiles. | Dedicated per-job temp + profile directories wiped in `finally`; startup & periodic cron reaper cleans `/tmp/lo-*` older than `10 minutes`. |
| **Silent Cloud Upload Privacy Violation** | Calling server endpoints automatically without explicit user consent. | Preserve `allowCloudUpload = false` default; show explicit confirmation dialog/toggle noting file upload for conversion and immediate ephemeral deletion after streaming. |

### 6.3 Non-Disruptive Flutter UI Integration Plan

No existing tools or Phase 1–6B screens should be replaced or redesigned:
1. **`WordToPdfScreen`, `ExcelToPdfScreen`, `PowerpointToPdfScreen`:**
   - Replace misleading `"100% On-Device / Full formatting preservation"` copy with an honest **Mode Selector**:
     - **Offline Quick Text Export** (`.docx`, `sheet1` `.xlsx`, `.pptx` text outline — explicitly notes images/charts/legacy `.doc`/`.xls`/`.ppt` require Server mode).
     - **High-Fidelity Conversion (Server Upload Required)** — triggers explicit one-tap consent sheet before calling `PdfConversionApiService` (`allowCloudUpload: true`).
   - Add `"Select from Vertex Vault"` alongside device `FilePicker` using the existing `LocalVaultPdfPickerModal` generalized with an optional `allowedExtensions` filter (`pdf` default preserved so existing callers remain identical).
   - Wire existing `_fitToPage` (`ExcelToPdfScreen:34, 382`) and `_orientation` into both the API payload and filter options.
   - `await` `DocumentProvider.addDocument(...)` before displaying completion state.
2. **Contextual Entry Points (No Duplicate Converters):**
   - `DocumentDetailSheet` (`mobile/lib/features/documents/widgets/document_detail_sheet.dart`): for Word/Excel/PowerPoint documents, add a `"Convert to PDF"` tile that navigates directly to `WordToPdfScreen`, `ExcelToPdfScreen`, or `PowerpointToPdfScreen` with `initialFile` and `initialFileName` pre-filled.
   - `WordPreviewScreen` (`mobile/lib/features/preview/screens/word_preview_screen.dart:211`): add `"Convert to PDF"` to the existing `PopupMenuButton` opening `WordToPdfScreen(initialFile: _file, initialFileName: widget.document.fileName)`.

### 6.4 Exact Files Requiring Modification During Future Phase 6C Implementation

*(Zero files below have been modified during this analysis.)*

**New / Extended Worker & Backend (`backend/` & standalone non-Docker worker):**
- `office-converter/` *(prospective lightweight Python/Node HTTP worker running natively with OS `libreoffice` + `systemd` — no Docker required)*: ZIP-bomb pre-validator, concurrency semaphore (`1`), sandboxed `-env:UserInstallation` runner, `X-Internal-Secret` middleware, `/tmp` reaper.
- `backend/src/config/environment.ts` — Add optional `OFFICE_CONVERTER_URL`, `OFFICE_CONVERTER_SECRET` (or reuse `INTERNAL_SERVICE_SECRET`), `LIBREOFFICE_BIN`, `OFFICE_CONVERTER_TIMEOUT_MS`.
- `backend/src/services/pdf-conversion-worker.service.ts` *(new service)* — HTTP client to isolated LibreOffice worker (plus optional local CLI dev fallback), ZIP-bomb check, MIME/magic-byte verification, fallback behavior documentation.
- `backend/src/services/pdf-advanced.service.ts` — Route `wordToPdf`, `excelToPdf` (fixing the 8-col/22-char truncation bug), and `powerpointToPdf` through `PdfConversionWorkerService` when enabled, accepting `orientation` and `fitToPage`.
- `backend/src/controllers/pdf.controller.ts` & `backend/src/routes/pdf.routes.ts` — Support ephemeral stream-back (`saveToCloud` default `false` for uploaded local files), optional async `/office-to-pdf/jobs` status/download endpoints to bypass the global `60s` timeout cleanly, and aligned free/pro rate-limited conversion entitlement.
- `backend/src/middlewares/timeout.middleware.ts` / `backend/src/app.ts` — Allow configurable longer timeout (`90s`) or async job handoff for `/api/pdf/office-to-pdf*`.

**Mobile (`mobile/`):**
- `mobile/lib/features/pdf_tools/services/pdf_conversion_api_service.dart` — Pass `fitToPage` for Excel, align with ephemeral stream/async job endpoints, keep `allowCloudUpload = false` default, continue saving outputs via `LocalStorageService.writeBytesToManagedVault`.
- `mobile/lib/features/pdf_tools/services/local_pdf_service.dart` — Route `convertWordToPdfOnDevice`, `convertExcelToPdfOnDevice`, and `convertPowerpointToPdfOnDevice` output writes through `LocalStorageService.writeBytesToManagedVault` (adding quota check + SHA-256 + collision-safe names); optionally fix Word `<w:tbl>` inline ordering for offline quick text mode.
- `mobile/lib/features/pdf_tools/widgets/local_vault_pdf_picker_modal.dart` — Parameterize optional `allowedExtensions` (defaulting to PDFs so existing callers are 100% unchanged).
- `mobile/lib/features/pdf_tools/screens/word_to_pdf_screen.dart`, `excel_to_pdf_screen.dart`, `powerpoint_to_pdf_screen.dart` — Add Vault picker trigger, fix misleading on-device label, implement explicit upload consent dialog + High-Fidelity vs Offline Quick Text toggle, wire `_fitToPage`, `await addDocument(...)`.
- `mobile/lib/features/documents/widgets/document_detail_sheet.dart` & `mobile/lib/features/preview/screens/word_preview_screen.dart` — Add contextual `"Convert to PDF"` navigation entry points.

---

## 7. Task 6 — Ordered Implementation & Verification Plan

### 7.1 Ordered Implementation Steps (Future Execution)

1. **Step 1 — LibreOffice Worker & Native Dev Profile:** Build the small standalone non-Docker HTTP worker (`X-Internal-Secret`, concurrency semaphore = 1, ZIP-bomb & sheet-size guard, isolated `UserInstallation`, `45s` timeout + `SIGKILL`, `finally` cleanup) and test locally against native `soffice`.
2. **Step 2 — Backend Integration & Ephemeral Stream-Back:** Add `OFFICE_CONVERTER_URL` env config, `PdfConversionWorkerService`, async job or `90s` route handling, ownership checks (`documentId`), and ephemeral `saveToCloud = false` stream-back (removing forced Cloud Vault quota drain). Adjust access gating/rate limits cleanly.
3. **Step 3 — Mobile Storage & Privacy Alignment:** Update `LocalPdfService.convert*ToPdfOnDevice` to write through `LocalStorageService.writeBytesToManagedVault` (quota + SHA-256 + collision safety). Keep `allowCloudUpload = false` default in `PdfConversionApiService`, wire `fitToPage` & ephemeral stream/job download.
4. **Step 4 — Non-Disruptive Flutter UI Wiring:** Update `WordToPdfScreen`, `ExcelToPdfScreen`, `PowerpointToPdfScreen` with honest labels, mode switch + consent dialog, Vault picker reuse (`allowedExtensions`), and `await addDocument(...)`, plus contextual triggers in `DocumentDetailSheet` and `WordPreviewScreen`.
5. **Step 5 — End-to-End QA & Regression:** Execute backend TypeScript build/tests, worker security tests, Flutter unit/widget tests, physical-device tests (against staging `127.0.0.1:5000` with native LibreOffice), and full Phase 1–6B regressions.

### 7.2 Comprehensive Test Plan (Required Scenarios)

| Test Category | Specific Test Cases & Verification Assertions |
| :--- | :--- |
| **1. Word (`DOC` / `DOCX`)** | - `DOCX` containing multi-row bordered/merged tables, embedded PNG/JPEG images, headers/footers with page numbers, bulleted lists, and page breaks -> output PDF preserves table position inline with text (not pushed to end), images intact, headers present.<br>- Legacy binary `.doc` file -> succeeds cleanly on server worker without UTF-8 binary corruption; returns descriptive error in Offline Text mode explaining server mode is needed for `.doc`. |
| **2. Excel (`XLS` / `XLSX`)** | - Multi-worksheet `.xlsx` (`Sheet1`, `Sheet2`, `Sheet3`) -> PDF contains pages for **all** sheets (not `sheet1` only).<br>- Workbook with evaluated formulas (`SUM`, `VLOOKUP`), merged cells, currency formatting, and an embedded chart -> formulas display evaluated numbers, chart renders visually, text is **not** truncated at 22 chars or capped at 8 columns.<br>- Wide spreadsheet (`15+` columns) toggling `_orientation` (Landscape vs Portrait) and `_fitToPage` (ON vs OFF) -> Landscape + Fit-to-Page keeps all columns across width without splitting horizontally.<br>- Legacy binary `.xls` -> renders accurately via server worker. |
| **3. PowerPoint (`PPT` / `PPTX`)** | - `PPTX` with 16:9 widescreen & 4:3 decks, master background colors, embedded images, DrawingML shapes, and slide tables -> PDF preserves aspect ratio per slide, graphics intact, exact slide order (N slides -> N PDF pages).<br>- Legacy binary `.ppt` -> succeeds on server worker instead of outputting blank summary card. |
| **4. Password-Protected & Corrupt Files** | - Encrypted `.docx` / `.xlsx` / `.pptx` -> fails fast with explicit `"PasswordProtectedDocument"` user message; zero hanging `soffice` processes; temp dir removed.<br>- Corrupt bytes / renamed `.txt` with `.docx` extension / `.zip` bomb (`> 100:1` ratio or `> 150 MB` unpacked) -> rejected pre-conversion with `400/422` error before launching `soffice`. |
| **5. Large Docs & Timeouts** | - Input `25 MB` boundary -> accepted up to `26,214,400` bytes; `> 25 MB` rejected client-side and server-side (`413 PayloadTooLarge`) prior to conversion.<br>- Simulated hung/slow job exceeding `45s` worker limit -> worker kills entire `soffice` process tree (`SIGKILL`), returns `504`/`JobTimeout`, deletes `/tmp/lo-*-<uuid>`, and subsequent conversions continue normally. |
| **6. Network Failure & Consent Gating** | - **Privacy Consent Gate:** Verify converting in default mode (`allowCloudUpload == false`) executes **zero** HTTP requests (`MockClient` verifies 0 calls). Verify High-Fidelity Server mode cannot transmit bytes until explicit confirmation is accepted.<br>- Worker/network down (`SocketException` / `503`) -> clean retryable error message shown in Flutter; zero partial corrupt files left in `vault_documents/`. |
| **7. Storage Collisions, Quota & Cleanup** | - Converting `"Quarterly Report.docx"` twice -> generates `"Quarterly Report.pdf"` and `"Quarterly Report (1).pdf"` with distinct valid `checksumSha256`, `fileSizeBytes`, and zero source overwrite.<br>- Low managed storage quota (`LocalStorageService.checkCanFitOperation` false) -> fails cleanly before writing output.<br>- After both successful and failed conversions -> server `/tmp` and Flutter temp dirs contain zero leftover job directories or profile locks. |
| **8. PDF Output Validity & Pipeline Interop** | - Every generated PDF starts with `%PDF-1.`, opens without errors in `Syncfusion`/`PyMuPDF`/`pdf-lib`, reports page count >= 1, and renders cleanly through Phase 6B `Printing.raster` and `EditPdfScreen`. |

---

## 8. Confirmed Summary of Key Facts Observed

1. **Dockerless `soffice` is viable on Linux VMs and Windows/macOS local dev**, but **not** inside a 512 MB RAM Render Free Node service.
2. **Existing gaps are concrete and verified:** `ExcelToPdfScreen._fitToPage` is unwired; `WordToPdfScreen` displays a false `"100% On-Device / Full formatting preservation"` claim; `LocalPdfService.convertWordToPdfOnDevice` puts tables after all paragraphs; `LocalPdfService.convertExcelToPdfOnDevice` reads `sheet1.xml` only; all three `LocalPdfService` Office converters bypass `LocalStorageService.writeBytesToManagedVault` (no quota/SHA-256); backend `PdfAdvancedService` drops `.doc`/`.ppt` and truncates Excel to 8 cols / 22 chars; and `PdfController` permanently drains Cloud Vault quota on every backend conversion.
3. **Phase 1–6B baseline remains untouched** throughout this analysis.
