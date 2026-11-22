# JM DOXS (VERTEX DOCS MOBILE) SECURITY AUDIT – PHASE 1 REPORT
**Document Classification:** Confidential — Security Audit & Architectural Inventory  
**Audit Phase:** Phase 1 — Project Inventory & Architecture Verification  
**Auditor:** Senior Application Security Auditor & Software Architect  
**Target Repository:** `https://github.com/Aswin9342373834/Vertex-Docs-Mobile-App-Development`  
**Inspected Workspaces:**  
- Mobile Application Workspace: `C:\Users\aswin\AndroidStudioProjects\vertexdoxs`
- Full Monorepo Workspace: `C:\Users\aswin\AndroidStudioProjects\Vertex-Docs-Mobile-App-Development`
- Backend Standalone Directory: `C:\Users\aswin\AndroidStudioProjects\vertex-docs-backend`

---

## EXECUTIVE SUMMARY

Phase 1 of the JM Doxs (Vertex Docs Mobile) Privacy, Legal, and Cybersecurity Audit has been executed strictly in a **read-only, non-destructive inspection mode**. No application source code was modified, no dependencies were installed or updated, no environment variables or credentials were changed or rotated, no database migrations or queries altering state were run, and no changes were pushed to GitHub.

This audit establishes the baseline technical reality of the application across its three primary functional components:
1. **Flutter / Dart Mobile Client** (Android & iOS targets)
2. **Node.js / Express / TypeScript Backend** (PostgreSQL & Prisma ORM)
3. **Python FastAPI AI & NLP Service** (PyMuPDF, RAG embeddings, ONNX, MarianMT Translation)

### Critical Security Findings Summary
- **CRITICAL [SEC-01]: Payment Verification Bypass in `PaymentService.verifyPayment`**  
  Passing `sandboxVerification: true` in `POST /api/payments/verify` bypasses Razorpay HMAC SHA-256 signature verification entirely and upgrades any user to the PRO subscription tier free of charge.
- **CRITICAL [SEC-02]: Hardcoded Fallback Secrets in Server Configuration**  
  `backend/src/config/environment.ts` and `ai-service/app/config.py` specify hardcoded fallback strings for `JWT_ACCESS_SECRET`, `JWT_REFRESH_SECRET`, and `INTERNAL_SERVICE_SECRET`.
- **HIGH [SEC-03]: Insecure Direct Object Access (IDOR) & Leakage in Translation Controller**  
  `POST /api/translation/translate-pdf` accepts a guest context (`guest-local-user`) where the `userId` query parameter is evaluated to `undefined` in Prisma, exposing arbitrary documents across tenant boundaries.
- **HIGH [SEC-04]: Missing `android:allowBackup="false"` in AndroidManifest**  
  The Android manifest does not disable application backups, allowing local vault documents, SQLite/cache files, and app preferences to be extracted via ADB backup on unlocked devices.
- **HIGH [SEC-05]: Known High-Severity Vulnerabilities in Transitive Node Dependencies**  
  `npm audit` detected high-severity prototype pollution and ReDoS vulnerabilities in `xlsx` and infinite-loop DoS vulnerabilities in `image-size` (via `pptxgenjs`).

---

## 1. REPOSITORY & DIRECTORY STRUCTURE VERIFICATION

The inspection verified that the GitHub repository `Vertex-Docs-Mobile-App-Development` is structured as a monorepo containing three core sub-projects along with operational orchestration configurations.

### Directory Mapping
```
Vertex-Docs-Mobile-App-Development/
├── mobile/                           # Flutter mobile client (mirrored in vertexdoxs/)
│   ├── android/                      # Native Android project (Gradle, Manifest, ProGuard)
│   ├── ios/                          # Native iOS project (Runner, Podfile, Info.plist)
│   ├── lib/                          # Dart application source
│   │   ├── core/                     # Architecture foundation (config, network, security, storage)
│   │   ├── features/                 # Modular feature domains (auth, documents, pdf_tools, etc.)
│   │   └── shared/                   # Shared UI widgets
│   ├── pubspec.yaml                  # Flutter dependencies & metadata
│   └── test/                         # Unit and widget test suite
├── backend/                          # Node.js Express API service
│   ├── src/                          # TypeScript source code
│   │   ├── config/                   # Environment & gateway configurations
│   │   ├── controllers/              # HTTP route controllers
│   │   ├── middlewares/              # Security, auth, rate limiting, and upload handlers
│   │   ├── modules/                  # Modular domains (payments, assistant)
│   │   ├── routes/                   # Express routers
│   │   ├── schemas/                  # Zod validation schemas
│   │   ├── services/                 # Core business logic & database services
│   │   ├── tests/                    # Integration & security test suite
│   │   └── utils/                    # Password hashing, token signing utilities
│   ├── prisma/                       # Prisma ORM schema & migration history
│   ├── package.json                  # Node.js dependencies & scripts
│   ├── Dockerfile                    # Containerization manifest
│   └── DEPLOYMENT.md                 # Deployment documentation
├── ai-service/                       # Python FastAPI microservice
│   ├── app/                          # Core FastAPI application
│   │   ├── api/                      # RAG, chat, health, and ingestion endpoints
│   │   ├── schemas/                  # Pydantic request/response models
│   │   ├── security/                 # Internal secret validation middleware
│   │   └── services/                 # Chunking, embeddings, extraction, retrieval
│   ├── translation/                  # Neural Machine Translation (MarianMT / ONNX)
│   ├── requirements.txt              # Python production dependencies
│   └── Dockerfile                    # Python service containerization
├── Caddyfile                         # Reverse proxy & TLS termination config
├── docker-compose.prod.yml           # Production multi-service orchestration
└── docs/                             # Engineering, architectural, and security documents
```

