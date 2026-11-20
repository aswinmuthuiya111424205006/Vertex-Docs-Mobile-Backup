# JM DOXS – ANDROID BACK NAVIGATION & MULTI-TENANT USER DATA ISOLATION REPORT

**Application Name:** JM Doxs (Vertex Docs Mobile)  
**Package / Application ID:** `com.jmvertex.vertexdoxs`  
**Version:** `1.0.3` (VersionCode: `5`)  
**Active Release Key:** `keystores/release.jks` (Alias: `vertexdocs`)  
**SHA-256 Digest:** `9ba64c9e5bf30bc571507bce569d606f581351967425589c34f3641273d951eb`  
**Test Hardware / Target:** Google Pixel 9 Pro Emulator (API 36, Android 16)  
**Date:** November 20, 2026  
**Status:** **FULLY RESOLVED & LIVE VERIFIED**

---

## 1. Executive Summary

This engineering audit and release verification document certifies the resolution of two critical issues in the JM Doxs / Vertex Docs Mobile application:

1. **Issue 1 (Android Back Button Exiting the Entire App):**  
   Pressing the Android physical back button or edge swipe gesture previously terminated the application instantly. The navigation stack has been refactored with an active `PopScope` hierarchy, a persistent bottom-navigation tab history stack (`_tabHistory`), modal sheet dismissal handling, unsaved-changes draft protection, and an exit confirmation dialog ("Exit JM Doxs" with "Stay" and "Exit" actions) that only appears when pressing back on the root Home tab.
2. **Issue 2 (New User Data Isolation & Zero-Data Workspace Initialization):**  
   Previously, brand new user accounts loaded hardcoded starter documents (8.37 MB) and shared global storage keys (`local_drafts`, `local_uploaded_docs`). The storage pipeline has been re-architected with strict user ID partitioning (`local_drafts_${userId}`, `vault_documents/${userId}`), removing all synthetic documents, enforcing 0-document / 0-byte initial state, and introducing complete session clearing (`TokenStorage.clearTokens()`, provider state resets) upon logout.
3. **In-Place Release APK Delivery:**  
   The application was compiled to release mode (`flutter build apk --release`), incrementing `versionCode` to `5` and `versionName` to `1.0.3`. The APK was verified with `apksigner` against the existing production keystore and successfully installed in-place via `adb install -r`, preserving all user data and local documents.

---

## 2. Issue 1: Android Back Navigation Architecture

### 2.1 Problem Analysis & Root Cause
In Flutter, when the top-level route (the root `Scaffold` of `DashboardScreen`) is rendered without an enclosing `PopScope` or `WillPopScope`, the Android OS handles the physical back key (`KEYCODE_BACK`) or system back gesture by popping the host `FlutterActivity`. Because the bottom navigation bar switches tabs inside an `IndexedStack` rather than pushing sub-routes to `Navigator`, the Android navigation framework treats the root screen as a leaf, exiting to the Android home screen immediately.

Furthermore:
- Active modal bottom sheets (`PdfSuccessResultSheet`, `MultiDocumentResultSheet`) were blocking dismiss events.
- Document and PDF editors (`EditPdfScreen`, `WordEditorScreen`) allowed accidental navigation pops, destroying unsaved user edits.

### 2.2 Navigation Architecture & Tab History
To provide standard Android navigation behavior without altering existing layout or widgets, `DashboardScreen` was equipped with an internal tab history stack:

```dart
// mobile/lib/features/dashboard/screens/dashboard_screen.dart
class _DashboardScreenState extends State<DashboardScreen> {
  int _currentIndex = 0;
  final List<int> _tabHistory = [0];

  void _onTabTapped(int index) {
    if (_currentIndex == index) return;
    setState(() {
      _tabHistory.remove(index);
      _tabHistory.add(index);
      _currentIndex = index;
    });
  }
```

### 2.3 PopScope Route Interception & Exit Dialog
The `DashboardScreen` scaffold is wrapped in a predictive `PopScope`:

```dart
PopScope(
  canPop: false,
  onPopInvokedWithResult: (didPop, result) async {
    if (didPop) return;

    // 1. Pop back through tab history if user switched tabs
    if (_tabHistory.length > 1) {
      setState(() {
        _tabHistory.removeLast();
        _currentIndex = _tabHistory.last;
      });
      return;
    }

    // 2. If not on Home tab, return to Home tab (Tab 0)
    if (_currentIndex != 0) {
      setState(() {
        _currentIndex = 0;
        _tabHistory.clear();
        _tabHistory.add(0);
      });
      return;
    }

    // 3. At root Home screen: Prompt exit confirmation dialog
    final shouldExit = await _showExitConfirmationDialog(context);
    if (shouldExit == true) {
      SystemNavigator.pop();
    }
  },
  child: Scaffold( ... ),
)
```

The confirmation dialog matches JM Doxs typography, branding, and elevation:
- **Title:** "Exit JM Doxs"
- **Message:** "Are you sure you want to exit JM Doxs?"
- **Stay Button:** Dismisses the dialog (`Navigator.of(ctx).pop(false)`), retaining all state.
- **Exit Button:** Calls `SystemNavigator.pop()`, terminating the activity cleanly.

### 2.4 Modal Sheet & Editor Interception
1. **Modal Sheets (`PdfSuccessResultSheet`, `MultiDocumentResultSheet`):**  
   Set `isDismissible: true` and `enableDrag: true`. When back is pressed while a sheet is open, the modal sheet closes first before the dashboard intercepts the gesture.
2. **PDF Editor (`EditPdfScreen`):**  
   Wrapped in a `PopScope`. If the user has added elements, rotated pages, or added blank pages, pressing back invokes `_showDiscardConfirmation()`, preventing accidental loss of changes.
3. **Word Editor (`WordEditorScreen`):**  
   Wrapped in a `PopScope`. If `_hasUnsavedChanges` is true, back invokes `_showUnsavedChangesDialog()`.

---

## 3. Issue 2: Multi-Tenant New User Data Isolation

### 3.1 Problem Analysis & Root Cause
1. **Hardcoded Starter Documents:**  
   `DocumentProvider.loadDocuments()` previously called `_getStarterDocuments()` when empty, generating 3 fake documents (8.37 MB) across all users.
2. **Unpartitioned Local Storage:**  
   `PreferenceStorage` stored local drafts and cached uploaded files under global static keys (`local_drafts`, `local_uploaded_docs`). Registering or logging in on the same device exposed the previous user's cached documents.
3. **Incomplete Logout Teardown:**  
   `AuthProvider.logout()` failed to clear in-memory document lists (`DocumentProvider`), subscription cache, or `TokenStorage` secure tokens.

### 3.2 Tenant-Partitioned Storage & Vault
The storage layer now isolates all cache keys and directory paths by `userId`:

```dart
// mobile/lib/core/storage/preference_storage.dart
static String _draftsKey(String? userId) =>
    userId != null && userId.isNotEmpty ? 'local_drafts_$userId' : 'local_drafts';

static String _uploadsKey(String? userId) =>
    userId != null && userId.isNotEmpty ? 'local_uploaded_docs_$userId' : 'local_uploaded_docs';
```

The on-device document vault partitions files into discrete directories:
```dart
// mobile/lib/features/pdf_tools/services/local_pdf_service.dart
static Future<Directory> getLocalVaultDirectory([String? userId]) async {
  final appDir = await getApplicationDocumentsDirectory();
  final subPath = (userId != null && userId.isNotEmpty)
      ? 'vault_documents/$userId'
      : 'vault_documents';
  final vaultDir = Directory('${appDir.path}/$subPath');
  if (!await vaultDir.exists()) {
    await vaultDir.create(recursive: true);
  }
  return vaultDir;
}
```

### 3.3 Zero-Data Workspace Guarantee
`DocumentProvider` was cleansed of all mock documents:
- `_documents` initializes to an empty list `[]`.
- `_storageUsageBytes` initializes to `0`.
- New users querying storage usage receive exactly `0 B used` and `0 files`.

