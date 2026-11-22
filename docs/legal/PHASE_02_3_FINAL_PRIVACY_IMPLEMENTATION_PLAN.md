# JM DOXS – PHASE 2.3: FINAL PRIVACY IMPLEMENTATION PLAN

**Project:** JM Doxs – Vertex Docs Mobile  
**Canonical Repository:** `https://github.com/Aswin9342373834/Vertex-Docs-Mobile-App-Development`  
**Active Working Branch:** `security/phase-1-critical-remediation`  
**Stage:** Phase 2.3 – Final Architectural Blueprint & Implementation Specification  
**Execution Mode:** Strictly Read-Only (Zero Code Edits, Zero DB Writes, Zero Migrations, Zero Commits/Pushes)  
**Date:** November 22, 2026  

---

## 1. EXECUTIVE SUMMARY & ARCHITECTURAL FOUNDATION

This document establishes the definitive, production-grade technical and legal blueprint for resolving the seven privacy and data-protection findings identified in JM Doxs. It incorporates all mandatory corrections from Phase 2.1 and Phase 2.2, establishing an evidence-based, legally disciplined architecture that respects data minimization, separates notice from consent, ensures statutory financial record preservation without database locks, and enforces secure data portability.

### Foundational Principles Observed
1. **Unbundled Legal Basis (Notice $\ne$ Consent):** Contractual agreement (Terms of Service) is strictly separated from statutory notice acknowledgment (Privacy Notice) and optional processing consents (Cloud AI, marketing).
2. **Data Minimization:** Unnecessary telemetry and identifiers (such as default IP harvesting in consent audit logs) are eradicated.
3. **Statutory Financial Ledger Segregation:** Rather than applying fragile schema-level `SetNull` cascades, statutory accounting records are transitioned into an isolated, pseudonymized financial audit ledger, ensuring zero database integrity breakage and zero un-reusable account tombstones.
4. **No Placeholder Deception:** Legal screen scaffolding is created with strict staging gates and legal approval flags, guaranteeing that unreviewed placeholder legal copy can never be presented to production users.

---

## 2. SEPARATING LEGAL NOTICE FROM CONSENT (CORRECTION 1)

### 2.1. Distinct Legal Bases Under DPDPA 2023 and GDPR

| Legal Instrument / Interaction | Statutory Legal Basis | User Action | Obligation / Consequence |
| :--- | :--- | :--- | :--- |
| **Terms of Service (ToS)** | **Contractual Necessity** (Agreement between user and platform) | Mandatory Checkbox:  <br>`[x] I agree to the Terms of Service` | Necessary to provide the service. User cannot create an account without agreeing to platform rules and acceptable use. |
| **Privacy Notice Delivery** | **Statutory Transparency Obligation** (DPDPA 2023 Sec 5; GDPR Art 13) | Mandatory Acknowledgment Checkbox:  <br>`[x] I acknowledge that I have read the Privacy Notice` | Proof of notice delivery. Confirms the user was informed of processing practices, data fiduciary identity, user rights, and grievance contacts. **Does NOT constitute blanket consent for secondary processing.** |
| **Cloud AI Document Processing** | **Specific, Voluntary Consent** (DPDPA 2023 Sec 6; GDPR Art 6(1)(a)) | Optional In-App Toggle & Just-in-Time Prompt:  <br>`[ ] Consent to Cloud AI processing` | Freely given, specific, informed, and revocable consent to transmit extracted text excerpts to third-party cloud LLMs (Google Gemini / OpenAI). **Standard on-device PDF tools function 100% without this consent.** |
| **Marketing Communications** | **Specific, Voluntary Consent** (DPDPA 2023 Sec 6; e-Privacy) | Optional Checkbox:  <br>`[ ] Send me feature updates and announcements` | Optional opt-in. Unchecked by default. Revocable at any time without affecting service access. |

### 2.2. Auditable Consent Lifecycle & Withdrawal Mechanics