### Verified Structural Realities
- **CI/CD Status:** The directory `.github/workflows` **DOES NOT EXIST**. There are currently no automated GitHub Actions or CI/CD pipelines configured for continuous testing, linting, build artifact generation, or secret scanning.
- **Standalone Mobile Workspace:** The directory `c:\Users\aswin\AndroidStudioProjects\vertexdoxs` is an active Android Studio workspace cloned from/mirrored to `mobile/`, currently checked out on branch `feature/local-cloud-storage`.

---

## 2. ARCHITECTURAL OVERVIEW

The application implements a hybrid **Local-First, Cloud-Optional** architectural model.

```mermaid
graph TD
    subgraph Client ["Client Device (Android / iOS)"]
        FlutterApp["JM Doxs Mobile App (Flutter)"]
        LocalVault["App-Private Local Vault (/vault_documents/{userId})"]
        SecureStorage["FlutterSecureStorage (Keystore)"]
        SharedPreferences["SharedPreferences (Metadata)"]
        FlutterApp --> LocalVault
        FlutterApp --> SecureStorage
        FlutterApp --> SharedPreferences
    end

    subgraph NetworkEdge ["Network & Perimeter"]
        CaddyOrRender["Reverse Proxy (Render / Caddy TLS)"]
        RateLimiter["Rate Limiting & Helmet Middleware"]
    end

    subgraph BackendGateway ["Node.js API Gateway (Express 5 + TypeScript)"]
        AuthMiddleware["JWT Authentication Middleware"]
        Controllers["Feature Controllers (Documents, PDF, Payments, etc.)"]
        PrismaORM["Prisma Client"]
    end

    subgraph DataStorage ["Persistent Data Tier"]
        PostgreSQL[("PostgreSQL Database (Neon / Render)")]
        DiskOrS3["File Storage (Local Disk /uploads or AWS S3 ap-south-1)"]
    end

    subgraph AIService ["AI Microservice Tier (Python FastAPI)"]
        FastAPI["FastAPI (Port 8000)"]
        LocalNLP["PyMuPDF + Local Embeddings / MarianMT"]
    end

    subgraph ExternalThirdParty ["External Services"]
        RazorpayGateway["Razorpay Payments API"]
        GeminiAPI["Google Gemini 1.5 Flash"]
        OpenAIAPI["OpenAI API (Optional)"]
        SMTPGateway["SMTP Server (Nodemailer)"]
    end

    FlutterApp -- HTTPS / REST --> CaddyOrRender
    CaddyOrRender --> RateLimiter
    RateLimiter --> AuthMiddleware
    AuthMiddleware --> Controllers
    Controllers --> PrismaORM
    Controllers --> DiskOrS3
    PrismaORM --> PostgreSQL
    Controllers -- Internal Secret HTTP --> FastAPI
    FastAPI --> LocalNLP
    Controllers -- HTTPS API --> RazorpayGateway
    Controllers -- HTTPS API --> GeminiAPI
    Controllers -- HTTPS API --> OpenAIAPI
    Controllers -- SMTP / TLS --> SMTPGateway
```

---

## 3. EXTERNAL SERVICE INVENTORY

| Provider | Configured In | Purpose | Data Processed | Production Status | Verification Status |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Google Gemini API** | `backend/src/lib/ai-provider.ts`, `backend/src/config/environment.ts` | Document summarization, Q&A, markdown conversion | Extracted document text, user chat prompts | Configurable (`AI_PROVIDER=gemini`) | **Confirmed** (Executed if API key provided) |
| **Razorpay** | `backend/src/config/razorpay.ts`, `backend/src/modules/payments/`, `mobile/pubspec.yaml` | In-app subscription purchases (PRO tiers) | User IDs, order amounts, email addresses, transaction IDs | Active production gateway | **Confirmed** (SDK integrated, endpoints live) |
| **AWS S3** | `backend/src/services/s3.service.ts`, `backend/src/config/environment.ts` | Cloud Vault document storage (Mumbai `ap-south-1`) | Encrypted/raw uploaded user documents & metadata | Optional (`STORAGE_DRIVER=s3`) | **Confirmed** (Fallback to local disk if unconfigured) |
| **SMTP Provider** | `backend/src/services/email.service.ts`, `backend/src/config/environment.ts` | Password reset codes & signature invitations | Recipient email addresses, 6-digit reset codes | Optional (`isConfigured()` check) | **Confirmed** (Safe fallback to dev console if unconfigured) |
| **OpenAI API** | `backend/src/lib/ai-provider.ts`, `ai-service/app/config.py` | Fallback LLM and embedding generation | User prompts, document chunks | Optional | **Confirmed** |
| **Firebase** | *None* | Authentication, analytics, push messaging | N/A | Not Used | **Confirmed Absent** (Zero Firebase libraries or configs exist) |
| **Analytics / Crashlytics** | *None* | App telemetry / crash tracking | N/A | Not Used | **Confirmed Absent** |
| **Ad Networks (AdMob)** | *None* | In-app advertising | N/A | Not Used | **Confirmed Absent** |
| **OAuth / Social Logins** | *None* | Google/Apple/Facebook federated login | N/A | Not Used | **Confirmed Absent** (Password-only authentication) |
| **Remote WebViews** | *None* | External web content rendering | N/A | Not Used | **Confirmed Absent** (Pure native Flutter UI) |

