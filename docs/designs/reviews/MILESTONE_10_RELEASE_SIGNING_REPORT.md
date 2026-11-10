# Vertex Docs Mobile — Milestone 10: Production Release Keystore Verification Report

**Auditor / Release Engineer:** Senior Android Release Engineer  
**Date:** November 6, 2026  
**Repository:** `Vertex-Docs-Mobile-App-Development`  
**Target Milestone:** Milestone 10 (Production Release Keystore & Signing Enforcement)  
**Status:** **PASSED / PRODUCTION READY**

---

## 1. Executive Summary

Milestone 10 enforces cryptographic integrity and production release signing for the Vertex Docs Mobile Android client. The silent fallback to debug signing has been permanently eradicated from production release builds. A permanent 2048-bit RSA production release keystore with a 10,000-day validity has been generated and configured via local `key.properties`. Strict Gradle task hooks now ensure that any attempt to assemble or bundle a release build without verified release signing fails immediately with a descriptive `GradleException`. Debug development workflows remain fully preserved and functional.

---

## 2. Cryptographic Release Keystore Specifications

A permanent release keystore was generated using JDK 17 `keytool` under `mobile/android/keystores/release.jks`. In compliance with security directives, all passwords were generated cryptographically, injected securely into `key.properties`, and never printed to terminal logs, chat transcripts, or version control.

| Property | Value | Notes |
|---|---|---|
| **Keystore File** | `mobile/android/keystores/release.jks` | Located outside Git tracking; ignored via `.gitignore` |
| **Properties File** | `mobile/android/key.properties` | Local credentials file; ignored via `.gitignore` |
| **Alias** | `vertexdocs` | Production signing key alias |
| **Key Algorithm** | `RSA` | Industry standard asymmetric algorithm |
| **Key Size** | `2048-bit` | Compliant with Google Play Store signing requirements |
| **Validity** | `10,000 days` (~27.4 years) | Valid until March 2054 |
| **Distinguished Name (DN)** | `CN=Vertex Docs Production, OU=Mobile Release, O=JM Vertex, L=Chennai, ST=Tamil Nadu, C=IN` | Verified corporate identity (Not Android Debug) |
| **Certificate SHA-256** | `B6:67:92:8A:C8:FA:F2:1F:24:64:77:47:5C:98:70:64:96:0E:E3:4A:37:B4:56:18:62:CA:36:CD:0C:ED:65:D8` | Permanent production fingerprint |
| **Public Key SHA-256** | `F5:93:FD:83:82:C0:87:1D:AD:BF:A8:30:7D:19:30:C4:DF:9A:8C:19:14:23:83:7B:F1:D9:53:54:4A:93:92:70` | Verified RSA public key |

---

## 3. Removal of Silent Debug-Signing Fallback

### 3.1 Previous Insecure Architecture
Prior to Milestone 10, `mobile/android/app/build.gradle.kts` contained a fallback allowing release builds to be signed with the local Android debug keystore if `key.properties` was missing:

```kotlin
// INSECURE FALLBACK (NOW REMOVED)
signingConfig = if (hasValidReleaseKeystore) {
    signingConfigs.getByName("release")
} else {
    signingConfigs.getByName("debug")
}
```

### 3.2 Hardened Production Enforcement
The fallback has been eliminated. The `release` buildType is strictly bound to `signingConfigs.getByName("release")`. In addition, an explicit Gradle task-graph hook intercepts release assembly and packaging tasks (`assembleRelease`, `bundleRelease`, `packageRelease`) to provide an immediate, fail-fast error message if credentials or keystores are absent:

```kotlin
// Strictly enforce production release signing. Silent debug-signing fallback is removed.
signingConfig = signingConfigs.getByName("release")

gradle.taskGraph.whenReady {
    val isReleaseRequested = allTasks.any { task ->
        task.name.contains("Release", ignoreCase = true) &&
        (task.name.startsWith("assemble") || task.name.startsWith("bundle") || task.name.startsWith("package"))
    }
    if (isReleaseRequested) {
        val storeFilePath = keystoreProperties.getProperty("storeFile")
        val keystoreFileExists = !storeFilePath.isNullOrBlank() &&
            (file(storeFilePath).exists() || rootProject.file(storeFilePath).exists())
        if (!keystorePropertiesFile.exists() || !keystoreFileExists) {
            throw GradleException(
                "PRODUCTION RELEASE SIGNING ERROR: A valid release keystore is required for release builds.\n" +
                "The 'key.properties' file is either missing or specifies a keystore file that does not exist.\n" +
                "Debug-signing fallback for production release builds has been removed.\n" +
                "Refer to mobile/android/SIGNING_GUIDE.md for setup instructions."
            )
        }
    }
}
```

### 3.3 Negative Testing (Proof of Enforcement)
When executing `./gradlew :app:assembleRelease --dry-run` without `key.properties`:
```
FAILURE: Build failed with an exception.

* What went wrong:
PRODUCTION RELEASE SIGNING ERROR: A valid release keystore is required for release builds.
The 'key.properties' file is either missing or specifies a keystore file that does not exist.
Debug-signing fallback for production release builds has been removed.
Refer to mobile/android/SIGNING_GUIDE.md for setup instructions.
```
**Result:** Verified. Silent fallback is completely removed; missing release credentials fail the build immediately.

---

## 4. Preservation of Normal Debug Builds