```mermaid
stateDiagram-v2
    [*] --> NoticeDelivered: User views Registration Screen
    NoticeDelivered --> TermsAgreed: User checks ToS Checkbox
    TermsAgreed --> NoticeAcknowledged: User checks Privacy Notice Checkbox
    NoticeAcknowledged --> AccountCreated: Submit Registration
    
    state "Consent Lifecycle (Cloud AI & Marketing)" as ConsentFlow {
        AccountCreated --> ConsentWithdrawn: Default (Cloud AI OFF)
        ConsentWithdrawn --> ConsentGranted: User opts-in via Settings / JIT Prompt
        ConsentGranted --> ConsentWithdrawn: User toggles OFF in Settings
    }
    
    ConsentGranted --> AuditLogged: Log event (action: GRANTED, version)
    ConsentWithdrawn --> AuditLogged: Log event (action: WITHDRAWN, version)
    AuditLogged --> [*]
```

1. **Granting Consent:** When a user opts in (either during registration or via an in-app just-in-time modal), a record is appended to `consent_audit_logs` with `status: GRANTED`, the active `policyVersion`, and timestamp.
2. **Withdrawing Consent:** Users can toggle off Cloud AI processing or marketing communications at any time in `AccountSettingsScreen`. This action:
   - Immediately sets `User.cloudAiConsent = false`.
   - Appends a new immutable row in `consent_audit_logs` with `status: WITHDRAWN`.
   - Immediately halts text transmission to Google Gemini and OpenAI endpoints for that user's sessions.

---

## 3. CONSENT AUDIT DATA MINIMIZATION (CORRECTION 2)

### 3.1. Field Minimization Analysis
The initial proposal to collect `ipAddress` and `userAgent` on every consent log entry violated the principle of data minimization (DPDPA Sec 6(1); GDPR Art 5(1)(c)).
- **Ordinary Consent Verification:** To prove that consent was freely given and informed, the platform only needs to verify **who** consented (`userId`), **what** was consented to (`consentType`), **under which terms** (`policyVersion`), and **when** (`createdAt`).
- **Elimination of Default IP Logging:** IP addresses are **excluded** from `ConsentAuditLog` by default. IP addresses will only be recorded where strict statutory necessity exists (e.g. `SignatureAuditLog` for non-repudiation of legally binding electronic contracts under the Information Technology Act 2000).

### 3.2. Retention and Deletion Rules for Consent Records
1. **Active Account Lifecycle:** Consent records remain stored for the duration of the active account relationship to substantiate lawful processing.
2. **Post-Account Deletion Retention:**
   - Under Section 6(7) of DPDPA 2023, the data fiduciary must cease processing personal data upon withdrawal of consent or account deletion.
   - However, to defend against potential statutory claims or regulatory inquiries regarding whether processing was lawful during the account's active existence, consent audit logs are retained for **3 years** following account deletion (aligning with the general limitation period under the Indian Limitation Act 1963 for civil actions).
   - Upon completion of the 3-year limitation window, consent logs are permanently purged by an automated background pruning worker.

---

## 4. COMPLETE FINANCIAL RECORD ANONYMIZATION REVIEW (CORRECTION 3)

An exhaustive, field-by-field audit was conducted across `Payment` and `SubscriptionTransaction` in `backend/prisma/schema.prisma`.

### 4.1. Comprehensive Field Categorization & Treatment Matrix