---

## 4. USER DATA FLOW TRACING

### Summary of 10 Core Workflows

1. **Registration & Login:**
   - **Ingress:** Email, full name, plaintext password submitted via `RegisterScreen` / `LoginScreen`.
   - **Flutter Component:** `AuthProvider` (`lib/features/auth/providers/auth_provider.dart`).
   - **Backend Route:** `POST /api/auth/register`, `POST /api/auth/login`.
   - **Database Models:** `User` (stores `passwordHash` via bcrypt 10 rounds), `RefreshToken` (stores SHA-256 `tokenHash`).
   - **Token Storage:** Tokens returned to client; access token and refresh token saved to `FlutterSecureStorage`.
2. **User Profile Management:**
   - **Ingress:** Full name, preferences, base64/URL avatar.
   - **Flutter Component:** `ProfileScreen`, `ProfileApiService`.
   - **Backend Route:** `GET /api/profile`, `PUT /api/profile`, `PATCH /api/profile/avatar`.
   - **Database Models:** `User` table updated with JSON preferences and avatar string.
3. **PDF Upload & Storage:**
   - **Ingress:** Document binary via `FilePicker`.
   - **Flutter Component:** `UploadDocumentScreen`, `DocumentApiService`.
   - **Backend Route:** `POST /api/documents/upload` (Multer writes to `uploads/temp`).
   - **Processing:** SHA-256 checksum calculated, UUID storage key generated.
   - **Storage Destination:** Stored either in `uploads/documents/{userId}/{storageKey}.ext` or uploaded to AWS S3 (`s3://{bucket}/users/{userId}/...`).
   - **Database Model:** `Document` table record created.
4. **Document Opening & Local Editing:**
   - **Ingress:** Document read from local vault or downloaded from `/api/documents/:id/download`.
   - **Flutter Component:** `WordEditorScreen`, `PdfToolsScreen`, `SyncfusionFlutterPdf`.
   - **Storage Destination:** App-private local storage directory (`vault_documents/{userId}/`).
5. **AI Document Processing & RAG:**
   - **Ingress:** User query or document ingestion request.
   - **Backend Route:** `POST /api/ai/conversations/:id/messages` or `POST /api/pdf/ai/*`.
   - **Microservice Communication:** Node.js API Gateway forwards document/query to FastAPI (`http://127.0.0.1:8000`) with headers `X-Internal-Secret` and `X-User-Id`.
   - **Database Models:** `AiConversation`, `AiMessage`, `DocumentChunk`, `AiJob`.
6. **Translation:**
   - **Ingress:** Text string or uploaded PDF document.
   - **Backend Route:** `POST /api/translation/translate-pdf`, `POST /api/translation/translate-text`.
   - **Service:** Handled by `TranslationController` and `PdfIntelligenceService` (calling MarianMT model or local NLP heuristics).
7. **Razorpay Payments:**
   - **Ingress:** Plan selection (`PRO_MONTHLY` / `PRO_YEARLY`).
   - **Backend Route:** `POST /api/payments/create-order` creates order via Razorpay API.
   - **Mobile SDK:** `Razorpay.open()` launches native payment sheet.
   - **Verification:** Client posts payment credentials to `POST /api/payments/verify`. Webhook received at `POST /api/payments/webhook`.
   - **Database Models:** `Payment`, `SubscriptionTransaction`, `User` (upgrades `storagePlan` and `storageQuotaBytes`).
8. **Local Vault:**
   - **Ingress:** Local scans, conversions, or downloads.
   - **Storage:** Completely local on device flash storage (`getApplicationDocumentsDirectory()/vault_documents/{userId}/`).
   - **Quota & Isolation:** 100 MB default quota enforced locally by `LocalStorageService`. Zero cloud transfer occurs unless migrated.
9. **Cloud Vault:**
   - **Ingress:** User initiates cloud migration or cloud upload.
   - **Access Control:** User must have active PRO subscription (`hasCloudAccess`). Verified by `subscription.middleware.ts`.
   - **Storage:** Node.js file storage or AWS S3 bucket.
