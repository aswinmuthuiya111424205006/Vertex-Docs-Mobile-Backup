# Vertex Docs Mobile – Backend Connection & Payment API Remediation Report

**Date:** 10 November 2026  
**Target Device:** Physical OnePlus Nord CE4 Lite 5G (CPH2717, Android 14/15)  
**Host Environment:** Windows 11 PC (LAN IPv4: `192.168.1.5`)  
**Backend Port:** `5000` (Node.js Express + Prisma + PostgreSQL)  
**AI Service Port:** `8000` (Python FastAPI + Uvicorn)  
**Deliverable Status:** Production Ready & Physically Verified  

---

## 1. Executive Summary & Root Cause Analysis

When running Vertex Docs Mobile on the physical OnePlus device, the application reported:
```
Unable to connect to backend server (http://127.0.0.1:5000/api/health)
```
Payment and subscription order creation requests failed with the identical connection error.

### Root Cause 1: Loopback Namespace Isolation on Physical Android
* **Diagnosis:** On an Android device, `127.0.0.1` represents the phone's *own* loopback network namespace, not the host computer. Without active ADB reverse port forwarding, any request to `http://127.0.0.1:5000` was routed to the phone itself, where no server was listening on port 5000, triggering an immediate `SocketException: OS Error: Connection refused, errno = 111`.
* **Verification:** Running `adb -s WGAIMZXGORC6GQ55 reverse --list` revealed that zero port forwarding rules were registered.

### Root Cause 2: Hardcoded Stale Wi-Fi Preset in Flutter
* **Diagnosis:** The previous Flutter configuration contained hardcoded references to an obsolete LAN IP (`10.247.211.157`). When running untethered over Wi-Fi, the phone was unable to connect to the developer's current Wi-Fi subnet (`192.168.1.5`).

### Root Cause 3: Android Cleartext HTTP Policy
* **Diagnosis:** Android 9+ (API 28+) strictly blocks unencrypted HTTP (`http://`) traffic unless explicit domain exceptions or cleartext permissions are registered in an Android XML Network Security Configuration. While `android:usesCleartextTraffic="true"` was present in `AndroidManifest.xml`, `network_security_config.xml` was absent, risking silent network blocks on modern Android builds.

### Root Cause 4: Duplicate `/api/api/` Route Resolution Bug
* **Diagnosis:** Certain client services (such as PDF conversions) included hardcoded `/api/` prefixes in their route strings (e.g. `/api/pdf/pdf-to-word`), while `ApiClient._resolveUrl` also appended the path to `baseUrl` (`.../api`), generating invalid endpoints like `http://127.0.0.1:5000/api/api/pdf/pdf-to-word` (HTTP 404).

### Root Cause 5: Premature Storage Persistence Before Verification
* **Diagnosis:** In the previous Server Configuration Dialog, tapping "Test Connection" immediately committed the unverified URL to persistent storage, corrupting the app state when testing an unreachable or misspelled address.

---

## 2. Architectural Remediation & Implementation

### 2.1 Android Network Security Configuration
Created `android/app/src/main/res/xml/network_security_config.xml` explicitly permitting cleartext HTTP traffic for local development endpoints:
```xml
<?xml version="1.0" encoding="utf-8"?>
<network-security-config>
    <domain-config cleartextTrafficPermitted="true">
        <domain includeSubdomains="true">127.0.0.1</domain>
        <domain includeSubdomains="true">localhost</domain>
        <domain includeSubdomains="true">10.0.2.2</domain>
        <domain includeSubdomains="true">192.168.1.5</domain>
    </domain-config>
    <base-config cleartextTrafficPermitted="true">
        <trust-anchors>
            <certificates src="system" />
            <certificates src="user" />
        </trust-anchors>
    </base-config>
</network-security-config>
```
Updated `android/app/src/main/AndroidManifest.xml` with `android:networkSecurityConfig="@xml/network_security_config"`.

---

### 2.2 Modernized `ApiConfig` with Multi-Mode Networking
Updated `lib/core/config/api_config.dart` with dedicated `ConnectionMode` enum support:
* **USB Reverse Mode:** `http://127.0.0.1:5000/api` (requires `adb reverse tcp:5000 tcp:5000`)
* **Wi-Fi LAN Mode:** `http://<HOST_IP>:5000/api` (default: `http://192.168.1.5:5000/api`)
* **Android Emulator Mode:** `http://10.0.2.2:5000/api` (Android Studio virtual router)
* **Custom URL Mode:** Configurable HTTPS or tunnel endpoint.

Key capabilities added:
* `normalizeUrl(String)`: Trims whitespace, trailing slashes, ensures scheme (`http://`/`https://`), and guarantees `/api` suffix.
* `detectMode(String)`: Auto-identifies connection mode from endpoint pattern.
* `buildWifiUrl(String hostIp)` & `extractHostIp(String)`: Dynamic IP parsing and URL composition.

---

### 2.3 Resilient `PreferenceStorage` & `ApiClient`
* **Non-destructive Health Testing:** Added `ApiClient.checkHealthDirect({String? baseUrl, Duration timeout})` allowing `ServerConfigDialog` to test candidate URLs without altering active user session or preferences until verified.
* **Double `/api` Guard:** In `ApiClient._resolveUrl`:
  ```dart
  if (cleanBase.endsWith('/api') && cleanPath.startsWith('/api/')) {
    cleanPath = cleanPath.substring(4);
  }
  ```
* **Fixed Route Constants:** Fixed hardcoded `/api/` prefixes across `pdf_conversion_api_service.dart`.
* **State Persistence:** `PreferenceStorage` now records both `keyCustomBaseUrl`, `keyConnectionMode`, and `keyHostWifiIp`.

---

