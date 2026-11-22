# JM DOXS – PHASE 2: COMPLETE DATA PRIVACY AND THIRD-PARTY DATA FLOW AUDIT

**Project:** JM Doxs – Vertex Docs Mobile  
**Canonical Repository:** `https://github.com/Aswin9342373834/Vertex-Docs-Mobile-App-Development`  
**Active Working Branch:** `security/phase-1-critical-remediation`  
**Audit Phase:** Phase 2 (Data Privacy & Third-Party Data Flow Audit)  
**Execution Mode:** Strictly Read-Only (Zero Code Modifications, Zero DB Writes, Zero External Network Calls)  
**Auditor:** Senior Privacy Engineer & Application Security Architect  
**Date of Audit:** November 22, 2026  

---

## EXECUTIVE SUMMARY

This report delivers the comprehensive Data Privacy, Third-Party Data Flow, and Regulatory Compliance Audit (Phase 2) for **JM Doxs – Vertex Docs Mobile**. 

Following the successful completion and verification of the eight critical security remediations in Phase 1.5, this audit investigates every category of personal data collected, processed, stored, and transmitted across the Flutter mobile application, Express/TypeScript backend, Python AI microservice, PostgreSQL database (Prisma ORM), Amazon Web Services (AWS S3), Google Gemini API, and Razorpay payment gateway.

### High-Level Privacy Posture Assessment
1. **Strong Core Data Isolation:** 
   - Core document operations (merging, splitting, compressing, watermarking, page reordering, cropping, local OCR via ML Kit) execute entirely **on-device** inside the Flutter client sandbox or via stateless backend utilities without third-party exposure.
   - Local Vault storage is strictly local to the device application sandbox (`${appDir}/vault_documents`), protected by biometric local authentication (`local_auth`), with zero automated cloud synchronization for Free-tier users.
   - Cloud storage (AWS S3) is private-by-design, partitioned strictly by `userId` (`documents/${userId}/${storageKey}`), encrypted at rest with AES-256, and only accessible via time-bounded presigned URLs (900-second TTL) or authenticated server streaming.
2. **Zero Third-Party Advertising & Tracking SDKs:**
   - Exhaustive static analysis confirmed that **no advertising or behavioral tracking SDKs** (Google AdMob, Meta/Facebook SDK, AppsFlyer, Mixpanel, Amplitude, Adjust) are present in `mobile/pubspec.yaml` or compiled binaries.
   - No third-party crash reporting SDKs (Sentry, Firebase Crashlytics) or external web analytics are transmitting telemetry.
   - No external fonts (Google Fonts) or WebViews are utilized in the mobile UI; all typography and UI rendering leverage local Flutter engine assets and system fonts.
3. **Key Compliance & Privacy Gaps Identified:**
   - **Absence of Consent & Privacy Notice at Registration:** The user registration screen (`RegisterScreen`) does not display a Privacy Policy link, Terms of Service link, or mandatory consent checkbox.
   - **Third-Party AI Text Transmission:** When users execute AI Document Summaries, Document Translation, Question Generation, or Cloud RAG Chat, **extracted document text** is transmitted to external LLM APIs (Google Gemini API via `generativelanguage.googleapis.com` or OpenAI API via `api.openai.com`) when cloud providers are configured. Document confidentiality warnings are not surfaced prior to initiating external AI transmission.
   - **Transaction Record Deletion Conflict:** User account deletion currently cascades (`onDelete: Cascade`) to delete `Payment` and `SubscriptionTransaction` records, which conflicts with statutory financial and tax audit record retention mandates (e.g., Indian GST / Companies Act 8-year requirement, GDPR Art. 17(3)(b)).
   - **Missing Data Portability Export:** While users can download individual PDF documents, there is no automated "Export My Data" facility to obtain an archive of account history, audit logs, and signatures in a structured, machine-readable format.

---

## TASK 1 – PERSONAL DATA INVENTORY

An exhaustive inventory of every data category across the application, database, and microservices was conducted.

