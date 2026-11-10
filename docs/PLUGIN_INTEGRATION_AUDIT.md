# Vertex Docs Mobile – Plugin Integration Audit & Architectural Plan

**Date**: November 10, 2026  
**Flutter SDK**: 3.47.8  
**Dart SDK**: 3.13.7 (Tools Dart 3.13.7, `sdk: ^3.13.7`)  
**Target Platforms**: Android (API 24 - 36), iOS (14.0+)

---

## 1. Executive Summary

This audit assesses the current state of plugins, networking, state management, security, and hardware capabilities within **Vertex Docs Mobile**. The goal is to integrate all required mobile platform capabilities (Dio networking, biometrics, offline connectivity, local notifications, printing, advanced file management, OCR text recognition, QR scanning, in-app purchases, and image compression) without disrupting existing working architecture, user data, or breaking any of the 150 automated test cases.

---

## 2. Existing Plugins Audit

| Category | Package | Current Version | Status | Role in Codebase |
| :--- | :--- | :--- | :--- | :--- |
| **State Management** | `provider` | `^6.1.5+1` | Active | Global state (`AuthProvider`, `DocumentProvider`, `SubscriptionProvider`, etc.) |
| **Networking** | `http` | `^1.6.0` | Active | Currently powering `ApiClient` (`http.Client`) |
| **Secure Storage** | `flutter_secure_storage` | `^11.2.0` | Active | Encrypted token storage (JWT access & refresh tokens) |
| **Preferences** | `shared_preferences` | `^2.5.6` | Active | App settings, base URL configuration |
| **File Picker** | `file_picker` | `^13.3.0` | Active | Document picker (PDF, DOCX, images) |
| **Path Provider** | `path_provider` | `^2.1.6` | Active | Device file paths for local cache & download |
| **PDF Processing** | `pdf` | `^3.13.1` | Active | PDF creation & document rendering |
| **PDF Advanced** | `syncfusion_flutter_pdf`| `^35.1.42` | Active | PDF manipulation, page merging, cropping |
| **File Viewer** | `open_filex` | `^5.0.0` | Active | Opening downloaded files with default native viewers |
| **Image Picker** | `image_picker` | `^1.2.4` | Active | Camera & gallery image acquisition |
| **Archiving** | `archive` | `^4.6.0` | Active | ZIP compression/decompression |
| **Sharing** | `share_plus` | `^13.3.1` | Active | Exporting/sharing files via OS share sheet |
| **Payments** | `razorpay_flutter` | `^1.4.7` | Active | Test Mode payment checkout for web & UPI |
| **Formatting** | `intl` | `^0.20.3` | Active | Date, time, and currency formatting |
| **Markdown** | `flutter_markdown` | `^0.7.7+1` | Active | Rendering AI assistant formatting and docs |

---

## 3. Missing Plugins & Integration Candidates

| Category | Candidate Package | Target Version | Compatibility & Rationale |
| :--- | :--- | :--- | :--- |
| **Networking** | `dio` | `^5.8.0+1` | Upgrades API client with request cancellation, upload/download progress, request retries, and interceptors while preserving existing error handling contracts. |
| **Connectivity** | `connectivity_plus` | `^6.1.4` | Real-time network detection (WiFi, Cellular, Offline), preventing broken uploads when offline. |
| **Security & Auth** | `local_auth` | `^3.0.1` | Native biometric authentication (Fingerprint, Face Unlock, TouchID/FaceID) for app lock. |
| **Permissions** | `permission_handler` | `^12.0.1` | Explicit permission workflows (Camera, Notifications, Photos). |
| **Security & Hashing**| `crypto` | `^3.0.6` | Client-side SHA-256 file checksums and signature verification before upload. |
| **Device & App Info** | `device_info_plus` | `^12.3.0` | Device fingerprinting for session audit and backend device telemetry. |
| **Package Metadata** | `package_info_plus` | `^9.0.0` | App version, build number, and update checks. |
| **Printing & PDF** | `printing` | `^5.14.2` | Direct hardware printing and native PDF preview rasterization. |
| **Image Caching** | `cached_network_image`| `^3.4.1` | High-performance memory and disk caching for document thumbnails and user avatars. |
| **Local Notifications**| `flutter_local_notifications` | `^19.5.0` | System notifications for completed downloads, upload progress, and security alerts. |
| **Freemium & Billing**| `in_app_purchase` | `^3.2.3` | Google Play Billing and Apple App Store in-app purchases. |
| **External Links** | `url_launcher` | `^6.3.2` | Safe browser navigation for terms of service, support, and documentation. |
| **OCR / ML Kit** | `google_mlkit_text_recognition` | `^0.15.0` | On-device OCR text extraction from document photos and scanned invoices. |
| **QR / Barcode** | `mobile_scanner` | `^7.2.0` | Fast on-device camera scanning for document QR codes and verification links. |
| **Image Optimization**| `flutter_image_compress` | `^2.4.0` | Compressing photos before uploading to save mobile data and prevent memory exhaustion. |

