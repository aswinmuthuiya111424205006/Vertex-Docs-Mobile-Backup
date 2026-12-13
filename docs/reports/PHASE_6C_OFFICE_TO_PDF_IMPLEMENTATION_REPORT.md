# Phase 6C — Office Documents to PDF Implementation Report

**Repository:** `C:\Users\aswin\AndroidStudioProjects\Vertex-Docs-Mobile-App-Development`  
**Phase Scope:** Phase 6C (`DOC / DOCX / XLS / XLSX / PPT / PPTX -> PDF`) — isolated Dockerless native LibreOffice worker, authenticated streaming backend integration, and consented Flutter screen integration.  
**Architecture Reference:** `docs/reports/PHASE_6C_OFFICE_TO_PDF_ANALYSIS.md`  
**Safety Compliance:** Zero Docker dependencies added, zero production/Render/Razorpay settings modified, zero server deployments or git pushes performed, Phase 1–6B offline PDF/image workflows preserved intact.

---

## 1. Summary of Implemented Architecture

1. **Isolated Native LibreOffice Worker (`office-converter/`):**
   - Zero-runtime-dependency Node/TypeScript HTTP worker binding by default to `127.0.0.1:8001` (`HOST` / `PORT` configurable).
   - Accepts `DOC`, `DOCX`, `XLS`, `XLSX`, `PPT`, and `PPTX` over `POST /convert` protected by constant-time `X-Internal-Secret` comparison (`crypto.timingSafeEqual`) and required `X-User-Id`.
   - Enforces security and resource limits before invoking LibreOffice: max `25 MB` (`26,214,400` bytes), max `150 MB` unpacked OOXML size, max `100:1` compression ratio, max `10,000` ZIP entries, Zip64 rejection, ZIP entry path-traversal rejection, `<!DOCTYPE`/`<!ENTITY` DTD rejection, and OLE2/ZIP password-protection detection.
   - Runs one conversion at a time (`MAX_CONCURRENT_JOBS=1`, bounded queue, `503 WorkerBusy` when saturated), spawns `soffice --headless --norestore --nofirststartwizard --nodefault --nolockcheck --nologo` (`shell: false`) with an isolated UUID working directory and isolated `-env:UserInstallation` containing a hardened `user/registrymodifications.xcu` (`MacroSecurityLevel=3`, `DisableMacrosExecution=true`, external link updates disabled), terminates runaway subprocess trees (`SIGKILL` / `taskkill /T /F`) at `45s`, cleans temp/profile directories in `finally` plus a 5-minute stale-dir reaper, and exposes `GET /health`.
   - Never installed inside `backend/Dockerfile` or the Render Free backend container; separate hardened Linux `systemd` service & font setup files are documented in `office-converter/`.
2. **Backend Integration (`backend/`):**
   - Added optional environment variables in `backend/src/config/environment.ts` (`OFFICE_CONVERTER_URL`, `OFFICE_CONVERTER_SECRET`, `OFFICE_CONVERTER_TIMEOUT_MS`, `OFFICE_CONVERTER_MAX_RESPONSE_BYTES`).
   - Created `PdfConversionWorkerService` (`backend/src/services/pdf-conversion-worker.service.ts`) enforcing extension checks, 25 MB input ceiling, `X-Internal-Secret` + `X-User-Id` worker authentication, abort timeouts, response-size streaming limits (`50 MB`), `%PDF-` header verification, and zero credential/content logging.
   - Added authenticated `POST /api/pdf/office-to-pdf` route in `backend/src/routes/pdf.routes.ts` inheriting `authenticateToken`, `requireCloudAccess`, `conversionRateLimiter`, and `DocumentOperationLogService`, plus a `90s` request timeout override in `backend/src/app.ts` (`60s` preserved on all other endpoints).
   - Added `PdfController.officeToPdf` (`backend/src/controllers/pdf.controller.ts`) enforcing explicit upload consent (`cloudUploadConsent: true` / `X-Cloud-Upload-Consent: true` -> HTTP `403 ConsentRequired` otherwise), user ownership validation on `documentId` via `DocumentService.getDocumentBuffer`, ephemeral PDF byte streaming back to the client without automatically saving to Cloud Vault, and `finally` temp cleanup.
