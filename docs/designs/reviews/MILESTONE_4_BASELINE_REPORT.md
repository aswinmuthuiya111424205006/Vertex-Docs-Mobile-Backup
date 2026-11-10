# Milestone 4: PDF Tools & Processing — Baseline Pre-Implementation Report

**Project:** Vertex Docs Mobile App & Cloud Vault Backend  
**Date:** 2026-11-05  
**Review Type:** Pre-Implementation Architectural Gap Analysis & Baseline Inspection  
**Scope:** Phase 4 — Milestone 4: PDF Tools & Processing  
**Status:** **INSPECTION COMPLETE — READY FOR IMPLEMENTATION**

---

## 1. Context & Objectives

Milestones 1 (Database & Authentication), 2 (Authorization), and 3 (Document Management Core) established:
- Secure JWT authentication with refresh token rotation.
- Tenant isolation with strict document ownership scoping (`WHERE userId = :userId`).
- Free Tier quota entitlement of 100 MiB (`104,857,600` bytes) with atomic row locking (`SELECT ... FOR UPDATE`) and HTTP 413 `STORAGE_QUOTA_EXCEEDED`.
- Document CRUD, file validation, pagination, title search, category filter, dynamic sorting, inline preview (`GET /:id/preview`), streaming download (`GET /:id/download`), and resilient deletion.

The objective of **Milestone 4: PDF Tools & Processing** is to implement and connect the full suite of PDF manipulation and analysis capabilities across the Node.js/Express backend and the Flutter mobile client:
1. **Merge multiple PDF files** (with bounded memory and max file/size limits).
2. **Split PDF files** into individual or partitioned documents.
3. **Extract selected pages** into a newly generated PDF.
4. **Reorder PDF pages** according to custom 1-indexed sequences.
5. **Rotate selected pages** (90°, 180°, 270°).
6. **Compress PDF files** (stream optimization and object stream packing).
7. **Retrieve comprehensive PDF metadata** (page count, dimensions, encryption status, author, title, file size).

---

## 2. Existing Component Inspection

### 2.1 Git Working Tree & Branch
- **Branch:** `main`
- **Status:** Clean build, 0 compiler errors, all previous milestone tests passing (18/18 Document Management, 14/14 Authorization, 10/10 PDF Merge, 52/52 Flutter tests).
- **Working Tree:** Uncommitted additions from Milestones 1–3 present and verified.

### 2.2 Backend PDF Processing Architecture

#### 2.2.1 `backend/src/services/pdf.service.ts`
- Currently provides:
  - `mergePdfBuffers(buffers)`: Uses `pdf-lib` to create a merged PDF. Checks password protection/encryption and 0-page documents.
  - `inspectPdf(buffer)`: Returns `pageCount` and `isEncrypted`.
- **Gaps Identified**:
  - Lacks magic bytes signature validation (`%PDF-` header check).
  - Lacks `splitPdf` (splitting a PDF into separate pages or ranges).
  - Lacks `extractPages` (extracting a specific subset of 1-indexed pages).
  - Lacks `reorderPages` (reordering pages by an index array).
  - Lacks `rotatePages` (rotating specific or all pages by 90/180/270 degrees).
  - Lacks `compressPdf` (compressing content streams and object streams via `pdf-lib`).
  - Lacks detailed metadata extraction (title, author, creation date, modification date, page dimensions).

#### 2.2.2 `backend/src/services/document.service.ts`
- Currently provides `mergeDocuments(userId, files, customTitle)`:
  - Reads files from disk, checks quota, generates UUID key, writes to disk or S3, and updates quota with `SELECT ... FOR UPDATE`.
- **Gaps Identified**:
  - `mergeDocuments` loads all file buffers into memory simultaneously; requires bounded memory checks to guard against V8 OOM crashes (Risk RSK-06).
  - No methods for `splitDocument`, `extractPages`, `reorderPages`, `rotatePages`, `compressDocument`, or `getPdfMetadata`.
  - Operations must support both direct multipart file uploads AND existing vault `documentId` references.
  - Source document ownership verification is missing for operations operating on vault document IDs.

#### 2.2.3 `backend/src/middlewares/upload.middleware.ts`
- `pdfUpload`: Configured with `limits: { fileSize: 25MB, files: 20 }`.
- **Gaps Identified**:
  - Per approved specification and architecture risk RSK-06, multi-file merges should be capped at 5 files and 30 MB total combined size to prevent Node.js heap exhaustion.
  - Needs a dedicated single-PDF upload middleware for single-document PDF tools (`split`, `extract`, `rotate`, `compress`, `metadata`).

#### 2.2.4 Backend Routes & Controllers
- `POST /api/documents/merge`: Mounted on `documentRouter` with `requireCloudAccess` (subscription-gated).
- **Gaps Identified**:
  - No endpoints for `POST /api/documents/split`.
  - No endpoints for `POST /api/documents/extract`.
  - No endpoints for `POST /api/documents/reorder`.
  - No endpoints for `POST /api/documents/rotate`.
  - No endpoints for `POST /api/documents/compress`.
  - No endpoints for `POST /api/documents/metadata` or `GET /api/documents/:id/metadata`.

### 2.3 Subscription Policy & Entitlement Analysis

