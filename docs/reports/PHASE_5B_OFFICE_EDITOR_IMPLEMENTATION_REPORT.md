# Phase 5B: Free Office Editor Integration Report (Word Vertical Slice)

**Project:** JM Vertex Docs (`Vertex-Docs-Mobile-App-Development`)  
**Engine:** Collabora Online Development Edition (CODE) — **Development & Local Testing Only**  
**Budget:** ₹0 (free open-source CODE + official `webview_flutter` plugin)  
**Scope:** Local CODE configuration + Backend WOPI host + Word (`.doc`, `.docx`) vertical slice. Stopping here before extending to Excel and PowerPoint.  
**Date:** 2026-12-10

---

## 1. Local Collabora CODE Server Setup

- **Host Check:** `docker --version` reported that Docker is **not currently installed** on this Windows workstation.
- **Prepared Local Configuration (`dev-office/collabora/`):**
  - `dev-office/collabora/docker-compose.yml`: Configures `collabora/code:latest` bound strictly to `127.0.0.1:9980:9980` (never exposed to the internet), requires `${COLLABORA_ADMIN_USER}` and `${COLLABORA_ADMIN_PASSWORD}` via `.env` (zero hardcoded credentials), configures `aliasgroup1` for local backend port `5000`, and sets `cpus: 2.0` and `mem_limit: 2g`.
  - `dev-office/collabora/.env.example`: Placeholder credential template.
  - `dev-office/collabora/README.md`: Documents RAM (`2 GB` min, ~150–300 MB/doc), CPU (`2+` cores), disk (`~2.5 GB`), and `adb reverse tcp:9980 tcp:9980` instructions for USB-connected Android testing.
- **Important Notice:** Collabora CODE is **not** production-supported and has **not** been deployed to any public server.

---

## 2. Backend Endpoints & WOPI Security

### Files Created / Modified
- **Created:** `backend/src/services/wopi.service.ts`
- **Created:** `backend/src/routes/wopi.routes.ts`
- **Created:** `backend/src/tests/wopi.test.ts`
- **Modified:** `backend/src/app.ts` (mounted `/api/office` and `/wopi`)

### Endpoints
- **Authenticated Session Endpoints (`/api/office/*`, protected by `authenticateToken`):**
  - `POST /api/office/sessions`: Accepts explicit single-document upload (`.doc`/`.docx`, `<= 25 MB`), stores in isolated `wopi_sessions` temp directory via `.tmp` atomic write, issues a 15-minute HMAC-SHA256 WOPI `access_token` scoped to `(sessionId, userId)`, and returns `wopiSrc`, `accessToken`, `accessTokenTtl`, and `editorUrl`.
  - `GET /api/office/sessions/:sessionId/download`: Verifies `req.user!.id === session.userId` and streams saved edited bytes back to Flutter.
  - `DELETE /api/office/sessions/:sessionId`: Verifies ownership and deletes the session and temporary file.
- **WOPI Host Endpoints (`/wopi/files/:fileId*`, verified with `crypto.timingSafeEqual`):**
  - `GET /wopi/files/:fileId` (`CheckFileInfo`)
  - `GET /wopi/files/:fileId/contents` (`GetFile`)
  - `POST /wopi/files/:fileId/contents` (`PutFile` — atomic `.tmp` -> `fs.renameSync`, enforces `X-WOPI-Lock` and `25 MB` max size)
  - `POST /wopi/files/:fileId` (`LOCK`, `UNLOCK`, `REFRESH_LOCK`, `GET_LOCK` — returns `409 Conflict` with `X-WOPI-Lock` on lock mismatch)

Internal filesystem paths are never returned in API responses.

---

## 3. Flutter Integration & Save-Back Implementation

### Files Created / Modified
- **Added dependency:** `webview_flutter: ^4.14.1` in `mobile/pubspec.yaml`
- **Created:** `mobile/lib/features/office/services/office_editor_service.dart`
- **Created:** `mobile/lib/features/office/screens/office_editor_screen.dart`
- **Modified:** `mobile/lib/features/preview/screens/word_preview_screen.dart` (added **"Edit in Collabora (CODE)"** menu action)
- **Created:** `mobile/test/phase5b_office_word_test.dart`