| Category | Collected? | Exact Source / DB Model | Purpose | Storage Location | Retention Behavior | Shared Status | Necessity |
| :--- | :---: | :--- | :--- | :--- | :--- | :--- | :--- |
| **Full Name** | YES | `User.fullName`<br>`RegisterScreen`<br>`ProfileService` | User account identification, personalized UI, team collaboration, document signatures. | PostgreSQL `users` table | Retained until user deletes account (`DELETE /api/profile`). | Shared with team members and signature recipients. | Optional / Functional |
| **Email Address** | YES | `User.email`<br>`RegisterScreen`<br>`AuthService` | Primary user identity, authentication, password reset, payment order notes. | PostgreSQL `users` table | Retained until account deletion. | Shared with Razorpay in order notes; sent in invitation emails. | Strictly Mandatory |
| **Phone Number** | NO | Schema: None<br>Mobile: None | Not collected anywhere in JM Doxs. | N/A | N/A | Not Collected | N/A |
| **Password Hash** | YES | `User.passwordHash`<br>`AuthService` | Secure authentication. Hashed with bcrypt (salt rounds: 10/12). | PostgreSQL `users` table | Retained until account deletion or password change. | Strictly Private. Never transmitted or logged. | Strictly Mandatory |
| **Account Identifiers** | YES | `User.id` (UUID v4)<br>`prisma.schema` | System-wide relational identity, data partitioning, object keys. | PostgreSQL, JWT claims, S3 object prefixes | Retained until account deletion. | Internal only. Embedded in signed JWT tokens. | Strictly Mandatory |
| **Device Identifiers** | NO / INACTIVE | `DeviceMetadataUtils`<br>`device_info_plus` | Utility method `getDeviceDescription()` exists but is never invoked by mobile app logic. | N/A | Not stored in DB or transmitted. | Not Transmitted | Not Needed |
| **IP Addresses** | YES | `RefreshToken.ipAddress`<br>`SignatureAuditLog.ipAddress` | Security auditing, multi-session management, electronic signature non-repudiation audit trail. | PostgreSQL `refresh_tokens`, `signature_audit_logs` | Token IPs purged on logout/refresh; Signature audit log retained with signature. | Internal only. Never shared with third parties. | Legitimate Interest / Legal Non-repudiation |
| **Auth Tokens** | YES | `RefreshToken.tokenHash`<br>`mobile/flutter_secure_storage` | Session maintenance and JWT token refreshment. Stored as SHA-256 hash in DB. | Server: PostgreSQL `refresh_tokens`<br>Client: Android Keystore / iOS Keychain | Expire after 7 days; revoked immediately upon logout. | Client-Server only. | Strictly Mandatory |
| **Uploaded Documents** | YES | `Document`<br>`DocumentService`<br>`S3Service` | Storing, managing, converting, and rendering user PDFs. | Local: `./uploads/documents/${userId}/`<br>Cloud: S3 `documents/${userId}/` | Retained until document deleted or account erased. | Private to user; accessible to team members if shared. | Core Product Functionality |
| **Document Metadata** | YES | `Document.title`, `fileName`, `fileSizeBytes`, `mimeType`, `pageCount` | Document display, search, quota tracking, type validation. | PostgreSQL `documents` table | Retained until document deleted or account erased. | Not shared externally. | Core Product Functionality |
| **Extracted PDF Text** | YES | `DocumentChunk.content`<br>`pdf-intelligence.service.ts` | Powering semantic search, grounded RAG Q&A, AI summaries, and translations. | PostgreSQL `document_chunks` table | Deleted when parent document is deleted (`onDelete: Cascade`). | Sent to Gemini/OpenAI if user requests AI operations. | Required for AI Features |
| **OCR Results** | YES | `DocumentChunk.content` (`isOcr: true`)<br>`intelligent_ocr_engine.dart` | Text recognition on scanned pages. Local OCR uses ML Kit on-device; backend OCR uses Tesseract. | Local device or PostgreSQL `document_chunks` | Retained with document chunks. | Sent to LLM only if user requests AI operations on OCR text. | Functional |
| **Translation Content** | YES | `pdf-intelligence.service.ts`<br>`AiMessage.content` | Translating document text between 15 supported languages. | Transient in memory during stream, stored if saved to document. | Retained if saved as new translated PDF document. | Sent in 4000-character chunks to Gemini/OpenAI/Ollama. | Feature-Specific |
| **AI Prompts & Responses**| YES | `AiConversation`<br>`AiMessage`<br>`AssistantMessage` | Storing chat history, grounded answers, page citations, token metrics. | PostgreSQL `ai_conversations`, `ai_messages` | Retained until user deletes conversation or account. | Prompts sent to LLM API; responses received from LLM API. | Feature-Specific |
| **Payment IDs & Orders** | YES | `Payment.orderId`, `paymentId`<br>`SubscriptionTransaction` | Processing subscription upgrades, billing history, payment reconciliation. | PostgreSQL `payments`, `subscription_transactions` | Deleted upon account deletion (regulatory conflict identified). | Razorpay API & Webhook. | Mandatory for Billing |
| **Card / UPI Credentials**| NO | `razorpay_flutter` SDK | Processing payments securely via RBI/PCI-DSS Level 1 compliant gateway. | Directly on Razorpay hosted servers. | Zero persistence on JM Doxs infrastructure. | Handled entirely by Razorpay. | Zero Risk (Not Collected) |
| **Subscription Records** | YES | `User.storagePlan`, `subscriptionStatus`, `subscriptionExpiresAt` | Feature gating, cloud storage quota enforcement (5 GB Pro). | PostgreSQL `users` table | Retained with user profile. | Synchronized with Razorpay webhooks. | Mandatory for Billing |
| **Support Requests** | NO | Schema: None | In-app support ticketing system is not implemented. | N/A | N/A | Not Collected | N/A |
| **Crash & Diagnostics** | NO | Schema: None<br>Pubspec: None | No remote crash reporting SDK is integrated. Console logs only. | Local device console / Server terminal stdout | Ephemeral (log buffers). | Never transmitted externally. | N/A |
| **Security Audit Logs** | YES | `SignatureAuditLog`<br>`signature.service.ts` | Compliance with Information Technology Act / eIDAS for electronic signatures. | PostgreSQL `signature_audit_logs` | Linked to signature record; retained with document. | Disclosed to document signers on completion certificate. | Legal Compliance |

---

## TASK 2 – GEMINI AND AI DATA PROCESSING

### 1. Architectural Architecture & Provider Chains
JM Doxs implements a hybrid AI pipeline supporting three distinct runtime configurations:
1. **Google Gemini API (`gemini-1.5-flash`):** Activated when `GEMINI_API_KEY` is present and `AI_PROVIDER=gemini` (or `auto`).
2. **OpenAI API (`gpt-4o-mini` & `text-embedding-3-small`):** Activated when `OPENAI_API_KEY` is present and `AI_PROVIDER=openai`.
3. **Local / Private Ollama (`qwen2.5:1.5b` & `all-minilm`):** Activated when `AI_PROVIDER=ollama` pointing to internal endpoint `http://localhost:11434`.
4. **Offline Deterministic Fallback:** `LocalSemanticEmbeddingProvider` (deterministic 384-dimension n-gram and token hashing) and rule-based extractive summaries.

