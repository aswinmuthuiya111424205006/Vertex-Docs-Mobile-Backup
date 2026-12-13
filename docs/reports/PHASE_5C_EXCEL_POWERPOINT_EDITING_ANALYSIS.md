# Phase 5C — Excel & PowerPoint Editing Engine Analysis

**Repository:** `C:\Users\aswin\AndroidStudioProjects\Vertex-Docs-Mobile-App-Development`  
**Date:** 2026-12-12  
**Scope:** Strictly analysis and architecture planning only (zero source code, dependency, configuration, database, or deployment changes; Phase 1–6C work preserved untouched).  
**Target Formats Evaluated:**
- **Excel:** `.xls`, `.xlsx` (plus OpenDocument `.ods` compatibility note)
- **PowerPoint:** `.ppt`, `.pptx` (plus OpenDocument `.odp` compatibility note)

---

## 1. Executive Summary & Clear Recommendation

### Recommended Solution: **Extend Existing Collabora Online / LibreOffice Online (`MPL-2.0`) + WOPI Stack (`Phase 5B` Vertical Slice)**

After evaluating native Flutter packages, browser/WebView JS libraries, WebAssembly LibreOffice ports, ONLYOFFICE, Syncfusion, and Collabora Online against Vertex Docs' strict requirements (full formula/chart/slide/shape/legacy-format editing, zero file corruption on save-back, ₹0 budget / free open-source licensing, Android performance, APK size, and existing codebase integration):

- **Recommended Primary Architecture:** Extend the **existing Phase 5B WOPI + `webview_flutter` WebView editor** ([`WopiService`](../../backend/src/services/wopi.service.ts), [`wopiRouter`](../../backend/src/routes/wopi.routes.ts), [`OfficeEditorService`](../../mobile/lib/features/office/services/office_editor_service.dart), [`OfficeEditorScreen`](../../mobile/lib/features/office/screens/office_editor_screen.dart)) from its current Word-only slice (`.doc`, `.docx`) to **Excel (`.xls`, `.xlsx`)** and **PowerPoint (`.ppt`, `.pptx`)** backed by **Collabora Online (`MPL-2.0`)** on a dedicated Linux/containerized host (`>= 2 GB RAM`, separate from the 512 MB Render Free backend).
- **Important Commercial Licensing Note (Read Carefully):**
  - The underlying engine (**Collabora Online / LibreOffice Core**) is **MPL-2.0** (free open source, permissive to integrate with a closed-source Flutter/Node application as long as modifications to MPL-covered Collabora files remain under MPL-2.0 — **no AGPL-3.0 viral infection** onto your backend or mobile app).
  - Prebuilt `collabora/code` Docker images (**CODE**) carry Collabora trademarks, include **no production SLA/LTS**, and Collabora recommends CODE only for development, testing, or non-commercial/pilot deployments (enterprise production scale uses a self-compiled unbranded MPL-2.0 build *or* a paid **Collabora Online (`COOL`)** subscription).
- **Why No Pure-Offline Free Mobile Engine Meets All Requirements Today:**
  - **No free, permissive (`MIT`/`Apache-2.0`) offline Dart or JavaScript library can faithfully edit and round-trip save both complex `.xls`/`.xlsx` (charts, formulas, pivots, formatting) AND `.ppt`/`.pptx` (slide masters, shapes, images, layouts, `.ppt` binary) without stripping or corrupting unsupported document parts.**
  - Preview and extraction libraries (`OfficeDocumentViewerScreen`, `spreadsheet_decoder`, `SheetJS Community`, `pptxgenjs`, `syncfusion_flutter_xlsio`) are **not** full round-trip WYSIWYG editors.
  - Bundling LibreOffice WASM (`ZetaOffice`) or native C++ `LibreOfficeKit` `.so` libraries offline inside the Android APK adds **120–250+ MB** (pushing the current ~305 MB debug APK past 425–550 MB) and consumes **500 MB–1.2 GB+ mobile RAM**, crashing low/mid-tier Android phones.

