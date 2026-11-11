# VERTEX DOCS MOBILE – PLUGIN CONFIGURATION GUIDE

**Comprehensive Platform Setup, Permissions & Runtime Integration Reference**  
*Date: November 10, 2026*  
*Target Platforms: Android (API 24 to 34), iOS (iOS 13.0 to 17+)*

---

## 1. Android Platform Configuration

### 1.1 Minimum SDK Requirements
Several plugins (`google_mlkit_text_recognition`, `local_auth`, `mobile_scanner`) require Android API level 21 or higher. The project is standardized on:
- `minSdk = 24` (Android 7.0 Nougat)
- `targetSdk = 34` (Android 14)
- `compileSdk = 34`

File: `android/app/build.gradle.kts`
```kotlin
android {
    namespace = "com.jmvertex.vertexdoxs"
    compileSdk = 34

    defaultConfig {
        applicationId = "com.jmvertex.vertexdoxs"
        minSdk = 24
        targetSdk = 34
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }
}
```

### 1.2 Android Activity Class (`FlutterFragmentActivity`)
`local_auth` uses Android's `BiometricPrompt` API, which strictly requires a `FragmentActivity`.
File: `android/app/src/main/kotlin/com/jmvertex/vertexdoxs/MainActivity.kt`
```kotlin
package com.jmvertex.vertexdoxs

import io.flutter.embedding.android.FlutterFragmentActivity

class MainActivity: FlutterFragmentActivity()
```

### 1.3 Permissions Configuration (`AndroidManifest.xml`)
File: `android/app/src/main/AndroidManifest.xml`
```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <!-- Network & Internet Access -->
    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>

    <!-- Biometric Hardware -->
    <uses-permission android:name="android.permission.USE_BIOMETRIC"/>
    <uses-permission android:name="android.permission.USE_FINGERPRINT"/>

    <!-- Camera & Flashlight for Scanners -->
    <uses-permission android:name="android.permission.CAMERA"/>
    <uses-feature android:name="android.hardware.camera" android:required="false"/>
    <uses-feature android:name="android.hardware.camera.autofocus" android:required="false"/>

    <!-- Notifications -->
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>

    <!-- Package Queries for URL & Document Launchers -->
    <queries>
        <intent>
            <action android:name="android.intent.action.VIEW" />
            <data android:scheme="https" />
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW" />
            <data android:scheme="http" />
        </intent>
        <intent>
            <action android:name="android.intent.action.SENDTO" />
            <data android:scheme="mailto" />
        </intent>
    </queries>
</manifest>
```

---

## 2. iOS Platform Configuration

### 2.1 Privacy Descriptions (`Info.plist`)
Apple App Store review strictly rejects apps that access native hardware or protected directories without explicit user-facing rationales.
File: `ios/Runner/Info.plist`
```xml
<dict>
    <!-- Camera for Document Scanner & QR Scanner -->
    <key>NSCameraUsageDescription</key>
    <string>Vertex Docs requires camera access to scan physical documents, capture ID cards, and scan document QR codes.</string>

    <!-- Photo Library for Document Imports -->
    <key>NSPhotoLibraryUsageDescription</key>
    <string>Vertex Docs requires photo library access to import images and documents into your secure vault.</string>
    <key>NSPhotoLibraryAddUsageDescription</key>
    <string>Vertex Docs saves exported documents and receipts to your Photos upon request.</string>

    <!-- Face ID for Biometric Vault Protection -->
    <key>NSFaceIDUsageDescription</key>
    <string>Vertex Docs uses Face ID to protect your private vault documents and sensitive credentials.</string>

    <!-- URL Schemes for Launchers -->
    <key>LSApplicationQueriesSchemes</key>
    <array>
        <string>https</string>
        <string>http</string>
        <string>mailto</string>
        <string>tel</string>
    </array>
</dict>
```

### 2.2 Podfile Minimum Deployment Target
File: `ios/Podfile`
```ruby
platform :ios, '13.0'
```

---

## 3. Dependency Conflict Resolution & Overrides

### 3.1 XML Package Transitive Collision
When installing `flutter_local_notifications` alongside `pdf: ^3.13.1`, a version collision occurs:
- `pdf 3.13.1` requires `xml: ^7.0.1`
- `flutter_local_notifications_windows` pinned `xml: ^6.5.0`

**Resolution**: Added `dependency_overrides` in `pubspec.yaml`:
```yaml
dependency_overrides:
  xml: ^7.0.1
```
This resolves the constraint cleanly across Windows, Android, and iOS builds.

### 3.2 Win32 Transitive Conflict
`share_plus: ^13.3.1` requires `win32: ^6.0.1`. Older versions of `device_info_plus` and `package_info_plus` pinned `win32 ^5.x`.
**Resolution**: Standardized on modern releases:
- `device_info_plus: ^13.3.0`
- `package_info_plus: ^10.0.0`

---

## 4. Service Initializations (`main.dart`)

All background listeners and platform channels are initialized in `lib/main.dart` before `runApp()`:

```dart
void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Local Notifications
  await NotificationService.initialize();

  // Check initial Biometric App Lock state
  final isLockEnabled = await BiometricService.isBiometricLockEnabled();
  if (isLockEnabled) {
    BiometricService.setAppLocked(true);
  }

  // Initialize Native Store Billing
  await InAppPurchaseService.initialize();

  runApp(const VertexDocsApp());
}
```

---

## 5. Runtime Permissions Management

Use `PermissionUtils` (`lib/core/utils/permission_utils.dart`) to request permissions before invoking hardware features:

```dart
// Request camera access
final hasCamera = await PermissionUtils.requestCameraPermission(context);
if (!hasCamera) return;

// Request notification permission (Android 13+)
final hasNotifications = await PermissionUtils.requestNotificationPermission(context);
```

If the user permanently denies permission, `PermissionUtils.openAppSettings()` is presented to allow the user to enable permissions from device settings.