| Model | Field Name | Type | Privacy & Legal Classification | Statutory Retention Rationale | Lifecycle & Anonymization Action Upon Account Deletion |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `Payment` | `id` | UUID | Internal Primary Key | Relational integrity | Retained in isolated ledger. |
| `Payment` | `userId` | String | **Direct Personal Identifier** | Links transaction to user profile | **Scrubbed / Decoupled.** Replaced by surrogate key `anonymizedCustomerId`. |
| `Payment` | `orderId` | String | Gateway Order Reference | Proof of supply / Razorpay reconciliation | **Retained.** Required for GST and payment gateway audits. |
| `Payment` | `paymentId` | String | Gateway Payment ID | Proof of payment settlement | **Retained.** Required for statutory tax and banking audits. |
| `Payment` | `signature` | String | Cryptographic Callback Hash | Verifies transaction authenticity | **Retained.** Cryptographic hash contains zero plaintext PII. |
| `Payment` | `amount` | Int | **Invoice / Tax Financial Value** | Invoiced value of service (paise) | **Retained.** Mandatory under tax and corporate law. |
| `Payment` | `currency` | String | **Tax Currency Metric** | Currency of transaction ("INR") | **Retained.** Mandatory for tax accounting. |
| `Payment` | `status` | String | Transaction State | CAPTURED, REFUNDED, FAILED | **Retained.** Proof of tax liability / refund claim. |
| `Payment` | `planId` / `planName` | String | Service Category | Description of digital supply | **Retained.** Required on tax invoices. |
| `Payment` | `billingCycle` | String | Service Duration | MONTHLY / YEARLY supply period | **Retained.** Tax period reconciliation. |
| `Payment` | `paymentMethod` | String | Banking Channel | Card, UPI, Netbanking | **Retained.** Zero card numbers stored. |
| `Payment` | `receipt` | String | Internal Receipt ID | Invoice reference number | **Retained.** Audit trail continuity. |
| `Payment` | `errorMessage` | String | Diagnostic Note | Gateway error message | **Retained.** Chargeback defense. |
| `Payment` | `notes` | JSON | **Contains Direct PII** (`email`, `userId`, `name`) | Client notes passed during order creation | **MUST BE SCRUBBED.** All email and user IDs purged: set to `{ "scrubbed": true, "planId": "..." }`. |
| `Payment` | `createdAt` | DateTime | **Invoice Tax Date** | Date of taxable supply | **Retained.** Statutory invoice date. |
| `Payment` | `updatedAt` | DateTime | Operational Timestamp | Record update tracking | **Retained.** Audit trail. |
| `SubscriptionTransaction` | `id` | UUID | Internal Primary Key | Relational integrity | Retained in isolated ledger. |
| `SubscriptionTransaction` | `userId` | String | **Direct Personal Identifier** | Links subscription to user | **Scrubbed / Decoupled.** Replaced by surrogate key. |
| `SubscriptionTransaction` | `planId` / `planName` | String | Service Category | Digital subscription tier | **Retained.** |
| `SubscriptionTransaction` | `billingCycle` | String | Service Period | MONTHLY / YEARLY | **Retained.** |
| `SubscriptionTransaction` | `amount` / `currency` | Int/Str | **Invoice Financial Value** | Tax amount and currency | **Retained.** |
| `SubscriptionTransaction` | `status` | String | Transaction State | Entitlement state | **Retained.** |
| `SubscriptionTransaction` | `orderId` / `paymentId`| String | Gateway References | Gateway reconciliation | **Retained.** |
| `SubscriptionTransaction` | `paymentSignature` | String | Gateway Signature | Verification hash | **Retained.** |
| `SubscriptionTransaction` | `paymentProvider` | String | Provider Identifier | "RAZORPAY" | **Retained.** |
| `SubscriptionTransaction` | `notes` | String | Free-Text Field | Optional order metadata | **MUST BE SCRUBBED.** Purged of personal data. |
| `SubscriptionTransaction` | `createdAt` / `updatedAt` | DateTime | Statutory Timestamps | Tax period dates | **Retained.** |

### 4.2. Re-Identification Risk Assessment & Pseudonymization Truthfulness
- **Pseudonymization vs. True Anonymization:**  
  Even after direct PII (`email`, `fullName`, `userId`) is scrubbed from the application database, the Razorpay `paymentId` (`pay_***`) remains recorded. An authorized auditor possessing administrative access to the merchant's Razorpay Dashboard could look up the `paymentId` and view the payer's banking name or email.
- **Legal Characterization:**  
  Therefore, this report **does not claim** financial transaction records are irreversibly anonymous. They are **pseudonymized, decoupled financial records** preserved strictly to fulfill mandatory statutory legal obligations pursuant to GDPR Article 17(3)(b) and DPDPA 2023 Section 12.

### 4.3. Preventing Blocked Accounts & Re-Registration Conflicts
- **Failure Mode of Tombstone / Soft-Delete:**  
  If account deletion leaves a tombstoned `User` row in the database (`isDeleted = true`) holding the user's original `email`, any future attempt by that user to create a new account with that same email address fails with `409 Conflict ("Email already in use")`. This permanently blocks the user.
- **Remediation Architecture (Isolated Financial Ledger Archive):**
  1. The database relationship on `Payment` and `SubscriptionTransaction` is updated to allow archival decoupling.
  2. Upon account deletion:
     - Completed financial transactions are transferred into an isolated `ArchivedFinancialTransaction` ledger, or updated so that `userId = null` and `anonymizedCustomerId = sha256(userId + PEPPER)`.
     - Direct PII in `Payment.notes` and `SubscriptionTransaction.notes` is completely scrubbed.
     - The user's row in the `User` table is **completely and permanently deleted** (`prisma.user.delete`).
  3. **Outcome:** The user's email address is completely freed. If the user decides to re-register in the future, the registration succeeds seamlessly without collisions or residual data linkage.

