# Vertex Docs Mobile — Google Play Store Release Checklist

**Target Version:** 1.0.0 (Version Code: 1)  
**Package / Application ID:** `com.jmvertex.vertexdoxs`  
**Target Platform:** Android (Google Play Console)  
**Target SDK:** Android 14 / 15 (API Level 34/35)  
**Minimum SDK:** Android 7.0 (API Level 24)

---

## 1. Application Identity & Versioning

- [x] **Application ID Configured:** `com.jmvertex.vertexdoxs` defined in `android/app/build.gradle.kts`.
- [x] **Namespace Set:** `com.jmvertex.vertexdoxs` set in Android block.
- [x] **Initial Versioning:**
  - `versionName`: `1.0.0`
  - `versionCode`: `1` (increment by +1 for every subsequent Play Console upload).
- [ ] **Next Action:** Ensure release git tag is created (`v1.0.0-release`).

---

## 2. Release Signing & Key Management

- [x] **Debug Fallback Identified:** Currently, `build.gradle.kts` release buildType uses `signingConfigs.getByName("debug")`.
- [ ] **Action Required Before Upload:**
  1. Generate a production release keystore (do NOT commit to git):
     ```bash
     keytool -genkey -v -keystore vertex-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias vertex-key
     ```
  2. Create `android/key.properties`:
     ```properties
     storePassword=YOUR_STORE_PASSWORD
     keyPassword=YOUR_KEY_PASSWORD
     keyAlias=vertex-key
     storeFile=../vertex-release.jks
     ```
  3. Update `android/app/build.gradle.kts` to load `key.properties` for the release build type.
  4. Enable Play App Signing in Google Play Console.

---

## 3. Android Permissions & Privacy Review

### 3.1 Declared Permissions in `AndroidManifest.xml`
| Permission | Purpose | Justification for Play Console |
|---|---|---|
| `android.permission.INTERNET` | Backend connectivity & cloud vault sync | Core cloud features |
| `android.permission.ACCESS_NETWORK_STATE` | Offline detection & connectivity status | Adaptive offline tool UX |
| `android.permission.USE_BIOMETRIC` | App lock & document vault security | Local user authentication |
| `android.permission.POST_NOTIFICATIONS` | Background job & workflow notifications | Android 13+ push notifications |
| `android.permission.CAMERA` | Document scanning & OCR image capture | Optional (`required="false"`) |
| `android.permission.RECORD_AUDIO` | Voice commands for AI Assistant | User-initiated speech-to-text |

### 3.2 Storage Permissions
- Uses scoped storage and Android file pickers (`file_picker`, `open_filex`).
- Does **NOT** request broad `MANAGE_EXTERNAL_STORAGE` or `READ_EXTERNAL_STORAGE`, complying with Google Play Scoped Storage policies.

---

## 4. Google Play Data Safety Declaration

When completing the **Data Safety** questionnaire in Google Play Console:
1. **Personal Info:** Name, Email address collected for account creation and digital signatures (Encrypted in transit via HTTPS, user can request deletion).
2. **Files & Documents:** User PDFs and images uploaded to Cloud Vault (Encrypted at rest with AES-256 and in transit with TLS 1.3).
3. **Audio:** Voice recordings processed strictly for immediate speech-to-text transcription (Not stored permanently, not used for advertising).
4. **Financial Info:** Handled directly through PCI-DSS compliant Razorpay SDK (Vertex Docs servers never store raw credit card numbers or CVVs).
5. **Data Deletion Mechanism:** The application provides in-app account deletion under **Account Settings -> Security -> Delete Account**, which purges user documents, tokens, and records.

---

## 5. Network Security Configuration for Release

- [x] **Network Security Config Created:** `res/xml/network_security_config.xml` exists.
- [ ] **Release Hardening Step:**
  - Before building production bundle:
    - In `android/app/src/main/AndroidManifest.xml`, change `android:usesCleartextTraffic="true"` to `android:usesCleartextTraffic="false"`.
    - In `network_security_config.xml`, remove cleartext domain permissions for 127.0.0.1 and set `cleartextTrafficPermitted="false"`.

---

## 6. Store Listing & Graphic Assets

- [ ] **App Icon:** High-resolution 512 × 512 px 32-bit PNG with alpha channel.
- [ ] **Feature Graphic:** 1024 × 500 px JPG or PNG (24-bit, no alpha).
- [ ] **Phone Screenshots:** Minimum 4 screenshots (1080 × 1920 px or 1080 × 2400 px) demonstrating:
  1. All 72 PDF Tools & Dashboard.
  2. Document Management Vault & Offline Mode.
  3. Real AI Document Summary, Translation & Question Generator.
  4. Digital Signature & Request Signatures Workflow.
- [ ] **App Category:** Productivity / Business.
- [ ] **Privacy Policy URL:** Hosted public URL (e.g., `https://vertexdocs.com/privacy-policy`).

---

## 7. App Bundle Build Command & Verification

To produce the Google Play Store Android App Bundle (`.aab`):
```bash
# 1. Clean build directory
flutter clean

# 2. Fetch dependencies
flutter pub get

# 3. Build release App Bundle
flutter build appbundle --release
```
- **Output File:** `build/app/outputs/bundle/release/app-release.aab`
- **Validation:** Inspect bundle size, manifest, and ensure desugaring libraries are packaged.

---

## 8. Deployment Gate & Sign-off

- [x] Static Code Analysis: **0 errors, 0 warnings** (`flutter analyze`)
- [x] Test Suite: **374 unit/widget tests passing** (`flutter test`)
- [x] Backend API: **TypeScript compiled, all 15 integration suites passing**
- [ ] Production Keystore Configured (Pending Developer Keystore)
- [ ] User Approval Received (Audit gate reached)