---

## 4. Platform Configuration Audit

### Android (`android/`)
- **Compile SDK**: `flutter.compileSdkVersion` (default 36 / Android 16)
- **Min SDK**: Recommended `24` for biometric and ML Kit support.
- **Java/Kotlin**: Java 17 and Kotlin JVM 17.
- **Permissions Present**:
  - `INTERNET`
  - `ACCESS_NETWORK_STATE`
- **Permissions Needed**:
  - `USE_BIOMETRIC` (for `local_auth`)
  - `POST_NOTIFICATIONS` (Android 13+ / API 33+)
  - `CAMERA` (for `image_picker`, `mobile_scanner`, OCR)
  - `READ_MEDIA_IMAGES` (Android 13+)
  - Queries for text processing and external browsers.

### iOS (`ios/`)
- **Info.plist Keys Needed**:
  - `NSCameraUsageDescription` (Document camera scan & OCR)
  - `NSPhotoLibraryUsageDescription` (Upload document images)
  - `NSPhotoLibraryAddUsageDescription` (Save exported documents)
  - `NSFaceIDUsageDescription` (Biometric app lock via FaceID)

---

## 5. Potential Breaking Changes & Safeguards

1. **State Management**:
   - The user request mentions `flutter_riverpod` and `go_router` as architectural options.
   - *Safeguard*: The existing codebase heavily relies on `Provider` (`MultiProvider`) and named routes (`/dashboard`, `/login`, etc.) across 150 passed tests. We retain `Provider` as the core state manager to prevent breaking existing provider trees and tests.
2. **Networking (`http` vs `dio`)**:
   - Existing services rely on `ApiClient.get()`, `ApiClient.post()`, `ApiClient.uploadMultipart()`.
   - *Safeguard*: We upgrade `ApiClient` to use `Dio` internally while preserving all existing method signatures and return types, ensuring full backward compatibility for all existing feature services while enabling progress callbacks and cancellation tokens.
3. **Android Min SDK**:
   - `local_auth` and `google_mlkit_text_recognition` require `minSdkVersion 24`.
   - *Safeguard*: Ensure `android/app/build.gradle.kts` specifies `minSdk = 24` or higher.

---

## 6. Integration Roadmap (Phase 2 to 10)

- **Phase 2**: Add compatible dependencies to `pubspec.yaml` and verify resolution with `flutter pub get`.
- **Phase 3**: Implement extended document management (multi-upload, progress, cancel, download, print, share, search, folders, open with external app).
- **Phase 4**: Implement local biometric authentication (`local_auth`) and secure app lock lifecycle.
- **Phase 5**: Complete Dio client integration with interceptors, token refresh, and network telemetry (`connectivity_plus`).
- **Phase 6**: Integrate `flutter_local_notifications` for background task status.
- **Phase 7**: Implement Store billing (`in_app_purchase`) alongside Razorpay test mode.
- **Phase 8**: Integrate OCR text extraction and QR scanning.
- **Phase 9**: Add tests (unit, widget, integration).
- **Phase 10**: Verify `flutter analyze`, `flutter test`, `flutter build apk --release`.