10. **Account Logout & Deletion:**
    - **Logout:** Client calls `POST /api/auth/logout`. Refresh token marked revoked in database. Flutter clears `TokenStorage`, cached profile in `PreferenceStorage`, and resets in-memory document state.
    - **Deletion:** User calls `DELETE /api/profile`. `ProfileService.deleteAccount` invokes `prisma.user.delete`. Prisma triggers cascading deletion of database records. *Physical files on disk/S3 remain orphaned.*

---

## 5. AUTHENTICATION & SESSION INVENTORY

| Control | Status | Technical Implementation | Security Assessment |
| :--- | :--- | :--- | :--- |
| **Password Hashing** | Verified | `bcryptjs` with 10 salt rounds (`backend/src/utils/password.ts`) | Adequate resistance against offline brute-force attacks. |
| **JWT Access Tokens** | Verified | Signed via `jsonwebtoken` (`backend/src/utils/token.ts`). Payload: `{ sub, email, role }`. Expiration: 15 minutes. | Secure format; however, fallback secret key exists in code. |
| **Query Token Leakage** | Vulnerable | `auth.middleware.ts:15` accepts tokens from `req.query.token`. | **High Risk:** Leaks bearer tokens into server access logs, browser history, and proxy logs. |
| **Refresh Tokens** | Verified | Cryptographically random 40-byte hex strings. Stored as SHA-256 hashes (`tokenHash`). 7-day expiration. | Secure hashing in database; supports single-session revocation and `logout-all`. |
| **Session Tracking** | Verified | Device info and IP logged in `RefreshToken` table (`deviceInfo`, `ipAddress`, `lastActiveAt`). | Provides visibility into active user sessions. |
| **User Enumeration** | Vulnerable | `AuthService.login` returns HTTP 404 `"No account found with this email"` if user is absent, and HTTP 401 `"Incorrect password"` if password fails. | **Medium Risk:** Allows attackers to harvest registered email addresses. |
| **Email Verification** | Missing | `User` table has no `emailVerified` or confirmation token fields. | Unverified accounts are immediately granted active status upon registration. |
| **Password Reset** | Verified | 6-digit cryptographically random code (`crypto.randomInt`), valid for 15 minutes, hashed with SHA-256. | In non-production environments without SMTP, code is returned in the API response JSON. |

---

## 6. ADMIN & USER ROLE INVENTORY

### Role Definitions
1. **`USER`:** Standard user role assigned to all newly registered accounts.
2. **`MAIN_ADMIN`:** Super-administrator role. Strictly required to assign or alter roles (`PATCH /api/admin/users/:id/role`). Cannot demote own account.
3. **`TEAM_ADMIN`:** Administrative delegate. Authorized to access dashboard metrics (`GET /api/admin/dashboard`), list all users (`GET /api/admin/users`), activate/deactivate accounts (`PATCH /api/admin/users/:id/status`), and view signature audit trails (`GET /api/admin/audit-logs`).
4. **`ADMIN`:** Generic admin alias recognized by `requireAdmin` middleware.

### Role Middleware Inspection
- **`requireAdmin` (`backend/src/middlewares/role.middleware.ts:3`):** Validates that `req.user.role` matches `MAIN_ADMIN`, `TEAM_ADMIN`, or `ADMIN`.
- **`requireMainAdmin` (`backend/src/middlewares/role.middleware.ts:29`):** Validates that `req.user.role` strictly matches `MAIN_ADMIN`.
- **RBAC Enforcement:** Admin routes are mounted under `/api/admin` with `authenticateToken` applied globally, and individual route handlers guarded by role middlewares.

---

## 7. BACKEND API ENDPOINT INVENTORY

All endpoints are mounted on Express application (`backend/src/app.ts`) and protected by global rate limiting (`globalApiLimiter: 300 req/15min`) and security headers (`helmet`).