3. **Flutter Integration (`mobile/`):**
   - Added `ApiClient.multipartPostRawBytes` (`mobile/lib/core/network/api_client.dart`) with pre-request token checks, single-retry 401 token refresh (`filesBuilder`), `90s` timeout, and typed `ApiException` error parsing.
   - Updated `PdfConversionApiService` (`mobile/lib/features/pdf_tools/services/pdf_conversion_api_service.dart`): keeps `allowCloudUpload = false` default, adds `ConsentRequiredException` + `cloudUploadConsent` check before network calls, routes consented Office conversions to `POST /pdf/office-to-pdf`, validates `%PDF-`, and persists locally using `LocalStorageService.writeBytesToManagedVault` (`SyncStatus.localOnly`, collision-safe naming, quota checks, atomic staging, SHA-256 checksums, source preservation).
   - Updated `LocalPdfService` (`convertWordToPdfOnDevice`, `convertExcelToPdfOnDevice`, `convertPowerpointToPdfOnDevice`) to write offline outputs via `LocalStorageService.writeBytesToManagedVault` rather than bypassing quota and SHA-256 hashing.
   - Extended `LocalVaultPdfPickerModal` cleanly with optional `allowedExtensions`, `itemTypeLabel`, and `allowMultiSelect` (defaulting to existing PDF multi-select behavior).
   - Created shared `OfficeConversionModeCard`, `showOfficeUploadConsentDialog`, and `showOfficeSourcePickerSheet` (`mobile/lib/features/pdf_tools/widgets/office_conversion_mode_card.dart`), connecting `WordToPdfScreen`, `ExcelToPdfScreen` (wiring `_orientation` and `_fitToPage`), and `PowerpointToPdfScreen`, replacing misleading `"100% On-Device"` copy, enabling Local Vault selection, enforcing pre-upload consent confirmation, and surfacing server/quota errors clearly. Fixed a missing `Material` ancestor around `SwitchListTile.adaptive` inside `ExcelToPdfScreen`.

---

## 2. Modified & New Files (Phase 6C Scope)

### Newly Added Files
1. `office-converter/package.json`
2. `office-converter/tsconfig.json`
3. `office-converter/README.md`
4. `office-converter/src/config.ts`
5. `office-converter/src/validator.ts`
6. `office-converter/src/libreoffice-runner.ts`
7. `office-converter/src/server.ts`
8. `office-converter/systemd/vertex-office-converter.service`
9. `office-converter/scripts/setup-linux-worker.sh`
10. `office-converter/tests/worker.test.ts`
11. `backend/src/services/pdf-conversion-worker.service.ts`
12. `backend/src/tests/phase6c-office-to-pdf.test.ts`
13. `mobile/lib/features/pdf_tools/widgets/office_conversion_mode_card.dart`
14. `mobile/test/phase6c_office_to_pdf_test.dart`
15. `docs/reports/PHASE_6C_OFFICE_TO_PDF_IMPLEMENTATION_REPORT.md`

### Modified Files (Phase 6C)
1. `backend/package.json` (added `test:pdf-phase6c` script)
2. `backend/src/config/environment.ts`
3. `backend/src/app.ts`
4. `backend/src/routes/pdf.routes.ts`
5. `backend/src/controllers/pdf.controller.ts`
6. `mobile/lib/core/network/api_client.dart`
7. `mobile/lib/features/pdf_tools/services/local_pdf_service.dart`
8. `mobile/lib/features/pdf_tools/services/pdf_conversion_api_service.dart`
9. `mobile/lib/features/pdf_tools/widgets/local_vault_pdf_picker_modal.dart`
10. `mobile/lib/features/pdf_tools/screens/word_to_pdf_screen.dart`
11. `mobile/lib/features/pdf_tools/screens/excel_to_pdf_screen.dart`
12. `mobile/lib/features/pdf_tools/screens/powerpoint_to_pdf_screen.dart`