---

## 5. CLOUD AI DATA FLOW & TRUTHFUL DISCLOSURES (CORRECTION 2)

```mermaid
sequenceDiagram
    autonumber
    actor User as User Mobile Client
    participant UI as Flutter Screen (Chat / Summarizer)
    participant JIT as Just-in-Time Disclosure Modal
    participant Backend as Express Backend API
    participant PyMicro as AI Microservice (:8000)
    participant ExtCloud as Public Cloud API (Gemini / OpenAI)
    participant Ollama as Self-Hosted Ollama Server

    User->>UI: Selects Document & Requests AI Summary / Chat
    
    alt User has NOT granted Cloud AI Consent
        UI->>JIT: Display Cloud AI Disclosure Modal
        Note over JIT: Discloses Google Gemini / OpenAI sub-processing.<br/>Explains standard PDF tools remain 100% on-device.
        
        alt User Clicks [Cancel]
            JIT-->>UI: Operation Aborted
            UI-->>User: Document remains untouched on device
        else User Clicks [Consent & Proceed]
            JIT->>Backend: PATCH /api/profile/consent { cloudAiConsent: true }
            Backend->>Backend: Log ConsentAuditLog (type: CLOUD_AI, status: GRANTED)
            JIT-->>UI: Consent Recorded
        end
    end

    UI->>Backend: POST /api/pdf/ai/* or /api/ai/* (JWT + Document)
    Backend->>PyMicro: Internal extraction & chunking
    
    alt AI_PROVIDER == "gemini" or "openai"
        PyMicro->>ExtCloud: POST extracted text chunks (TLS 1.3)
        Note over ExtCloud: Text processed by Google/OpenAI cloud API.<br/>No user ID, email, or filename transmitted.
        ExtCloud-->>PyMicro: Streamed completion text
    else AI_PROVIDER == "ollama"
        PyMicro->>Ollama: POST to self-hosted server (http://127.0.0.1:11434)
        Note over Ollama: Self-hosted backend server.<br/>Zero third-party cloud exposure.
        Ollama-->>PyMicro: Streamed completion text
    end

    PyMicro-->>Backend: Return generated answer & citations
    Backend-->>UI: Render response with grounded [Page X] badges
```

### Truthful UI Copy Replacement in `ai_chat_screen.dart`
- **Current Misleading Text (Line 568):**  
  `Text('• Never shared with third parties or public models')`
- **Approved Truthful Replacement:**  
  ```dart
  Text(
    '• Text excerpts processed via enterprise cloud AI APIs (Google Gemini / OpenAI) when Cloud AI is enabled',
    style: TextStyle(fontSize: 11, color: AppColors.textSecondaryColor(context)),
  )
  ```

---

## 6. SECURE DATA EXPORT ARCHITECTURE (CORRECTION 4)

### 6.1. Re-Authentication & Ownership Verification
Because personal data exports contain sensitive historical transcripts, billing receipts, and signature audit logs, the export flow enforces **Step-Up Re-Authentication**:
1. **Endpoint:** `POST /api/profile/export/request`
   - **Payload:** `{ password: string }` (or biometrically signed auth token from mobile).
   - The backend validates the password using `bcrypt.compare(password, user.passwordHash)`.
   - If invalid, returns `401 Unauthorized ("Re-authentication failed. Password required to export personal data.")`.

### 6.2. Strict Ownership Scoping
Every exported entity query explicitly binds the authenticated user ID:
```typescript
const [user, documents, aiChats, signatures, payments] = await Promise.all([
  prisma.user.findUnique({ where: { id: userId } }),
  prisma.document.findMany({ where: { userId } }),
  prisma.aiConversation.findMany({ where: { userId }, include: { messages: true } }),
  prisma.signature.findMany({ where: { userId } }),
  prisma.payment.findMany({ where: { userId } }),
]);
```

### 6.3. Archive Generation, Ephemeral Storage & Automatic Cleanup
1. **Temp Storage Location:** Scratch directory restricted to operating system process owner:  
   $$\text{Path} = \text{env.STORAGE\_LOCAL\_PATH} / \text{temp\_exports} / \{exportId\}.zip$$