### 2.4 Server Configuration Dialog UI/UX Redesign
Redesigned `lib/features/profile/screens/server_config_dialog.dart` following the approved Vertex Docs design system:
1. **Active vs. Draft Indicator:** Real-time badge distinguishing verified active configuration from draft changes.
2. **Mode Selection Chips:** Quick toggles for `USB (ADB)`, `Wi-Fi (LAN)`, `Emulator`, and `Custom`.
3. **USB Mode Guidance:** Context card with clear explanation and one-click copyable terminal command (`adb reverse tcp:5000 tcp:5000`).
4. **Wi-Fi Mode Controls:** Editable Host IP field pre-populated with `192.168.1.5`, reset button, and real-time target URL preview.
5. **Rich Diagnostics Feedback:** Displays HTTP response code, round-trip latency in milliseconds, database connectivity status (`connected`), and actionable context-aware troubleshooting advice upon error.
6. **Dark & Light Theme Adaptability:** Native support for both themes with high-contrast text and border treatments.
7. **Global Access Points:** Accessible directly from Login Screen, Profile Settings, and Razorpay Payment Screen.

---

### 2.5 Payment & Subscription Flow Integration
* **Unified Pipeline:** All payment operations (`PaymentApiService.createOrder`, `PaymentApiService.verifyPayment`, `PaymentApiService.getHistory`, `SubscriptionApiService.createCheckout`) route strictly through `ApiClient` and use the validated base URL.
* **Error Resilience:** In `RazorpayPaymentScreen` and `UpgradeToProScreen`, network failures now present an instant "Server Settings" shortcut button alongside a "Retry" action, preventing payment dead-ends.

---

## 3. Physical Device Verification Results

### 3.1 ADB Reverse Port Forwarding
Configured port forwarding rules for physical OnePlus device:
```bash
adb -s WGAIMZXGORC6GQ55 reverse tcp:5000 tcp:5000
adb -s WGAIMZXGORC6GQ55 reverse tcp:8000 tcp:8000
```
Verified active rules:
```
UsbFfs tcp:5000 tcp:5000
UsbFfs tcp:8000 tcp:8000
```

### 3.2 End-to-End Live Backend Telemetry
Live telemetry recorded from backend (`http://0.0.0.0:5000`) during physical OnePlus device execution:

| Operation | Endpoint | HTTP Status | Response Time | Result |
| :--- | :--- | :---: | :---: | :--- |
| **Server Health** | `GET /api/health` | **200 OK** | 11ms | `database: "connected"`, `status: "healthy"` |
| **Token Refresh** | `POST /api/auth/refresh` | **200 OK** | 93ms | JWT refreshed |
| **User Profile** | `GET /api/auth/me` | **200 OK** | 4ms | `PRO_YEARLY` plan detected |
| **Document Sync** | `GET /api/documents` | **200 OK** | 6ms | Synchronized active documents |
| **Payment History** | `GET /api/payments/history` | **200 OK** | 30ms | Retrieved captured & pending orders |
| **AI Feature Query** | `POST /api/assistant/chat` | **200 OK** | 40ms | Natural language recommendation |

### 3.3 Visual & UX Verification on Physical Phone
Captured physical screenshots confirmed:
1. **Home Screen:** Dynamic Cloud Vault Storage card accurately reflects `PRO_YEARLY Plan • 5.0 GB Quota` with 0 B used and zero layout overflows.
2. **Server Configuration Dialog:** Tested connection in USB mode returning `Connected Successfully (HTTP 200) • Database: connected • Latency: 43ms`.
3. **Wi-Fi Diagnostics:** Accurately detected when phone was on cellular 5G data rather than local Wi-Fi, returning `Connection timed out (6s). Check if PC and phone are on the same Wi-Fi network and port 5000 is open in firewall.`
4. **Payment History:** Rendered real captured orders (`Pro Yearly • ₹499`, Order ID: `order_test_1794304345740_cb0981cd5ccd`).
5. **Payment Receipt Modal:** Rendered complete digital receipt sheet with exact timestamps, payment gateway (`Razorpay`), and receipt references.

---

## 4. Test Suite & Build Verification

* **Flutter Analyzer:**
  ```bash
  flutter analyze
  # Result: No issues found! (ran in 15.6s)
  ```
* **Flutter Unit & Widget Tests:**
  ```bash
  flutter test
  # Result: 219 tests passed (0 failures)
  ```
* **Debug APK Compilation:**
  ```bash
  flutter build apk --debug
  # Result: Built build\app\outputs\flutter-apk\app-debug.apk in 36.0s
  ```
* **Physical Device Installation:**
  ```bash
  adb -s WGAIMZXGORC6GQ55 install -r build/app/outputs/flutter-apk/app-debug.apk
  # Result: Performing Streamed Install -> Success
  ```

---

## 5. Developer Quick Reference Guide

To connect any physical Android device or emulator to the Vertex Docs local development backend:

### Option A: USB Cable Mode (Recommended - Fastest & Zero Wi-Fi Latency)
1. Connect phone via USB cable with **USB Debugging** enabled.
2. On your host PC, execute:
   ```bash
   adb reverse tcp:5000 tcp:5000
   adb reverse tcp:8000 tcp:8000
   ```
3. Open Vertex Docs -> Tap Server Icon (top right of Login or Profile screen) -> Select **USB (ADB)** -> Tap **Test Connection** -> Tap **Save & Apply**.

### Option B: Wi-Fi Mode (Untethered)
1. Ensure both your PC and phone are connected to the same Wi-Fi network.
2. Verify host PC IPv4 address (`ipconfig` -> `192.168.1.5`).
3. Open Vertex Docs -> Tap Server Icon -> Select **Wi-Fi (LAN)** -> Enter `192.168.1.5` -> Tap **Test Connection** -> Tap **Save & Apply**.