---

## 2. Current Project State Audit (Verified Existing Codebase)

### 2.1 Capabilities & Gaps Across Modules

| Component | File & Observed Symbols | Current Behavior for Excel & PowerPoint |
| :--- | :--- | :--- |
| **Capability Registry** | `mobile/lib/core/constants/file_type_registry.dart` (`L51-83`) | `xlsx`/`xls`: `isEditableInApp: false, isViewableInApp: true`.<br>`pptx`/`ppt`: `isEditableInApp: false, isViewableInApp: false`. |
| **Document Opener** | `mobile/lib/core/navigation/universal_document_opener.dart` (`L76-145`) | Routes `.xlsx`, `.xls`, `.pptx`, `.ppt` to `OfficeDocumentViewerScreen`. Falls back to `openWithAnotherApp` (`open_filex`) when unrecognized or when user sets external-app preference. |
| **Read-Only Office Preview** | `mobile/lib/features/preview/screens/office_document_viewer_screen.dart` (`L66-186`) | **Read-only text/cell scraper only:**<br>- `.xlsx`: reads `xl/worksheets/sheet1.xml` only (drops extra tabs, styles, borders, merges, formula recalculation, charts, and binary `.xls`).<br>- `.pptx`: reads plain `<a:t>` paragraph text only (drops layouts, themes, shapes, images, charts, and binary `.ppt`).<br>Offers **Share & Export** and **Open with Another App**, zero editing. |
| **Android Intents** | `mobile/android/app/src/main/AndroidManifest.xml` (`L43-95`), `ExternalPdfFile.supportedExtensions` | **Already registered:** `ACTION_VIEW`, `ACTION_SEND`, and `ACTION_SEND_MULTIPLE` already declare MIME types for `.xls`, `.xlsx`, `.ppt`, and `.pptx`, and `ExternalPdfFile` lists all four extensions. |
| **Intent Validator & Tabs** | `mobile/lib/core/services/external_pdf_intent_service.dart` (`L324-351`), `mobile/lib/features/pdf_tools/screens/multi_pdf_viewer_screen.dart` (`L86-152`) | `validateDocumentFile` checks `PK` header for `.docx`/`.xlsx`/`.pptx` (no OLE2 magic verification for `.doc`/`.xls`/`.ppt`). `MultiPdfViewerScreen` (`maxOpenTabs = 10` inside `IndexedStack`) renders **PDF**, **Word**, and **Image** tabs only — **Excel & PowerPoint tabs fall through to `"Unsupported preview format"`!** |
| **Word Collabora Editor & WOPI Host** | `backend/src/services/wopi.service.ts`, `backend/src/routes/wopi.routes.ts`, `mobile/lib/features/office/services/office_editor_service.dart`, `mobile/lib/features/office/screens/office_editor_screen.dart`, `dev-office/collabora/docker-compose.yml` | **Built in Phase 5B (Word vertical slice only):**<br>- `WopiService` enforces `WORD_EXTENSIONS = new Set([".doc", ".docx"])` (`L24`) and `OfficeEditorService.startWordSession` rejects non-Word files (`L113`).<br>- Already implements 15-min HMAC-SHA256 WOPI tokens, `crypto.timingSafeEqual`, `CheckFileInfo`, `GetFile`, atomic `.tmp` `PutFile` (`25 MB` max), `LOCK`/`UNLOCK`/`REFRESH_LOCK` (`409` conflict), and atomic vault save-back with SHA-256 verification.<br>- **Note from Phase 5B/6C host audits:** Docker and `libreoffice` are not installed on the local Windows workstation; Render Free backend (`512 MB` RAM) cannot host Collabora CODE. |
| **Word Custom Editor & Document Sheet** | `mobile/lib/features/editor/screens/word_editor_screen.dart`, `mobile/lib/features/documents/widgets/document_detail_sheet.dart` (`L400-450`) | `WordEditorScreen` handles Word drafts/reading cleanly; `DocumentDetailSheet` shows dedicated edit shortcuts for PDF and Word only (none for Excel or PowerPoint). |
| **Managed Local Storage** | `mobile/lib/core/storage/local_storage_service.dart` (`L157-350`), `DocumentProvider` | Enforces 100 MiB default quota (`ensureQuotaForOperation`), atomic `.tmp` staging (`writeBytesToManagedVault`), SHA-256 checksums, collision-safe filenames, and user isolation. |
| **PDF & Conversion Tools (Phases 1–6C)** | `EditPdfScreen`, `OfflineImagePdfService`, `office-converter/`, `PdfConversionWorkerService` | Untouched PDF annotation/signing/forms/zoom (`EditPdfScreen`) and Phase 6B–6C conversion tools remain separate from interactive Office editing. |