Per `docs/designs/vertex_docs_mobile_spec.md` (Section 3.1) and `docs/designs/reviews/BLOCKER_RESOLUTION_REPORT.md` (BLK-01):
1. **Premium Features (`requireCloudAccess`)**:
   - `POST /api/documents/merge` (server-side heavy multi-document merge) remains strictly subscription-gated.
   - Cross-device sync (`POST /api/storage/sync`) remains subscription-gated.
2. **Free Tier Permitted Operations**:
   - Free users have 100 MiB of cloud storage.
   - Single-document operations (`split`, `extract`, `reorder`, `rotate`, `compress`, `metadata`) are accessible to all authenticated users (Free & Paid).
   - Any resulting generated documents that increase storage consumption are strictly bounded by the atomic quota check (`SELECT ... FOR UPDATE`), rejecting quota overflows with HTTP 413 `STORAGE_QUOTA_EXCEEDED`.

### 2.4 Flutter Mobile Client Inspection

#### 2.4.1 Existing Screens & Services
- `mobile/lib/features/pdf_tools/screens/merge_pdf_screen.dart`:
  - Rich UI for selecting multiple PDFs from Local Vault or Phone Storage.
  - Only invokes on-device `LocalPdfService.mergePdfs()`.
  - Does not call `DocumentApiService` or backend `POST /api/documents/merge`.
- `mobile/lib/features/pdf_tools/screens/generic_local_pdf_tool_screen.dart`:
  - Handles Split, Compress, Rotate, Page Numbers, Watermark, Protect, Unlock.
  - Only executes on-device via `LocalPdfService`.
  - Does not connect to cloud endpoints.
- `mobile/lib/features/documents/services/document_api_service.dart`:
  - Lacks client methods for `mergeDocuments`, `splitDocument`, `extractPages`, `reorderPages`, `rotatePages`, `compressDocument`, and `getPdfMetadata`.
- `mobile/lib/core/constants/api_endpoints.dart`:
  - Only defines `mergeDocuments = '/documents/merge'`. Missing endpoints for split, extract, reorder, rotate, compress, metadata.

---

## 3. Implementation Plan for Milestone 4

### Phase A: Backend PDF Engine Expansion (`PdfService`)
1. **Magic Bytes Signature Check**: Implement `validatePdfSignature(buffer: Buffer): boolean` checking for `%PDF-` header.
2. **Split Implementation**: `splitPdf(buffer, options)` dividing a document into individual pages or ranges.
3. **Extract Implementation**: `extractPages(buffer, pages: number[])` creating a new document with selected 1-indexed pages.
4. **Reorder Implementation**: `reorderPages(buffer, pageOrder: number[])` rearranging pages according to requested order.
5. **Rotate Implementation**: `rotatePages(buffer, { degrees: 90 | 180 | 270, pages?: number[] })`.
6. **Compress Implementation**: `compressPdf(buffer)` optimizing streams and saving with object streams.
7. **Metadata Extraction**: `getPdfMetadata(buffer)` extracting page count, dimensions, title, author, producer, creation/modification dates, and encryption status.

### Phase B: Document Service & Quota Integration (`DocumentService`)
1. Implement methods for `splitDocument`, `extractPages`, `reorderPages`, `rotatePages`, `compressDocument`, and `getPdfMetadata`.
2. Support dual source modes:
   - **Vault Reference**: Pass `documentId`, verify ownership (`WHERE id = documentId AND userId = req.user.id`), verify path traversal immunity.
   - **Multipart Upload**: Pass uploaded `file`, process from temporary disk storage.
3. Enforce atomic row locking (`SELECT ... FOR UPDATE`) before saving any generated documents.
4. Ensure temporary files are always cleaned up in `finally` blocks (both on success and error).
5. Roll back database and disk writes if any stage fails.

### Phase C: Controller & Routing Layer
1. Add routes to `backend/src/routes/document.routes.ts`:
   - `POST /api/documents/merge` (enforce 5 files / 30 MB cap, `requireCloudAccess`).
   - `POST /api/documents/split`
   - `POST /api/documents/extract`
   - `POST /api/documents/reorder`
   - `POST /api/documents/rotate`
   - `POST /api/documents/compress`
   - `POST /api/documents/metadata`
   - `GET /api/documents/:id/metadata`
2. Add controller methods in `backend/src/controllers/document.controller.ts`.
3. Add input validation with parameter bounds checking (degrees, page ranges, file signatures).

### Phase D: Flutter Mobile Client Integration
1. Extend `ApiEndpoints` in `api_endpoints.dart` with new PDF tool endpoints.
2. Extend `DocumentApiService` in `document_api_service.dart` with methods calling backend PDF APIs.
3. Update `MergePdfScreen` and `GenericLocalPdfToolScreen` to offer cloud processing options with progress indicators, error dialogs (subscription 403, quota 413), generated PDF previews, and automatic document list refreshes.

### Phase E: Comprehensive Automated Testing & Validation
1. Create `backend/src/tests/pdf-tools.test.ts` covering all 17 specified backend test scenarios.
2. Add Flutter tests in `mobile/test/pdf_tools_screen_test.dart` verifying PDF tool UI flows, validation, and error states.
3. Execute `npm run build`, `npm test`, `npx prisma validate`, `flutter analyze`, and `flutter test`.
4. Compile final `docs/designs/reviews/MILESTONE_4_PDF_TOOLS_REPORT.md`.