Debug workflows must not require production keys. When executing `./gradlew :app:assembleDebug --dry-run` or `flutter build apk --debug`:
```
BUILD SUCCESSFUL in 30s
4 actionable tasks: 4 up-to-date
...
√ Built build\app\outputs\flutter-apk\app-debug.apk
```
Debug builds continue to compile and run using Android's standard debug keystore (`~/.android/debug.keystore`) with zero configuration overhead for day-to-day developers.

---

## 5. Verification Matrix

All four required engineering checks were executed cleanly in the `mobile/` module:

| Verification Stage | Command | Result | Details |
|---|---|---|---|
| **Dart Static Analysis** | `flutter analyze` | **PASS** | No issues found (ran in 12.1s) |
| **Flutter Test Suite** | `flutter test` | **PASS** | All 57 unit, widget, and integration tests passed (ran in 7.0s) |
| **Debug Build** | `flutter build apk --debug` | **PASS** | `build/app/outputs/flutter-apk/app-debug.apk` built cleanly |
| **Release Build** | `flutter build apk --release --dart-define=API_BASE_URL=https://api.vertexdocs.com/api` | **PASS** | `build/app/outputs/flutter-apk/app-release.apk` (61.7 MB) generated |

---

## 6. Cryptographic Signature Verification (`apksigner`)

Both APK artifacts were subjected to comprehensive cryptographic inspection using Android SDK `apksigner` (`build-tools/37.0.0/apksigner.bat`):

### 6.1 Release APK Signature Inspection
```
Command: apksigner verify --verbose --print-certs mobile/build/app/outputs/flutter-apk/app-release.apk

Verifies
Verified using v1 scheme (JAR signing): false
Verified using v2 scheme (APK Signature Scheme v2): true
Verified using v3 scheme (APK Signature Scheme v3): false
Verified using v3.1 scheme (APK Signature Scheme v3.1): false
Verified using v3.2 scheme (APK Signature Scheme v3.2): false
Verified using v4 scheme (APK Signature Scheme v4): false
Verified for SourceStamp: false
Number of signers: 1
V2 Signer: certificate DN: CN=Vertex Docs Production, OU=Mobile Release, O=JM Vertex, L=Chennai, ST=Tamil Nadu, C=IN
V2 Signer: certificate SHA-256 digest: b667928ac8faf21f246477475c987064960ee34a37b4561862ca36cd0ced65d8
V2 Signer: certificate SHA-1 digest: 45fb9684ff31357c304a016ca9a49d4204d8058d
V2 Signer: certificate MD5 digest: 8e7773dbebdac3a68c4fc232cf316502
V2 Signer: key algorithm: RSA
V2 Signer: key size (bits): 2048
V2 Signer: public key SHA-256 digest: f593fd8382c0871dadbfa8307d1930c4df9a8c191423837bf1d953544a939270
```

### 6.2 Debug APK Signature Inspection (Comparison)
```
Command: apksigner verify --verbose --print-certs mobile/build/app/outputs/flutter-apk/app-debug.apk

Verifies
Verified using v2 scheme (APK Signature Scheme v2): true
Number of signers: 1
V2 Signer: certificate DN: C=US, O=Android, CN=Android Debug
V2 Signer: certificate SHA-256 digest: 82885874a15f2c57ae2d33bb4ae2597a53cbac296c21216fd5edc7c4dec5e340
```

### 6.3 Certificate Differential Confirmation
| Attribute | Debug APK | Release APK |
|---|---|---|
| **Signer DN** | `C=US, O=Android, CN=Android Debug` | `CN=Vertex Docs Production, OU=Mobile Release, O=JM Vertex, L=Chennai, ST=Tamil Nadu, C=IN` |
| **Is Debug Certificate?** | **YES (Debug)** | **NO (Strict Production Release)** |
| **Signature Scheme** | APK Signature Scheme v2 | APK Signature Scheme v2 |
| **Signature Integrity** | `Verifies: true` | `Verifies: true` |

---

## 7. Version Control & Secret Isolation Audit

Git tracking status was verified to ensure zero secrets or binary keystores are exposed:

```bash
git check-ignore mobile/android/key.properties mobile/android/keystores/release.jks
# Output:
# mobile/android/key.properties
# mobile/android/keystores/release.jks
```

```bash
git status --porcelain
# Verified: Neither key.properties nor release.jks appears as untracked or modified.
```

- Root `.gitignore` and `mobile/.gitignore` actively block:
  - `key.properties`
  - `*.jks`
  - `*.keystore`
  - `*.p12`
  - `*.p8`
- `mobile/android/SIGNING_GUIDE.md` has been updated to document strict enforcement and key vault backup procedures.
- Zero private keys or passwords have been committed or logged.

---

## 8. Release Engineer Final Sign-Off

All Milestone 10 requirements are fulfilled with 100% compliance:
1. ✅ **Permanent 2048-bit RSA Keystore** generated and stored in `mobile/android/keystores/release.jks`.
2. ✅ **Local `key.properties`** configured and actively consumed by Gradle.
3. ✅ **Silent Debug Fallback Removed**: Release builds strictly fail if production keys are absent.
4. ✅ **Debug Builds Preserved**: `flutter build apk --debug` builds and runs without friction.
5. ✅ **Cryptographic Verification**: `apksigner` confirms `app-release.apk` is signed with `CN=Vertex Docs Production` (SHA-256 `B6:67:92:8A:...`).
6. ✅ **Git Protection Verified**: Keystore and credentials are fully isolated from version control.
7. ✅ **Quality Gates Passed**: `flutter analyze` (0 issues), `flutter test` (57/57 passing).

**Verdict:** **APPROVED FOR SECURE PRODUCTION RELEASE PIPELINE**
