# Vertex Docs Mobile — Release Build Information

**Build Target:** Android Release APK (Universal Fat Binary)  
**Package / Application ID:** `com.jmvertex.vertexdoxs`  
**Build Date:** November 11, 2026  
**Build Tool:** Flutter 3.24+ / Dart 3.13.7 / Gradle 9.3.1  

---

## 1. Release Binary Provenance & Integrity

| Property | Value |
|---|---|
| **File Name** | `app-release.apk` |
| **File Path** | `c:\Users\aswin\AndroidStudioProjects\vertexdoxs\build\app\outputs\flutter-apk\app-release.apk` |
| **File Size** | 137,068,660 bytes (130.7 MB) |
| **SHA-256 Checksum** | `263370AFD239EA912B2F4441582F4B9F5108EA22331CEE57511DE148C44198AE` |
| **Build Status** | Clean Build (Exit Code: 0) |
| **Build Duration** | 283.5 seconds |

---

## 2. Platform SDK & Environment Specification

| Parameter | Configured Value | Compliance Status |
|---|---|---|
| **Namespace** | `com.jmvertex.vertexdoxs` | Valid |
| **Application ID** | `com.jmvertex.vertexdoxs` | Valid |
| **Version Name** | `1.0.0` | Production Baseline |
| **Version Code** | `1` | Integer > 0 |
| **Minimum SDK** | `24` (Android 7.0 Nougat) | Covers 95%+ of active devices |
| **Target SDK** | `34` / `35` (Android 14 / 15) | Compliant with Google Play 2024/2025 mandates |
| **Compile SDK** | `35` (Android 15) | Valid |
| **Java / JVM Target** | Java 17 (OpenJDK 17.0.x) | Modern Android standards |
| **Core Desugaring** | Enabled (`desugar_jdk_libs:2.1.4`) | Java 8+ time & stream APIs backported |

---

## 3. Included Architecture ABIs

The release binary packages native 64-bit and 32-bit compiled engines for complete hardware compatibility:
- `arm64-v8a` (Primary target for modern Android smartphones & tablets)
- `armeabi-v7a` (Legacy 32-bit ARM devices)
- `x86_64` (Intel/AMD ChromeOS devices and high-performance emulators)

---

## 4. Security & Hardening State in Built Binary

- **Cleartext HTTP:** **Disabled** (`android:usesCleartextTraffic="false"`).
- **Network Security Config:** Enforces HTTPS with system CA trust; disallows user certificates.
- **R8 / ProGuard:** Active with custom preservation rules for ML Kit, Razorpay, Syncfusion, and Crypto libraries.
- **Icon Tree-shaking:** Font asset `MaterialIcons-Regular.otf` was tree-shaken, reducing from 1,645,184 to 58,064 bytes (96.5% reduction).
- **Signing State:** Built with default debug keystore fallback. To sign with a production key, populate `android/key.properties` and rebuild.

---

## 5. Verification Commands & Execution Logs

```powershell
# 1. Static Code Analysis (0 issues found)
cmd /c "cd /d C:\Users\aswin\AndroidStudioProjects\vertexdoxs && flutter analyze"
# Exit Code: 0

# 2. Automated Test Suite (374 tests passing)
cmd /c "cd /d C:\Users\aswin\AndroidStudioProjects\vertexdoxs && flutter test"
# Exit Code: 0 (374 passed, 0 failed)

# 3. Release APK Compilation
cmd /c "cd /d C:\Users\aswin\AndroidStudioProjects\vertexdoxs && flutter build apk --release"
# Exit Code: 0 (Built app-release.apk: 130.7MB)

# 4. SHA-256 Checksum Computation
Get-FileHash c:\Users\aswin\AndroidStudioProjects\vertexdoxs\build\app\outputs\flutter-apk\app-release.apk -Algorithm SHA256
# Hash: 263370AFD239EA912B2F4441582F4B9F5108EA22331CEE57511DE148C44198AE
```

---

## 6. How to Build Google Play App Bundle (.aab)

For uploading to Google Play Console:
```powershell
cmd /c "cd /d C:\Users\aswin\AndroidStudioProjects\vertexdoxs && flutter build appbundle --release"
```
The output file will be generated at:
`build\app\outputs\bundle\release\app-release.aab`
*(Expected size: ~35–45 MB due to dynamic split APK delivery per device architecture).*