```
+---------------------------------------------------------------------------------------------+
|                                    AI PROCESSING TOPOLOGY                                   |
+---------------------------------------------------------------------------------------------+

 [Flutter Mobile Client]
         |
         | (1) User JWT + Document ID + Prompt
         v
 [Express Backend API (/api/pdf/ai/* & /api/ai/*)]
         |
         +---------------------------------------+
         |                                       |
         | (2) Binary PDF Buffer                 | (3) Extracted Text Chunks
         v                                       v
 [FastAPI AI Microservice (:8000)]       [AiProviderManager (ai-provider.ts)]
         |                                       |
         +-------------------+                   +------------------+------------------+
         |                   |                   |                  |                  |
         v                   v                   v                  v                  v
  [Local Hashing]    [Ollama (Local)]     [Google Gemini]    [OpenAI API]       [Local Ollama]
  (Zero Network)     (Zero Network)     (External Cloud)   (External Cloud)    (Zero Network)
```

### 2. Detailed Transmission Verification
- **Are full raw PDF binaries transmitted to external AI APIs?**
  **NO.** Full raw PDF binaries are sent *only* over the internal loopback interface (`http://127.0.0.1:8000/ingest`) to the dedicated Python microservice. The external Google Gemini and OpenAI APIs **never** receive raw binary PDF files.
- **Is extracted text transmitted to external AI APIs?**
  **YES.** 
  - In `pdf-intelligence.service.ts` (`generateSummary`), up to **14,000 characters** of extracted document text are passed directly in the prompt body: `const userPrompt = \`${modeInstruction}\n\nDOCUMENT TEXT:\n${truncatedText}\``.
  - In `pdf-intelligence.service.ts` (`generateTranslation`), document text is partitioned into **4,000-character segments** and transmitted sequentially to the active provider.
  - In `pdf-intelligence.service.ts` (`generateQuestions`), up to **24,000 characters** of extracted text are passed to the active LLM.
  - In `rag.py` / `ai.service.ts`, retrieved semantic chunks (up to 5 chunks, ~3,000 tokens) are combined into the system context and sent to the LLM.
- **Are user identifiers or document titles transmitted to external AI APIs?**
  **NO.** Inspection of `AiProviderManager.callGemini()` and `AiProviderManager.callOpenAi()` confirms that prompts contain purely document text and system instructions. User names, user emails, and internal user UUIDs are strictly stripped and **never** included in API payloads to Google or OpenAI.
- **Are prompts and responses stored?**
  **YES.** For conversational AI features, prompts and responses are persisted in the PostgreSQL database within `ai_conversations` and `ai_messages` tables, linked to the `userId`. For stateless tools (quick summary, instant translation, question generator), results are streamed back to the client and only stored if the user explicitly saves or creates an annotated document.
- **Third-Party Provider Data Retention & Privacy Terms:**
  - **Google Gemini API (`generativelanguage.googleapis.com`):** Under the standard Google AI Studio / Gemini Developer Terms of Service, prompts and responses may be logged and reviewed by human reviewers for product improvement unless deployed through an enterprise Google Cloud Vertex AI service account with zero-data-logging agreements.
  - **OpenAI API (`api.openai.com`):** Business data submitted via the OpenAI API is **not** used to train OpenAI models by default, but is retained for up to 30 days for abuse monitoring before deletion.
  - **Ollama / Local Microservice:** Zero external network transmission. Fully private and GDPR/DPDP compliant.

---

## TASK 3 – AWS S3 AND LOCAL VAULT ARCHITECTURE

### 1. Amazon S3 Cloud Storage Configuration
- **Access Control & Bucket Policy:** S3 integration is managed by `S3Service` (`@aws-sdk/client-s3`). The bucket is private-by-design. No public read, write, or list permissions exist.
- **Encryption at Rest:** Every uploaded object is encrypted using server-side 256-bit Advanced Encryption Standard (`ServerSideEncryption: "AES256"`).
- **Object Key Partitioning:** Keys are strictly namespaced by user ID:
  $$\text{Key} = \text{documents/}\{userId\}/\{storageKey\}\{.ext\}$$
  Cross-user directory traversal is prevented by strict path formatting and database ownership validation prior to issuing S3 operations.
- **Presigned URLs:** Downloads are issued using AWS S3 Presigned URLs (`generatePresignedDownloadUrl`) with a default Time-To-Live (TTL) of **900 seconds (15 minutes)**. The presigned URL sets `ResponseContentDisposition: attachment; filename="{sanitizedFileName}"` with strict newline, carriage-return, and quote character stripping.
- **Tier Isolation:**
  - **Free Tier:** Restricted strictly to device-local storage. The backend rejects cloud upload attempts with `403 Forbidden` (`Cloud Vault is available with a subscription`).
  - **Pro / Paid Tier:** Granted 5 GB cloud storage quota (`storageQuotaBytes = 5368709120`). Enforced server-side in `document.service.ts` before S3 ingestion.

### 2. Local Vault Architecture
- **Location:** On Android and iOS, Local Vault documents reside in the application's sandboxed data directory:
  $$\text{Path} = \text{getApplicationDocumentsDirectory}() / \text{vault\_documents}$$