---

## 3. Critical Distinction: Preview/Extraction Libraries vs. True Editing Engines

Many Dart/JS packages advertise Excel or PowerPoint "support" yet fail completely as end-user editors for existing user documents:

1. **Pure-Dart `excel` / `excel_community` / `spreadsheet_decoder` (`MIT`):** Can read/modify raw cell values/strings in Dart, **cannot** evaluate formulas dynamically in real time, **cannot** render or update embedded Excel charts in a UI grid, have **no** touch spreadsheet UI widget, and re-serializing an existing complex `.xlsx` often strips pivot tables, Sparklines, data validations, shapes, and conditional formatting (corrupting fidelity of user files!). Legacy `.xls` writing is unsupported.
2. **Syncfusion Flutter (`syncfusion_flutter_xlsio`, `syncfusion_flutter_datagrid`):** `xlsio` is **programmatic `.xlsx`-only generation** (cannot open legacy `.xls`, does not evaluate live formulas as a standalone calc engine inside Flutter widgets, has no PowerPoint editor, and requires commercial/Community revenue-capped licensing).
3. **`SheetJS CE` (`Apache-2.0`) / `ExcelJS` (`MIT`) / `PptxGenJS` (`MIT`):**
   - `PptxGenJS` is **write-only** — it cannot parse or render an existing `.pptx` for slide editing.
   - `SheetJS CE` drops styling/charts on export (formatting requires SheetJS Pro commercial edition or pairing with `ExcelJS` which supports `.xlsx` only, not `.xls`).

---

## 4. Comparison of Free & Open-Source Editing Engines