*(Pre-existing modified/untracked files from Phases 1–6B were preserved untouched.)*

---

## 3. Worker Setup Instructions for Local Development (No Docker)

1. **Install LibreOffice natively on your development host:**
   - **Windows:** Install LibreOffice so `C:\Program Files\LibreOffice\program\soffice.exe` is available (or set `LIBREOFFICE_BIN` in the shell environment).
   - **Debian / Ubuntu Linux:**
     ```bash
     sudo apt-get update && sudo apt-get install -y --no-install-recommends \
       libreoffice-writer libreoffice-calc libreoffice-impress \
       fonts-liberation fonts-crosextra-carlito fonts-crosextra-caladea \
       fonts-noto-core fonts-dejavu-core
     ```
2. **Start the isolated worker locally:**
   ```powershell
   cd office-converter
   $env:INTERNAL_SERVICE_SECRET = "local_dev_worker_secret_at_least_32_characters"
   npm run build
   npm start
   ```
   Verify `GET http://127.0.0.1:8001/health` returns `"status": "ok"` and `"sofficeAvailable": true`.
3. **Configure local `backend/.env`:**
   ```env
   OFFICE_CONVERTER_URL=http://127.0.0.1:8001
   OFFICE_CONVERTER_SECRET=local_dev_worker_secret_at_least_32_characters
   ```
4. **Separate Linux Host Deployment Reference (Not Executed):**
   Use `office-converter/scripts/setup-linux-worker.sh` and `office-converter/systemd/vertex-office-converter.service` on a separate Linux VM (`>= 1.5–2 GB` RAM) running as unprivileged user `vertex-lo` with `IPAddressDeny=any` / `IPAddressAllow=localhost` behind TLS termination. Do not deploy into the Render Free container.

---

## 4. Tests Executed & Results

All Phase 6C checks below were executed after the final code edit:

### 4.1 Native Worker (`office-converter/`)
- **Build (`npm run build` / `tsc`):** Passed (`exit 0`, 0 errors).
- **Worker Test Suite (`npm test` -> `tests/worker.test.ts`):** **5 / 5 passed (`0` failed, `0` skipped):**
  1. Validates all 6 Office extensions (`doc`, `docx`, `xls`, `xlsx`, `ppt`, `pptx`) and rejects `.txt` (`400 UnsupportedFormat`).
  2. Rejects OLE2 `EncryptedPackage` `.docx`, ZIP bit-0 encrypted `.xlsx`, corrupt archives, `<!DOCTYPE`/`<!ENTITY` XXE XML, ZIP `../` traversal, deflated & declared ZIP bombs, and `> maxFileSizeBytes` (`413`).
  3. Verifies isolated per-job `-env:UserInstallation` profiles, `registrymodifications.xcu` macro disablement (`MacroSecurityLevel=3`, `DisableMacrosExecution=true`), secret omission from subprocess env, temp dir cleanup, `maxConcurrentJobs=1` serialization, and queue overflow `503 WorkerBusy`.
  4. Verifies real OS child process termination via `SIGKILL` / `taskkill` on timeout (`504 ConversionTimeout`) and temp dir deletion.
  5. Verifies HTTP `GET /health`, `401` on invalid `X-Internal-Secret`, `400` on missing `X-User-Id`, `%PDF-` streaming on `POST /convert`, and orphan temp dir reaper.