- **OS Sandboxing:** Android and iOS enforce strict kernel-level sandbox boundaries (UID-based isolation on Android, application sandbox containers on iOS). Other apps installed on the device cannot read or enumerate files in this directory.
- **Biometric Authentication:** Protected by `BiometricService` wrapping `local_auth`. Biometric challenges (fingerprint, Face ID) execute entirely on-device via Android BiometricPrompt / iOS LocalAuthentication framework. **Zero biometric data (fingerprint vectors or facial images) ever reaches application code, backend servers, or external services.**
- **Temporary Files & Intermediate Artifacts:** Conversion and compression operations generate transient files in `${tempDir}/vertex_docs_*`. A thorough inspection confirmed that `LocalPdfService` and `PdfToolsService` invoke `file.delete()` in `finally` blocks upon task completion or failure.

---

## TASK 4 – RAZORPAY AND PAYMENT DATA FLOW

### 1. Data Flow Architecture
JM Doxs integrates Razorpay for processing subscription payments for Cloud Vault and Premium PDF tools.

```
+---------------------------------------------------------------------------------------+
|                                  PAYMENT DATA FLOW                                    |
+---------------------------------------------------------------------------------------+

  [Flutter Client] 
         |
         | (1) POST /api/payments/create-order { planId: "PRO_MONTHLY" }
         v
  [Express Backend (PaymentService)]
         |
         | (2) Calculates price strictly server-side (SUBSCRIPTION_PLANS)
         | (3) Calls Razorpay Orders API:
         |     - amount: 49900 (paise)
         |     - currency: "INR"
         |     - notes: { userId, email, planId, planName }
         v
  [Razorpay Servers]
         |
         | (4) Returns { orderId: "order_xyz123" }
         v
  [Express Backend]
         |
         | (5) Saves PENDING record in `payments` & `subscription_transactions`
         | (6) Returns orderId and keyId (public key) to client
         v
  [Flutter Client (Razorpay Flutter SDK)]
         |
         | (7) Opens native Razorpay checkout UI
         |     [User enters Card / UPI / Netbanking directly into Razorpay]
         v
  [Razorpay Hosted Gateway]
         |
         +----------------------------------+
         | (8) Client Callback              | (9) Server Webhook (Async)
         v                                  v
  [Flutter Client]                  [Express Backend (/api/payments/webhook)]
         |                                  |
         | (10) POST /verify                | (11) HMAC-SHA256 signature verification
         v                                  | (12) Idempotent transaction capture
  [Express Backend] <-----------------------+
         |
         | (13) Validates HMAC-SHA256 signature, order ownership, amount & currency
         | (14) Activates 5 GB Cloud Vault subscription in PostgreSQL
```

### 2. Personal Data Shared with Razorpay
- **Transmitted to Razorpay:** User's email address (`user.email`), user ID (`user.id`), subscription plan ID, and plan name.
- **Stored in JM Doxs Database:**
  - `Payment`: `id`, `userId`, `orderId`, `paymentId`, `signature`, `amount`, `currency`, `status`, `notes`.
  - `SubscriptionTransaction`: `id`, `userId`, `planId`, `planName`, `billingCycle`, `amount`, `currency`, `status`, `orderId`.
- **Cardholder & Banking Data Protection:**
  - **Zero Cardholder Data Stored:** Credit/debit card numbers, CVVs, card expiry dates, bank account numbers, netbanking passwords, and UPI PINs are **never** received, processed, or stored by JM Doxs servers.
  - All sensitive financial payment instruments are entered directly into Razorpay's PCI-DSS Level 1 compliant checkout interface.

---

## TASK 5 – ANALYTICS, TRACKING, AND THIRD-PARTY SCRUTINY

An exhaustive sweep was conducted across all files, configuration manifests, build scripts, and dependencies.

### Detailed Findings

| Scrutiny Angle | Finding / Dependency | Evidence Status | Impact Assessment |
| :--- | :--- | :---: | :--- |
| **Advertising SDKs** | None found (`admob`, `facebook_audience_network`, `unity_ads` absent). | **CONFIRMED ABSENT** | Zero commercial ad profiling or device tracking. |
| **Product Analytics** | None found (`firebase_analytics`, `mixpanel`, `amplitude`, `segment` absent). | **CONFIRMED ABSENT** | Zero user behavioral telemetry transmitted. |
| **Crash Reporting** | None found (`firebase_crashlytics`, `sentry_flutter` absent). | **CONFIRMED ABSENT** | Zero stack traces or memory dumps sent to third parties. |
| **WebViews** | Zero `WebView` or `InAppWebView` instances in `mobile/lib/`. | **CONFIRMED ABSENT** | No hidden cookie jars or cross-site tracking vectors. |
| **External Fonts** | Zero `google_fonts` network requests. App uses local Material Design fonts. | **CONFIRMED ABSENT** | Google Fonts IP-harvesting risk eliminated. |
| **Remote Images** | `cached_network_image` in `pubspec.yaml`. Used strictly for `user.avatarUrl` if configured. | **CONFIRMED LOW** | Minimal; only downloads user-specified avatar if hosted remotely. |
| **Device Info SDK** | `device_info_plus: ^13.3.0` present in `pubspec.yaml`. | **CONFIRMED INACTIVE** | `DeviceMetadataUtils.getDeviceDescription()` is implemented but never invoked in application logic. |
| **CocoaPods Analytics** | Explicitly disabled in `mobile/ios/Podfile` (`# CocoaPods analytics sends network stats...`). | **CONFIRMED DISABLED** | Build-time telemetry suppressed. |
| **UI Icon Names** | References to `Icons.analytics_rounded` and `Icons.analytics_outlined` found in 3 files. | **CONFIRMED BENIGN** | Static visual Material Design icons representing document metrics (page count, size). Zero telemetry code. |