| Engine / Stack | Supported Formats & Editing Depth | Licensing & Commercial Rules | Offline vs. Server | Flutter Integration | Android Performance & APK Impact | Non-Corrupting Save-Back Fidelity |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **1. Collabora Online (`CODE` / Self-Built `COOL` core) via Existing WOPI + `webview_flutter`** *(Recommended)* | **Excel (`.xls`, `.xlsx`, `.ods`):** Multi-sheet, formulas (Calc engine), rows/cols, formatting, tables, charts.<br>**PowerPoint (`.ppt`, `.pptx`, `.odp`):** Multi-slide, add/delete/dup/reorder slides, text, images, shapes, layouts, charts. | **MPL-2.0** source license (commercial closed-source app allowed; modifications to Collabora MPL source stay MPL). *Caveat:* prebuilt `CODE` lacks production SLA & shows dev limits/prompts; scalable production requires unbranded MPL source build or paid `COOL` subscription. | **Online** (requires Collabora server container/VM `>= 2 GB RAM`). Zero offline editing (offline read-only preview remains available). | **Reuses 90% of Phase 5B code:** `webview_flutter: ^4.14.1` already installed; extend `WopiService`, `OfficeEditorService`, `OfficeEditorScreen`, `MultiPdfViewerScreen`. | **0 KB additional APK bloat.** UI streams rendered tiles & touch controls cleanly inside Android WebView (~80–150 MB client WebView RAM). | **Highest free fidelity.** LibreOffice C++ document model preserves formulas, charts, slide masters, shapes, tables, and legacy `.xls`/`.ppt` across `PutFile`. |
| **2. ONLYOFFICE Docs Community (`v9.4+`) vs Developer Edition** | **Full** `.xlsx`/`.pptx` (and `.xls`/`.ppt` conversion) with highest MS OOXML parity, charts, formulas, slides, mobile web UI. | **BLOCKED for closed-source SaaS unless paid:** Community Edition is **AGPL-3.0** (v9.4 removed 20-conn cap, but requires open-sourcing networked commercial software). Proprietary **Developer Edition** requires paid sales license (250-conn minimum). | **Online only** (requires 2–4 GB RAM, 40 GB disk Document Server). | Requires new JWT callback backend & mobile config rewrite (incompatible with Phase 5B WOPI host). | 0 KB APK bloat; heavy server RAM (4 GB recommended). | Highest OOXML round-trip preservation, but licensing fails ₹0 closed-source criteria. |
| **3. ZetaOffice / LibreOffice WASM (`LOWA` + `zetajs`)** | **Full** Writer/Calc/Impress `.doc/.docx/.xls/.xlsx/.ppt/.pptx` in browser WASM. | **MPL-2.0** (LibreOffice core) + **MIT** (`zetajs`). Free for commercial use under MPL rules; paid commercial packaging optional. | **Offline** (client-side WASM inside WebView). | Complex: needs bundled local HTTP server inside Android with `COOP`/`COEP` headers for `SharedArrayBuffer` in WebView. | **Severely degrades APK & RAM:** +**120–250 MB** WASM payload on top of 305 MB APK; **500 MB–1.2 GB+ RAM** & 10–25s cold boot crash mid/low-end phones. | Full LibreOffice fidelity, but impractical mobile memory & APK footprint. |
| **4. LibreOfficeKit Native Android C++ (`LOKit` / Collabora Core Android)** | **Full** `.xls/.xlsx/.ppt/.pptx` native Calc & Impress rendering/editing. | **MPL-2.0** source (prebuilt Play binaries are proprietary; must cross-compile LibreOffice C++ via Android NDK). | **Offline** (on-device C++ `.so` libs). | Requires custom Kotlin JNI C++ bridge + Android `PlatformView` UI built from scratch (no Flutter SDK). | **Very Heavy APK:** +**150–220 MB** native `.so` per ABI; high RAM (500–900 MB); fragile maintenance across Android NDK updates. | Full LibreOffice round-trip fidelity, prohibitive engineering & APK size cost. |
| **5. Pure-JS Offline Bundle (`Luckysheet` MIT + `ExcelJS` MIT; Custom JS Slide Canvas + `JSZip`)** | **Excel (`.xlsx` only):** basic sheets/cells/formulas/colors.<br>**PowerPoint:** **NO viable permissive `.pptx` editor** (`PPTist` is **AGPL-3.0**; `PptxGenJS` is write-only). | `Luckysheet` / `ExcelJS` / `PptxGenJS` are **MIT** (free commercial). **Trap:** `Univer Pro` XLSX exchange is **$99/mo+** paid; `HyperFormula` is **GPLv3**; `PPTist` is **AGPL-3.0**. | **Offline** inside bundled local WebView HTML assets. | Requires custom Flutter <-> WebView JS Base64 bridge and custom touch mobile toolbar CSS. | Lightweight (+4–8 MB APK), fast mobile load for small `.xlsx`. | **High corruption risk on complex files:** Re-saving `.xlsx` strips pivot tables, advanced charts, comments & `.xls` completely; **fails PowerPoint requirement**. |
| **6. Syncfusion Community (`xlsio` / JS Spreadsheet) + Custom UI** | **Programmatic `.xlsx` only** (no `.xls` open, no PowerPoint editor). | Revenue/headcount-capped Community License (<$1M rev, <=5 devs, <=10 staff) or ~$1,199+/dev/yr commercial. | Partial offline (`.xlsx` gen) / server conversion for full JS controls. | Custom grid/formula/toolbar UI must be built in Dart/WebView. | Small-Medium APK impact. | Incomplete format coverage (drops `.xls`, `.ppt`, `.pptx`). |

