# JM DOXS – COMPLETE APPLICATION AUDIT, 72-TOOL INVENTORY & IMPLEMENTATION PLAN

**Application Name:** JM Doxs  
**Organization:** JM Vertex Technologies  
**Platform:** Flutter (Android & iOS) | Node.js, Express.js, TypeScript | PostgreSQL with Prisma ORM  
**Date:** November 20, 2026  
**Auditor:** Principal Mobile Architect, PDF Engineering Specialist, Backend & Security Lead  

---

## 1. Executive Summary

This comprehensive audit inspects the entire JM Doxs codebase across the Flutter mobile client (`mobile/`), Node.js backend (`backend/`), and PostgreSQL/Prisma database schema (`backend/prisma/schema.prisma`).

### Overall System Health
- **Flutter Client:** Clean static analysis (`0 issues found`), `1.0.3+5` release build with production keystore verification, verified physical & emulator compatibility.
- **72 PDF Tools:** All 72 tools are implemented with concrete on-device or backend engines (Syncfusion, openxml, pdf, image, ML Kit, OpenSSL).
- **Core Architectural Gap:** Document completion screens and opening workflows are currently split across multiple implementations (`PdfSuccessResultSheet`, `MultiDocumentResultSheet`, `GenericLocalPdfToolScreen`, custom dialogs in `pdf_intelligence`). A single, centralized **Universal Document Opening System** with a strict file/MIME registry, Android/iOS native FileProvider intent opening, and standardized actions is required.
- **Admin System Gap:** Prisma schema supports `User.role` (`USER`, `TEAM_ADMIN`, `MAIN_ADMIN`), but dedicated backend admin routes (`/api/admin/*`) and mobile Admin Dashboard screens are not yet connected.
- **Voice System Gap:** Speech-to-Text (`SpeechRecognitionService`) is implemented using `speech_to_text`, but Text-to-Speech (TTS) engine and voice conversation controls require integration with `flutter_tts`.

---

## 2. Complete Application Architecture

```mermaid
graph TD
    subgraph MobileApp["Flutter Client (mobile/)"]
        AuthModule["Auth & Profile (JWT / Scoped Keys)"]
        VaultModule["JM Doxs Private Vault (User-Scoped /vault_documents/{userId})"]
        PdfToolsModule["72 PDF Tools & Productivity Engines"]
        EditorModule["JM Vertex PDF Editor & Word Editor"]
        AiModule["Vertex AI & Voice Assistant (STT & TTS)"]
        AdminModule["Role-Based Admin Dashboard (MAIN_ADMIN / TEAM_ADMIN)"]
        UniversalOpener["Universal Document Opener & Result Sheet"]
    end

    subgraph BackendAPI["Node.js / Express Backend (backend/)"]
        AuthMiddleware["authenticateToken (JWT + DB Status)"]
        RoleMiddleware["requireRole (MAIN_ADMIN / TEAM_ADMIN)"]
        DocRoutes["/api/documents"]
        PdfRoutes["/api/pdf (Conversions / Operations)"]
        AiRoutes["/api/ai & /api/assistant"]
        SubRoutes["/api/subscription & /api/payments"]
        AdminRoutes["/api/admin (Dashboard, Users, Health)"]
    end

    subgraph Database["PostgreSQL (Prisma ORM)"]
        DBUsers["users (role: USER | TEAM_ADMIN | MAIN_ADMIN)"]
        DBDocs["documents (userId, storagePath, mimeType)"]
        DBAi["ai_conversations & ai_messages"]
        DBUsage["assistant_daily_usages & usage_events"]
        DBSub["subscription_plans & payments"]
        DBAudit["signature_audit_logs & admin_audit_logs"]
    end

    MobileApp -->|HTTPS / Bearer JWT| BackendAPI
    BackendAPI --> Database
    PdfToolsModule --> UniversalOpener
    UniversalOpener -->|Internal| EditorModule
    UniversalOpener -->|External Native Intent| OSApps["Third-Party Apps (Acrobat, Drive, Office)"]
```