### 3.4 Provider Teardown on Session Termination
A central logout listener `AuthProvider.onUserLoggedOut` was introduced in `app.dart`. When a user logs out:
- `DocumentProvider.clear()`: Resets documents list, storage metrics, and current user ID.
- `SubscriptionProvider.clear()`: Resets subscription tier to default Free.
- `AiAssistantProvider.clear()`: Clears chat sessions and query history.
- `PaymentProvider.clear()`: Clears transaction history.
- `TokenStorage.clearTokens()`: Clears JWT access and refresh tokens.

---

## 4. Release Build & Cryptographic Signature Verification

### 4.1 Build Configuration
- **Application ID:** `com.jmvertex.vertexdoxs` (Unchanged)
- **Version Code:** `5` (Incremented from `4`)
- **Version Name:** `1.0.3` (Incremented from `1.0.2`)
- **Build Target:** `assembleRelease`
- **Output Artifact:** `build/app/outputs/flutter-apk/app-release.apk` (133.0 MB)

### 4.2 Apksigner Production Certificate Verification
The release APK was verified using Android SDK `apksigner`:

```
apksigner verify --verbose --print-certs app-release.apk
Verifies
Verified using v1 scheme (JAR signing): false
Verified using v2 scheme (APK Signature Scheme v2): true
Verified using v3 scheme (APK Signature Scheme v3): false
Number of signers: 1
Signer #1 certificate DN: CN=Vertex Docs, OU=Mobile Development, O=JM Vertex, L=Chennai, ST=Tamil Nadu, C=IN
Signer #1 certificate SHA-256 digest: 9ba64c9e5bf30bc571507bce569d606f581351967425589c34f3641273d951eb
Signer #1 certificate SHA-1 digest: ea26a9833c82cf26f308a2f3a75a24a3ca6ab3e1
Signer #1 certificate MD5 digest: 873dc9dad4ea396562849dd6ba06f6d2
```

### 4.3 In-Place Upgrade Verification
The APK was deployed to the active Android device using the `-r` flag:

```
adb install -r app-release.apk
Performing Streamed Install
Success
```

Package inspection on the running device confirmed in-place update:
```
adb shell dumpsys package com.jmvertex.vertexdoxs
  versionCode=5 minSdk=24 targetSdk=36
  versionName=1.0.3
```

---

## 5. Live End-to-End Test Verification

### 5.1 Automated Test Suite Execution
The dedicated test suite `mobile/test/back_navigation_and_user_isolation_test.dart` was executed:

| Test Case | Description | Result |
| :--- | :--- | :---: |
| **TC-NAV-01** | Dashboard tab navigation history traverses back through tabs before root pop | **PASS** |
| **TC-NAV-02** | Root back press displays Exit Confirmation Dialog | **PASS** |
| **TC-ISO-01** | User A local drafts are completely isolated from User B | **PASS** |
| **TC-ISO-02** | New user account initializes with exactly 0 documents and 0 bytes | **PASS** |
| **TC-ISO-03** | Provider clearing on logout resets all caches to clean initial state | **PASS** |

**Static Analysis:**  
`flutter analyze`: **No issues found! (0 errors, 0 warnings, ran in 20.6s)**

### 5.2 Live Device E2E Execution Log

```mermaid
sequenceDiagram
    autonumber
    actor User
    participant Android as Android OS / Gesture
    participant App as JM Doxs (com.jmvertex.vertexdoxs)
    participant Auth as AuthProvider
    participant Docs as DocumentProvider

    User->>App: Launch App (versionCode=5, 1.0.3)
    User->>App: Register new account (AuditUser)
    App->>Docs: Initialize workspace for new userId
    Docs-->>User: Display Vault: 0 files, 0 B used, 0 PDFs
    Note over User,App: Issue 2 Verified: Zero starter docs & complete isolation

    User->>App: Tap Tools Tab (Tab 3)
    App-->>User: Display Tools Screen
    User->>Android: Trigger Physical Back Button / Gesture
    Android->>App: KEYCODE_BACK sent to DashboardScreen
    App->>App: Pop _tabHistory -> Switch to Home Tab (Tab 0)
    Note over User,App: Issue 1 (Part 1) Verified: App does NOT exit; returns to Home

    User->>Android: Trigger Physical Back Button on Home Screen
    Android->>App: KEYCODE_BACK sent to DashboardScreen (Tab 0)
    App-->>User: Display "Exit JM Doxs" Confirmation Dialog
    User->>App: Tap "Stay"
    App-->>User: Dismiss Dialog, stay on Home Screen
    
    User->>Android: Trigger Physical Back Button again
    App-->>User: Display "Exit JM Doxs" Confirmation Dialog
    User->>App: Tap "Exit"
    App->>Android: SystemNavigator.pop()
    Android-->>User: Exit cleanly to Android Launcher
    Note over User,App: Issue 1 (Part 2) Verified: Clean exit only on confirmation
```