---

## 5. Deep Dive: Requirements Fit Using Extended Collabora Online + WOPI

### 5.1 Excel Editing (`.xls`, `.xlsx`) via Collabora Calc
- **Supported out-of-the-box:** Multiple worksheet tabs, cell values & types, live Calc formula evaluation (`SUM`, `VLOOKUP`, `IF`, financial/date functions), row/column insert/delete/hide/resize, number/currency/date/text styling, borders/fills, merged cells, conditional formatting, tables/filters, embedded charts, and legacy `.xls` + `.xlsx` + `.ods`.
- **Save Without Corrupting Original File:** Collabora keeps untouched OOXML/BIFF structures intact where supported and commits edits via WOPI `PutFile` atomic swap (`backend`), followed by Flutter's atomic `.tmp` staging (`targetFile.tmp` -> `targetFile`), byte-size verification, and pre-save local backup retention option until write completes cleanly.

### 5.2 PowerPoint Editing (`.ppt`, `.pptx`) via Collabora Impress
- **Supported out-of-the-box:** Multi-slide navigation filmstrip, add new slide, duplicate slide, delete slide, drag/reorder slides, edit text boxes & lists, font/color styling, insert local images (requires wiring Android `WebView` file-chooser callback in `webview_flutter_android` / `OfficeEditorScreen`!), resize/reposition/add vector shapes, slide tables, slide layouts/master templates, and legacy `.ppt` + `.pptx` + `.odp`.

### 5.3 Offline Fallback Story (Zero Broken Promises)
- Full WYSIWYG Excel and PowerPoint editing runs when connected to the Collabora WOPI host (explicitly initiated by the user — **zero background auto-upload**).
- When offline, Vertex Docs continues providing:
  1. Honest status notice (`"Full Excel/PowerPoint editing requires connection to the Vertex Docs Office server"`).
  2. Read-only in-app preview via `OfficeDocumentViewerScreen` (for quick inspection of `.xlsx`/`.pptx`/`.csv`) — optionally enhanced in later polish with `sheetNames` tabs for `.xlsx` read-only viewing.
  3. One-tap **"Open with Another App"** via `UniversalDocumentOpener.openWithAnotherApp` (`open_filex`).

---

## 6. Target Integration Architecture Across Vertex Docs

```text
[Entry Points]
  - Library / DocumentDetailSheet ("Open / Preview" & new "Edit in Office Editor" for XLS/XLSX/PPT/PPTX/DOC/DOCX)
  - Android ACTION_VIEW / ACTION_SEND / ACTION_SEND_MULTIPLE (already in AndroidManifest.xml)
  - UniversalDocumentOpener.openInJmDoxs / MultiPdfViewerScreen
       |
       +--> PDF? --------> EditPdfScreen (Untouched Phase 1-6C)
       +--> Images? -----> InAppImageViewerScreen (MultiPdfViewerScreen Tab)
       +--> Offline Word?> WordEditorScreen (Existing quick editor/reading)
       +--> Office File (DOC/DOCX/XLS/XLSX/PPT/PPTX) in MultiPdfViewerScreen Tab OR Detail Sheet:
             |-- [Read-Only Offline Mode] -> OfficeDocumentViewerScreen / WordEditorScreen
             |-- [Edit in Office Editor (Explicit User Action + Consent)]
                   |
                   v
       [OfficeEditorService.startSession(file, doc)]
          - Validates .doc/.docx/.xls/.xlsx/.ppt/.pptx (<= 25 MB)
          - Explicit upload notice / consent before transmitting local file
          - POST /api/office/sessions (JWT + ownership/quota + file bytes)
                   |
                   v
       [Node.js Backend (wopi.routes.ts + WopiService)]
          - Extends OFFICE_EXTENSIONS = {.doc, .docx, .xls, .xlsx, .ppt, .pptx}
          - Stores isolated temp session in wopi_sessions/<uuid><ext> (15m TTL, sliding refresh)
          - Issues signed HMAC WOPI access_token + returns editorUrl + wopiSrc
          - WOPI endpoints: CheckFileInfo, GetFile, LOCK/UNLOCK (409), atomic PutFile
                   |
                   v
       [Collabora Online Server (Separate >= 2 GB RAM Linux/Container Host)]
          - Streams Calc (Excel) / Impress (PowerPoint) / Writer (Word) mobile touch UI
          - Saves edits to Node backend via PutFile; WebView triggers Save/Upload image hooks
                   |
                   v
       [Safe Save-Back -> Managed Local Storage (LocalStorageService / DocumentProvider)]
          - Preserves pre-edit local copy (optional backup or atomic swap)
          - Downloads via GET /api/office/sessions/:id/download
          - Writes atomically via LocalStorageService.writeBytesToManagedVault / .tmp rename
          - Enforces 100 MiB quota pre-check, computes SHA-256, updates DocumentModel metadata
          - Triggers background sync only for already cloud-synced docs if enabled; deletes server session
```