2. **Expiring Download Token:**
   - The export endpoint generates a single-use signed download token with an expiration of **15 minutes**.
3. **Automatic Purging:**
   - Once the client downloads the file via `GET /api/profile/export/download?token=...`, the file stream triggers `fs.promises.unlink()` on stream close.
   - A scheduled cleanup worker unlinks any uncollected ZIP archives older than **1 hour**.

### 6.4. Rate Limiting Without Rights Infringement
- The rate limit is set to **1 export per 24 hours per account**.
- If a user requests a second export within the window, the API returns `429 Too Many Requests` accompanied by a precise `Retry-After` timestamp:
  ```json
  {
    "error": "ExportRateLimitExceeded",
    "message": "Your personal data archive was generated recently. To prevent server abuse, next export is available in 18 hours.",
    "nextAvailableAt": "2026-11-23T05:30:00.000Z"
  }
  ```

---

## 7. LEGAL DOCUMENT READINESS & STAGING SAFEGUARDS (CORRECTION 5)

### 7.1. Zero Placeholder Deception Policy
- **Prohibition:** At no point during code construction shall fictitious Terms of Service or invented Privacy Policies be presented as binding legal agreements.
- **Scaffolding vs. Content:**
  - Technical scaffolding (screens, scrollable readers, markdown parsers, acceptance checkboxes, API validation schemas) **will be fully implemented**.
  - Legal content will be loaded through an official document registry: `legal_document_registry.dart`.

### 7.2. Implementation Scaffolding vs. Phase 3 Legal Deliverables

| Component | Built in Phase 2.4 (Technical Scaffolding) | Built in Phase 3 (Legal Content & Sign-Off) |
| :--- | :--- | :--- |
| **Terms of Service Screen** | Complete Flutter UI reader, scroll listeners, acceptance tracking, back navigation. | Final binding terms drafted by legal counsel covering acceptable use, IP rights, liabilities. |
| **Privacy Notice Screen** | Complete Flutter UI reader, collapsible sections, contact links, local caching. | Final statutory notice drafted by legal counsel specifying data categories, retention, sub-processors. |
| **Legal Readiness Flag** | `static const bool LEGAL_DOCUMENTS_APPROVED = false;` | Toggled to `true` only after final legal counsel approval. |
| **Staging Watermark** | In development/testing, legal screens render a non-dismissible banner:  <br>`[DRAFT FOR AUDIT REVIEW - NOT A PRODUCTION CONTRACT]`. | Banner automatically removed when `LEGAL_DOCUMENTS_APPROVED = true`. |

---

## 8. STATUTORY GRIEVANCE REDRESSAL MECHANISM (CORRECTION 5)

### 8.1. Statutory Entity & Grievance Architecture
- **Statutory Foundation:** Pursuant to Section 8(10) of DPDPA 2023 and Rule 3(2) of the Information Technology (Intermediary Guidelines) Rules 2021, all data fiduciaries must publish grievance redressal particulars.
- **Configuration-Driven Metadata (`backend/src/config/environment.ts` & `mobile/lib/core/constants/app_config.dart`):**
  - `COMPANY_LEGAL_NAME`: Configurable legal corporate name.
  - `GRIEVANCE_OFFICER_NAME`: Designated Grievance Officer title.
  - `GRIEVANCE_EMAIL`: Official contact email (`grievance@...`).
  - `GRIEVANCE_POSTAL_ADDRESS`: Registered business address in India.

### 8.2. In-App Legal & Grievance Screen (`AccountSettingsScreen`)
```
+---------------------------------------------------------------+
|                   LEGAL, PRIVACY & GRIEVANCE                  |
+---------------------------------------------------------------+
|  [Terms of Service]                       View Terms >        |
|  [Privacy Notice]                         View Notice >       |
|  [Download My Personal Data]              Request ZIP >       |
+---------------------------------------------------------------+
|  STATUTORY GRIEVANCE REDRESSAL (DPDPA 2023 / IT RULES 2021)   |
|                                                               |
|  Operating Entity: ${COMPANY_LEGAL_NAME}                      |
|  Grievance Officer: ${GRIEVANCE_OFFICER_NAME}                 |
|  Email: ${GRIEVANCE_EMAIL}                                    |
|  Address: ${GRIEVANCE_POSTAL_ADDRESS}                         |
|                                                               |
|  Statutory Timelines:                                         |
|  • Acknowledgment within 48 hours                             |
|  • Resolution within 30 days                                  |
+---------------------------------------------------------------+
```

