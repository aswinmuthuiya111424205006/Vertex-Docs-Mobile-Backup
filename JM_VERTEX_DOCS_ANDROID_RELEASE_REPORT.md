# JM Vertex Docs Mobile — Final Android Release Preparation Report

**Report Date:** 2026-12-13  
**Target Codebase:** `Vertex-Docs-Mobile-App-Development` (`mobile/`, `backend/`, `ai-service/`)  
**Overall Release Status:** **BLOCKED (APK Build Blocked by Host Windows Application Control Policy; Physical Device Verification Pending)**

---

## 1. Task 1 — `OBS-001` Security Hardening Completed

Applied `LocalStorageService.sanitizeTitle(...)` across all 6 remaining secondary Dart helper engines in `mobile/lib/features/pdf_tools/services/`:
1. [document_conversion_engine.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/pdf_tools/services/document_conversion_engine.dart) (9 `outputTitle` call sites)
2. [advanced_split_mix_engine.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/pdf_tools/services/advanced_split_mix_engine.dart) (3 `outputTitle` call sites)
3. [page_layout_engine.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/pdf_tools/services/page_layout_engine.dart) (5 `outputTitle` call sites)
4. [metadata_structure_engine.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/pdf_tools/services/metadata_structure_engine.dart) (6 `outputTitle` call sites)
5. [pdf_annotator_engine.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/pdf_tools/services/pdf_annotator_engine.dart) (1 `outputTitle` call site)
6. [split_by_size_engine.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/pdf_tools/services/split_by_size_engine.dart) (1 `outputTitle` call site)

- **Regression Tests Added:** Added `OBS-001 - Secondary Dart engines sanitize outputTitle against path traversal & unsafe characters` in [qa_74_tools_comprehensive_test.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/test/qa_74_tools_comprehensive_test.dart), verifying `../../`, `..\\..\\`, `.`, `...`, `null`, and unsafe OS characters (`[:*?"<>|]`) across all 6 engines (`14 / 14` passed).

---

## 2. Task 2 — Android Device Readiness Audit

| Capability | Source / Manifest Verification (Static & Unit) | Physical Device Verification Status |
| :--- | :--- | :--- |
| **Camera Permissions & Scan to PDF** | `CAMERA` declared in [AndroidManifest.xml](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/android/app/src/main/AndroidManifest.xml); `android.hardware.camera` & `autofocus` marked `required="false"`. [PermissionUtils.requestCameraPermission](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/core/utils/permission_utils.dart) handles runtime request and catches exceptions cleanly. | **Pending Physical Device** (no ADB device connected) |
| **Biometric Authentication** | `USE_BIOMETRIC` declared in `AndroidManifest.xml`. `MainActivity` extends `FlutterFragmentActivity` ([MainActivity.kt](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/android/app/src/main/kotlin/com/jmvertex/vertexdoxs/MainActivity.kt)). [BiometricService](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/core/security/biometric_service.dart) uses `local_auth` with `persistAcrossBackgrounding: true`. | **Pending Physical Device** |
| **Native Android Share Sheet** | `VIEW`, `SEND`, `SEND_MULTIPLE` intent filters configured in `AndroidManifest.xml` for PDF, DOC/DOCX, XLS/XLSX, PPT/PPTX, TXT, CSV, JPEG, PNG, WEBP. Outbound sharing uses `SharePlus.instance.share(...)` in `DocumentShareService` & `SmartShareExportService`. | **Pending Physical Device** |
| **Payment Callback Handling** | [RazorpayPaymentScreen](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/payments/presentation/screens/payment_screen.dart) registers `EVENT_PAYMENT_SUCCESS`, `EVENT_PAYMENT_ERROR`, and `EVENT_EXTERNAL_WALLET`, and disposes via `_razorpay.clear()`. ProGuard keep rules configured for `com.razorpay.**`. | **Pending Physical Device** (live Razorpay checkout sheet & sandbox callback) |
| **File Access & Storage Permissions** | `PermissionUtils.requestPhotoPermission` requests `Permission.photos` with fallback to `Permission.storage`. `MainActivity` handles `content://` and `file://` URIs asynchronously on `ioExecutor` and queries storage via `StatFs`. `allowBackup="false"`, `backup_rules.xml`, and `data_extraction_rules.xml` exclude app vaults, DBs, and sharedprefs from backup/device-transfer. | **Pending Physical Device** (scoped storage / external `content://` intents from WhatsApp/Files) |
| **Android Lifecycle Handling** | `MainActivity` implements `onCreate`, `onNewIntent` (for `singleTask` intent delivery), and `onDestroy` (`ioExecutor.shutdownNow()`). [request_signatures_screen.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/pdf_tools/screens/request_signatures_screen.dart) implements `WidgetsBindingObserver.didChangeAppLifecycleState`. | **Pending Physical Device** |

---

## 3. Task 3 — Release Configuration Audit