---

## TASK 6 – DATA RETENTION AND DELETION PROCEDURES

### 1. Account Deletion Lifecycle (`DELETE /api/profile`)
When a user deletes their account:
1. **Document File Cleanup:** The system queries all `Document` records owned by `userId`.
   - Local files in `./uploads/documents/${userId}/*` are deleted with path-traversal safeguards (`resolvedPath.startsWith(userStorageDir)`).
   - The user directory is recursively removed (`fs.promises.rm(userStorageDir, { recursive: true, force: true })`).
   - S3 objects in `documents/${userId}/*` are deleted via `S3Service.deleteObject(s3Key)`.
2. **Database Cascade Deletion:** Invokes `prisma.user.delete({ where: { id: userId } })`. Under Prisma schema cascade rules:
   - `Document` and `DocumentChunk` records $\rightarrow$ Deleted.
   - `AiConversation` and `AiMessage` records $\rightarrow$ Deleted.
   - `RefreshToken` and `PasswordResetToken` records $\rightarrow$ Deleted.
   - `SignatureRequest`, `SignatureRecipient`, `SignatureAuditLog` records $\rightarrow$ Deleted.
   - `Payment` and `SubscriptionTransaction` records $\rightarrow$ Deleted.

### 2. Compliance Conflict: Payment Record Deletion
> [!WARNING]
> **STATUTORY CONFLICT (FINDING PRIV-01):**
> Under Indian GST regulations (CGST Act Section 36) and the Companies Act 2013 (Section 128), electronic transaction and invoicing records must be retained for a minimum of **8 years (72 months)**. Similarly, GDPR Article 17(3)(b) explicitly overrides the "Right to Erasure" where retention is required for compliance with a legal obligation.
>
> In JM Doxs, `SubscriptionTransaction` and `Payment` models specify `onDelete: Cascade`. Deleting a user immediately purges all payment records, destroying financial audit trails.

---

## TASK 7 – USER RIGHTS AND CONSENT AUDIT

Evaluation against the Digital Personal Data Protection Act (DPDPA 2023 - India) and the General Data Protection Regulation (GDPR - EU).

| User Right | Status in JM Doxs | Technical Reality / Evidence | Compliance Gap |
| :--- | :---: | :--- | :--- |
| **Notice & Consent** | **MISSING** | `RegisterScreen` collects Name, Email, Password without presenting Terms of Service, Privacy Notice, or Consent Checkbox. Database `User` table lacks consent timestamp fields (`consentGivenAt`, `policyVersion`). | **CRITICAL** |
| **Right to Access** | **PARTIAL** | Users can view their profile (`GET /api/profile`), active sessions (`GET /api/auth/sessions`), documents (`GET /api/documents`), and billing history (`GET /api/payments/history`). | Low (UI accessible, but lacks unified data download) |
| **Right to Correction** | **SUPPORTED** | Users can update full name, preferences, and avatar (`PUT /api/profile`). Password can be changed via reset flow. | Fully Compliant |
| **Right to Erasure** | **SUPPORTED** | Full self-service deletion available in app (`AccountSettingsScreen` $\rightarrow$ `deleteAccountAndVault`) calling `DELETE /api/profile`. Unlinks S3 and disk files. | Fully Compliant |
| **Right to Data Portability** | **PARTIAL** | Documents can be downloaded individually. However, there is no single-click export function to package all user data (conversations, signatures, metadata) into a ZIP/JSON archive. | Medium |
| **Grievance Redressal** | **MISSING** | No designated Data Protection Officer (DPO) or grievance redressal contact email is surfaced in the mobile interface. | High |

---

## TASK 8 – DATA FLOW ARCHITECTURAL DIAGRAMS

### Diagram 1: User Registration & Authentication
```mermaid
sequenceDiagram
    autonumber
    actor User as User Mobile Client
    participant AuthScreen as RegisterScreen
    participant Backend as Express Auth Controller
    participant DB as PostgreSQL (Prisma)
    participant SecStore as Secure Storage (Keystore)

    User->>AuthScreen: Enters Name, Email, Password
    Note over AuthScreen: Missing: Terms & Privacy Consent Checkbox
    AuthScreen->>Backend: POST /api/auth/register { email, password, fullName }
    Backend->>Backend: Validate email regex & password complexity
    Backend->>Backend: Hash password with bcrypt (salt 12)
    Backend->>DB: INSERT INTO users (email, passwordHash, fullName)
    DB-->>Backend: Created User { id, email, role: "USER" }
    Backend->>Backend: Generate JWT Access Token (15m) & Refresh Token (7d)
    Backend->>DB: INSERT INTO refresh_tokens (tokenHash, userId, ipAddress)
    Backend-->>AuthScreen: HTTP 201 { user, accessToken, refreshToken }
    AuthScreen->>SecStore: Save accessToken & refreshToken in Android Keystore / iOS Keychain
    AuthScreen-->>User: Navigate to Dashboard Screen
```

