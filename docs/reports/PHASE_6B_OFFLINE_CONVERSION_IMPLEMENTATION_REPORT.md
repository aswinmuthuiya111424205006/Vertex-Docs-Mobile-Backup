# Phase 6B — Reliable Offline Image & PDF Conversion Implementation Report

**Repository:** `C:\Users\aswin\AndroidStudioProjects\Vertex-Docs-Mobile-App-Development`  
**Phase Scope:** Phase 6B only (Offline `PDF → JPG/PNG`, `JPG/JPEG/PNG/WEBP → PDF`, Managed Storage hardening, and removal of unconsented cloud uploads & non-existent `/pdf/conversion-jobs` calls). Office → PDF / PDF → Office engine logic was preserved unchanged.

---

## 1. Summary of Implemented Changes

### 1.1 PDF → JPG (`LocalPdfService.pdfToJpg` & `PdfToJpgScreen`)
- Eliminated the placeholder implementation in `mobile/lib/features/pdf_tools/services/local_pdf_service.dart` that previously prepended fake JPEG/PNG headers onto raw PDF bytes.
- Replaced it with sequential, page-by-page rasterization via shared `OfflineImagePdfService.rasterizeSinglePage(...)` (`Printing.raster` on Android/iOS/Desktop with injectable test raster hook and opaque pure-Dart fallback canvas in headless tests), followed by genuine `image.encodeJpg(pageImage, quality: ...)` / `image.encodePng(...)`.
- Preserves page order across multipage PDFs cleanly while holding only one decoded page bitmap in memory per loop iteration and clamping raster DPI above `4096 px` long edge to protect mobile RAM.
- Updated `PdfToJpgScreen` (`mobile/lib/features/pdf_tools/screens/pdf_to_jpg_screen.dart`) to pass `deleteTempImagesAfterZip: _asZip`, stream live stage progress, register **only** the final ZIP in `DocumentProvider` when `_asZip == true` (leaving zero unregistered page images in `vault_documents/`), and register **all** exported page images (rather than only `.first`) with SHA-256 checksums when `_asZip == false`.

### 1.2 PDF → PNG (`ExtractionFormatEngine.pdfToPng` & `PdfToPngScreen`)
- Refactored `ExtractionFormatEngine.pdfToPng` (`mobile/lib/features/pdf_tools/services/extraction_format_engine.dart`) to share `OfflineImagePdfService.rasterizeSinglePage(...)` sequentially page-by-page (replacing single-shot multi-page buffering in `Printing.raster(pages: zeroBasedPages)`), generating genuine opaque PNG images (`img.encodePng` / RGBA white compositing).
- Added pre-flight managed-storage quota enforcement (`LocalStorageService.ensureQuotaForOperation`), atomic collision-safe file writes (`LocalStorageService.writeBytesToManagedVault`), rollback cleanup of partial outputs on mid-batch errors, temporary staging cleanup in `finally`, and optional `keepIndividualImagesWhenZip` control.
- Updated `PdfToPngScreen` (`mobile/lib/features/pdf_tools/screens/pdf_to_png_screen.dart`) to pass `currentUsedBytes: docProvider.actualVaultUsageBytes` and populate `checksumSha256`, `fileExtension`, `originalFileName`, `storedFileName`, `importedAt`, and `userId` on every registered PNG and ZIP `DocumentModel`.

### 1.3 Image → PDF (`JPG`, `JPEG`, `PNG`, `WEBP`)
- Created `mobile/lib/features/pdf_tools/services/offline_image_pdf_service.dart` (`OfflineImagePdfService.prepareImageForPdf` & `computeFittedImageRect`):
  - Decodes `.webp` images (`RIFF....WEBP` or `.webp`) using `img.decodeWebP(bytes, frame: 0)`, applies `img.bakeOrientation`, resizes only if exceeding `4096 px`, and encodes lossless PNG for crisp embedding in both `sf.PdfBitmap` (`LocalPdfService.jpgToPdf` / `LocalPdfService.scanToPdf`) and `pw.MemoryImage` (`ImageToPdfScreen`).
  - Passes valid unrotated PNG (verified via IHDR dimensions) and unrotated JPEG within pixel bounds directly through with zero lossy recompression.
  - Fixes EXIF-rotated JPEGs cleanly via `img.bakeOrientation`.
- Fixed `LocalPdfService.jpgToPdf` to honor `fit` (`contain`, `cover` with clip, and `original` 1:1 sizing) plus `pageSize` (`a4`, `letter`, `custom`) and `orientation` (`portrait`, `landscape`, `auto`) without stretching aspect ratios.
- Updated `JpgToPdfScreen` (`mobile/lib/features/pdf_tools/screens/jpg_to_pdf_screen.dart`) to permit `'webp'` in its `FilePicker` fallback, expose the `'original'` (`Original Size`) fit option, and await `DocumentProvider.addDocument`.
- Updated `ImageToPdfScreen` (`mobile/lib/features/pdf_tools/screens/image_to_pdf_screen.dart`) to accept optional `initialImages`, pre-process every image through `OfflineImagePdfService.prepareImageForPdf`, and save collision-safe checksummed PDFs through `LocalStorageService.writeBytesToManagedVault`.
- Updated `LocalPdfService.scanToPdf`, `ScanToPdfEngine`, and `ScanToPdfScreen` (`scan_to_pdf_screen.dart`) to share `prepareImageForPdf`, aspect-preserving scaling, quota checking, collision safety, and SHA-256 metadata.