- **Application ID & Namespace:** `com.jmvertex.vertexdoxs` ([build.gradle.kts](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/android/app/build.gradle.kts))
- **Version Name & Code:** `1.0.6+11` -> `versionName = 1.0.6`, `versionCode = 11` ([pubspec.yaml](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/pubspec.yaml))
- **SDK Targets:** `minSdk = 24`, `compileSdk = flutter.compileSdkVersion`, `targetSdk = flutter.targetSdkVersion`, Java 17 + `coreLibraryDesugaringEnabled = true`
- **App Signing:** `mobile/android/key.properties` is present (`Test-Path` = `True`); `signingConfigs.release` loads keystore properties when present without modifying or exposing credentials.
- **ProGuard / R8:** [proguard-rules.pro](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/android/app/proguard-rules.pro) configured alongside `proguard-android-optimize.txt` (MLKit, `java.time`, Razorpay SDK, `androidx.security.crypto`, Syncfusion PDF).
- **Environment & Production API:** No `.env*` files exist in `mobile/`. [ApiConfig.baseUrl](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/core/config/api_config.dart) resolves to `https://vertex-docs-mobile-app-development.onrender.com/api` when `kReleaseMode` is true (unless overridden via `--dart-define=API_BASE_URL=...`), and `PreferenceStorage.getBaseUrl()` ignores custom debug URLs in release mode.
- **Firebase Configuration:** `mobile/android/app/google-services.json` is not present (`False`) and `com.google.gms.google-services` is not applied in Gradle (authentication uses custom Node.js backend + optional `--dart-define=GOOGLE_WEB_CLIENT_ID`).
- **Network Security:** `android:usesCleartextTraffic="false"` and `@xml/network_security_config` ([network_security_config.xml](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/android/app/src/main/res/xml/network_security_config.xml)) enforce `cleartextTrafficPermitted="false"` with system CA trust only.

---

## 4. Task 4 — Final Regression Results (Post-`OBS-001` Edits)

| Suite | Command | Result |
| :--- | :--- | :--- |
| **Flutter Static Analysis** | `cd mobile; flutter analyze --no-fatal-infos` | **PASS** (`0` errors, `0` warnings; 45 info lints; exit `0`) |
| **74-Tool & `OBS-001` Suite** | `cd mobile; flutter test test/qa_74_tools_comprehensive_test.dart --reporter expanded` | **PASS** (`14 / 14` passed; concurrent 25p workload `1648ms`; exit `0`) |
| **Complete Flutter Test Suite** | `cd mobile; flutter test --reporter compact` | **PASS** (`960 / 960` passed in `04:51`; exit `0`) |
| **Backend TypeScript & Core Suite** | `cd backend; npx tsc --noEmit; npm test` | **PASS** (`0` TS errors; `15 / 15` suites passed; exit `0`) |
| **Python AI Service** | `cd ai-service; .venv\Scripts\python.exe -m pytest -v` | **PASS** (`32 / 32` passed in `61.57s`; exit `0`) |

---

## 5. Task 5 — Release APK Build Status (**BLOCKED**)

- **Command:** `cd mobile; flutter build apk --release`
- **Result:** **FAILED (Exit code 1)** during `:app:compileFlutterBuildRelease` (`Target android_aot_release_android-x64 failed`)
- **Blocking Error:**
  - `ProcessException: An Application Control policy has blocked this file (at ../../runtime/bin/process_win.cc:579)`
  - Blocked binary: `C:\Users\aswin\Downloads\flutter\bin\cache\artifacts\engine\android-x64-release\windows-x64\gen_snapshot.EXE`
  - Host Windows Security Smart App Control / WDAC policy prevented execution of Flutter's AOT `gen_snapshot.EXE`.
- **Artifact State on Disk:** `mobile/build/app/outputs/flutter-apk/app-release.apk` on disk is **stale** (`12/12/2026 8:05:36 PM`, `194,395,127` bytes) from a prior build before Phase 2 and `OBS-001` fixes, and therefore was **not** produced or checksummed as a valid release artifact.
- **Unblock Instructions for Maintainer:**
  1. Allow/exclude `C:\Users\aswin\Downloads\flutter\` in Windows Security (Smart App Control / WDAC / AppLocker) or build on an unrestricted CI runner (GitHub Actions / Linux / macOS).
  2. Re-run `cd mobile; flutter build apk --release` (or `flutter build appbundle --release` for Play Store).
  3. Verify the fresh APK SHA-256 (`Get-FileHash mobile\build\app\outputs\flutter-apk\app-release.apk -Algorithm SHA256`) and install onto a physical Android device via `adb install -r mobile\build\app\outputs\flutter-apk\app-release.apk`.

---

## 6. Play Store Readiness Statement

**NOT READY FOR PLAY STORE SUBMISSION.**  
While all automated code, security (`OBS-001`), backend, AI service, and 960 Flutter tests pass cleanly, Play Store readiness requires:
1. Generating a fresh signed release APK / AAB from the current codebase on a host/CI environment where `gen_snapshot.EXE` is not blocked by Application Control policy.
2. Completing physical Android device verification for camera scanning (`Scan to PDF`), biometric lock, native share sheet / external `VIEW`/`SEND` intents, lifecycle transitions, and live Razorpay payment checkout/callbacks.
