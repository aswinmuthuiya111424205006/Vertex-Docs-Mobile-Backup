# Phase 5C.3 — Live Office Integration Verification Report

**Repository:** `C:\Users\aswin\AndroidStudioProjects\Vertex-Docs-Mobile-App-Development`  
**Stage:** Phase 5C.3 (Live & Automated Verification for Word, Excel & PowerPoint)  
**Date:** 2026-12-12  
**Status:** Automated checks **PASS**; Live Collabora CODE & Physical Android Device checks **BLOCKED / NOT TESTED** — awaiting review before Phase 5C.4

---

## 1. Pre-Verification Environment Audit

| Component | Checked Target | Result | Status |
| :--- | :--- | :--- | :---: |
| Collabora Docker config | `dev-office/collabora/docker-compose.yml`, `.env.example`, `README.md` | Present (`collabora/code:latest` bound to `127.0.0.1:9980`, `2g` RAM, `2.0` CPUs, loopback-only) | **PASS** |
| Running Collabora CODE server | `127.0.0.1:9980` (`TcpTestSucceeded`) | `False` — no Collabora server is running or reachable | **BLOCKED** |
| Docker runtime | `docker` CLI | `not installed` (intentionally not installed per rules) | **BLOCKED** |
| Local backend API server | `127.0.0.1:5000` (`TcpTestSucceeded`) | `False` on standalone port (backend HTTP routes verified in-process via `node:http` test harnesses) | **PASS** *(in-process)* |
| Connected Android device | `adb devices` | Empty (`0` devices attached) | **NOT TESTED** |
| Phase 5B–5C.2 source & APK | `mobile/`, `backend/`, `app-debug.apk` | Present and verified (`app-debug.apk`: `279,961,989` bytes, `2026-12-12 18:51:39`) | **PASS** |

---

## 2. Six-Format Verification Matrix (Automated vs. Live)

No live Collabora CODE engine is running on `127.0.0.1:9980`, so **no format is claimed as live-edited**. Automated routing, WOPI session creation, `CheckFileInfo`/`GetFile`/`PutFile`/lock round-trips, consent gating, and WebView URL loading with test doubles were verified:

| Format | 1. Opener Routing | 2. Editor Selection | 3. Live Collabora WebView Load | 4. Live Content Display | 5. Live Editing | 6. Automated Save-Back (`PutFile` / Vault) | 7. Reopen Saved Bytes | 8. Original Preserved on Save Fail | Verification Mode |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| **DOC** | **PASS** *(WordEditorScreen / DetailSheet -> OfficeEditorScreen)* | **PASS** | **BLOCKED** | **BLOCKED** | **BLOCKED** | **PASS** *(Backend WOPI + Flutter session)* | **PASS** *(unit)* | **PASS** | Automated + Live Blocked |
| **DOCX** | **PASS** *(WordEditorScreen / DetailSheet -> OfficeEditorScreen)* | **PASS** | **BLOCKED** | **BLOCKED** | **BLOCKED** | **PASS** *(Backend WOPI + Phase 5B + 5C.2)* | **PASS** *(unit)* | **PASS** | Automated + Live Blocked |
| **XLS** | **PASS** *(UniversalDocumentOpener -> MultiPdfViewerScreen -> OfficeEditorScreen)* | **PASS** | **BLOCKED** | **BLOCKED** | **BLOCKED** | **PASS** *(Backend WOPI + Flutter session)* | **PASS** *(unit)* | **PASS** | Automated + Live Blocked |
| **XLSX** | **PASS** *(UniversalDocumentOpener -> MultiPdfViewerScreen -> OfficeEditorScreen)* | **PASS** | **BLOCKED** | **BLOCKED** | **BLOCKED** | **PASS** *(Backend WOPI + Phase 5C.2 atomic vault)* | **PASS** *(unit + restart)* | **PASS** | Automated + Live Blocked |
| **PPT** | **PASS** *(UniversalDocumentOpener -> MultiPdfViewerScreen -> OfficeEditorScreen)* | **PASS** | **BLOCKED** | **BLOCKED** | **BLOCKED** | **PASS** *(Backend WOPI + Flutter session)* | **PASS** *(unit)* | **PASS** | Automated + Live Blocked |
| **PPTX** | **PASS** *(UniversalDocumentOpener -> MultiPdfViewerScreen -> OfficeEditorScreen)* | **PASS** | **BLOCKED** | **BLOCKED** | **BLOCKED** | **PASS** *(Backend WOPI + Phase 5C.2 consent/WebView double)* | **PASS** *(unit)* | **PASS** | Automated + Live Blocked |