| Module | HTTP Method | Endpoint Route | Authentication | Authorization | Rate Limiting | Risk Classification |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Health** | `GET` | `/api/health` | None | Public | Global | Low |
| **Health** | `GET` | `/api/health/ready`, `/live` | None | Public | Global | Low |
| **Auth** | `POST` | `/api/auth/register` | None | Public | 10 / 60 min | Medium (Spam accounts) |
| **Auth** | `POST` | `/api/auth/login` | None | Public | IP: 20/15m, Acc: 5/15m | High (Credential stuffing) |
| **Auth** | `POST` | `/api/auth/refresh` | None | Public (Token) | Global | Low |
| **Auth** | `POST` | `/api/auth/logout` | None | Public (Token) | Global | Low |
| **Auth** | `GET` | `/api/auth/me` | Bearer Token | Any active user | Global | Low |
| **Auth** | `POST` | `/api/auth/forgot-password` | None | Public | 5 / 15 min | Medium (Flooding) |
| **Auth** | `POST` | `/api/auth/reset-password` | None | Public | 5 / 15 min | High (Code brute-force) |
| **Auth** | `POST` | `/api/auth/change-password` | Bearer Token | Self | Global | High (Account takeover) |
| **Auth** | `GET` | `/api/auth/sessions` | Bearer Token | Self | Global | Low |
| **Auth** | `DELETE`| `/api/auth/sessions/:id` | Bearer Token | Self | Global | Low |
| **Auth** | `POST` | `/api/auth/logout-all` | Bearer Token | Self | Global | Low |
| **Documents**| `GET` | `/api/documents` | Bearer Token | Self | Global | Medium (Data access) |
| **Documents**| `POST` | `/api/documents/upload` | Bearer Token | Self + Quota | Global (25MB limit) | High (Malicious files) |
| **Documents**| `POST` | `/api/documents/upload-ticket`| Bearer Token | Self | Global | Low |
| **Documents**| `POST` | `/api/documents/confirm-upload`| Bearer Token | Self | Global | Low |
| **Documents**| `POST` | `/api/documents/merge` | Bearer Token | Self | Global (20 files max) | Medium (DoS) |
| **Documents**| `GET` | `/api/documents/:id` | Bearer Token | Tenant check | Global | Medium |
| **Documents**| `GET` | `/api/documents/:id/download` | Bearer Token | Tenant check | Global | High (Exfiltration) |
| **Documents**| `DELETE`| `/api/documents/:id` | Bearer Token | Tenant check | Global | Medium |
| **PDF Tools** | `POST` | `/api/pdf/*` (40+ routes) | Bearer Token | Self | 40 / 200 per 15 min | High (Resource DoS) |
| **Storage** | `GET` | `/api/storage/usage` | Bearer Token | Self | Global | Low |
| **Subscriptions**| `GET`| `/api/subscription` | Bearer Token | Self | Global | Low |
| **Subscriptions**| `GET`| `/api/subscription/plans` | Optional | Public | Global | Low |
| **Subscriptions**| `POST`| `/api/subscription/checkout` | Bearer Token | Self | Global | Medium |
| **Subscriptions**| `POST`| `/api/subscription/verify` | Bearer Token | Self | Global | High |
| **Payments** | `POST` | `/api/payments/webhook` | None | HMAC Signature | Global | **CRITICAL** |
| **Payments** | `POST` | `/api/payments/create-order` | Bearer Token | Self | Global | Medium |
| **Payments** | `POST` | `/api/payments/verify` | Bearer Token | Self | Global | **CRITICAL (Bypass)** |
| **Payments** | `GET` | `/api/payments/history` | Bearer Token | Self | Global | Low |
| **Payments** | `GET` | `/api/payments/:id` | Bearer Token | Self | Global | Low |
| **AI Assist** | `POST` | `/api/ai/conversations` | Bearer Token | Self | Global | Medium |
| **AI Assist** | `POST` | `/api/ai/conversations/:id/messages`| Bearer Token | Self | Global | High (Cost / Prompt Inj.)|
| **AI Assist** | `POST` | `/api/ai/documents/:id/ingest`| Bearer Token | Self | Global | High (Resource DoS) |
| **Profile** | `GET`, `PUT` | `/api/profile` | Bearer Token | Self | Global | Low |
| **Profile** | `DELETE`| `/api/profile` | Bearer Token | Self | Global | High (Account removal) |
| **Teams** | `POST`, `GET`| `/api/teams` | Bearer Token | Self | Global | Medium |
| **Teams** | `DELETE`| `/api/teams/:id` | Bearer Token | Owner strictly | Global | Medium |
| **Signatures**| `POST`, `GET`| `/api/signatures` | Bearer Token | Self | Global | Medium |
| **Sig. Requests**| `POST`| `/api/signature-requests` | Bearer Token | Self | Global | High (Legal document) |
| **Sig. Requests**| `GET`, `POST`| `/api/signature-requests/sign/:token`| None | Token possession | Global | High (Public Signing) |
| **Admin** | `GET` | `/api/admin/dashboard` | Bearer Token | `requireAdmin` | Global | High (System Intel) |
| **Admin** | `GET` | `/api/admin/users` | Bearer Token | `requireAdmin` | Global | High (User PII) |
| **Admin** | `PATCH`| `/api/admin/users/:id/status`| Bearer Token | `requireAdmin` | Global | High (Disruption) |
| **Admin** | `PATCH`| `/api/admin/users/:id/role` | Bearer Token | `requireMainAdmin` | Global | **CRITICAL (Privilege)** |
| **Admin** | `GET` | `/api/admin/audit-logs` | Bearer Token | `requireAdmin` | Global | High (Compliance) |
| **Translation**| `POST`| `/api/translation/translate-pdf`| Optional | None (Guest allowed)| Global | **HIGH (IDOR / Leakage)**|

---

## 8. DATABASE & PRISMA MODEL INVENTORY

The database schema (`backend/prisma/schema.prisma`) comprises 26 models managed through 11 Prisma migration steps.