### Key Code-Level Integration Touchpoints

1. **`UniversalDocumentOpener` (`mobile/lib/core/navigation/universal_document_opener.dart`) & `FileTypeRegistry` (`file_type_registry.dart`):**
   - Update `FileTypeRegistry` for `xls`, `xlsx`, `ppt`, `pptx` (`isEditableInApp: true`, `isViewableInApp: true`).
   - Optionally route incoming external Office intents (`.doc`, `.docx`, `.xls`, `.xlsx`, `.ppt`, `.pptx`) or DocumentLibrary "Open in New Tab" cleanly through `ExternalPdfIntentService.openFileInTab(...)` -> `MultiPdfViewerScreen` (sharing the 10-tab browser workspace!).
   - Keep `WordEditorScreen` (offline `.docx` reading/light editing) & `OfficeDocumentViewerScreen` (offline `.xlsx`/`.pptx`/`.csv` preview) as zero-upload fast viewers with an explicit **"Edit in Office Editor (Calc/Impress)"** action button in their AppBar!
2. **`MultiPdfViewerScreen` (`mobile/lib/features/pdf_tools/screens/multi_pdf_viewer_screen.dart`):**
   - Extend `_iconForTab` and `_buildTabContent` beyond PDF/Word/Images so Excel (`.xls`, `.xlsx`) and PowerPoint (`.pptx`, `.ppt`) tabs render cleanly instead of showing `"Unsupported preview format"`.
   - When an Office tab enters full edit mode (`OfficeEditorWidget` / embedded `OfficeEditorScreen`), guard tab switching / closing and `"Close All Tabs"` with `_hasUnsavedChanges` confirmation and trigger WOPI session close + WebView controller disposal on tab close (to cap Android WebView memory across multiple tabs — e.g., limit active heavy `WebView` edit tabs simultaneously, such as max 2–3 active live Collabora WebView sessions out of the 10 open document tabs, suspending inactive Office edit tabs after auto-saving cleanly!).
3. **`ExternalPdfIntentService.validateDocumentFile` (`external_pdf_intent_service.dart:337`):**
   - Add OLE2 magic byte validation (`D0 CF 11 E0 A1 B1 1A E1`) for `.doc`, `.xls`, `.ppt` alongside existing `PK` check for `.docx`, `.xlsx`, `.pptx`.
4. **Backend WOPI Extension (`backend/src/services/wopi.service.ts` & `backend/src/routes/wopi.routes.ts`):**
   - Replace `WORD_EXTENSIONS` with `OFFICE_EXTENSIONS = new Set([".doc", ".docx", ".xls", ".xlsx", ".ppt", ".pptx"])` and MIME mappings in `getCheckFileInfo`.
   - Add subscription/entitlement policy decision (`requireCloudAccess` or explicit rate-limited editing tier), sliding session renewal on active WOPI `REFRESH_LOCK` / `PutFile` (preventing data loss if an edit session exceeds the initial 15-minute `SESSION_TTL_MS`!), orphan disk reaper for expired `wopi_sessions/*` files, and explicit `saveCopy` vs overwrite support.