---

## 9. FINAL DATABASE SCHEMA SPECIFICATION

```prisma
// File: backend/prisma/schema.prisma

model User {
  id                      String    @id @default(uuid())
  email                   String    @unique
  passwordHash            String    @map("password_hash")
  fullName                String?   @map("full_name")
  role                    String    @default("USER")
  isActive                Boolean   @default(true) @map("is_active")
  storageQuotaBytes       BigInt    @default(104857600) @map("storage_quota_bytes")
  storageUsedBytes        BigInt    @default(0) @map("storage_used_bytes")
  storagePlan             String    @default("FREE") @map("storage_plan")
  subscriptionStatus      String    @default("FREE") @map("subscription_status")
  subscriptionExpiresAt   DateTime? @map("subscription_expires_at")
  avatarUrl               String?   @map("avatar_url")
  preferences             Json?
  createdAt               DateTime  @default(now()) @map("created_at")
  updatedAt               DateTime  @updatedAt @map("updated_at")

  // Consent & Statutory Transparency Tracking
  termsAcceptedAt         DateTime? @map("terms_accepted_at")
  termsVersion            String?   @map("terms_version")
  privacyNoticeAckAt      DateTime? @map("privacy_notice_ack_at")
  privacyPolicyVersion    String?   @map("privacy_policy_version")
  cloudAiConsent          Boolean   @default(false) @map("cloud_ai_consent")
  cloudAiConsentAt        DateTime? @map("cloud_ai_consent_at")
  marketingOptIn          Boolean   @default(false) @map("marketing_opt_in")
  marketingOptInAt        DateTime? @map("marketing_opt_in_at")

  // Relationships
  consentLogs             ConsentAuditLog[]
  documents               Document[]
  refreshTokens           RefreshToken[]
  passwordResetTokens     PasswordResetToken[]
  subscriptionTransactions SubscriptionTransaction[]
  payments                Payment[]
  aiConversations         AiConversation[]
  documentChunks          DocumentChunk[]
  aiJobs                  AiJob[]
  signatures              Signature[]
  signatureRequests       SignatureRequest[]
  workflows               Workflow[]
  workflowExecutions      WorkflowExecution[]
  assistantConversations  AssistantConversation[]
  assistantDailyUsages    AssistantDailyUsage[]
  usageEvents             UsageEvent[]

  @@map("users")
}

enum ConsentType {
  TERMS_OF_SERVICE
  PRIVACY_NOTICE_ACKNOWLEDGEMENT
  CLOUD_AI_PROCESSING
  MARKETING_COMMUNICATIONS
}

enum ConsentStatus {
  GRANTED
  WITHDRAWN
}

model ConsentAuditLog {
  id            String        @id @default(uuid())
  userId        String        @map("user_id")
  user          User          @relation(fields: [userId], references: [id], onDelete: Cascade)
  consentType   ConsentType   @map("consent_type")
  status        ConsentStatus @map("status")
  policyVersion String        @map("policy_version")
  purpose       String        @map("purpose")
  createdAt     DateTime      @default(now()) @map("created_at")

  @@index([userId, consentType])
  @@map("consent_audit_logs")
}

model SubscriptionTransaction {
  id               String   @id @default(uuid())
  userId           String?  @map("user_id")
  user             User?    @relation(fields: [userId], references: [id], onDelete: SetNull)
  planId           String   @map("plan_id")
  planName         String   @map("plan_name")
  billingCycle     String   @map("billing_cycle")
  amount           Int      @map("amount")
  currency         String   @default("INR") @map("currency")
  status           String   @default("PENDING") @map("status")
  orderId          String   @unique @map("order_id")
  paymentId        String?  @map("payment_id")
  paymentSignature String?  @map("payment_signature")
  paymentProvider  String   @default("RAZORPAY") @map("payment_provider")
  notes            String?  @map("notes")
  createdAt        DateTime @default(now()) @map("created_at")
  updatedAt        DateTime @updatedAt @map("updated_at")

  @@index([userId])
  @@index([orderId])
  @@map("subscription_transactions")
}

model Payment {
  id            String   @id @default(uuid())
  userId        String?  @map("user_id")
  user          User?    @relation(fields: [userId], references: [id], onDelete: SetNull)
  orderId       String   @unique @map("order_id")
  paymentId     String?  @unique @map("payment_id")
  signature     String?  @map("signature")
  amount        Int      @map("amount")
  currency      String   @default("INR") @map("currency")
  status        String   @default("PENDING") @map("status")
  planId        String?  @map("plan_id")
  planName      String?  @map("plan_name")
  billingCycle  String?  @map("billing_cycle")
  paymentMethod String?  @map("payment_method")
  receipt       String?  @map("receipt")
  errorMessage  String?  @map("error_message")
  notes         Json?    @map("notes")
  createdAt     DateTime @default(now()) @map("created_at")
  updatedAt     DateTime @updatedAt @map("updated_at")

  @@index([userId])
  @@index([orderId])
  @@index([status])
  @@map("payments")
}
```

