# Phase 4A: Managed Document Storage Architecture Analysis

**Project:** JM Vertex Docs (`Vertex-Docs-Mobile-App-Development`)  
**Phase:** Phase 4A – Pre-Implementation Architecture Inspection  
**Date:** 2026-12-10

---

## 1. Current Storage Architecture

### 1.1 Local Managed Directory & Persistence
- **`LocalStorageService`** (`mobile/lib/core/storage/local_storage_service.dart`):
  - Resolves user-partitioned app-private storage at `<ApplicationDocumentsDirectory>/vault_documents/<userId>` (falling back to `vault_documents/` when unauthenticated).
  - Enforces a `100 MiB` (`104,857,600` bytes) default local vault quota with `checkCanFitOperation(...)`, `verifyPostProcessingStorage(...)`, `calculateUserVaultUsageBytes(...)`, `calculateSha256(...)`, `syncVaultWithDisk(...)`, and `deleteVaultFile(...)`.
- **`DocumentModel`** (`mobile/lib/features/documents/models/document_model.dart`):
  - Stores `id`, `title`, `fileName`, `mimeType`, `fileSizeBytes`, `storagePath`, `storageKey`, `checksumSha256`, `fileExtension`, `description`, `createdAt`, `updatedAt`, `isLocalDraft`, `syncStatus`, `folder`, and `userId`.
- **`DocumentProvider`** (`mobile/lib/features/documents/providers/document_provider.dart`):
  - Persists document metadata per user via `PreferenceStorage` (`_persistAll`) and reconciles disk files on load via `LocalStorageService.syncVaultWithDisk(...)`.
  - Provides `filteredDocuments`, `recentDocuments`, `addDocument`, `renameDocument`, `deleteLocalCopy`, `deleteCloudCopy`, `deleteEverywhere`, `deleteDocumentsBatch`, and `refreshStorageMetrics`.
- **`ExternalDocumentImportService`** (`mobile/lib/core/services/external_document_import_service.dart`):
  - Created in Phase 2 to copy validated external documents into `vault_documents/`, resolve filename collisions (`report (1).pdf`), and register metadata in `DocumentProvider`.
- **`DocumentsScreen` & `DocumentDetailSheet`** (`mobile/lib/features/documents/`):
  - Provides search, filter chips (`All`, `Cloud Vault`, `Local Device`, `PDF`, `Word`), sort (`newest`, `oldest`, `nameAsc`, `nameDesc`), Grid/List view, multi-select Share/Cloud/Delete, and single-document Rename/Delete/Details.

### 1.2 Backend Cloud Storage Readiness (Phase 4F)
- **`backend/src/routes/document.routes.ts`**:
  - Already provides authenticated, subscription-gated S3 storage endpoints (`POST /api/documents/upload`, `GET /api/documents`, `GET /api/documents/:id/download`, `GET /api/documents/:id/presigned-url`, `DELETE /api/documents/:id`).
  - No new cloud provider or backend schema changes are required for Phase 4. Automatic background uploads must remain disabled; cloud upload stays strictly opt-in / subscription-gated.

---

## 2. Identified Risks & Missing Features

1. **Non-Atomic Import & Missing Local Quota Check:**
   - `ExternalDocumentImportService.importToLibrary` copies directly to the final path (`sourceFile.copy(targetFile.path)`) rather than writing to a `.tmp` staging file and atomically renaming, risking partial files if interrupted.
   - It does not check `DocumentProvider.checkCanFitOperation(fileSize)` before local import, nor does it populate `checksumSha256`.
2. **Hash-Based Duplicate Detection Not Wired:**
   - Duplicate detection only compares `(fileName, fileSizeBytes, userId)`. Importing the same file under a different filename is not detected via `checksumSha256`.
3. **Metadata Field Gaps:**
   - `DocumentModel` lacks explicit `originalFileName`, `storedFileName`, and `importedAt` fields for full auditability of imported vs renamed documents.
4. **Incomplete Library Filters, Sorts, and Error State:**
   - `DocumentFilter` lacks `recentlyImported`, `excel`, `powerpoint`, `text`, and `images`.
   - `DocumentSort` lacks `sizeDesc`, `sizeAsc`, and `importDateDesc`.
   - `DocumentsScreen` lacks an explicit error state (`errorMessage` + Retry) and an in-screen **Import Document** action.
5. **Unsafe Deletion When Open in a Tab & Missing-File Resilience:**
   - Deleting a document in `DocumentProvider` / `DocumentDetailSheet` / `DocumentsScreen` does not close its open tab in `ExternalPdfIntentService` first.
   - Corrupted or missing local files in `DocumentProvider` need explicit consistency checking (`verifyMetadataConsistency`) without silently discarding user records.

---

## 3. Recommended Phase 4B–4E Implementation Plan

1. **Phase 4B & 4E (Managed Storage & Reliability):**
   - Extend `DocumentModel` with backward-compatible `originalFileName`, `storedFileName`, and `importedAt` fields.
   - Upgrade `ExternalDocumentImportService.importToLibrary` with:
     - Local vault quota pre-check (`checkCanFitOperation`) returning a clear insufficient-storage error.
     - SHA-256 hash computation (`LocalStorageService.calculateSha256`) and hash + filename/size duplicate detection.
     - Atomic staged copy (`<target>.tmp` -> verify size -> `rename(target.path)` -> cleanup `.tmp` on failure).
     - `importFromLocalFile(...)` helper for in-app `FilePicker` imports.
   - Add `ExternalPdfIntentService.closeTabForPath(String path)` and call it before deleting local files in `DocumentProvider` (`deleteLocalCopy`, `deleteEverywhere`, `deleteDocumentsBatch`) so open tabs close safely.
   - Add `DocumentProvider.verifyMetadataConsistency()` to detect missing/corrupted local files without silently deleting user metadata.
2. **Phase 4C & 4D (Library UI & Document Operations):**
   - Extend `DocumentFilter` (`all`, `recentlyImported`, `pdf`, `word`, `excel`, `powerpoint`, `text`, `images`, `localOnly`, `cloudOnly`) and `DocumentSort` (`newest`, `oldest`, `importDateDesc`, `nameAsc`, `nameDesc`, `sizeDesc`, `sizeAsc`), plus `errorMessage` state in `DocumentProvider`.
   - Update `DocumentFilterChips` and `DocumentsScreen` with the new filters, sorts, error state + Retry, and an **Import** action (`FilePicker` -> `ExternalDocumentImportService`).
   - Ensure `DocumentCard` / `DocumentDetailSheet` handle missing files gracefully, support Rename, Delete (with confirmation & tab cleanup), Share (`DocumentShareService`), and Details (showing original/stored filename, import date, size, and SHA-256 checksum).