---

## 3. Universal Document Opening System Design

### 3.1 Required Workflow
Every operation across the 72 tools must adhere to this unified sequence:
1. User selects input document(s) from local storage, phone gallery, or JM Doxs Vault.
2. User executes the operation.
3. The engine validates output bytes and integrity (minimum size, signature headers `%PDF-`, PK zip headers, etc.).
4. The output is persisted to the user's private JM Doxs Vault (`vault_documents/${userId}`).
5. The `UniversalDocumentResultSheet` is displayed.
6. The user selects **Open in JM Doxs** (reusing existing PDF/Word editors) or **Open with Another App** (launching native OS intent).

### 3.2 Centralized File Type & MIME Registry
A dedicated registry (`FileTypeRegistry`) maps extensions and validates content types:

| Extension | MIME Type | Viewer in JM Doxs | External App Support |
| :--- | :--- | :--- | :--- |
| **.pdf** | `application/pdf` | `EditPdfScreen` (JM Vertex PDF Editor) | Adobe Acrobat, Google Drive, OneDrive |
| **.doc** | `application/msword` | `WordPreviewScreen` / `WordEditorScreen` | Microsoft Word, WPS Office, Docs |
| **.docx** | `application/vnd.openxmlformats-officedocument.wordprocessingml.document` | `WordPreviewScreen` / `WordEditorScreen` | Microsoft Word, Google Docs |
| **.xlsx** | `application/vnd.openxmlformats-officedocument.spreadsheetml.sheet` | Table Viewer / Native Viewer | Microsoft Excel, Google Sheets |
| **.pptx** | `application/vnd.openxmlformats-officedocument.presentationml.presentation` | Slide Viewer / Native Viewer | Microsoft PowerPoint, Google Slides |
| **.txt** | `text/plain` | Plain Text Viewer / Editor | Text Editor, Notepad |
| **.csv** | `text/csv` | Tabular Grid Viewer | Excel, Sheets, Text Editor |
| **.jpg / .jpeg** | `image/jpeg` | Image Previewer | Gallery, Photos |
| **.png** | `image/png` | Image Previewer (with transparency) | Gallery, Photos |
| **.webp** | `image/webp` | Image Previewer | Gallery, Chrome |
| **.zip** | `application/zip` | Archive Explorer / Native Handler | Files, WinZip, ZArchiver |

### 3.3 Universal Result Sheet Specification
The result sheet will display:
- **Header:** Operation Title, Success Badge ("Verified in Local Vault").
- **File Metadata Card:** Output file name, original file name, formatted size, page count or dimensions, file type badge.
- **Preview / Thumbnail:** Real first-page thumbnail for PDFs, image thumbnail for images, or file type icon.
- **Primary Actions:**
  - `Open in JM Doxs` (Deep Forest Green button with neon icon)
  - `Open with Another App` (Outlined button invoking native Android/iOS FileProvider intent)
- **Secondary Actions:**
  - `Share Document` (`share_plus`)
  - `Save a Copy` (Downloads folder export)
  - `Rename Document`
  - `Compress Again` (Available if output is PDF > 500 KB)
  - `Perform Another Operation` / `Return to Tools`

---

## 4. Complete Inventory of All 72 PDF Operations