### 4.2 Backend (`backend/`)
- **TypeScript Build (`npm run build`):** Passed (`exit 0`, 0 errors).
- **Phase 6C Backend Integration (`npm run test:pdf-phase6c`):** **6 / 6 passed (`0` failed):**
  1. Unauthenticated `POST /api/pdf/office-to-pdf` rejected (`401`), worker uninvoked.
  2. `FREE` tier user blocked by `requireCloudAccess` (`403`), worker uninvoked.
  3. Uploaded `.docx` without `cloudUploadConsent` rejected (`403 ConsentRequired`), worker uninvoked.
  4. All 6 Office extensions (`.doc`, `.docx`, `.xls`, `.xlsx`, `.ppt`, `.pptx`) with consent stream valid `%PDF-` responses with `X-Vertex-Page-Count`, forward Excel `orientation` & `fitToPage`, send `X-Internal-Secret` & `X-User-Id`, and leave Cloud Vault `document.count` unchanged.
  5. Enforces cross-tenant `documentId` ownership (`404`/`403` for User B; `200` `%PDF-` stream for owner User A).
  6. Propagates worker `422 PasswordProtectedDocument`, `422 ZipBombDetected`, `504 ConversionTimeout`, `502` corrupt worker output, `502` oversized worker response (> response ceiling), `502` worker auth mismatch without secret leakage, and `503 WorkerUnavailable` when worker port is unreachable.
- **WOPI Regression (`npx tsx src/tests/wopi.test.ts`):** **10 / 10 passed (`exit 0`)**.
- **Pre-Existing `pdf-phase3.test.ts` (`npx tsx src/tests/pdf-phase3.test.ts`):** **Failed (`exit 1`)** — pre-existing failure at test setup (`POST /api/auth/register -> 400`) because legacy `pdf-phase3.test.ts` omits `termsAccepted` and `privacyNoticeAcknowledged` fields added during later privacy compliance work (unrelated to Phase 6C).

### 4.3 Flutter (`mobile/`)
- **Analyzer (`flutter analyze --no-pub` on 9 Phase 6C files):** **0 errors, 0 warnings** (`2` pre-existing `info`-level `curly_braces_in_flow_control_structures` lints at untouched lines `3872` & `3874` of `local_pdf_service.dart`).
- **Phase 6C Standalone Suite (`flutter test --no-pub test/phase6c_office_to_pdf_test.dart`):** **7 / 7 passed (`0` failed, `0` skipped):**
  1. Explicit `cloudUploadConsent` enforcement (`ConsentRequiredException` with 0 network calls) + consented conversion across `.doc`, `.docx`, `.xls`, `.xlsx`, `.ppt`, `.pptx` saving SHA-256 checksummed PDFs locally while preserving source files.
  2. Collision-safe filenames (`Quarterly_Report.pdf` & `Quarterly_Report (1).pdf`), `StorageQuotaExceededException` handling, invalid server PDF stream rejection, and temp stage cleanup.
  3. Live `MockClient` `ApiClient.multipartPostRawBytes` 401 refresh + stream rebuild retry-once flow returning `%PDF-` bytes and headers.
  4. Hero empty states across all 3 screens show `"Server Fidelity or Offline"` and `"Browse Local Vault"` instead of `"100% On-Device"`.
  5. `WordToPdfScreen` opens `"Upload for Word to PDF Conversion?"`, cancels with 0 uploads on `"Cancel"`, and saves checksummed `Agreement.pdf` in `DocumentProvider` on `"I Agree, Upload & Convert"`.
  6. `ExcelToPdfScreen` forwards toggled `portrait` and `fitToPage: false` after consent; `PowerpointToPdfScreen` surfaces `WorkerUnavailable` error message cleanly on failure.
  7. `LocalVaultPdfPickerModal` filters `.docx/.doc` cleanly while excluding `.pdf` files when `allowedExtensions` is provided.
- **Combined Phase 1–6C Flutter Regression Run (`flutter test --no-pub` across 15 test files):** **146 / 146 passed (`0` failed, `0` skipped):**
  - `phase6c_office_to_pdf_test.dart`, `phase6b_offline_conversion_test.dart`, `pdf_office_conversion_test.dart`, `pdf_pinch_zoom_test.dart`, `phase2_share_import_test.dart`, `phase3_multi_document_tabs_test.dart`, `phase4_managed_storage_test.dart`, `phase5b_office_word_test.dart`, `pdf_to_png_conversion_test.dart`, `phase_e_extraction_format_test.dart`, `phase2_tools_test.dart`, `phase3_tools_test.dart`, `external_pdf_intent_test.dart`, `pdf_viewer_scroll_and_edit_test.dart`, `ai_auth_refresh_test.dart`.

