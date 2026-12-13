# Phase 5A: Office Editing Engine Evaluation & Architecture Plan

**Project:** JM Vertex Docs (`Vertex-Docs-Mobile-App-Development`)  
**Scope:** Investigation and architecture recommendation only (no source edits, package installs, license purchases, or server deployments)  
**Date:** 2026-12-10

---

## 1. Existing Application Architecture

### 1.1 Current Viewing, Editing, Saving & Exporting Capabilities
- **PDF Viewing & Editing (Unchanged):** `EditPdfScreen` (`mobile/lib/features/pdf_tools/screens/edit_pdf_screen.dart`) provides full in-app rasterized PDF viewing, Phase 1 pinch-to-zoom, annotations, forms, search, and export.
- **Word (`DOC`, `DOCX`):**
  - `WordPreviewScreen` (`mobile/lib/features/preview/screens/word_preview_screen.dart`) and `DocxImportService` (`mobile/lib/features/editor/services/docx_import_service.dart`) parse basic `.docx` XML paragraphs/tables on-device.
  - `WordEditorScreen` (`mobile/lib/features/editor/screens/word_editor_screen.dart`) provides a custom Flutter rich-text A4 editor (`DocxExportService`, `PdfExportService`), **not** full-fidelity OOXML layout/tables/charts/styles/legacy `.doc` editing.
- **Excel (`XLS`, `XLSX`):**
  - **No** in-app Excel viewer or editor exists (`FileTypeRegistry` sets `isEditableInApp: false`; `UniversalDocumentOpener` falls back to external apps via `open_filex`).
- **PowerPoint (`PPT`, `PPTX`):**
  - **No** in-app PowerPoint viewer or editor exists (`FileTypeRegistry` sets `isViewableInApp: false, isEditableInApp: false`; `UniversalDocumentOpener` falls back to external apps via `open_filex`).
- **Multi-Tab Workspace & Managed Storage (Phases 2–4):**
  - `MultiPdfViewerScreen` + `ExternalPdfIntentService` manage up to 10 tabs with lazy materialization.
  - `ExternalDocumentImportService` + `LocalStorageService` + `DocumentProvider` manage local `vault_documents/<userId>` storage with SHA-256 checksums, atomic `.tmp` staging, and metadata persistence.
- **Backend & WebView Status:**
  - `backend/src/routes/document.routes.ts` provides JWT-authenticated, subscription-gated S3 upload/download/presigned-URL endpoints.
  - `mobile/pubspec.yaml` currently has **no** WebView plugin (`webview_flutter` / `flutter_inappwebview`), and **no** Excel/PowerPoint UI SDKs.

---

## 2. Engine Comparison Table

| Criteria | ONLYOFFICE Docs Developer / Enterprise | Collabora Online (CODE / COOL) | Syncfusion Document Solutions |
|---|---|---|---|
| **DOC / DOCX Editing** | **Full** native OOXML editing (`.docx` native; `.doc` via built-in conversion) | **Full** LibreOffice-engine editing (`.doc`, `.docx`, `.odt`) | **Partial** JS `DocumentEditor` (`.docx`/`.sfdt`); `.doc` requires server conversion; Flutter native UI editor is newer/limited |
| **XLS / XLSX Editing** | **Full** (formulas, pivot tables, charts, formatting, `.xls` via conversion) | **Full** (Calc engine: formulas, charts, `.xls`, `.xlsx`, `.ods`) | **Partial** JS `Spreadsheet` (350+ formulas, charts); Flutter `syncfusion_flutter_xlsio` is programmatic-only (no full Excel UI parity) |
| **PPT / PPTX Editing** | **Full** slide editing, layouts, themes, transitions, `.ppt` via conversion | **Full** (Impress engine: `.ppt`, `.pptx`, `.odp` slide editing) | **Limited** JS/Flutter Presentation SDK focuses on viewing/slideshow & programmatic `.pptx`, not full PowerPoint WYSIWYG slide editing |
| **Formatting Preservation** | **Highest** for Microsoft OOXML (internal model is OOXML) | **High** (occasional minor LibreOffice-to-OOXML layout shifts on complex files) | **Moderate–High** for `.docx`/`.xlsx` via SFDT/JS; weaker on `.doc`/`.ppt`/`.pptx` |
| **Mobile / WebView UI** | Dedicated responsive mobile web editor (`type: "mobile"`) | Responsive mobile webview UI + touch toolbar | Desktop-first JS controls; requires custom responsive CSS/JS wrappers in WebView |
| **Offline Support** | **No** (requires Document Server) | **No** (requires Collabora Online Server) | **Partial** (programmatic Dart libs work offline; full UI controls require web/server or custom Flutter wiring) |
| **Integration Protocol** | Config JSON + JWT + `callbackUrl` save-back | WOPI (`CheckFileInfo`, `GetFile`, `PutFile`) | Custom REST/JS interop bridge + server conversion endpoints |
| **Server Requirements** | Docker/Linux; min 2-core CPU, 2–4 GB RAM, 40 GB disk, 4 GB swap | Docker/Linux; min 2 GB RAM + ~150–300 MB RAM per active document | Separate backend only for conversion/spellcheck if using JS controls |
| **Licensing & Cost** | Commercial proprietary; Developer Edition starts at **250 concurrent connections** (custom quote; AWS Marketplace hourly option) | MPLv2 open-source (`CODE` free for dev/test; `COOL` Enterprise ~$19–$25/user/yr SLA/LTS) | Per-developer/yr (~$1,199+/dev/yr per SDK); free **Community License** only if <$1M revenue, ≤5 devs, ≤10 employees |
| **White-Labeling** | Included in **Developer Edition** | Possible via custom CSS/branding (MPLv2 attribution rules apply) | Full control (custom UI wrapper) |

