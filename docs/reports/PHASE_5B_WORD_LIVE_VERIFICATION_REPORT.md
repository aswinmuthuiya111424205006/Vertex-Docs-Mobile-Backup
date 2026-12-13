# Phase 5B: Word Vertical Slice Live Verification Report

**Project:** JM Vertex Docs (`Vertex-Docs-Mobile-App-Development`)  
**Scope:** Pre-live environment check, WOPI HTTP verification, Android debug loopback fix, regression tests, and APK rebuild  
**Date:** 2026-12-10

---

## 1. Docker Desktop & Host Availability

- **Docker Desktop Check (`C:\Program Files\Docker\Docker\Docker Desktop.exe`):** `False` (not installed).
- **WSL2 Check (`wsl --status`):** `The Windows Subsystem for Linux is not installed.`
- **Android Device Check (`adb devices`):** No physical Android device or emulator currently attached.
- **Action Taken:** No installation was attempted (awaiting your approval).

### Official Windows Installation Instructions (for your approval/execution)
1. **Enable WSL 2** (Administrator PowerShell):
   ```powershell
   wsl --install
   ```
   Reboot Windows if prompted.
2. **Install Docker Desktop for Windows** from the official Docker documentation:  
   `https://docs.docker.com/desktop/setup/install/windows-install/`
3. After Docker Desktop is running, start local Collabora CODE from `dev-office/collabora/`:
   ```powershell
   Copy-Item .env.example .env
   # Edit .env with your local test credentials
   docker compose up -d
   curl.exe -s http://127.0.0.1:9980/hosting/discovery
   ```

---

## 2. Issue Found & Fixed During Live Readiness Check

- **Issue:** `mobile/android/app/src/main/res/xml/network_security_config.xml` sets `<base-config cleartextTrafficPermitted="false">` with no loopback exception, which would block `http://127.0.0.1:5000` (local staging backend) and `http://127.0.0.1:9980` (Collabora CODE) in Android WebView (`ERR_CLEARTEXT_NOT_PERMITTED`) over `adb reverse`.
- **Fix Applied:** Added **debug-only** `mobile/android/app/src/debug/res/xml/network_security_config.xml` permitting cleartext **strictly** on `127.0.0.1` and `localhost` for debug builds, while keeping `src/main/res/xml/network_security_config.xml` (used by release/production builds) 100% HTTPS-only.

---

## 3. Verified vs. Untested Behavior

### Verified Behavior (Executed & Observed)
1. **WOPI Backend Unit & Express HTTP Route Roundtrip (`backend/src/tests/wopi.test.ts`):**
   - `npm run build` (`tsc`) passed (`exit code 0`).
   - `npx tsx src/tests/wopi.test.ts`: **`10` of `10` passed** (`All 10 WOPI Office Editor tests (unit + HTTP) passed!`), verifying:
     - `POST /api/office/sessions` / `WopiService.createSession` validation (`.doc`/`.docx` only, non-empty, `<= 25 MB`, path-traversal sanitization)
     - HTTP `GET /wopi/files/:fileId` (`CheckFileInfo`) returning `401` without token and `200` with valid HMAC token
     - HTTP `GET /wopi/files/:fileId/contents` (`GetFile`)
     - HTTP `POST /wopi/files/:fileId` (`LOCK` -> `200`, conflicting `LOCK` -> `409`, `UNLOCK` -> `200`)
     - HTTP `POST /wopi/files/:fileId/contents` (`PutFile`) atomic write and `X-WOPI-ItemVersion` increment (`3`)
     - Cross-user ownership rejection (`403`) and session cleanup (`DELETE`)
2. **Flutter Word Save-Back & Metadata Integrity (`mobile/test/phase5b_office_word_test.dart`):**
   - Verified `OfficeEditorService.saveSessionBackToVault` downloads edited bytes, stages atomically to `.tmp`, renames to the exact managed target file, updates `fileSizeBytes` and `checksumSha256` in `DocumentProvider`, and preserves the original file on download failure.
3. **Flutter Analyze & Phase 1–5B Regression Suite:**
   - `flutter analyze` on Phase 5B Dart files (`--no-pub`): **`No issues found!`** (`0` errors, `0` warnings).
   - `flutter test` across `phase5b_office_word_test.dart`, `phase4_managed_storage_test.dart`, `phase3_multi_document_tabs_test.dart`, `phase2_share_import_test.dart`, `pdf_pinch_zoom_test.dart`, `external_pdf_intent_test.dart`, and `pdf_viewer_scroll_and_edit_test.dart` (`--no-pub`): **`44` passed, `0` failed** (`All tests passed!`, exit code `0`).
4. **Debug APK Rebuild:**
   - `flutter build apk --debug --no-pub`: **Succeeded** (`33.2s`, `exit code 0`).
   - **Exact APK Path:** `C:\Users\aswin\AndroidStudioProjects\Vertex-Docs-Mobile-App-Development\mobile\build\app\outputs\flutter-apk\app-debug.apk`
   - **Size & Timestamp:** `319,619,402` bytes (`304.81 MB`), built `2026-12-10 16:59:43`.

### Untested Behavior (Blocked Pending Docker Desktop + Attached Android Device)
- Starting the `collabora/code:latest` Docker container on `127.0.0.1:9980`.
- Connecting a physical Android device/emulator via `adb reverse tcp:5000 tcp:5000` and `adb reverse tcp:9980 tcp:9980`.
- Opening a real `.docx` inside the live Collabora CODE WebView, editing text/tables/formatting in the Collabora mobile UI, saving via Collabora's live `PutFile` callback, closing, reopening, and visually inspecting formatting preservation on-device.

---

## 4. Next Steps to Complete Live Verification

1. Approve and install WSL 2 + Docker Desktop on Windows, then start `dev-office/collabora/docker-compose.yml`.
2. Connect your Android phone via USB and run:
   ```powershell
   adb reverse tcp:5000 tcp:5000
   adb reverse tcp:9980 tcp:9980
   adb install -r C:\Users\aswin\AndroidStudioProjects\Vertex-Docs-Mobile-App-Development\mobile\build\app\outputs\flutter-apk\app-debug.apk
   ```
3. Start the local staging backend (`cd backend; node scripts/with-staging-env.js node dist/server.js`) and test opening, editing, saving, closing, and reopening a real `.docx` file from `WordPreviewScreen` -> **Edit in Collabora (CODE)**.
