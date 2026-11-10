# Milestone 3: Document Management Core — Baseline Pre-Implementation Report

**Project:** Vertex Docs Mobile App & Cloud Vault Backend  
**Date:** 2026-11-05  
**Review Type:** Pre-Implementation Architectural Gap Analysis  
**Scope:** Phase 4 — Milestone 3 (Document Management Core)  

---

## 1. Context & Purpose
Milestones 1 (Database & Authentication) and 2 (Authorization) established secure JWT sessions, strict multi-tenant ownership, the Free vs. Premium permission boundary (BLK-01), and atomic quota row locking (`SELECT ... FOR UPDATE`).
Milestone 3 focuses on the **Document Management Core**: complete CRUD, secure multipart uploads, file validation, advanced listing (pagination, search, filter, sort), preview and download streaming, robust deletion with missing file tolerance, and complete integration with the Flutter mobile client.

---

## 2. Existing Component Inspection

### 2.1 Prisma Model (`Document`)
- Defined in `backend/prisma/schema.prisma` with `id`, `userId`, `title`, `fileName`, `originalName`, `mimeType`, `fileSizeBytes`, `storagePath`, `storageKey`, `fileExtension`, `checksumSha256`, `description`, `createdAt`, `updatedAt`.
- Indexes on `userId` and `storageKey`.
- Status: **Complete & Valid**.

### 2.2 Upload Middleware (`backend/src/middlewares/upload.middleware.ts`)
- Configured with `multer.diskStorage` writing to `temp/` folder.
- `pdfFileFilter`: Validates `.pdf` extension and MIME type for merge operations.
- `documentFileFilter`: Checks extension in `allowedExtensions` (`.pdf`, `.docx`, `.doc`, `.txt`, `.rtf`, `.png`, `.jpg`, `.jpeg`).
- **Gaps Identified**:
  - `documentFileFilter` does not verify MIME type against extension (allows spoofed extensions with binary executables or invalid MIME types).
  - Needs MIME type validation for all supported formats.

### 2.3 Document Routes & Controllers (`backend/src/routes/document.routes.ts`, `backend/src/controllers/document.controller.ts`)
- Existing endpoints:
  - `POST /api/documents/upload`
  - `POST /api/documents/merge`
  - `GET /api/documents`
  - `GET /api/documents/:id`
  - `GET /api/documents/:id/download`
  - `GET /api/documents/:id/presigned-url`
  - `DELETE /api/documents/:id`
- **Gaps Identified**:
  - `GET /api/documents` lacks pagination (`page`, `limit`), search (`q`/`search`), file type filtering, sorting (`sortBy`, `sortOrder`), total counts, and storage usage summary.
  - `GET /api/documents/:id/preview` is missing (preview route returning `Content-Disposition: inline` with correct MIME type).
  - Deletion handler needs graceful tolerance when the physical file on disk/S3 is already missing (avoid failing the DB transaction if the storage object was unlinked externally).

### 2.4 Flutter Mobile Client (`mobile/lib/`)
- `DocumentModel`: Has complete JSON serialization/deserialization for metadata, file size, sync status, etc.
- `DocumentApiService`: Implements HTTP client methods for `/documents`, `/documents/upload`, `/documents/merge`, `/documents/:id`, `/storage/usage`.
- `DocumentProvider`: Manages document state, local vault, and cloud sync.
- **Gaps Identified**:
  - `DocumentProvider._syncWithCloudServer()` previously short-circuited for FREE users (`if (!_hasCloudAccess) return;`), preventing Free users from syncing their 100 MiB server documents.
  - `DocumentProvider.uploadDocumentToCloud()` and `downloadDocumentToLocal()` threw exceptions for FREE users.
  - `UploadDocumentScreen._uploadAndSecure()` contained client-side gate checking `!hasCloudAccess` and preventing Free tier uploads to cloud storage.
  - `DocumentApiService.fetchUserDocuments()` lacked query parameters for search, filter, and pagination.

---

## 3. Implementation Plan for Milestone 3
1. **File Upload & MIME Verification**: Extend `upload.middleware.ts` to validate MIME types matching extensions.
2. **Document Listing API**: Enhance `DocumentService.getUserDocuments` and `DocumentController.list` to support pagination, query search, file type filters, sorting, and storage metrics.
3. **Preview Endpoint**: Add `GET /api/documents/:id/preview` with `Content-Disposition: inline`.
4. **Resilient Deletion**: Update `DocumentService.deleteDocument` to tolerate missing storage objects gracefully while updating quota and DB records.
5. **Flutter Client Integration**:
   - Update `DocumentApiService` to send search/filter/pagination params.
   - Update `DocumentProvider` to enable cloud sync, upload, download, and deletion for Free tier users (within 100 MiB quota) as well as Pro tier.
   - Update `UploadDocumentScreen` to allow Free users to upload to server and show clear HTTP 413 quota error messages.
6. **Automated Verification**: Build 18 automated test scenarios in `backend/src/tests/document-management.test.ts`. Run full backend suite and Flutter analyzer.