### 1.4 Managed Storage Hardening (`LocalStorageService`)
- Added shared primitives in `mobile/lib/core/storage/local_storage_service.dart`:
  - `StorageQuotaExceededException`
  - `ManagedVaultWriteResult` (`toDocumentModel(...)` with `checksumSha256`, `fileSizeBytes`, `fileExtension`, `originalFileName`, `storedFileName`, `importedAt`, `userId`)
  - `resolveUniqueVaultFile(...)` (also reused via delegation by `ExternalDocumentImportService.resolveUniqueVaultFile`)
  - `ensureQuotaForOperation(...)`
  - `writeBytesToManagedVault(...)` — writes atomically via a temporary staging file, checks quota & source-file preservation, renames/copies into `vault_documents/{userId}`, computes SHA-256, and guarantees temporary staging cleanup in `finally` on both success and failure.
  - Wrapped `PreferenceStorage.getCachedUserId()` inside `_resolveEffectiveUserId` so headless tests without a `shared_preferences` mock do not crash with `MissingPluginException` (preserving full `SharedPreferences` behavior on Android).

### 1.5 Cloud Behavior & Explicit Consent (`PdfConversionApiService`)
- Audited and updated `mobile/lib/features/pdf_tools/services/pdf_conversion_api_service.dart`:
  - Added explicit `bool allowCloudUpload = false` (defaulting to `false`) across `convertPdfToWord`, `convertPdfToExcel`, `convertPdfToPowerpoint`, `convertWordToPdf`, `convertExcelToPdf`, `convertPowerpointToPdf`, and `ocrPdf`.
  - Eliminated automatic background cloud uploads from offline/default flows: when `allowCloudUpload == false`, zero network calls occur and conversions execute purely on-device.
  - Removed all calls to the non-existent `/pdf/conversion-jobs` endpoint; `startAsyncConversionJob` is deprecated and raises `UnsupportedError` without hitting the network.
  - Preserved synchronous cloud conversion paths strictly for callers passing `allowCloudUpload: true`, enforcing `AppConstants.maxFileSizeBytes` (25 MB) and writing downloaded outputs atomically into managed storage with collision-safe names, quota checks, and SHA-256 metadata via a shared `_runConsentedCloudConversion` helper.

---

## 2. Modified & Added Files (Phase 6B Scope)

### Newly Added Files
1. `mobile/lib/features/pdf_tools/services/offline_image_pdf_service.dart`
2. `mobile/test/phase6b_offline_conversion_test.dart`
3. `docs/reports/PHASE_6B_OFFLINE_CONVERSION_IMPLEMENTATION_REPORT.md`

### Modified Files (Phase 6B)
1. `mobile/lib/core/storage/local_storage_service.dart`
2. `mobile/lib/core/services/external_document_import_service.dart`
3. `mobile/lib/features/pdf_tools/services/extraction_format_engine.dart`
4. `mobile/lib/features/pdf_tools/services/local_pdf_service.dart`
5. `mobile/lib/features/pdf_tools/services/pdf_conversion_api_service.dart`
6. `mobile/lib/features/pdf_tools/services/scan_to_pdf_engine.dart`
7. `mobile/lib/features/pdf_tools/screens/jpg_to_pdf_screen.dart`
8. `mobile/lib/features/pdf_tools/screens/image_to_pdf_screen.dart`
9. `mobile/lib/features/pdf_tools/screens/pdf_to_jpg_screen.dart`
10. `mobile/lib/features/pdf_tools/screens/pdf_to_png_screen.dart`
11. `mobile/lib/features/pdf_tools/screens/scan_to_pdf_screen.dart`

*(Other modified/untracked files in `mobile/`, `backend/`, and `docs/reports/` belong to prior Phases 1–6A and were preserved untouched.)*

---

## 3. Verification & Test Results

All checks below were executed after the final Phase 6B edit:

### 3.1 `flutter analyze`
- Targeted analysis (`flutter analyze --no-pub lib test/phase6b_offline_conversion_test.dart`):
  - **20 issues found** — all 20 are pre-existing `info`-level lints in untouched `lib/` files (`app_theme.dart`, `admin_dashboard_screen.dart`, `admin_api_service.dart`, `ollama_api_service.dart`, `compress_pdf_screen.dart`, `edit_pdf_screen.dart`, `ocr_pdf_screen.dart`, and pre-existing lines of `extraction_format_engine.dart` & `local_pdf_service.dart`).
  - **0 errors, 0 warnings, and 0 issues** in Phase 6B modified/new files or `test/phase6b_offline_conversion_test.dart`.