### Primary Data Models & Sensitive Fields
1. **`User` (table: `users`):**
   - **Sensitive Fields:** `passwordHash` (bcrypt), `email`, `role`, `storagePlan`, `subscriptionStatus`, `paymentReference`.
   - **Access & Relationships:** 1-to-many relationship with documents, tokens, payments, signatures, workflows. Cascading delete enabled.
2. **`Document` (table: `documents`):**
   - **Sensitive Fields:** `storagePath`, `storageKey`, `checksumSha256`, `fileName`, `fileSizeBytes`.
   - **Access Control:** Foreign key `userId` references `User(id)`. Indexed on `userId` and `storageKey`.
3. **`RefreshToken` (table: `refresh_tokens`):**
   - **Sensitive Fields:** `tokenHash` (SHA-256), `deviceInfo`, `ipAddress`, `expiresAt`, `revoked`.
4. **`PasswordResetToken` (table: `password_reset_tokens`):**
   - **Sensitive Fields:** `tokenHash` (SHA-256), `expiresAt`, `used`.
5. **`Payment` & `SubscriptionTransaction` (tables: `payments`, `subscription_transactions`):**
   - **Sensitive Fields:** `orderId`, `paymentId`, `signature`, `amount`, `receipt`, `notes` (contains user email/plan).
6. **`AiConversation`, `AiMessage`, `DocumentChunk`, `AiJob`:**
   - **Sensitive Fields:** `content` (extracted document text and prompt logs), `citations`, `embeddingJson`.
7. **`SignatureRequest`, `SignatureRecipient`, `SignatureField`, `SignatureAuditLog`:**
   - **Sensitive Fields:** `tokenHash`, `signatureData` (base64 signature vectors), `ipAddress`, `userAgent`, audit history.

### Database Connection & Migration Security
- **Provider:** PostgreSQL.
- **Connection URL:** Injected via `DATABASE_URL` environment variable.
- **Migration Status:** 11 migrations tracked in `backend/prisma/migrations/`. No unapplied schema drift detected in repository.

---

## 9. DEPENDENCY INVENTORY & KNOWN VULNERABILITIES

### Node.js Backend (`backend/package.json`)
Direct dependencies: 27 | Dev dependencies: 11
- **Vulnerability Audit (`npm audit` Output):**
  - **`xlsx` (Version ^0.18.5) — HIGH SEVERITY:**
    - GHSA-4r6h-8v6p-xvw6: Prototype Pollution in SheetJS.
    - GHSA-5pgg-2g8v-p4x9: Regular Expression Denial of Service (ReDoS).
  - **`image-size` via `pptxgenjs` (Version ^4.0.1) — HIGH SEVERITY:**
    - GHSA-5p2g-fcmc-qvqq: JXL and HEIF infinite loop denial of service.
    - GHSA-w3rx-r6r6-pgpr: ICNS parser infinite loop denial of service.
  - **`glob` / `minimatch` via `rimraf` — MODERATE SEVERITY:**
    - GHSA-3g3m-2fjr-6pw4: AbortSignal cancellation bypass.
    - GHSA-g3hv-75wg-m249: ReDoS / globparts amplification.

### Flutter Mobile Client (`pubspec.yaml`)
Key security & utility dependencies:
- `flutter_secure_storage: ^11.2.0` (EncryptedSharedPreferences on Android, Keychain on iOS)
- `local_auth: ^3.0.1` (Biometric authentication)
- `crypto: ^3.0.6` (SHA-256 integrity verification)
- `syncfusion_flutter_pdf: ^35.1.42` & `pdf: ^3.13.1` (Local PDF manipulation)
- `razorpay_flutter: ^1.4.7` (Payment gateway bridge)
- *Unused Dependencies Identified:* `cached_network_image`, `google_mlkit_text_recognition` are present in `pubspec.yaml` but not invoked in active application logic.

### Python AI Service (`ai-service/requirements.txt`)
- FastAPI 0.162.0, Uvicorn 0.54.0, PyMuPDF 2.1, PyMuPDF4LLM 2.1, Pydantic 2.14.2, OpenAI 3.45.0, ONNXRuntime 1.31.1.
- No critical CVEs reported in active core stack.

---

## 10. CONFIGURATION & SECRET INVENTORY

> **Policy Compliance:** No plaintext secrets, API keys, private passwords, or keystore credentials are printed or exposed in this report.