### Diagram 2: PDF Upload & Storage Segregation (Local Vault vs Cloud Vault)
```mermaid
sequenceDiagram
    autonumber
    actor User as User Mobile Client
    participant UploadUI as UploadDocumentScreen
    participant LocalVault as Local Vault (App Sandbox)
    participant Backend as Express Document Controller
    participant S3 as Amazon S3 (ap-south-1)
    participant DB as PostgreSQL (Prisma)

    User->>UploadUI: Selects PDF file from Device Storage
    UploadUI->>UploadUI: User selects target: [Local Vault] or [Cloud Vault]
    
    alt Target = Local Vault (Free or Pro)
        UploadUI->>LocalVault: Copy file to ${appDir}/vault_documents/${fileName}
        LocalVault-->>UploadUI: File saved locally (0 KB cloud quota used)
        UploadUI-->>User: "Document saved to encrypted Local Vault!"
    else Target = Cloud Vault (Pro Plan Only)
        UploadUI->>Backend: POST /api/documents/upload (multipart formData + JWT)
        Backend->>DB: Check User subscription & storageQuotaBytes
        alt User is Free Tier or Exceeded Quota
            Backend-->>UploadUI: HTTP 403 Forbidden ("Cloud Vault requires subscription")
            UploadUI-->>User: Show Upgrade Prompt
        else User has Active Subscription
            Backend->>S3: PutObjectCommand (AES-256, documents/{userId}/{key}.pdf)
            S3-->>Backend: S3 Upload Confirmed
            Backend->>DB: INSERT INTO documents (userId, title, storagePath, sizeBytes)
            Backend->>DB: UPDATE users SET storageUsedBytes = storageUsedBytes + size
            Backend-->>UploadUI: HTTP 201 Document Created
            UploadUI-->>User: "Document secured in Cloud Vault!"
        end
    end
```

### Diagram 3: AI Document Processing & Grounded Q&A
```mermaid
sequenceDiagram
    autonumber
    actor User as User Mobile Client
    participant ChatUI as AiChatScreen
    participant Backend as Express AiService
    participant PyMicro as FastAPI Microservice (:8000)
    participant ExtLLM as External LLM (Gemini / OpenAI)
    participant DB as PostgreSQL (Prisma)

    User->>ChatUI: Submits question: "What are the payment terms?"
    ChatUI->>Backend: POST /api/ai/conversations/{id}/messages { content }
    Backend->>DB: INSERT INTO ai_messages (sender: "USER", content)
    Backend->>DB: SELECT * FROM document_chunks WHERE documentId = docId
    
    alt Chunks Missing (Auto-Ingestion)
        Backend->>PyMicro: POST /ingest (PDF Buffer)
        PyMicro->>PyMicro: Extract text pages & compute chunk boundaries
        PyMicro->>PyMicro: Compute embeddings (Local or Ollama/OpenAI)
        PyMicro-->>Backend: Return semantic chunks
        Backend->>DB: INSERT INTO document_chunks (chunkIndex, content, embeddingJson)
    end

    Backend->>PyMicro: POST /rag/query { question, chunks }
    PyMicro->>PyMicro: Vector dot-product retrieval (Top-5 chunks)
    
    alt AI_PROVIDER == "gemini" or "openai"
        PyMicro->>ExtLLM: POST /chat/completions (System prompt + Excerpts + Question)
        Note over ExtLLM: Text excerpts transmitted to Google/OpenAI cloud!
        ExtLLM-->>PyMicro: Streamed completion text
    else AI_PROVIDER == "ollama" or "local"
        PyMicro->>PyMicro: Local LLM generation / Deterministic extraction (Zero network)
    end

    PyMicro-->>Backend: Return { answer, citations, tokensUsed }
    Backend->>DB: INSERT INTO ai_messages (sender: "ASSISTANT", answer, citations)
    Backend-->>ChatUI: HTTP 200 { answer, citations }
    ChatUI-->>User: Render formatted answer with [Page X] citation badges
```

### Diagram 4: Razorpay Payment Processing
```mermaid
sequenceDiagram
    autonumber
    actor User as User Mobile Client
    participant SubUI as UpgradeToProScreen
    participant Backend as Express Payment Controller
    participant RZP as Razorpay Payment Gateway
    participant DB as PostgreSQL (Prisma)

    User->>SubUI: Selects "Pro Yearly - ₹4,999/year"
    SubUI->>Backend: POST /api/payments/create-order { planId: "PRO_YEARLY" }
    Backend->>Backend: Look up plan price (499900 paise)
    Backend->>RZP: POST /v1/orders { amount: 499900, currency: "INR", notes: { userId, email } }
    RZP-->>Backend: Return { orderId: "order_K8s9xL2" }
    Backend->>DB: INSERT INTO payments (orderId, amount, status: "PENDING")
    Backend-->>SubUI: HTTP 200 { orderId, keyId: "rzp_live_***", amount: 499900 }
    SubUI->>RZP: Open Razorpay Native Checkout Sheet
    Note over SubUI,RZP: User inputs Card / UPI / Netbanking directly in Razorpay SDK
    RZP-->>SubUI: Payment Succeeded { razorpay_payment_id, razorpay_signature }
    SubUI->>Backend: POST /api/payments/verify { orderId, paymentId, signature }
    Backend->>Backend: Compute HMAC-SHA256(orderId + "|" + paymentId, KEY_SECRET)
    Backend->>Backend: Verify signature match & order ownership
    Backend->>DB: UPDATE payments SET status = "CAPTURED", paymentId = paymentId
    Backend->>DB: UPDATE users SET storagePlan = "PRO_YEARLY", storageQuotaBytes = 5GB, subscriptionStatus = "ACTIVE"
    Backend-->>SubUI: HTTP 200 { success: true, subscription: { status: "ACTIVE" } }
    SubUI-->>User: Display Success Dialog & Unlock Cloud Vault
```