---

## 3. Verified Format Support & Limitations

- **ONLYOFFICE Docs:** Confirmed official support for editing `.docx`, `.xlsx`, `.pptx`, `.txt`, `.csv`, `.odt`, `.ods`, `.odp` and handling legacy `.doc`, `.xls`, `.ppt` (converted to OOXML on open/save).
- **Collabora Online:** Confirmed official support for `.doc`, `.docx`, `.xls`, `.xlsx`, `.ppt`, `.pptx`, `.odt`, `.ods`, `.odp`, `.csv`, `.txt`.
- **Syncfusion:** Confirmed programmatic Dart `syncfusion_flutter_xlsio` and JS `DocumentEditor`/`Spreadsheet`, **not** a single drop-in Flutter mobile WYSIWYG editor covering `.doc`, `.docx`, `.xls`, `.xlsx`, `.ppt`, and `.pptx` with full slide/chart/formula editing.
- **Confirmed Universal Constraint:** Neither ONLYOFFICE nor Collabora can run a full desktop-fidelity Office editor purely offline inside an Android APK without a server.

---

## 4. Recommended Architecture

### Primary Engine: **ONLYOFFICE Docs Developer Edition**
**Why it fits JM Vertex Docs:**
- Highest OOXML fidelity across **all three** required suites (Word, Excel, PowerPoint), including tables, images, charts, Excel formulas, and slide layouts.
- Dedicated mobile web editor (`editorConfig.type = "mobile"`) renders cleanly inside an Android WebView (`webview_flutter` or `flutter_inappwebview`).
- White-label support matches JM Doxs branding.
- Existing `EditPdfScreen` remains 100% untouched.

### Alternative Engine: **Collabora Online (CODE for staging -> COOL Enterprise for production)**
**Why it is the best alternative:**
- Zero upfront license barrier during development (`CODE` Docker image) and predictable per-user pricing (`~$19–$25/user/year`) if ONLYOFFICE Developer's 250-connection minimum quote exceeds initial launch budget.
- Standard WOPI protocol integrates cleanly with Node.js/Express.

### End-to-End Vertex Docs Integration Flow (Primary Architecture)
1. **Launching from Flutter:**
   - User opens a `.doc`, `.docx`, `.xls`, `.xlsx`, `.ppt`, `.pptx` file from Library, External Intent, or `MultiPdfViewerScreen`.
   - When online and user taps **Edit in Office Editor**, Flutter opens an `OfficeEditorWebViewTab` inside `MultiPdfViewerScreen` (`ValueKey(tab.eventId)`).
   - When offline, Vertex Docs falls back to `WordPreviewScreen` (for `.docx`), text preview (for `.txt`/`.csv`), or a clear offline notice + **Open with Another App** (`open_filex`) — **never** failing silently.