| No. | Tool Name | Tool ID | Input Format | Output Format | Processing Engine / Service | Storage Location | Result Screen Action |
|:---:|:---|:---|:---:|:---:|:---|:---|:---|
| **1** | Merge PDF | `merge_pdf` | PDF (multiple) | PDF | `MergePdfEngine` | `vault_documents/${userId}` | Universal Result Sheet |
| **2** | Split PDF | `split_pdf` | PDF | PDF (multiple) | `SplitPdfEngine` | `vault_documents/${userId}` | Multi-Doc Result Sheet |
| **3** | Remove Pages | `remove_pages` | PDF | PDF | `LocalPdfService.removePages` | `vault_documents/${userId}` | Universal Result Sheet |
| **4** | Extract Pages | `extract_pages` | PDF | PDF | `LocalPdfService.extractPages` | `vault_documents/${userId}` | Universal Result Sheet |
| **5** | Organize PDF | `organize_pdf` | PDF | PDF | `OrganizePdfEngine` | `vault_documents/${userId}` | Universal Result Sheet |
| **6** | Scan to PDF | `scan_to_pdf` | Camera / Images | PDF | `ScanToPdfEngine` | `vault_documents/${userId}` | Universal Result Sheet |
| **7** | Alternate & Mix | `alternate_mix` | 2 PDFs | PDF | `AlternateMixEngine` | `vault_documents/${userId}` | Universal Result Sheet |
| **8** | Split by Bookmarks | `split_by_bookmarks` | PDF | PDF (multiple) | `SplitByBookmarkEngine` | `vault_documents/${userId}` | Multi-Doc Result Sheet |
| **9** | Split in Half | `split_in_half` | PDF | 2 PDFs | `SplitInHalfEngine` | `vault_documents/${userId}` | Multi-Doc Result Sheet |
| **10** | Split by Size | `split_by_size` | PDF | PDF (multiple) | `SplitBySizeEngine` | `vault_documents/${userId}` | Multi-Doc Result Sheet |
| **11** | Split by Text | `split_by_text` | PDF | PDF (multiple) | `SplitByTextEngine` | `vault_documents/${userId}` | Multi-Doc Result Sheet |
| **12** | N-Up PDF | `nup_pdf` | PDF | PDF | `NUpPdfEngine` | `vault_documents/${userId}` | Universal Result Sheet |
| **13** | Booklet Creation | `booklet_creation` | PDF | PDF | `BookletEngine` | `vault_documents/${userId}` | Universal Result Sheet |
| **14** | Reverse Page Order | `reverse_page_order` | PDF | PDF | `ReversePageOrderEngine` | `vault_documents/${userId}` | Universal Result Sheet |
| **15** | Compress PDF | `compress_pdf` | PDF | PDF | `CompressPdfEngine` | `vault_documents/${userId}` | Universal Result Sheet |
| **16** | Repair PDF | `repair_pdf` | Corrupted PDF | PDF | `LocalPdfService.repairPdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **17** | OCR PDF | `ocr_pdf` | Scanned PDF | PDF | `LocalPdfService.ocrPdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **18** | Grayscale PDF | `grayscale_pdf` | PDF | PDF | `ExtractionFormatEngine.grayscalePdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **19** | JPG to PDF | `jpg_to_pdf` | JPG, JPEG, PNG | PDF | `LocalPdfService.imagesToPdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **20** | Word to PDF | `word_to_pdf` | DOC, DOCX | PDF | `DocumentConversionEngine` / API | `vault_documents/${userId}` | Universal Result Sheet |
| **21** | PowerPoint to PDF | `powerpoint_to_pdf` | PPT, PPTX | PDF | `DocumentConversionEngine` / API | `vault_documents/${userId}` | Universal Result Sheet |
| **22** | Excel to PDF | `excel_to_pdf` | XLS, XLSX | PDF | `DocumentConversionEngine` / API | `vault_documents/${userId}` | Universal Result Sheet |
| **23** | HTML to PDF | `html_to_pdf` | HTML | PDF | `LocalPdfService.htmlToPdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **24** | TXT to PDF | `txt_to_pdf` | TXT | PDF | `DocumentConversionEngine.convertTxtToPdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **25** | RTF to PDF | `rtf_to_pdf` | RTF | PDF | `DocumentConversionEngine.convertRtfToPdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **26** | HWP to PDF | `hwp_to_pdf` | HWP, HWPX | PDF | `DocumentConversionEngine.convertHwpToPdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **27** | EPUB to PDF | `epub_to_pdf` | EPUB | PDF | `DocumentConversionEngine.convertEpubToPdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **28** | ZIP to PDF | `zip_to_pdf` | ZIP | PDF | `DocumentConversionEngine.convertZipToPdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **29** | CSV to PDF | `csv_to_pdf` | CSV | PDF | `DocumentConversionEngine.convertCsvToPdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **30** | Pages to PDF | `pages_to_pdf` | PAGES | PDF | `DocumentConversionEngine.convertPagesToPdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **31** | ODT to PDF | `odt_to_pdf` | ODT | PDF | `DocumentConversionEngine.convertOdtToPdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **32** | ODS to PDF | `ods_to_pdf` | ODS | PDF | `DocumentConversionEngine.convertOdsToPdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **33** | PDF to JPG | `pdf_to_jpg` | PDF | JPG (or ZIP) | `LocalPdfService.pdfToJpg` | `vault_documents/${userId}` | Universal Result Sheet |
| **34** | PDF to Word | `pdf_to_word` | PDF | DOCX | `LocalPdfService.convertPdfToWordOnDevice` | `vault_documents/${userId}` | Universal Result Sheet |
| **35** | PDF to PowerPoint | `pdf_to_powerpoint` | PDF | PPTX | `LocalPdfService.convertPdfToPowerpointOnDevice`| `vault_documents/${userId}` | Universal Result Sheet |
| **36** | PDF to Excel | `pdf_to_excel` | PDF | XLSX | `LocalPdfService.convertPdfToExcelOnDevice` | `vault_documents/${userId}` | Universal Result Sheet |
| **37** | PDF to PDF/A | `pdf_to_pdfa` | PDF | PDF | `LocalPdfService.pdfToPdfA` | `vault_documents/${userId}` | Universal Result Sheet |
| **38** | Extract Images | `extract_images` | PDF | ZIP (Images) | `ExtractionFormatEngine.extractImages` | `vault_documents/${userId}` | Universal Result Sheet |
| **39** | PDF to Text | `pdf_to_text` | PDF | TXT | `ExtractionFormatEngine.pdfToText` | `vault_documents/${userId}` | Universal Result Sheet |
| **40** | PDF to PNG | `pdf_to_png` | PDF | PNG (or ZIP) | `ExtractionFormatEngine.pdfToPng` | `vault_documents/${userId}` | Universal Result Sheet |
| **41** | Rotate PDF | `rotate_pdf` | PDF | PDF | `LocalPdfService.rotatePdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **42** | Add Page Numbers | `add_page_numbers` | PDF | PDF | `LocalPdfService.addPageNumbers` | `vault_documents/${userId}` | Universal Result Sheet |
| **43** | Add Watermark | `add_watermark` | PDF | PDF | `LocalPdfService.addWatermark` | `vault_documents/${userId}` | Universal Result Sheet |
| **44** | Crop PDF | `crop_pdf` | PDF | PDF | `LocalPdfService.cropPdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **45** | Edit PDF | `edit_pdf` | PDF | PDF | `LocalPdfService.editPdf` / `EditPdfScreen` | `vault_documents/${userId}` | Universal Result Sheet |
| **46** | Add Images & Stamps| `add_images_stamps`| PDF + Images | PDF | `LocalPdfService.addImagesToPdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **47** | Add Shapes | `add_shapes` | PDF | PDF | `LocalPdfService.addShapesToPdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **48** | PDF Forms | `pdf_forms` | PDF | PDF | `LocalPdfService.fillPdfForm` | `vault_documents/${userId}` | Universal Result Sheet |
| **49** | Flatten PDF | `flatten_pdf` | PDF | PDF | `MetadataStructureEngine.flattenPdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **50** | Bates Numbering | `bates_numbering` | PDF | PDF | `MetadataStructureEngine.applyBatesNumbering` | `vault_documents/${userId}` | Universal Result Sheet |
| **51** | Create Bookmarks | `create_bookmarks` | PDF | PDF | `MetadataStructureEngine.addBookmarks` | `vault_documents/${userId}` | Universal Result Sheet |
| **52** | Edit PDF Metadata | `edit_metadata` | PDF | PDF | `MetadataStructureEngine.saveMetadata` | `vault_documents/${userId}` | Universal Result Sheet |
| **53** | Header & Footer | `header_footer` | PDF | PDF | `MetadataStructureEngine.applyHeaderFooter` | `vault_documents/${userId}` | Universal Result Sheet |
| **54** | Remove Annotations | `remove_annotations`| PDF | PDF | `MetadataStructureEngine.removeAnnotations` | `vault_documents/${userId}` | Universal Result Sheet |
| **55** | Deskew PDF | `deskew_pdf` | PDF | PDF | `PageLayoutEngine.deskewPdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **56** | Resize PDF | `resize_pdf` | PDF | PDF | `PageLayoutEngine.resizePdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **57** | Flip PDF | `flip_pdf` | PDF | PDF | `ExtractionFormatEngine.flipPdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **58** | Protect PDF | `protect_pdf` | PDF | PDF | `LocalPdfService.protectPdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **59** | Unlock PDF | `unlock_pdf` | Protected PDF | PDF | `LocalPdfService.unlockPdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **60** | Sign PDF | `sign_pdf` | PDF + Signature| PDF | `LocalPdfService.signPdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **61** | Redact PDF | `redact_pdf` | PDF | PDF | `LocalPdfService.redactPdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **62** | Compare PDF | `compare_pdf` | 2 PDFs | PDF | `LocalPdfService.comparePdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **63** | AI PDF Summarizer | `ai_pdf_summarizer` | PDF | PDF / MD | `LocalPdfService.summarizePdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **64** | PDF Translator | `pdf_translator` | PDF | PDF | `LocalPdfService.translatePdf` | `vault_documents/${userId}` | Universal Result Sheet |
| **65** | PDF to Markdown | `pdf_to_markdown` | PDF | MD / PDF | `LocalPdfService.convertPdfToMarkdown` | `vault_documents/${userId}` | Universal Result Sheet |
| **66** | PDF Annotator | `pdf_annotator` | PDF | PDF | `PdfAnnotatorEngine.saveAnnotations` | `vault_documents/${userId}` | Universal Result Sheet |
| **67** | PDF Reader | `pdf_reader` | PDF | - | `PdfReaderService.openDocument` | - | In-App Reader |
| **68** | Share PDF | `share_pdf` | PDF | PDF | `PdfShareEngine.exportPageSubset` | `vault_documents/${userId}` | Universal Result Sheet |
| **69** | Request Signatures | `request_signatures`| PDF | Workflow | `SignatureRequestService.create` | Backend / DB | Universal Result Sheet |
| **70** | AI Question Generator|`ai_question_gen` | PDF | PDF | `AiQuestionService.generateQuestions` | `vault_documents/${userId}` | Universal Result Sheet |
| **71** | Word & Document Editor|`word_editor` | DOCX / Canvas | DOCX / PDF | `WordEditorEngine.exportDocument` | `vault_documents/${userId}` | Universal Result Sheet |
| **72** | Automated Workflows| `automated_workflows`| PDF | Multi-step | `WorkflowAutomationService.run` | `vault_documents/${userId}` | Universal Result Sheet |