| Secret Identifier / Type | Configuration File Path | Exposure Status | Git Status | Recommended Action |
| :--- | :--- | :--- | :--- | :--- |
| **JWT Access Secret** | `backend/src/config/environment.ts` | **Exposed Fallback** | Hardcoded in TS source | Remove default fallback; enforce strictly from environment. |
| **JWT Refresh Secret** | `backend/src/config/environment.ts` | **Exposed Fallback** | Hardcoded in TS source | Remove default fallback; enforce strictly from environment. |
| **AI Internal Secret** | `backend/src/config/environment.ts`, `ai-service/app/config.py` | **Exposed Fallback** | Hardcoded in TS & Python source | Remove default fallback; generate random 64-char secret in `.env`. |
| **Database URL** | `backend/.env` | Secure local | Git-ignored (`.gitignore`) | Verify production secret rotation in hosting platform. |
| **AWS S3 Credentials** | `backend/.env` | Secure local | Git-ignored (`.gitignore`) | Ensure IAM least-privilege policies (S3 Put/Get/Delete only). |
| **Razorpay API Keys** | `backend/.env` | Secure local | Git-ignored (`.gitignore`) | Ensure webhook secret matches Razorpay dashboard. |
| **Release Keystore** | `android/key.properties`, `upload-keystore.jks` | Secure local | Git-ignored (`android/.gitignore`) | Verified absent from Git commit history. |
| **Gemini API Key** | `backend/.env` | Secure local | Git-ignored (`.gitignore`) | Passed as URL query param; recommend migrating to request header. |

---

## 11. FILE STORAGE & VAULT ARCHITECTURE

### Local Vault Architecture
- **Location:** On-device application-private storage (`getApplicationDocumentsDirectory()/vault_documents/{userId}/`).
- **Isolation:** Multi-tenant separation achieved by scoping file paths under the active user ID.
- **Quota Management:** 100 MB default allowance managed locally by `LocalStorageService`.
- **Integrity:** SHA-256 checksums computed on import and post-processing.
- **Security Assessment:**
  - Documents are stored as unencrypted binary files on the local filesystem.
  - While protected by the Android sandbox from non-root applications, lack of `android:allowBackup="false"` in `AndroidManifest.xml` leaves files vulnerable to extraction via ADB backup.

### Cloud Vault Architecture
- **Location:** Server-side local filesystem (`./uploads/documents/{userId}/`) or Amazon Web Services S3 bucket (`s3://{bucket}/users/{userId}/`).
- **Access Control:** Cloud uploads require active `PRO_MONTHLY` or `PRO_YEARLY` subscription status (`subscription.middleware.ts`).
- **Naming & Obfuscation:** Documents are assigned UUID storage keys (`{storageKey}.pdf`) rather than retaining original user filenames on disk.

---

## 12. SECURITY CONTROLS EVALUATION MATRIX

| Control Domain | Specific Security Mechanism | Assessment Status | Detailed Notes |
| :--- | :--- | :--- | :--- |
| **Cryptography** | Password Hashing (bcrypt, 10 rounds) | **IMPLEMENTED AND VERIFIED** | Meets industry standards for password storage. |
| **Cryptography** | File Checksums (SHA-256) | **IMPLEMENTED AND VERIFIED** | Used for document integrity verification. |
| **Cryptography** | Local Vault File Encryption at Rest | **MISSING** | Local vault files are stored as plaintext PDFs/binaries. |
| **AuthN & AuthZ** | Access Token Verification | **IMPLEMENTED AND VERIFIED** | Validated via `jsonwebtoken` in middleware. |
| **AuthN & AuthZ** | Fallback Secrets in Code | **MISSING** (Vulnerable) | Hardcoded strings present in config files. |
| **AuthN & AuthZ** | Role-Based Access Control | **IMPLEMENTED AND VERIFIED** | Strict `MAIN_ADMIN` and `requireAdmin` guards. |
| **AuthN & AuthZ** | Query Parameter Token Acceptance | **MISSING** (Vulnerable) | `req.query.token` accepted by `auth.middleware.ts`. |
| **Perimeter** | Rate Limiting (Brute-force protection) | **IMPLEMENTED AND VERIFIED** | In-memory limits for login IP, account, and reset. |
| **Perimeter** | Distributed Rate Limiting | **MISSING** | Rate limiter is in-memory; ineffective if auto-scaled. |
| **Perimeter** | CORS Configuration | **PARTIALLY IMPLEMENTED** | Defaults to `*` if environment variable is omitted. |
| **Perimeter** | Security Headers (Helmet) | **IMPLEMENTED AND VERIFIED** | Standard HTTP headers applied in `app.ts`. |
| **Transport** | HTTPS Enforcement (Mobile) | **IMPLEMENTED AND VERIFIED** | Cleartext traffic disabled in AndroidManifest & XML config. |
| **Data Privacy** | Physical File Deletion on Account Delete | **MISSING** | `deleteAccount` cascades in SQL but leaves physical files orphaned. |
| **Mobile** | ADB Backup Protection | **MISSING** | `android:allowBackup="false"` omitted in `AndroidManifest.xml`. |
| **Operational** | Continuous Dependency & Secret Scanning | **MISSING** | No GitHub Actions workflows exist in the repository. |

---

## 13. UNVERIFIED ASSUMPTIONS

1. **Production Render / Hosting Environment Configuration:**  
   Because this audit is restricted to local repository inspection, the exact live environment variables provisioned inside the Render dashboard (whether `JWT_ACCESS_SECRET` is actually overridden in production) cannot be verified without dashboard access.
2. **PostgreSQL Database State:**  
   The audit verified the Prisma schema and migrations statically; live database contents and active records were not queried or altered.