5. **Managed Local Storage Safety (`mobile/lib/features/office/services/office_editor_service.dart`):**
   - Enforce pre-flight quota check (`LocalStorageService.ensureQuotaForOperation`), compute `sha256`, honor `Write` atomic staging (never truncate original file before verifying complete downloaded bytes), and support **"Save as New Copy"** cleanly alongside **"Save Over Original"** (via collision-safe `LocalStorageService.writeBytesToManagedVault`).
   - Add Android `WebView` file-picker delegate (`setOnShowFileSelector` via `webview_flutter_android`) inside `OfficeEditorScreen` so inserting images from Android Gallery/Files into PowerPoint slides and Excel sheets works cleanly inside Collabora!
6. **PDF Pipeline Isolation:**
   - Existing `EditPdfScreen` and Phase 6B–6C Office-to-PDF conversion pipelines remain completely untouched; optionally add `"Export to PDF"` shortcut routing into `ExcelToPdfScreen` / `PowerpointToPdfScreen` / `WordToPdfScreen`.

---

## 7. Technical Limitations & Risk Matrix

| Risk / Limitation | Severity | Concrete Cause & Impact | Recommended Mitigation |
| :--- | :--- | :--- | :--- |
| **1. Collabora CODE Licensing / SLA Boundary for Production** | **High** | Prebuilt `collabora/code` Docker image is meant for dev/testing/small pilots; no SLA/LTS and Collabora expects COOL Enterprise subscription (or unbranded self-built MPL-2.0 Collabora Online core) for large commercial production. | Keep CODE strictly for local/staging validation; before public production rollout, choose between (a) unbranded pure-MPL-2.0 Collabora Online build on dedicated Linux host, or (b) budgeted `COOL` licensing if revenue justifies SLA. |
| **2. Hosting Separation & RAM Requirements** | **High** | Render Free backend (`512 MB` RAM) cannot run Collabora CODE (`~2 GB` base + `~150–300 MB` RAM per concurrent Excel/PPT session). | Host Collabora on a dedicated Docker/Linux VM (`>= 2–4 GB` RAM, separate from Render API). Never install Collabora or LibreOffice inside Render Free backend. |
| **3. Heavy Multi-Tab Android WebView Memory** | **High** | Opening 10 live `WebView` Collabora sessions simultaneously in `MultiPdfViewerScreen`'s `IndexedStack` will trigger Android WebView `OOM` / renderer kill. | Enforce **max `2–3` active live WebView edit sessions** at a time inside the 10-tab workspace: auto-save/download + close WebView for backgrounded tabs beyond active slots while keeping lightweight read-only/PDF tabs mounted. |
| **4. 15-Minute Session Expiry During Long Edits** | **Medium** | `WopiService` currently hard-expires sessions `15 min` after creation (`L22`, `L177`), even if user is still typing! | Extend `expiresAt` (`L250`) on every `GetFile`, `LOCK`/`REFRESH_LOCK`, and `PutFile` call + implement explicit `/api/office/sessions/:id/keepalive`. |
| **5. Mobile Touch UX & WebView Image Insert** | **Medium** | Collabora's mobile toolbar inside `webview_flutter` requires custom `OnShowFileSelector` Android callback to insert local images into `.pptx`/`.xlsx`, plus smooth pinch/scroll coordination. | Wire `AndroidWebViewController.setOnShowFileSelector` cleanly to `image_picker` / `file_picker` for slide/sheet image insertion; test physical device keyboard resize (`adjustResize`). |
| **6. Format Round-Trip Fidelity Edge Cases** | **Medium** | Complex VBA macros, ActiveX controls, Excel 3D charts, PowerPoint Morph/animations, and obscure Windows fonts (`Calibri`, `Segoe UI`) undergo metric substitution (`Carlito`/`Liberation`) or non-executable macro preservation during editing. | Install metric-compatible font pack (`fonts-crosextra-carlito`, `caladea`, `liberation`, `noto-core`) in Collabora host; display clear user disclosure & keep pre-edit local backup option ("Save a Copy"). |
| **7. Security: WOPI SSRF / Encrypted Doc / Consent** | **Medium** | Malicious external users might supply another user's `sessionId`, send unconsented local docs, or open password-protected `.xlsx`/`.pptx`. | Keep HMAC-SHA256 + `timingSafeEqual`, explicit upload consent dialog in Flutter before creating a session, `userId` ownership check, `25 MB` max ceiling, and handle Collabora password prompts cleanly in WebView. |