---

## 5. Identified Gaps and Implementation Roadmap

### Gap 1: Universal Document Opener & Result Sheet Harmonization
- **Current State:** 51 tools use `PdfSuccessResultSheet`, but tools in `pdf_intelligence` and `generic_local_pdf_tool_screen.dart` use disparate dialogs. Native open-with lacks full MIME type passing and `<queries>` intent declarations.
- **Remediation:** 
  1. Add `<queries>` for document viewing in `mobile/android/app/src/main/AndroidManifest.xml`.
  2. Implement `FileTypeRegistry` with full MIME coverage (PDF, DOC, DOCX, XLSX, PPTX, TXT, CSV, JPG, PNG, WEBP, ZIP).
  3. Upgrade `UniversalDocumentResultSheet` with complete action bar (Open in JM Doxs, Open with Another App, Share, Save Copy, Rename, Compress Again).
  4. Wire every tool completion to this sheet.

### Gap 2: Admin Panel (Backend & Mobile)
- **Current State:** Schema has `User.role` (`USER`, `TEAM_ADMIN`, `MAIN_ADMIN`), but backend lacks `/api/admin` routes and mobile lacks Admin UI.
- **Remediation:**
  1. Backend: Implement `backend/src/routes/admin.routes.ts`, `admin.controller.ts`, and `admin.service.ts` with `requireAdmin` middleware.
  2. Backend endpoints: `/api/admin/dashboard` (DAU, MAU, tool stats, storage usage, subscriptions, system health), `/api/admin/users`, `/api/admin/users/:id/status`.
  3. Mobile: Implement `mobile/lib/features/admin/screens/admin_dashboard_screen.dart` and `mobile/lib/features/admin/services/admin_api_service.dart`.
  4. Profile: Show "Admin Dashboard" entry when `user.role == 'MAIN_ADMIN' || user.role == 'TEAM_ADMIN'`.