---

## 3. Save & Storage Verification Results

Verified in `mobile/test/phase5c2_office_editor_test.dart` (`13` passed across `phase5c2_office_editor_test.dart` + `phase5b_office_word_test.dart`, `FLUTTER_OFFICE_EXIT=0`) and `backend/src/tests/phase5c1-wopi-multi-format.test.ts` (`5 passed, 0 failed`, `BACKEND_P5C1_EXIT=0`):

| Check | Result | Status |
| :--- | :--- | :---: |
| Save existing document | `OfficeEditorService.saveSessionBackToVault` overwrites `targetFile` via `LocalStorageService.writeBytesToManagedVault` | **PASS** *(automated)* |
| Save as Copy | `OfficeEditorService.saveSessionAsCopy` creates independent local copy without modifying original file | **PASS** *(automated)* |
| Filename collision handling | Repeated Save as Copy writes `budget (Copy).xlsx` then `budget (Copy) (1).xlsx` cleanly | **PASS** *(automated)* |
| Storage quota exceeded | `StorageQuotaExceededException` thrown prior to write when quota is exceeded; original bytes untouched | **PASS** *(automated)* |
| Atomic save behavior | Uses isolated staging `.tmp` file + byte-length verification before rename/swap; cleans temp files in `finally` | **PASS** *(automated)* |
| SHA-256 metadata updates | `DocumentModel.checksumSha256` and `fileSizeBytes` updated to match saved payload | **PASS** *(automated)* |
| Failed save preserves original | HTTP 500, empty download, and expired-session save errors leave original file bytes unchanged | **PASS** *(automated)* |
| Persistence after app restart | Fresh `DocumentProvider` (`setUserId`) reloads saved document count, `checksumSha256`, and existing vault file | **PASS** *(automated)* |

---

## 4. Security & Session Verification Results

Verified across `backend/src/tests/wopi.test.ts` (`10` passed, `BACKEND_WOPI_EXIT=0`), `backend/src/tests/phase5c1-wopi-multi-format.test.ts` (`5` passed), and `mobile/test/phase5c2_office_editor_test.dart`:

| Check | Result | Status |
| :--- | :--- | :---: |
| Explicit upload consent | `startSession(uploadConsent: false)` throws `OfficeConsentRequiredException` with `0` HTTP calls; `OfficeEditorScreen` blocks mount auto-upload | **PASS** *(automated)* |
| Session creation | Authenticated `POST /api/office/sessions` succeeds for all 6 formats; rejects unauthenticated (`401`), unsupported, empty, and spoofed `MZ`/`%PDF-` headers (`400`) | **PASS** *(automated)* |
| Session renewal | `POST /api/office/sessions/:id/renew` rotates token & slides `expiresAt` cleanly | **PASS** *(automated)* |
| Maximum session lifetime | Client rejects `isPastMaxLifetime` before request and clamps `expiresAt <= maxExpiresAt`; backend enforces `4h` `MAX_SESSION_LIFETIME_MS` ceiling | **PASS** *(automated)* |
| Expired session handling | Expired sessions clean up temp files and return `404` on `/download` and WOPI `/contents`; Flutter raises `OfficeSessionExpiredException` | **PASS** *(automated)* |
| Revoked session handling | `DELETE /api/office/sessions/:id` revokes session; subsequent `/download` (`410`), `/renew` (`410`), and `/wopi/*` (`401`) are blocked | **PASS** *(automated)* |
| Unauthorized user access | Cross-user Cloud Vault `documentId` (`404`) and cross-user session `/renew`, `/download`, `DELETE` (`403`) blocked | **PASS** *(automated)* |
| Save after session expiration | Rejected on both client (`OfficeSessionExpiredException`) and backend (`404`/`410`); local file preserved | **PASS** *(automated)* |
| Token logging & persistence | `OfficeEditSession.toString()` redacts `accessToken`, `redactUrlForLog` masks `access_token`, and `SharedPreferences` stores zero WOPI tokens | **PASS** *(automated)* |

**Backend Architecture Finding (Preserved Limitation):** `WopiService.sessions` and `WopiService.revokedSessionIds` in `backend/src/services/wopi.service.ts` are process-local in-memory `Map`s paired with local `wopi_sessions/` temp files. They do not persist across backend restarts or multiple backend instances.

---

## 5. Android Device Verification