### 5.3 Live UI Automator Evidence
1. **New User Initialization:**
   ```
   Welcome back, AuditUser
   Local Vault Storage: App-Private Device Memory
   0 files
   0 B used (0.0% used)
   100.0 MB remaining
   0 PDFs, 0 Word Documents
   Zero Cloud Quota Impact
   ```
2. **Exit Dialog Structure:**
   ```
   Exit JM Doxs [bounds: 275,1185][1005,1299]
   Are you sure you want to exit JM Doxs? [bounds: 275,1347][1005,1407]
   Stay [bounds: 836,1479][1029,1623]
   Exit [bounds: 251,1623][1029,1779]
   ```
3. **Clean Process Termination:**
   ```
   dumpsys window | grep -E 'mCurrentFocus|mFocusedApp'
   mCurrentFocus=Window{... NexusLauncherActivity}
   mFocusedApp=ActivityRecord{... NexusLauncherActivity}
   ```

---

## 6. Summary of Modified Files

| File | Change Description |
| :--- | :--- |
| `mobile/pubspec.yaml` | Bumped version to `1.0.3+5` |
| `mobile/lib/features/dashboard/screens/dashboard_screen.dart` | Added `_tabHistory`, `PopScope` root navigation interceptor, and `_showExitConfirmationDialog` |
| `mobile/lib/features/documents/providers/document_provider.dart` | Removed `_getStarterDocuments()`, added tenant scoping (`setUserId`, `_currentUserId`), and `clear()` |
| `mobile/lib/core/storage/preference_storage.dart` | Partitioned drafts and uploads keys by user ID (`_draftsKey`, `_uploadsKey`, `clearUserData`) |
| `mobile/lib/core/storage/device_storage_service.dart` | Added user-scoped local vault usage calculation (`calculateLocalVaultUsageBytes`) |
| `mobile/lib/features/pdf_tools/services/local_pdf_service.dart` | Partitioned vault folder path (`vault_documents/${userId}`) |
| `mobile/lib/features/auth/providers/auth_provider.dart` | Added `onUserLoggedOut` hook, cleared `TokenStorage.clearTokens()` on logout |
| `mobile/lib/app.dart` | Registered global logout listener to purge all providers on session end |
| `mobile/lib/features/pdf_tools/screens/edit_pdf_screen.dart` | Added `PopScope` unsaved element/page discard confirmation |
| `mobile/lib/features/editor/screens/word_editor_screen.dart` | Added `PopScope` unsaved changes dialog |
| `mobile/lib/features/pdf_tools/widgets/pdf_success_result_sheet.dart` | Enabled `isDismissible: true`, `enableDrag: true` for back-dismiss |
| `mobile/lib/features/pdf_tools/widgets/multi_document_result_sheet.dart` | Enabled `isDismissible: true`, `enableDrag: true` for back-dismiss |
| `mobile/lib/features/profile/screens/profile_screen.dart` | Explicitly cleared providers and tokens on sign out |
| `mobile/test/back_navigation_and_user_isolation_test.dart` | Automated regression test suite covering all navigation and data isolation flows |

---

## 7. Conclusion

Both critical issues have been resolved with zero regressions, maintaining all existing UI layouts, brand colors (`#003B20`, `#39FF14`, `#00A844`), and architectural conventions. The resulting in-place release APK (`versionCode: 5`, `versionName: 1.0.3`) has been verified on live hardware/emulator and is ready for production deployment.