---

## 10. MIGRATION AND ROLLBACK PLAN

### Migration: `privacy_and_statutory_retention`
1. **Execution Steps:**
   - Run `npx prisma migrate dev --name privacy_and_statutory_retention --create-only`.
   - Inspect generated SQL for safety (zero destructive column drops).
   - Apply migration against local/test PostgreSQL database.
   - Run `npx prisma generate` to update Prisma Client TypeScript typings.
2. **Rollback Strategy:**
   - In case of failure, execute reverse migration dropping `consent_audit_logs` and reverting `onDelete: SetNull` back to `Cascade`.
   - Shadow database validation guarantees zero corruption of existing user data.

---

## 11. COMPLETE TEST CHECKLIST

### 11.1. Backend Test Suite (`backend/src/tests/privacy-remediation.test.ts`)
- [ ] **Test 1 (Consent Rejection):** Registration without `termsAccepted: true` fails with `400 Bad Request`.
- [ ] **Test 2 (Notice Acknowledgment):** Registration without `privacyNoticeAcknowledged: true` fails with `400 Bad Request`.
- [ ] **Test 3 (Consent Logging):** Registration with valid agreements creates an active `User` and records two distinct entries in `ConsentAuditLog` (`TERMS_OF_SERVICE` and `PRIVACY_NOTICE_ACKNOWLEDGEMENT`) without collecting IP addresses.
- [ ] **Test 4 (Cloud AI Consent Flow):** User toggling Cloud AI processing in Settings records `GRANTED` in `ConsentAuditLog`. Toggling off records `WITHDRAWN`.
- [ ] **Test 5 (Account Deletion & Financial Archival):** Deleting account via `DELETE /api/profile`:
  - Erases all `Document`, `DocumentChunk`, `AiConversation`, and `RefreshToken` rows.
  - Erases physical files from disk and S3.
  - Leaves `Payment` and `SubscriptionTransaction` intact with `userId = null`.
  - Confirms `Payment.notes` has personal identifiers scrubbed.
  - Confirms original email can be re-registered immediately without conflict.
- [ ] **Test 6 (Data Export Security):**
  - Calling `GET /api/profile/export` without re-authentication returns `401`.
  - Calling with valid re-authentication generates structured ZIP containing all personal records.
  - Cross-user test: User B cannot access User A's export archive.
  - Second export within 24 hours returns `429 RateLimitExceeded`.

### 11.2. Flutter UI & Widget Test Suite (`mobile/test/privacy_ui_test.dart`)
- [ ] **Test 1:** `RegisterScreen` submit button is disabled until both Terms and Privacy checkboxes are ticked.
- [ ] **Test 2:** Tapping "Terms of Service" opens `TermsOfServiceScreen`. Tapping "Privacy Notice" opens `PrivacyPolicyScreen`.
- [ ] **Test 3:** Initiating AI Summarizer or Q&A without Cloud AI consent displays `CloudAiNoticeDialog`.
- [ ] **Test 4:** Chatbot privacy disclaimer displays truthful provider-aware disclosure.
- [ ] **Test 5:** "Download My Personal Data" button initiates secure export flow and displays 24-hour rate limit countdown.

---

## 12. OUTSTANDING QUESTIONS FOR FORMAL LEGAL COUNSEL

1. **Statutory Financial Retention Period:**  
   Formal confirmation from Indian corporate and tax counsel on the exact retention duration (6 years under CGST Act / Income Tax Act vs. 8 years under Companies Act Section 128) for financial transaction ledgers.