### Diagram 5: User Account Deletion & Permanent Erasure
```mermaid
sequenceDiagram
    autonumber
    actor User as User Mobile Client
    participant Settings as AccountSettingsScreen
    participant Backend as Express Profile Controller
    participant S3 as Amazon S3 (ap-south-1)
    participant Disk as Local File Storage
    participant DB as PostgreSQL (Prisma)

    User->>Settings: Clicks "Delete Account & Vault Data"
    Settings->>User: Displays irreversible erasure warning dialog
    User->>Settings: Confirms deletion
    Settings->>Backend: DELETE /api/profile (Authenticated with JWT)
    Backend->>DB: Query all documents where userId = userId
    loop For Each Document
        alt Storage is S3
            Backend->>Backend: Verify s3Key starts with "users/{userId}/"
            Backend->>S3: DeleteObjectCommand(s3Key)
        else Storage is Local Disk
            Backend->>Backend: Verify resolvedPath starts with userStorageDir
            Backend->>Disk: fs.promises.unlink(filePath)
        end
    end
    Backend->>Disk: fs.promises.rm(userStorageDir, recursive: true)
    Backend->>DB: DELETE FROM users WHERE id = userId
    Note over DB: Cascade deletes linked documents, chunks, tokens, and payments
    Backend-->>Settings: HTTP 200 { message: "Account and associated data deleted permanently" }
    Settings->>Settings: Clear local secure storage & SharedPreferences
    Settings-->>User: Navigate to Onboarding / Login Screen
```

---

## TASK 9 – AUDIT FINDINGS AND CLASSIFICATION

All findings are classified according to severity and verifiable evidence status:

### Summary Matrix
- **CRITICAL:** 1 Finding
- **HIGH:** 2 Findings
- **MEDIUM:** 2 Findings
- **LOW:** 2 Findings
- **INFORMATIONAL:** 2 Findings

---

### [PRIV-01] [CRITICAL] Absence of Terms of Service and Privacy Policy Consent at User Registration
- **Category:** Regulatory Compliance / Consent Law (GDPR Art. 6 & 7; DPDPA 2023 Sec. 6).
- **Evidence Status:** **CONFIRMED** (`mobile/lib/features/auth/screens/register_screen.dart` lines 174–275).
- **Description:** The registration form collects the user's Full Name, Email Address, and Password, and creates an active account without presenting a Privacy Policy, Terms of Service, or requiring affirmative consent. Furthermore, the `User` database model possesses no audit fields (`consentTimestamp`, `policyVersion`, `termsAccepted`) to substantiate valid consent.
- **Risk:** Failure to obtain unambiguous consent prior to processing personal data constitutes a direct violation of global privacy laws, exposing the application to regulatory enforcement and rejection during Google Play Store review.
- **Actionable Remediation Required:**
  1. Add an explicit consent checkbox and hyperlinked disclaimers on `RegisterScreen`: *"By creating an account, you agree to our Terms of Service and Privacy Policy."*
  2. Add `termsAcceptedAt: DateTime` and `privacyPolicyVersion: String` to the Prisma `User` model.
  3. Validate consent server-side in `auth.schema.ts` and `auth.service.ts`.

---

### [PRIV-02] [HIGH] Document Text Transmitted to External Cloud AI Providers Without Granular Warning
- **Category:** Confidentiality & Third-Party Data Transmission.
- **Evidence Status:** **CONFIRMED** (`backend/src/services/pdf-intelligence.service.ts` lines 314–321, 514–542, 863–866; `backend/src/lib/ai-provider.ts` lines 198–240).
- **Description:** When the backend is configured with `AI_PROVIDER=gemini` or `AI_PROVIDER=openai`, extracted text from uploaded documents (up to 24,000 characters) is transmitted to Google Gemini or OpenAI endpoints. The mobile client does not surface a clear indicator informing the user that document content will leave the device and be processed by third-party cloud AI servers.
- **Risk:** Users processing sensitive, proprietary, or medical documents may inadvertently transmit confidential data to external AI model APIs without informed consent.
- **Actionable Remediation Required:**
  1. Add an in-app "AI Cloud Processing Notice" dialog before executing cloud summarization, translation, or Q&A.
  2. Provide a user preference toggle: *"Use Offline AI Only (Ollama/Local)"* vs *"Enable Cloud AI (Gemini/OpenAI)"*.
  3. Formally disclose Google Gemini and OpenAI as sub-processors in the Privacy Policy.

---

### [PRIV-03] [HIGH] Account Deletion Purges Payment Audit Records Required by Tax and Corporate Laws
- **Category:** Financial Record Retention / Legal Compliance (CGST Act Sec. 36; Companies Act Sec. 128; GDPR Art. 17(3)(b)).
- **Evidence Status:** **CONFIRMED** (`backend/prisma/schema.prisma` lines 115, 139; `backend/src/services/profile.service.ts` lines 201–205).
- **Description:** `SubscriptionTransaction` and `Payment` database models define `@relation(..., onDelete: Cascade)`. When a user requests account deletion (`DELETE /api/profile`), all payment transactions are permanently wiped from the database.
- **Risk:** Tax authorities and corporate auditors require financial records to be retained for 7 to 8 years. Permanent deletion creates legal non-compliance during statutory audits and dispute resolution.
- **Actionable Remediation Required:**
  1. Modify `schema.prisma` to set `onDelete: SetNull` or soft-delete on `userId` in `Payment` and `SubscriptionTransaction` records.
  2. Anonymize user identifiers (replace `userId` with an anonymized reference) while retaining invoice amounts, timestamps, currencies, and Razorpay order/payment IDs.

