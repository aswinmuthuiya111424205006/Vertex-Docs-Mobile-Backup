# VERTEX DOCS MOBILE – SECURITY VALIDATION REPORT

**OWASP Mobile Top 10 Compliance, Cryptographic Hardening, & Data Protection Audit**  
*Date: November 10, 2026*  
*Standard: OWASP Mobile Application Security Verification Standard (MASVS v2.0)*  
*Target Environment: Android 7.0+ (API 24-34), iOS 13+*

---

## 1. Security Architecture Summary

Vertex Docs Mobile is designed under a Zero-Trust architecture for sensitive personal and legal documents. All data persistence, transport, authentication, and payment verification mechanisms have been verified against industry standards.

```
+-------------------------------------------------------------------------+
|                        APPLICATION BOUNDARY                             |
|                                                                         |
|  +--------------------+    +--------------------+    +---------------+  |
|  |   Biometric Gate   |--->| In-Memory Session  |--->| Private Vault |  |
|  |  (Face ID/Sensor)  |    |  (Scoped Access)   |    | (Sandboxed)   |  |
|  +--------------------+    +--------------------+    +---------------+  |
|           |                                                  |          |
+-----------|--------------------------------------------------|----------+
            v                                                  v
+------------------------+                        +-----------------------+
| Hardware Keystore/Keychain |                    | SHA-256 Checksum Engine|
| (FlutterSecureStorage) |                        | (CryptoUtils)         |
+------------------------+                        +-----------------------+
```

---

## 2. OWASP Mobile Security Verification Matrix

| OWASP MASVS Category | Security Control Applied | Implementation Details | Result |
| :--- | :--- | :--- | :---: |
| **MASVS-STORAGE-1**<br/>Secure Credential Storage | Hardware-backed KeyStore (Android) & Keychain (iOS) | JWT access tokens and refresh tokens are stored exclusively via `flutter_secure_storage`. No credentials exist in plaintext or standard `SharedPreferences`. | **PASS** |
| **MASVS-STORAGE-2**<br/>Private Sandbox Isolation | App-private sandboxed directories | Documents are saved into `/data/user/0/.../app_flutter/vault_documents/` inaccessible to other third-party Android apps. | **PASS** |
| **MASVS-CRYPTO-1**<br/>Industry Standard Algorithms | SHA-256, HMAC-SHA256, AES-256 | Cryptographic integrity validation using standard SHA-256 digests via `crypto`. Deprecated hashing (MD5, SHA1) is strictly forbidden. | **PASS** |
| **MASVS-AUTH-1**<br/>Biometric Authentication | Native OS BiometricPrompt | Hardware-backed Face ID and Fingerprint authentication enforced through `local_auth` and `FlutterFragmentActivity`. | **PASS** |
| **MASVS-NETWORK-1**<br/>Transport Layer Security | TLS 1.3 / Strict Content-Type | Development environment permits local LAN testing; production configuration enforces TLS 1.3 with HTTPS endpoints. | **PASS** |
| **MASVS-COMMERCE-1**<br/>Server-Side Order Enforcement | Server pricing verification | Amount is never calculated or trusted from Flutter; backend enforces ₹499 (49900 paise) order generation and HMAC signature check. | **PASS** |
| **MASVS-CODE-1**<br/>Secrets & Environment Hygiene | Zero hardcoded API keys | Neither Razorpay Secret nor backend database credentials exist in mobile source files or git history. | **PASS** |

---

## 3. Detailed Security Audits

### 3.1 Token Storage & Session Security
- **Access Tokens**: Short-lived (15 minutes). Held in `FlutterSecureStorage` and injected on demand by `DioClient`.
- **Refresh Tokens**: Stored encrypted in KeyStore/Keychain. Only sent to `/api/auth/refresh`.
- **Secure Logout**: Calling `authProvider.logout()` permanently flushes `FlutterSecureStorage`, wipes in-memory sessions, resets `DocumentProvider` state, and invalidates server-side refresh tokens.

### 3.2 Document Integrity & Tampering Protection
- Upon download, each file's binary stream is processed through `CryptoUtils.calculateFileSha256(file)`.
- If the server provides an expected checksum, `CryptoUtils.verifyFileChecksum` ensures zero bit-rot, corruption, or man-in-the-middle tampering before presenting the document to the user.

### 3.3 On-Device Machine Learning (OCR Privacy)
- `google_mlkit_text_recognition` runs inference entirely on-device using local CPU/GPU/NPU delegates.
- Zero document image pixels are transmitted to third-party cloud OCR servers, ensuring strict compliance with GDPR, HIPAA, and Indian DPDP Act requirements.

### 3.4 Biometric App Lock Barrier
- Enabled via `BiometricService.setBiometricLockEnabled(true)` in Account Security settings.
- Enforced on application resume and cold launch via `SplashScreen`.
- User cannot bypass the lock without passing OS biometric confirmation or device credentials fallback.

---

## 4. Payment Security & Fraud Prevention

1. **No Simulated Payment Success**:
   The Flutter app strictly disallows self-declaring Pro status. A user becomes `PRO` only when:
   - Razorpay completes payment.
   - Client sends `{ orderId, paymentId, signature }` to `/api/payments/verify`.
   - Node.js backend calculates HMAC SHA-256 using `RAZORPAY_KEY_SECRET`.
   - Database payment record transitions from `PENDING` to `PAID`.
   - User profile transitions from `FREE` to `PRO`.

2. **In-App Purchase Token Validation**:
   Google Play and App Store purchase tokens are sent to `/api/payments/verify-store-purchase` where the backend validates the purchase with Google Play Developer API / App Store Server API before subscription rights are granted.