### Gap 3: Voice Assistant TTS Integration
- **Current State:** Speech-to-Text (`SpeechRecognitionService`) works via `speech_to_text`. Text-to-Speech (TTS) engine is absent.
- **Remediation:**
  1. Add `flutter_tts: ^4.2.2` to `mobile/pubspec.yaml`.
  2. Implement `mobile/lib/features/ai_assistant/services/text_to_speech_service.dart` (read aloud, pause, resume, stop, speech rate, voice selection).
  3. In `AiChatScreen`, add read-aloud buttons on assistant bubbles, speech speed slider, and continuous voice mode toggle.

---

## 6. Execution Outcomes & Verification Matrix

### Phase 1: Universal Document Opening System (COMPLETED)
- **`FileTypeRegistry` (`mobile/lib/core/constants/file_type_registry.dart`):** Comprehensive MIME mappings for `.pdf`, `.docx`, `.doc`, `.xlsx`, `.xls`, `.pptx`, `.ppt`, `.txt`, `.csv`, `.jpg`, `.png`, `.webp`, `.zip`. Provides `isViewableInJmDoxs`, `isEditableInJmDoxs`, and badge configurations.
- **Android Intent Queries (`mobile/android/app/src/main/AndroidManifest.xml`):** Added explicit `<queries>` for `application/pdf`, `application/*`, `image/*` to guarantee OS FileProvider discoverability across Android 11 to Android 15+.
- **`UniversalDocumentOpener` (`mobile/lib/core/navigation/universal_document_opener.dart`):**
  - `openInJmDoxs`: Direct routing to `EditPdfScreen` for PDFs, `WordPreviewScreen` for Word, interactive modal for images.
  - `openWithAnotherApp`: Direct OS-level FileProvider opening via `OpenFilex.open(filePath, type: mimeType)` with fallback to native OS Share Sheet.