3. **AWS S3 Bucket Policies:**  
   Whether the production S3 bucket is configured with Public Access Block, bucket encryption (SSE-S3/KMS), or versioning cannot be inspected from source code alone.

---

## 14. INITIAL RISK REGISTER

```
========================================================================================================
ID      SEVERITY  VULNERABILITY / FINDING                                   LOCATION / EVIDENCE
========================================================================================================
SEC-01  CRITICAL  Payment Verification Signature Bypass                     backend/src/modules/payments/payment.service.ts:232
SEC-02  CRITICAL  Hardcoded Fallback JWT & Internal Secrets in Code         backend/src/config/environment.ts:12-27
SEC-03  HIGH      Unauthenticated Guest IDOR & Document Leakage             backend/src/controllers/translation.controller.ts:33
SEC-04  HIGH      Missing Android Backup Prevention (allowBackup)           mobile/android/app/src/main/AndroidManifest.xml:12
SEC-05  HIGH      Vulnerable Transitive Dependencies (xlsx, image-size)     backend/package.json (npm audit)
SEC-06  MEDIUM    JWT Access Token Leakage via URL Query Parameter          backend/src/middlewares/auth.middleware.ts:15
SEC-07  MEDIUM    User Enumeration via Login Error Messages                 backend/src/services/auth.service.ts:109-126
SEC-08  MEDIUM    Orphaned Physical Files on Account Deletion               backend/src/services/profile.service.ts:155
SEC-09  MEDIUM    Wildcard CORS Fallback in Production                      backend/src/app.ts:40
SEC-10  LOW       In-Memory Rate Limiter Reset on Server Restart            backend/src/middlewares/rate-limiter.ts:24
SEC-11  LOW       Lack of CI/CD Automated Security Workflows                Repository root (.github/workflows)
========================================================================================================
```

### Risk Details & Recommended Remediation Actions

#### [SEC-01] Payment Verification Signature Bypass
- **Severity:** CRITICAL
- **File / Endpoint:** `backend/src/modules/payments/payment.service.ts:232` (`POST /api/payments/verify`)
- **Evidence:** `if (razorpayConfig.keySecret && !sandboxVerification)` skips HMAC verification if `sandboxVerification: true` is included in request body.
- **Potential Impact:** Complete business logic bypass; any authenticated user can upgrade their account to paid PRO tier without paying.
- **Verification Status:** Verified in source code and Zod validation schema.
- **Recommended Next Step (Phase 2):** Remove `sandboxVerification` parameter entirely from `verifyPaymentSchema` and require strict HMAC SHA-256 validation for all non-test environments.

#### [SEC-02] Hardcoded Fallback Secrets in Server Configuration
- **Severity:** CRITICAL
- **File / Endpoint:** `backend/src/config/environment.ts:12-27`, `ai-service/app/config.py:30`
- **Evidence:** Default string values provided in `zod` schema defaults for `JWT_ACCESS_SECRET`, `JWT_REFRESH_SECRET`, and `INTERNAL_SERVICE_SECRET`.
- **Potential Impact:** If the server runs without `.env` or missing variables, attackers can forge admin JWTs and authenticate to microservices using known default strings.
- **Verification Status:** Verified in source code.
- **Recommended Next Step (Phase 2):** Disallow default fallback values for secrets; throw a fatal startup error if required secrets are absent.

#### [SEC-03] Unauthenticated Guest IDOR & Document Leakage
- **Severity:** HIGH
- **File / Endpoint:** `backend/src/controllers/translation.controller.ts:33` (`POST /api/translation/translate-pdf`)
- **Evidence:** `where: { id: documentId, userId: userId !== "guest-local-user" ? userId : undefined }` evaluates `userId` to `undefined` for guest users, matching any document across the system.
- **Potential Impact:** Unauthorized users can access and translate private documents belonging to other users.
- **Verification Status:** Verified in controller source code.
- **Recommended Next Step (Phase 2):** Prohibit `documentId` resolution for unauthenticated guest requests; require guest requests to supply direct file buffers.

#### [SEC-04] Missing Android Backup Prevention
- **Severity:** HIGH
- **File / Endpoint:** `mobile/android/app/src/main/AndroidManifest.xml:12`
- **Evidence:** `<application>` tag omits `android:allowBackup="false"`.
- **Potential Impact:** Local vault documents, cached tokens, and SQLite records can be extracted via `adb backup` on unlocked physical devices.
- **Verification Status:** Verified in AndroidManifest.xml.
- **Recommended Next Step (Phase 2):** Explicitly add `android:allowBackup="false"` to `<application>`.

---

## 15. CONCLUSION & PHASE 1 AUDIT SIGN-OFF

Phase 1 Project Inventory and Architecture Verification is complete. The application possesses a solid architectural foundation with strong password hashing, structured RBAC, active rate limiting, and encrypted transport. However, critical vulnerabilities in payment verification, fallback credentials, and authorization checks must be resolved in Phase 2 before the application can be considered production-hardened or legally compliant.

*Report generated and committed to project documentation.*