2. **Loading Managed Local Documents (No Auto-Upload):**
   - Local files in `vault_documents/<userId>` are **never** uploaded automatically in the background.
   - Only when the user explicitly initiates an Office edit session does Flutter upload that single document to a short-lived, authenticated editing session endpoint on the Vertex Docs Node.js backend (`POST /api/office/sessions`), receiving a signed ONLYOFFICE config JSON (with JWT) and WebView URL.
3. **Save-Back to Managed Storage:**
   - ONLYOFFICE Document Server POSTs updated bytes to the backend's JWT-verified `callbackUrl` (`POST /api/office/callback`) on save/close.
   - Flutter polls/receives the save-ready event (or triggers force-save before closing a tab), downloads the updated file atomically via `.tmp` staging into `vault_documents/<userId>`, updates `checksumSha256`, `fileSizeBytes`, and `updatedAt` in `DocumentProvider`, and purges the temporary server session file.
4. **Temporary Files, Failures & Unsaved Edits:**
   - Backend session files live in an isolated temp store with strict TTL cleanup (e.g., 1 hour after session close).
   - On network drop or callback failure, the previous local file in `vault_documents/` remains intact (atomic `.tmp` swap never overwrites with partial data), and the user sees a Retry / Save Copy option.
   - `MultiPdfViewerScreen` tracks dirty/unsaved state per tab and prompts before closing an active Office tab.
5. **Authentication & Security:**
   - All `/api/office/*` endpoints require valid user JWT (`authenticateToken`), verify document/session ownership, sign ONLYOFFICE payloads with `ONLYOFFICE_JWT_SECRET`, and use HTTPS/TLS exclusively (`usesCleartextTraffic="false"`).
   - ONLYOFFICE Document Server runs in an isolated container/service behind a reverse proxy with no direct database or S3 credential access.

---

## 5. Phased Implementation Roadmap (Future Phases)

1. **Phase 5B – Infrastructure & Backend Bridge:**
   - Deploy staging ONLYOFFICE Document Server (Docker, 4 GB RAM, 40 GB disk) and add Node.js `/api/office/sessions`, `/api/office/file/:sessionId`, and JWT-verified `/api/office/callback` endpoints (no changes to Razorpay or existing PDF routes).
2. **Phase 5C – Word Editor Integration (`DOC`, `DOCX`):**
   - Add WebView plugin (`webview_flutter` or `flutter_inappwebview`), implement `OfficeEditorTabView` in `MultiPdfViewerScreen`, wire atomic save-back to `vault_documents/`, and test formatting/tables/images.
3. **Phase 5D – Excel Editor Integration (`XLS`, `XLSX`):**
   - Enable `isViewableInApp` / `isEditableInApp` for `.xls`/`.xlsx`, test formulas, multi-sheet navigation, charts, and mobile touch scrolling/zoom inside WebView.
4. **Phase 5E – PowerPoint Editor Integration (`PPT`, `PPTX`):**
   - Enable `.ppt`/`.pptx` in `FileTypeRegistry` and `MultiPdfViewerScreen`, test slide layouts, themes, text/image editing, and save-back.
5. **Phase 5F – Multi-Tab, Security & Performance Hardening:**
   - Enforce 10-tab lifecycle (suspending/disposing WebViews cleanly on tab close, prompting on unsaved edits), verify JWT tampering rejection, TTL temp cleanup, and physical Android device testing across low/medium network conditions.

---

## 6. Risks & Unresolved Decisions

1. **Licensing Quote Needed:** ONLYOFFICE Docs Developer Edition requires a formal sales quotation (250-connection minimum); if budget requires a smaller/cheaper starting footprint, **Collabora Online (`CODE` -> `COOL`)** is the ready fallback.
2. **Hosting Footprint:** Render's standard Node web service cannot host ONLYOFFICE Document Server inside the same small dyno; a dedicated Docker VM/service (2–4 GB RAM, 40 GB disk) is required.
3. **Offline Editing Expectation:** Users expecting full Excel/PowerPoint editing completely offline must be informed that rich Office editing requires connectivity to the Vertex Docs Document Server.
4. **WebView Plugin Choice:** Decide between `webview_flutter` (official Flutter team, lighter) and `flutter_inappwebview` (richer download/file-input hooks) before Phase 5C.

---

**Next Step:** Investigation is complete. Stopping here and awaiting your approval on engine choice (ONLYOFFICE Docs Developer vs. Collabora Online) and hosting/licensing budget before starting Phase 5B.