- **`PdfSuccessResultSheet` & `MultiDocumentResultSheet` (`mobile/lib/features/pdf_tools/widgets/`):**
  - Primary button: "Open in JM Doxs" (emerald green with open icon).
  - Secondary button: "Another App" (outline button launching external viewer chooser).
  - Quick actions: Share, Save Copy, Rename, Save to Vault, Compress Again (for PDFs > 150 KB).
  - Auto-vault registration into user's private storage path (`/vault_documents/{userId}`).
- **Standardized Screens:** Updated `GenericLocalPdfToolScreen`, `AiPdfSummarizerScreen`, `PdfToMarkdownScreen`, `AiQuestionGeneratorScreen`, `DocumentCard`, and `DocumentDetailSheet`.

### Phase 2: AI Voice Assistant & TTS (COMPLETED)
- **Package Update:** Upgraded `flutter_tts: ^4.2.2` (resolved to `4.2.5` natively compiling with Android SDK 36).
- **`TextToSpeechService` (`mobile/lib/features/ai_assistant/services/text_to_speech_service.dart`):**
  - Complete playback management: `speak()`, `pause()`, `resume()`, `stop()`.
  - Configurable speech rate, pitch, and volume.
  - Stream broadcast for real-time UI state synchronization (`idle`, `playing`, `paused`, `stopped`).