### Supported Formats (Word Vertical Slice)
- **Word:** `.doc`, `.docx` (validated on both Flutter and backend before creating a session).
- **Excel (`XLS`/`XLSX`) & PowerPoint (`PPT`/`PPTX`):** Intentionally deferred until Word vertical slice is verified with a live CODE container.
- **PDF:** Unchanged; continues routing through `EditPdfScreen`.

### Save-Back & Unsaved Changes
- `OfficeEditorService.saveSessionBackToVault` downloads edited bytes from `/api/office/sessions/:sessionId/download`, stages to `<target>.tmp`, verifies byte length, atomically renames to `<target>`, updates `checksumSha256` and `fileSizeBytes` in `DocumentProvider`, and preserves the original file if download or staging fails.
- `OfficeEditorScreen` prompts before closing when `_hasUnsavedChanges` is true (`Cancel` / `Discard` / `Save & Close`) and cleans up the backend session via `DELETE /api/office/sessions/:sessionId` on dispose.

---

## 4. Tests & Actual Results

### Backend
- **`npm run build` (`tsc`):** Passed (`exit code 0`).
- **`npx tsx src/tests/wopi.test.ts` (with `with-staging-env.js`):** **`9` passed, `0` failed** (`All 9 WOPI Office Editor tests passed!`), covering:
  - `.xlsx` rejection in Word vertical slice & empty file rejection
  - Path traversal sanitization (`../../evil/contract.docx` -> `contract.docx`)
  - `CheckFileInfo`, `GetFile`, `PutFile` atomic save-back, `LOCK`/`UNLOCK`/lock conflict (`409`)
  - Invalid/mismatched WOPI token rejection (`401`/`403`)
  - Cross-user unauthorized access rejection (`403`)
  - Oversized `PutFile` rejection (`413`) and session cleanup (`DELETE`)

### Flutter
- **`dart format`:** Passed across all modified/added Dart files.
- **`flutter analyze`** (`office_editor_service.dart`, `office_editor_screen.dart`, `word_preview_screen.dart`, `test/phase5b_office_word_test.dart` `--no-pub`): **`No issues found!`** (`0` errors, `0` warnings).
- **`flutter test test/phase5b_office_word_test.dart test/phase4_managed_storage_test.dart test/phase3_multi_document_tabs_test.dart test/phase2_share_import_test.dart test/pdf_pinch_zoom_test.dart test/external_pdf_intent_test.dart test/pdf_viewer_scroll_and_edit_test.dart --no-pub`:**
  - **`44` passed, `0` failed** (`All tests passed!`, exit code `0`).

### Android Debug APK Build
- **Command:** `flutter build apk --debug --no-pub`
- **Status:** Succeeded (`exit code 0`, `60.8s`).
- **Exact APK Path:** `C:\Users\aswin\AndroidStudioProjects\Vertex-Docs-Mobile-App-Development\mobile\build\app\outputs\flutter-apk\app-debug.apk`
- **Size & Timestamp:** `319,619,402` bytes (`304.81 MB`), built `2026-12-10 16:53:26`.

---

## 5. Known Limitations & Next Steps

1. **Docker Not Installed on Host:** Live end-to-end Collabora CODE WebView rendering and real-document formatting preservation (`.doc`/`.docx` tables, images, styles) could **not** be exercised against a live `collabora/code` container on this host until Docker Desktop is installed and `dev-office/collabora/docker-compose.yml` is started.
2. **Word Vertical Slice Boundary:** Stopped after the Word vertical slice as requested. Excel (`.xls`/`.xlsx`) and PowerPoint (`.ppt`/`.pptx`) will only be enabled after live Word vertical-slice verification with Docker + Collabora CODE is approved.
3. **CODE Development Only:** Collabora CODE is for local dev/testing only and is not production-supported.
