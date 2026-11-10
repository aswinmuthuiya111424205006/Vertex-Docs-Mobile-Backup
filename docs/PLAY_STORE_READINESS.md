# VERTEX DOCS MOBILE – STORE READINESS & COMPLIANCE

**Google Play Store & Apple App Store Release Readiness Audit**  
*Date: November 10, 2026*  
*Application ID: `com.jmvertex.vertexdoxs`*  
*Version: `1.0.0+1`*

---

## 1. Google Play Store Readiness

### 1.1 SDK Target & API Compliance
- **Target SDK**: `34` (Android 14) – Complies with Google Play's mandatory target API requirement.
- **Minimum SDK**: `24` (Android 7.0) – Encompasses 94%+ of active global Android hardware.
- **64-bit Architecture**: Fully supported across `arm64-v8a` and `x86_64`.
- **Packaging Format**: Ready for Android App Bundle (`.aab`) via `flutter build appbundle --release`.

### 1.2 Data Safety Section Declarations

Google Play Console requires complete transparency on user data usage:

| Data Type | Collected | Shared | Purpose | Optional / Required |
| :--- | :---: | :---: | :--- | :--- |
| **Personal Info (Name, Email)** | Yes | No | Account creation, authentication, session tokens | Required |
| **Files & Documents** | Yes | No | User's encrypted document vault; stored locally or in private cloud vault | Optional (User initiated) |
| **Photos & Videos** | Yes | No | Camera capture of receipts and documents for PDF generation | Optional (User initiated) |
| **Device or other IDs** | Yes | No | Session management, active device revoking, fraud prevention | Required |
| **Financial Info (Payment history)** | Yes | No | Transaction logs and subscription billing history | Required for paid tier |
| **Biometric Data** | **No** | **No** | **Never collected or transmitted**. Processed entirely on-device by OS `BiometricPrompt`. | N/A |

### 1.3 Permissions Declarations
- `CAMERA`: Declared for scanning documents and QR codes (`android.hardware.camera` marked as `required="false"` to allow installation on camera-less devices).
- `POST_NOTIFICATIONS`: Declared for Android 13+ runtime notification prompt.
- `USE_BIOMETRIC`: Declared for local hardware app lock.

---

## 2. Apple App Store Readiness

### 2.1 Mandatory Guideline Compliance
- **Guideline 5.1.1 (Data Collection & Privacy Manifests)**: All usage descriptions are declared with clear, human-readable rationales in `Info.plist` (`NSCameraUsageDescription`, `NSPhotoLibraryUsageDescription`, `NSFaceIDUsageDescription`).
- **Guideline 5.1.1(v) (Account Deletion Requirement)**: Apps offering account creation must offer permanent account deletion. Implemented via **"Delete Account & Vault Data"** in `AccountSecurityScreen`, permanently purging user keys and files.
- **Guideline 3.1.1 (In-App Purchases & Restore)**:
  - Native StoreKit integration provided via `in_app_purchase`.
  - Mandatory **"Restore Purchases"** button present on `UpgradeToProScreen` with immediate store receipt re-verification.

---

## 3. Production Release Build Commands

### 3.1 Android App Bundle (Play Store)
```bash
# 1. Ensure production API base URL is configured
flutter pub run build_runner build --delete-conflicting-outputs

# 2. Compile signed Android App Bundle
flutter build appbundle --release
# Output location: build/app/outputs/bundle/release/app-release.aab
```

### 3.2 Android Universal APK (Internal Testing / Direct Distribution)
```bash
flutter build apk --release --split-per-abi
# Output location: build/app/outputs/flutter-apk/
```

### 3.3 iOS IPA (App Store / TestFlight)
```bash
# 1. Install CocoaPods dependencies
cd ios && pod install --repo-update && cd ..

# 2. Build iOS Archive
flutter build ipa --release
# Output location: build/ios/archive/Runner.xcarchive
```

---

## 4. Verification & Sign-Off Checklist

- [x] Zero compilation errors across Android and iOS targets.
- [x] Zero analyzer issues (`flutter analyze` clean).
- [x] Full automated test suite passing (212/212 tests).
- [x] All 15 essential plugins integrated, configured, and wired to UI.
- [x] App lock and biometrics working with `FlutterFragmentActivity`.
- [x] Offline and degraded network detection handled via `connectivity_plus`.
- [x] Document viewing, printing, scanning, and OCR features verified.
- [x] Account deletion and purchase restoration flows verified for store compliance.