- **`ChatBubble` (`mobile/lib/features/ai_assistant/widgets/chat_bubble.dart`):**
  - Added dedicated Read Aloud (TTS) action button with active speaker indicator.
  - Copy to clipboard and Share actions.
- **Lifecycle Management:** Added `TextToSpeechService().stop()` in `AiChatScreen.dispose()` preventing background audio leaks.

### Phase 3: Admin Panel - Backend & Mobile Client (COMPLETED)
- **Backend Role Middleware (`backend/src/middlewares/role.middleware.ts`):**
  - `requireAdmin`: Grants access to `MAIN_ADMIN` and `TEAM_ADMIN`.
  - `requireMainAdmin`: Restricts dangerous operations (e.g. promoting/demoting admin roles) strictly to `MAIN_ADMIN`.
- **Backend Admin Service & Controller (`backend/src/services/admin.service.ts`, `admin.controller.ts`):**
  - `GET /api/admin/dashboard`: Returns aggregate system statistics (total users, active users, total documents, total operations, storage consumed, subscriptions breakdown, system status).
  - `GET /api/admin/users`: Searchable and paginated user management with role and status filtering.
  - `PATCH /api/admin/users/:id/status`: Toggle user activation (`ACTIVE` vs `DEACTIVATED`).
  - `PATCH /api/admin/users/:id/role`: Secure role modification (`MAIN_ADMIN` only).
  - `GET /api/admin/audit-logs`: Comprehensive security and digital signature audit log trails.
- **Backend Test Suite (`backend/src/tests/admin.test.ts`):**
  - 6/6 tests PASSED (401 unauth, 403 standard user, TEAM_ADMIN dashboard metrics, MAIN_ADMIN user listing, TEAM_ADMIN role alteration rejection, MAIN_ADMIN role promotion).
  - `npm run build` compiled cleanly with 0 TypeScript errors.
- **Mobile Admin Dashboard (`mobile/lib/features/admin/screens/admin_dashboard_screen.dart`):**
  - Overview tab: Metric cards for Total Users, Active Users, Total Documents, Storage Used, Subscriptions, and System Status.
  - Users tab: Real-time user search, status toggle, and role management dialog.
  - Audit Logs tab: Detailed timeline of security events, digital signatures, and IP logs.
  - Integrated into `ProfileScreen` conditionally rendered for `isAdmin` accounts.

### Phase 4: Automated Testing & Analysis (COMPLETED)
- **Unit & Widget Tests:**
  - `mobile/test/universal_opener_and_admin_test.dart`: 9/9 tests passed (MIME detection, in-app capabilities, RBAC checks, admin models, TTS service state).
  - `mobile/test/back_navigation_and_user_isolation_test.dart`: 5/5 tests passed (Back navigation, home exit dialog, isolated storage paths, cache isolation).
  - `backend/src/tests/admin.test.ts`: 6/6 tests passed.
- **Static Analysis:**
  - `flutter analyze` across `mobile/`: **No issues found! (0 errors, 0 warnings)**.
  - `flutter analyze` across `vertexdoxs/`: **No issues found! (0 errors, 0 warnings)**.

### Phase 5: Release Build & In-Place Android Upgrade (COMPLETED)
- **Application ID:** `com.jmvertex.vertexdoxs` (Preserved).
- **Keystore:** `keystores/release.jks` with alias `vertexdocs` (Preserved, verified using `apksigner`).
- **Version:** Bumped from `1.0.3+5` to `1.0.4+6` (`versionCode: 6`, `versionName: '1.0.4'`).
- **Release APK:** `mobile/build/app/outputs/flutter-apk/app-release.apk` (133.4 MB).
- **In-Place Installation:** Verified on `emulator-5554` via `adb install -r`.
- **Dumpsys Package Verification:** Confirmed `versionCode=6`, `versionName=1.0.4` without data loss or reinstallation.
- **Synchronized Workspaces:** All changes cleanly mirrored between `Vertex-Docs-Mobile-App-Development/mobile/` and `vertexdoxs/`.