---

### [PRIV-04] [MEDIUM] Absence of Unified "Export My Data" (Data Portability) Mechanism
- **Category:** User Rights (GDPR Art. 20; DPDPA 2023 Sec. 11).
- **Evidence Status:** **CONFIRMED** (`backend/src/routes/profile.routes.ts`, `backend/src/controllers/profile.controller.ts`).
- **Description:** While users can download their uploaded PDF documents individually, there is no automated endpoint or UI action permitting users to download a complete, machine-readable export of their profile data, AI conversation histories, signature audit logs, and account transactions.
- **Risk:** Non-compliance with statutory data portability requests within mandated timeframes (typically 30 days).
- **Actionable Remediation Required:**
  1. Implement `GET /api/profile/export` that packages user metadata, chat logs, and signature histories into a downloadable JSON/ZIP archive.
  2. Provide a "Download My Data" button in `AccountSettingsScreen`.

---

### [PRIV-05] [MEDIUM] Missing Grievance Redressal and Data Protection Officer Contact in Mobile UI
- **Category:** Regulatory Transparency (DPDPA 2023 Sec. 8(10); IT Rules 2021).
- **Evidence Status:** **CONFIRMED** (`mobile/lib/features/profile/screens/account_settings_screen.dart`).
- **Description:** The mobile application lacks a dedicated "Privacy & Legal" screen displaying the company's designated Data Protection Officer (DPO) or grievance redressal email contact.
- **Risk:** Mandatory requirement under Indian Digital Personal Data Protection Act 2023 and Information Technology Rules.
- **Actionable Remediation Required:**
  1. Add a "Legal & Privacy" section in `AccountSettingsScreen` linking to Privacy Policy, Terms of Service, and a Grievance Contact form/email.

---

### [PRIV-06] [LOW] Active Session Device Metadata Defaults to Generic String
- **Category:** Telemetry & User Awareness.
- **Evidence Status:** **CONFIRMED** (`mobile/lib/core/utils/device_metadata_utils.dart`; `backend/src/services/auth.service.ts` line 125).
- **Description:** `DeviceMetadataUtils.getDeviceDescription()` is implemented in Dart to gather friendly device names (`"Google Pixel 8 (Android 14)"`) for session management, but the authentication payload currently defaults to `"Mobile App"` instead of sending the device string.
- **Risk:** Users inspecting active sessions in `ActiveSessionsScreen` cannot distinguish between multiple mobile devices logging into their account.
- **Actionable Remediation Required:**
  1. Wire `DeviceMetadataUtils.getDeviceDescription()` into the login and registration request payloads so users can accurately audit their active sessions.

---

### [PRIV-07] [LOW] Inactive Package Dependencies in `pubspec.yaml`
- **Category:** Dependency Hygiene.
- **Evidence Status:** **CONFIRMED** (`mobile/pubspec.yaml` lines 40, 41, 46).
- **Description:** `device_info_plus`, `package_info_plus`, and `mobile_scanner` are declared in `pubspec.yaml`. While none of them transmit data externally, unused dependencies expand attack surfaces and build artifacts.
- **Risk:** Unnecessary maintenance overhead; false-positive triggers during static security scans.
- **Actionable Remediation Required:**
  1. Document active utility usage or prune unused packages during scheduled maintenance.

---

### [PRIV-08] [INFORMATIONAL] Zero Third-Party Advertising and Tracking SDKs Confirmed
- **Category:** Privacy-Preserving Architecture.
- **Evidence Status:** **CONFIRMED** (Exhaustive static audit of `mobile/lib/`, `pubspec.yaml`, `AndroidManifest.xml`).
- **Description:** JM Doxs does not integrate any third-party advertising SDKs, behavioral analytics trackers, social media SDKs, or background telemetric beacons.
- **Assessment:** Commendable privacy posture. This significantly simplifies legal compliance and reduces exposure under GDPR and COPPA.

---

### [PRIV-09] [INFORMATIONAL] Robust On-Device Processing & Ephemeral Cleanup Confirmed
- **Category:** Privacy-by-Design.
- **Evidence Status:** **CONFIRMED** (`LocalPdfService`, `intelligent_ocr_engine.dart`, `s3.service.ts`).
- **Description:** Standard PDF utilities (merge, split, crop, deskew, compress, watermark, page reorder, on-device OCR) operate completely offline inside the client sandbox without transmitting document bytes over the network. Temporary processing files are deterministically cleaned up.
- **Assessment:** Strong privacy-by-design architecture meeting the highest standards of data minimization.

---

## CONCLUSION AND TRANSITION TO PHASE 3

Phase 2 data privacy and third-party data flow audit is **100% COMPLETE**. 

All personal data categories, third-party data flows, storage partitioning, AI transmission channels, and legal compliance gaps have been rigorously documented and grounded in the actual codebase.

### Strict Scope Boundary Compliance
- **Zero code changes** were introduced during Phase 2.
- **Zero database modifications** were performed.
- **Zero external network requests** were initiated.
- **Zero Git pushes** were executed.
- The working branch `security/phase-1-critical-remediation` remains clean and ready.

**STATUS: STOPPED. Awaiting explicit user instruction and approval before proceeding to Phase 3 (Legal Policies, Consent Framework & Privacy Notice Implementation).**