2. **Multi-lingual Notice Requirements:**  
   Legal guidance on Section 5(3) of DPDPA 2023 regarding whether initial releases require notice delivery in all 22 official languages of India, or if English plus the app's supported regional languages (Tamil, Hindi, Telugu, Malayalam, Kannada) satisfies statutory compliance for initial launch.
3. **Sub-Processor Contractual Disclosures:**  
   Confirmation of whether Google LLC and OpenAI LLC must be explicitly named in registration consent text, or if comprehensive disclosure in the Privacy Notice is legally sufficient.
4. **Grievance Redressal Officer Particulars:**  
   Formal verification of the operating entity's legal corporate name, designated grievance officer, official postal address, and escalation procedures to be published in the mobile application.

---

## 13. PRIORITIZED IMPLEMENTATION SEQUENCE

```
+------------------------------------------------------------------------------------------+
| STAGE 1: REGISTRATION PRIVACY FOUNDATION                                                 |
| 1. Apply Prisma migration: User consent columns & ConsentAuditLog table.                 |
| 2. Update auth.schema.ts & auth.service.ts to enforce Terms, Notice ack, and consents.   |
| 3. Create TermsOfServiceScreen & PrivacyPolicyScreen scaffolding with legal draft gate.  |
| 4. Update RegisterScreen with granular consent checkboxes and policy links.              |
+------------------------------------------------------------------------------------------+
                                           │
                                           ▼
+------------------------------------------------------------------------------------------+
| STAGE 2: CLOUD AI DISCLOSURE & CONTROLS                                                  |
| 1. Replace misleading copy in ai_chat_screen.dart with truthful cloud disclosure.        |
| 2. Implement CloudAiNoticeDialog before sending text in Summarizer, Questions, Translate.|
| 3. Add Cloud AI Processing Toggle in AccountSettingsScreen.                              |
+------------------------------------------------------------------------------------------+
                                           │
                                           ▼
+------------------------------------------------------------------------------------------+
| STAGE 3: FINANCIAL RECORD RETENTION ARCHITECTURE                                         |
| 1. Update Payment & SubscriptionTransaction relations to onDelete: SetNull.             |
| 2. Update ProfileService.deleteAccount() with PII scrubbing in Payment.notes.            |
| 3. Verify clean account deletion with zero residual user locks.                          |
+------------------------------------------------------------------------------------------+
                                           │
                                           ▼
+------------------------------------------------------------------------------------------+
| STAGE 4: DATA ACCESS EXPORT & GRIEVANCE REDRESSAL                                        |
| 1. Implement rate-limited GET /api/profile/export with re-authentication and ZIP stream. |
| 2. Add "Download My Personal Data" in AccountSettingsScreen.                             |
| 3. Add "Legal, Privacy & Grievance" section in AccountSettingsScreen.                    |
+------------------------------------------------------------------------------------------+
                                           │
                                           ▼
+------------------------------------------------------------------------------------------+
| STAGE 5: DEVICE SESSIONS & DEPENDENCY HYGIENE                                            |
| 1. Implement coarse non-fingerprinting platform labels in DeviceMetadataUtils.           |
| 2. Prune verified unused dependencies (flutter_animate, flutter_svg, uuid, cross_file).  |
| 3. Relocate @types/sharp to devDependencies in backend/package.json.                     |
+------------------------------------------------------------------------------------------+
                                           │
                                           ▼
+------------------------------------------------------------------------------------------+
| STAGE 6: COMPREHENSIVE AUTOMATED VERIFICATION                                            |
| 1. Run backend automated regression suite (tsc --noEmit, test suites).                   |
| 2. Run Flutter automated widget suite (flutter analyze, test suites).                    |
| 3. Generate Phase 2.3 Verification & Sign-off Report.                                    |
+------------------------------------------------------------------------------------------+
```

---

## 14. COMPLETION CONFIRMATION

Phase 2.3 Final Privacy Implementation Plan is **100% COMPLETE**.

- **Read-Only Verification:** All specifications were constructed and verified strictly through read-only inspection.
- **Git Branch Status:** Maintained on `security/phase-1-critical-remediation`. Working tree clean of accidental modifications.
- **Deliverable Path:** `docs/legal/PHASE_02_3_FINAL_PRIVACY_IMPLEMENTATION_PLAN.md`.

**STATUS: STOPPED. Awaiting explicit user approval before beginning any implementation.**