---

## 5. Android Debug APK Build

- **Command:** `flutter build apk --debug --no-pub`
- **Status:** Succeeded (`exit 0`, Gradle task `assembleDebug` in `51.7s`)
- **APK Path:** `C:\Users\aswin\AndroidStudioProjects\Vertex-Docs-Mobile-App-Development\mobile\build\app\outputs\flutter-apk\app-debug.apk`
- **APK Size:** `319,674,122 bytes` (`304.87 MB`)
- **Modified Timestamp:** `2026-12-10 6:02:27 PM`

---

## 6. Formatting Limitations (Honest Disclosure)

1. **Linux Metric Font Substitution (LibreOffice Worker):** Windows proprietary fonts (`Calibri`, `Cambria`, `Segoe UI`, `Arial`) are substituted with `Carlito`, `Caladea`, `Liberation`, and `Noto` equivalents when rendered on a Linux worker; tight multi-page layouts may shift by +/- 1 line or page compared to desktop Microsoft Office. Pixel-perfect equivalence is not claimed.
2. **PowerPoint Dynamic Elements & Legacy OLE2:** Slide animations, transitions, audio, and embedded video flatten to static slide frames; complex 3D SmartArt shadows simplify cleanly.
3. **Excel `fitToPage` & Orientation Scope:** The backend and worker forward `orientation` and `fitToPage` parameters (`pdf:calc_pdf_Export` filter override via `LIBREOFFICE_CALC_FILTER_OPTIONS`), while LibreOffice CLI primarily respects the workbook's saved print-setup properties when exporting with plain `--convert-to pdf`.
4. **Offline Quick Text Export Fallback:** Continues as plain-text/XML extraction (`word/document.xml` text paragraphs before tables, Excel `sheet1.xml` only, PPTX slide text outlines) and does **not** render images, charts, headers/footers, or legacy binary `.doc`/`.xls`/`.ppt` files.

---

## 7. Security Review

- **Authentication & Subscription Preservation:** `/api/pdf/office-to-pdf` sits behind `authenticateToken`, `requireCloudAccess`, and `conversionRateLimiter`. Unauthenticated calls (`401`) and `FREE` accounts (`403`) remain strictly blocked.
- **Explicit Consent & Ownership:** Server upload is blocked in Flutter (`ConsentRequiredException` + consent modal) and backend (`403 ConsentRequired` if `cloudUploadConsent != true` on uploads), and cloud `documentId` access strictly verifies user ownership via `DocumentService.getDocumentBuffer`.
- **No Credential or Content Leakage:** `X-Internal-Secret`, bearer tokens, and document payloads are never logged on worker, backend, or client; error responses return safe mapped messages.
- **Worker Hardening:** Non-privileged `systemd` unit blocks network egress (`IPAddressDeny=any`), disables macros per job via isolated `UserInstallation`, rejects Zip bombs/XXE/encrypted inputs before spawning `soffice`, serializes concurrency (`1`), enforces `45s` process-tree `SIGKILL`, and cleans up all temporary files in `finally`.

---

## 8. Remaining Blockers Before Production Enablement

1. **No `libreoffice` (`soffice`) binary on this Windows test host:** Real binary conversion of sample `.doc`/`.docx`/`.xls`/`.xlsx`/`.ppt`/`.pptx` files through an OS `soffice` executable could not be executed locally because LibreOffice is not installed on this machine; all worker logic, process-tree timeout kills, security checks, backend routing, and Flutter UI flows were verified using automated suites (`node:test`, `tsx`, `flutter test`).
2. **External Linux Worker Provisioning (Out of Task Scope):** `OFFICE_CONVERTER_URL` must remain unset on the existing Render backend until a separate `>= 1.5–2 GB` RAM Linux worker host running `office-converter/` with LibreOffice + metric fonts is provisioned and explicitly approved for deployment.
