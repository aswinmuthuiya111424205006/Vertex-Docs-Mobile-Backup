# Android Release Signing Setup Guide — Vertex Docs Mobile

This guide explains how to generate, configure, and manage Android production signing credentials for **Vertex Docs Mobile** securely without exposing private keys.

---

## 1. Generating a Production Keystore

To generate a new release keystore, run the following command in a terminal (ensure JDK `keytool` is in your PATH):

```bash
keytool -genkey -v -keystore release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias vertexdocs
```

You will be prompted to enter:
1. Keystore password (minimum 8 characters, use a cryptographically strong password).
2. Your name, organization unit, organization name, city, state, and 2-letter country code.
3. Key password (or press Enter to use the same password as the keystore).

> [!CAUTION]
> Back up your `release.jks` keystore and passwords in a secure password manager or key vault (e.g. AWS Secrets Manager, 1Password). If you lose this keystore, you will **not** be able to publish updates to existing app installations on the Google Play Store!

---

## 2. Configuring `key.properties`

1. Navigate to the `mobile/android` directory.
2. Copy `key.properties.example` to `key.properties`:
   ```bash
   cp key.properties.example key.properties
   ```
3. Edit `key.properties` with your actual keystore details:
   ```properties
   storePassword=YOUR_ACTUAL_STORE_PASSWORD
   keyPassword=YOUR_ACTUAL_KEY_PASSWORD
   keyAlias=vertexdocs
   storeFile=release.jks
   ```

---

## 3. Security Requirements & Strict Enforcement

- Both `key.properties` and `*.jks` / `*.keystore` files are explicitly listed in `.gitignore`.
- **NEVER** commit `key.properties`, `*.jks`, or `*.keystore` into Git version control.
- **Strict Release Signing Enforcement**: Release builds (`assembleRelease`, `bundleRelease`) strictly require a valid production release keystore configuration. The silent debug-signing fallback has been removed. If `key.properties` or the keystore file is missing, the release build will fail immediately with a descriptive `GradleException`.
- **Debug Builds Preserved**: Debug builds (`flutter build apk --debug`, `flutter run`) automatically use the standard Android debug keystore and do not require `key.properties`.

---

## 4. Building the Signed Production Release APK & App Bundle

Once `key.properties` is in place:

### Production APK:
```bash
flutter build apk --release --dart-define=API_BASE_URL=https://api.vertexdocs.com/api
```
Output: `build/app/outputs/flutter-apk/app-release.apk`

### Production App Bundle (for Google Play Console):
```bash
flutter build appbundle --release --dart-define=API_BASE_URL=https://api.vertexdocs.com/api
```
Output: `build/app/outputs/bundle/release/app-release.aab`

---

## 5. Verifying the Signature

Verify the signature of the generated APK using Android SDK `apksigner`:

```bash
$env:LOCALAPPDATA\Android\Sdk\build-tools\37.0.0\apksigner.bat verify --verbose --print-certs mobile/build/app/outputs/flutter-apk/app-release.apk
```

Expected output:
- `Verifies: true`
- `Signer #1 certificate DN: ...`
- `Signer #1 key algorithm: RSA`