- Full analysis (`flutter analyze --no-pub`, `ANALYZE_EXIT=1`):
  - **34 issues found**: the same 20 `lib/` `info` lints + 2 pre-existing `info` lints in untouched `test/admin_control_center_test.dart` & `test/external_pdf_intent_test.dart` + **12 pre-existing errors** in untouched `test/pdf_forms_upgrade_test.dart`.

### 3.2 Phase 6B Standalone Suite (`test/phase6b_offline_conversion_test.dart`)
- Command: `flutter test --no-pub test/phase6b_offline_conversion_test.dart`
- Result: **13 / 13 passed (`P6B_EXIT=0`, 12s)** covering:
  1. Genuine PDF-to-JPG decodable bytes & transparent-canvas white compositing (no fake PDF header bytes)
  2. Genuine sequential PDF-to-PNG opaque rasterization & SHA-256 verification
  3. Multipage PDF-to-JPG order preservation + ZIP export with zero vault page orphans
  4. WEBP / PNG / JPG multipage conversion to PDF + lossless passthrough for unrotated PNG/JPEG
  5. Image aspect ratio & scaling (`contain`, `cover`, `original`, `custom`)
  6. Collision-safe duplicate filenames & source-file preservation
  7. Quota-exceeded enforcement (`StorageQuotaExceededException`) with zero partial vault files
  8. SHA-256 checksum & file-size metadata verification
  9. Temporary staging cleanup on both success (`deleteTempImagesAfterZip: true`) and failure
  10. `PdfConversionApiService` zero unconsented cloud uploads, removal of `/pdf/conversion-jobs` calls (`UnsupportedError`), and explicit `allowCloudUpload: true` opt-in flow
  11. `PdfToJpgScreen` widget test: ZIP export registers only the ZIP in `DocumentProvider` and leaves zero unregistered page images on disk
  12. `ImageToPdfScreen` widget test: converts WEBP end-to-end into vault PDF with SHA-256 metadata
  13. `JpgToPdfScreen` widget test: converts WEBP end-to-end and registers checksummed PDF metadata

### 3.3 Combined Phase 6B + Phase 1–5B & Existing Conversion Regression Suites
- Run A (11 files): `flutter test --no-pub test/phase6b_offline_conversion_test.dart test/pdf_pinch_zoom_test.dart test/phase2_share_import_test.dart test/phase3_multi_document_tabs_test.dart test/phase4_managed_storage_test.dart test/phase5b_office_word_test.dart test/pdf_to_png_conversion_test.dart test/phase_e_extraction_format_test.dart test/pdf_office_conversion_test.dart test/phase2_tools_test.dart test/phase3_tools_test.dart`
  - Result: **114 / 114 passed (`0` failures, `0` skipped, 15s)**.
- Run B (2 additional Phase 1–3 UI/intent files): `flutter test --no-pub test/external_pdf_intent_test.dart test/pdf_viewer_scroll_and_edit_test.dart`
  - Result: **14 / 14 passed (`0` failures, `0` skipped, 6s)**.

---

## 4. Android Debug APK Build
- Command: `flutter build apk --debug --no-pub`
- Status: **Succeeded (`APK_EXIT=0`, 46.2s)**
- APK Path: `C:\Users\aswin\AndroidStudioProjects\Vertex-Docs-Mobile-App-Development\mobile\build\app\outputs\flutter-apk\app-debug.apk`
- APK Size: `319,652,756 bytes` (`304.84 MB`)
- Modified Timestamp: `2026-12-10 17:31:29 +05:30`

---

## 5. Known Limitations & Remaining Issues
1. **Headless VM vs. Physical Android `Printing.raster`:** In Flutter VM unit/widget tests (`FLUTTER_TEST`), the native Android `PdfRenderer` channel behind `Printing.raster` is absent, so automated verification tested the RGBA→white-composite→JPEG/PNG encoding pipeline via `OfflineImagePdfService.pageRasterOverride` plus the pure-Dart fallback rasterizer. Physical Android device execution of `PdfToJpgScreen`, `PdfToPngScreen`, and WebP `ImageToPdfScreen`/`JpgToPdfScreen` has not yet been run on hardware in this session.
2. **`PdfToPngScreen` Registered Page PNGs Alongside ZIP:** By design, `PdfToPngScreen` shows an in-app multi-page gallery (`PngGalleryViewerScreen`) and individual share action, so `PdfToPngScreen._registerFiles` registers both every page PNG and the ZIP archive in `DocumentProvider` (meaning no unregistered files remain). Callers needing ZIP-only vault storage without individual PNG entries can pass `keepIndividualImagesWhenZip: false` to `ExtractionFormatEngine.pdfToPng`.
3. **Unrelated Pre-Existing Analysis Errors:** Untouched `mobile/test/pdf_forms_upgrade_test.dart` still has 12 pre-existing compilation errors left untouched outside Phase 6B scope.
4. **Deferred Beyond Phase 6B:** High-fidelity Office ↔ PDF conversion (LibreOffice / Collabora CODE / server OCR reconstruction) and cloud opt-in UI toggles on Office conversion screens remain scoped for Phase 6C / Phase 6D.