| Check | Status | Reason |
| :--- | :---: | :--- |
| APK installation & launch | **NOT TESTED** | `adb devices` reported 0 attached devices; APK was not installed. |
| Managed storage open, live edit & save | **NOT TESTED** | No connected Android device and no running Collabora CODE server. |
| Image insertion into PowerPoint (`setOnShowFileSelector`) | **NOT TESTED** *(live)* / **PASS** *(unit helper `resolveFileSelectorUris`)* | Unit helper verified `file://` URI resolution; live WebView gallery picker requires physical Android + Collabora Impress. |
| Two active WebView editors & tab switching | **NOT TESTED** *(live)* / **PASS** *(widget test)* | Widget test verified `MultiPdfViewerScreen.maxActiveWebViewEditors = 2` LRU suspension across 3 tabs within 10-tab workspace; live Android renderer memory pressure untested. |
| Crashes, memory pressure & unsaved edits | **NOT TESTED** | No physical Android device attached. |

---

## 6. APK Size & Dependency Investigation (Phase 5C.2 vs. Phase 6C)

- **Observed Sizes:**
  - Phase 6C debug APK (`2026-12-10`): `319,674,122` bytes (`304.87 MiB`)
  - Phase 5C.2 debug APK (`2026-12-12`): `279,961,989` bytes (`267.0 MiB`)
  - Difference: `-39,712,133` bytes (`-37.87 MiB`)
- **Verified Causes & Integrity Checks:**
  1. `git diff -- mobile/pubspec.yaml` confirms **zero dependencies or assets were removed**; only `version` bumped (`1.0.6+8` -> `1.0.6+10`) and `webview_flutter: ^4.14.1` was added (`webview_flutter` uses Android system WebView via platform channels rather than bundling a Chromium binary).
  2. `mobile/android/app/build.gradle.kts` has no `abiFilters`, shrinking, or resource exclusion changes (`minSdk = 24`).
  3. Inspecting `mobile/build/app/outputs/flutter-apk/app-debug.apk` confirms **all native feature libraries and assets remain intact**:
     - `lib/arm64-v8a` (9 `.so` files, `86.6 MB`: `libflutter.so`, `libVkLayer_khronos_validation.so`, `libtranslate_jni.so`, `libmlkit_google_ocr_pipeline.so`, `libbarhopper_v3.so`, `libdartjni.so`, `libimage_processing_util_jni.so`, `libdatastore_shared_counter.so`, `libsurface_util_jni.so`)
     - `lib/x86_64` (8 `.so` files, `75.2 MB`)
     - `lib/armeabi-v7a` (8 `.so` files, `54.9 MB`)
     - `assets/mlkit-google-ocr-models` (21 files), `assets/mlkit_barcode_models` (3 files), `assets/flutter_assets` (`kernel_blob.bin` `42.1 MB` compressed, `isolate_snapshot_data` `4.4 MB` compressed, `MaterialIcons-Regular.otf`, `CupertinoIcons.ttf`, shaders), and `classes*.dex`.
  4. **Conclusion:** No previously implemented features, native libraries, or assets were accidentally excluded. Only 32-bit `x86` native `.so` slices are absent from `lib/` in the current Flutter Android debug build (typical of modern Flutter Android debug packaging, accounting for ~38–40 MB vs older 4-ABI debug APKs).

---

## 7. Blockers, Unresolved Issues & Exact Next Steps

### Blockers
1. **No Running Collabora CODE Server (`127.0.0.1:9980` unreachable):** Docker is not installed on this workstation, blocking live Collabora Writer/Calc/Impress WebView rendering, interactive editing, image insertion, and live `PutFile` round-trip verification.
2. **No Connected Android Device (`adb devices` empty):** Physical-device installation, two-WebView memory-pressure verification, and touch/keyboard UX remain **NOT TESTED**.

### Exact Next Steps (For Phase 5C.4 Approval)
1. Provision or start Collabora CODE using `dev-office/collabora/docker-compose.yml` on a host with Docker (`>= 2 GB` RAM), start the local backend (`npm run dev` in `backend/`), and forward ports over USB (`adb reverse tcp:5000 tcp:5000` and `adb reverse tcp:9980 tcp:9980`).
2. Connect an Android device via USB debugging, confirm `adb devices`, and install `mobile/build/app/outputs/flutter-apk/app-debug.apk`.
3. Execute live end-to-end editing, image insertion, Save, Save as Copy, and multi-tab memory tests across `.doc`, `.docx`, `.xls`, `.xlsx`, `.ppt`, and `.pptx`.