---

## 8. Estimated Phased Implementation Stages (Future Roadmap)

Wait for explicit approval before starting any implementation code:

1. **Stage 5C.1 — Backend WOPI Multi-Format & Session Hardening (No UI Breakage):**
   - Extend `WopiService` from `WORD_EXTENSIONS` to all 6 Office formats (`.doc`, `.docx`, `.xls`, `.xlsx`, `.ppt`, `.pptx`) with accurate `CheckFileInfo` metadata, sliding session TTL on lock/save, `PostMessageOrigin` / security checks, and startup orphan session cleanup.
   - Add automated tests extending `backend/src/tests/wopi.test.ts` across Excel & PowerPoint sessions, conflicts, and ownership checks.
2. **Stage 5C.2 — Flutter `OfficeEditorService` & `OfficeEditorScreen` Multi-Format + Image Insert:**
   - Rename/generalize `startWordSession` -> `startSession(File file)` allowing Word, Excel, and PowerPoint (`<= 25 MB`) with explicit upload consent modal matching Phase 6C privacy standards.
   - Add quota pre-checks + **"Save (Atomic Overwrite)"** vs **"Save as Copy"** in `OfficeEditorService`.
   - Wire `webview_flutter_android` `setOnShowFileSelector` so inserting pictures into PowerPoint slides & Excel sheets works on Android.
3. **Stage 5C.3 — Integration into `UniversalDocumentOpener`, `OfficeDocumentViewerScreen`, `DocumentDetailSheet` & `MultiPdfViewerScreen`:**
   - Update `FileTypeRegistry` capability flags cleanly.
   - Add `"Edit in Office Editor"` action to `OfficeDocumentViewerScreen` and `DocumentDetailSheet` for `.xls`/`.xlsx`/`.ppt`/`.pptx`, while keeping offline read-only viewing + `"Open with Another App"` intact.
   - Add Office tab rendering + active-WebView cap (`<= 2–3` live WebView sessions across 10 tabs) + unsaved-change prompt to `MultiPdfViewerScreen`.
4. **Stage 5C.4 — Live Staging Verification with Real Workbooks & Decks (Docker / Linux Host + Physical Android):**
   - Stand up local/staging Collabora container/host with `adb reverse tcp:5000 tcp:5000` and `adb reverse tcp:9980 tcp:9980`.
   - Verify real `.xls`/`.xlsx` (multi-sheet, formulas, charts, row/col edits, merges) and `.ppt`/`.pptx` (add/delete/duplicate/reorder slides, text/shapes/images) round-trip save without corrupting original documents, plus offline/error/regression suites (`Phase 1–6C`).

---

## 9. Final Verdict

- **Go-Forward Recommendation:** Proceed with **extending the existing Collabora Online (`MPL-2.0`) + WOPI + `webview_flutter` integration (Stages 5C.1–5C.4)** after first resolving live testing of the Phase 5B Word vertical slice on a Docker/Linux Collabora host.
- **No-Go Warning:** Do **not** adopt `ONLYOFFICE Community` (AGPL-3.0 network copyleft conflict), `PPTist` (AGPL-3.0), `Univer Pro` (paid XLSX import/export), `ZetaOffice WASM` / `LibreOfficeKit .so` (120–250 MB APK bloat & high mobile OOM risk), or pure-Dart XML cell writers (`excel`/`spreadsheet_decoder`, which drop charts/styles and cannot edit PowerPoint).
