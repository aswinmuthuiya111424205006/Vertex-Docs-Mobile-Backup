# Vertex Docs Mobile — Comprehensive Security Audit Report

**Security Assessment Version:** 1.0.0-SEC  
**Audit Date:** November 11, 2026  
**Audited Target:** Vertex Docs Mobile (Flutter) & Vertex Docs Backend (Node.js/Express/Prisma/PostgreSQL)  
**Security Standard Baseline:** OWASP Mobile Top 10, OWASP API Security Top 10, NIST SP 800-63B

---

## 1. Authentication & Session Management

### 1.1 Password Hashing & Registration Security
- **Algorithm:** Passwords are hashed using `bcryptjs` with a cost factor (salt rounds) of 12.
- **Verification:** Plaintext passwords are never logged, stored in cache, or returned in API payloads.
- **Validation:** Minimum 8 characters with complexity enforcement.

### 1.2 JWT & Token Lifecycle
- **Access Tokens:** Signed using `HS256` with a short 15-minute time-to-live (`expiresIn: "15m"`).
- **Refresh Tokens:** High-entropy random tokens stored as SHA-256 hashes in PostgreSQL (`RefreshToken.tokenHash`).
- **Rotation & Replay Detection:** Every refresh operation rotates the token and revokes the old one. If a revoked token is presented (potential replay attack), the backend revokes all active sessions for that user immediately.
- **Evidence:** Verified by `src/tests/auth.test.ts` and `src/tests/phase8-production-audit.test.ts` Test 6 (`Refresh Token Rotation & Replay Attack Prevention`: PASS).

### 1.3 Session Control & Device Revocation
- **Granular Session Revocation:** Users can inspect active device logins (capturing IP, user agent, and last active timestamp) and revoke individual devices remotely.
- **Global Invalidation:** Changing the master password or invoking `/api/auth/logout-all` terminates all active refresh tokens in a single transaction.

---

## 2. Multi-Tenant Isolation & Document Ownership

### 2.1 Object-Level Access Control (BOLA / IDOR Prevention)
- **Database Query Filtering:** Every query accessing `Document`, `Workflow`, `SignatureRequest`, or `Payment` models binds explicitly to `userId: req.user.id`.
- **Cross-Tenant Test Verification:**
  - User A attempts to view, update, or delete User B's document: Returned **HTTP 404 / HTTP 403**.
  - User A attempts to verify payment for User B: Blocked with **HTTP 403** (`Forbidden: You do not own this payment order`).
  - Evidence: Verified via `src/tests/payment.test.ts` Test 4 and `src/tests/phase8-production-audit.test.ts` Test 13 (`Cloud Vault Storage & Strict Tenant Isolation`: PASS).

### 2.2 Storage Isolation & Cleanup
- **Directory Isolation:** Document storage paths use UUID directories and isolated storage keys (`storage/<userId>/<docId>.pdf`).
- **Temporary File Disposal:** Intermediate processing files created in `storage/temp/` during OCR or multi-page transformations are unlinked upon pipeline completion in `finally` blocks.

---

## 3. PDF Cryptography, Redaction & Integrity Verification

### 3.1 Content Stream Irreversible Redaction
- **Vulnerability Check:** Many rudimentary PDF apps simply draw black rectangles over sensitive text, allowing original text to be extracted from the underlying stream.
- **Vertex Docs Implementation:** `RedactPdfEngine` parses the PDF content stream operators (`Tj`, `TJ`), excises the underlying text glyph coordinates, removes underlying image sub-rectangles, and rebuilds the page stream.
- **Verification:** After redaction, text search for redacted terms yields 0 matches. Verified via `src/tests/phase8-production-audit.test.ts` Test 9 (`Irreversible PDF Content Stream Redaction`: PASS).

### 3.2 AES-256 Encryption & Decryption
- **Standard:** Complies with PDF Standard 2.0 AES-256 encryption using `@pdfsmaller/pdf-encrypt` and Syncfusion Security handlers.
- **Permissions Flagging:** Supports fine-grained permissions: Copy/Paste disabled, Printing disabled, Form filling disabled.
- **Verification:** Verified via `src/tests/phase8-production-audit.test.ts` Test 10 (`AES-256 PDF Encryption & Authenticated Decryption`: PASS).

### 3.3 Digital Signature Integrity
- **Tamper Evidence:** Modifying signed bytes invalidates the document hash.
- **Completion Certification:** Appends a certified audit page with recipient emails, IP addresses, signing order, and UTC timestamps.
- **Evidence:** Verified via `src/tests/signature-e2e.test.ts` (9/9 passed).

---

## 4. API Security, Rate Limiting & Input Validation

### 4.1 Input Validation & Schema Enforcement
- All incoming HTTP payloads are validated against `Zod` schemas before controller logic executes.
- File upload endpoints validate both MIME types and file extensions (e.g., rejecting executable extensions `.exe`, `.sh`, `.bat`).

### 4.2 Rate Limiting & Abuse Prevention
- **Authentication Endpoints:** `/api/auth/login` and `/api/auth/register` are protected against brute-force attacks via sliding window rate limiting.
- **AI Endpoints:** Capped at daily subscription quotas (Free: 20 msgs/day, Pro: 200 msgs/day). Excessive requests return HTTP 429 (`USAGE_LIMIT_REACHED`).

### 4.3 Webhook Security (HMAC-SHA256)
- Webhooks from Razorpay require a valid HMAC-SHA256 signature header (`x-razorpay-signature`).
- Signatures are verified against raw request buffers to prevent JSON formatting discrepancies.
- Forged signatures are rejected with HTTP 400. Verified via `src/tests/webhook-security.test.ts`.

---

## 5. Mobile Client Security Posture

### 5.1 Secure Storage on Android
- Sensitive client state (access token, refresh token, biometric settings) is stored using `flutter_secure_storage`, which utilizes Android KeyStore with EncryptedSharedPreferences (AES-256 GCM).

### 5.2 Network Security & Cleartext Traffic
- **Current State:** `AndroidManifest.xml` contains `android:usesCleartextTraffic="true"` and `res/xml/network_security_config.xml` enables cleartext for local IPs (`127.0.0.1`, `localhost`, `10.0.2.2`, `192.168.1.5`) for development debugging.
- **Production Requirement:** For Google Play production release, cleartext traffic must be disabled (`android:usesCleartextTraffic="false"`) and all API communication enforced over HTTPS/TLS 1.3.

---

## 6. Security Vulnerability & Risk Matrix

| Risk / Vector | Likelihood | Impact | Severity | Mitigation Status |
|---|:---:|:---:|:---:|:---:|
| **Replay Attacks (Refresh Token)** | Low | High | Medium | **Mitigated** (Automatic rotation & cascade revocation) |
| **Insecure Direct Object Reference (IDOR)** | Low | Critical | High | **Mitigated** (Strict userId binding on all queries) |
| **Fake Redaction Leakage** | Low | Critical | High | **Mitigated** (Glyph stream excision verified) |
| **Client-Side Subscription Bypass** | Low | High | Medium | **Mitigated** (Server-exclusive entitlement updates) |
| **Cleartext HTTP in Production** | Medium | Medium | Medium | **Action Required** (Toggle `usesCleartextTraffic` to false before release) |
| **API Secret Leakage in Flutter APK** | Very Low | Critical | High | **Mitigated** (All AI & payment keys reside solely on backend) |

**Overall Security Rating:** **EXCELLENT (A-)**  
*The application architecture enforces strict defense-in-depth, robust cryptographic handling, and comprehensive tenant isolation.*
