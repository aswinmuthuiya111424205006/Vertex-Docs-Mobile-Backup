# JM DOXS – PHASE 2.2: CORRECTED PRIVACY REMEDIATION PLAN

**Project:** JM Doxs – Vertex Docs Mobile  
**Canonical Repository:** `https://github.com/Aswin9342373834/Vertex-Docs-Mobile-App-Development`  
**Active Working Branch:** `security/phase-1-critical-remediation`  
**Audit Stage:** Phase 2.2 – Corrected Privacy Remediation Architecture & Implementation Plan  
**Execution Mode:** Strictly Read-Only (Zero Code Edits, Zero DB Writes, Zero Migrations, Zero Git Commits/Pushes)  
**Date:** November 22, 2026  

---

## 1. CURRENT REPOSITORY AND GIT STATUS

```
Repository: C:\Users\aswin\AndroidStudioProjects\Vertex-Docs-Mobile-App-Development
Branch: security/phase-1-critical-remediation
Commit: HEAD pointing to security/phase-1-critical-remediation
Working Tree Status:
- Previous security hardening (Phase 1.5) intact: exceljs, payment.service.ts, auth.service.ts, s3.service.ts, Android backup rules
- Phase 2 & Phase 2.1 documentation files intact in docs/legal/
- All unstaged working files preserved
- Zero stash, reset, merge, or branch switching performed
```

---

## 2. CORRECTED FINDINGS AND LEGAL MAPPING

### Summary Status & Correction Matrix

| Finding ID | Area | Status | Key Correction & Precision |
| :--- | :--- | :---: | :--- |
| **PRIV-01** | Registration Consent | **CONFIRMED** | Replaced blanket single-checkbox proposal with a granular consent model distinguishing contract necessity (Terms of Service) from privacy notice acknowledgement and distinct processing purposes (Cloud AI, marketing), with an immutable consent audit history table. |
| **PRIV-02** | Cloud AI Transmission | **CONFIRMED** | Clarified provider-specific disclosure (Google Gemini vs OpenAI). Identified Ollama as a remote/local HTTP server process (never to be labeled as "mobile offline"). Emphasized that standard PDF tools (merge, split, crop, compress, watermark, local OCR) remain 100% on-device and require no cloud consent. Removed misleading chatbot statement. |
| **PRIV-03** | Financial Retention | **NEEDS LEGAL REVIEW**<br>*(Code Confirmed)* | Rejected naive `SetNull` proposal. Designed an immutable, isolated Financial Ledger / De-identification architecture that preserves statutory tax and corporate accounting audit trails without breaking query integrity or leaving PII in notes. Marked retention period for legal confirmation. |
| **PRIV-04** | User Data Access & Export | **CONFIRMED** | Corrected legal classification: DPDPA 2023 Section 11 provides a "Right to Access Information" (summary of personal data, processing activities, and identities of shared fiduciaries/processors), NOT a GDPR-style data portability right. "Download My Data" is structured as a user transparency feature fulfilling and exceeding Section 11 access rights. |
| **PRIV-05** | Grievance Mechanism | **CONFIRMED** | Differentiated general statutory Grievance Redressal (mandatory for all Data Fiduciaries under DPDPA Sec 8(10) / IT Rules 2021) from formal Data Protection Officer (DPO) mandates (applicable only to Significant Data Fiduciaries under DPDPA Sec 10). Replaced invented contacts with configurable placeholders. |
| **PRIV-06** | Device Sessions | **PARTIALLY CONFIRMED** | Verified that invasive hardware fingerprints are NOT collected or sent. Replaced generic `"Mobile App"` session label with privacy-minimizing coarse platform identifiers (`"Android (${brand})"`, `"iOS"`, `"Web"`) for auditability without invasive tracking. |
| **PRIV-07** | Dependency Hygiene | **CONFIRMED** | Re-verified all dependencies across `lib/`, `test/`, `android/`, and `ios/`. Verified that `mobile_scanner` and `package_info_plus` are actively used and must NOT be removed. Identified 5 truly unused Flutter packages and 1 misplaced backend package. |

---

## 3. DETAILED ARCHITECTURAL SPECIFICATIONS

### 3.1. REGISTRATION CONSENT & NOTICE ARCHITECTURE (PRIV-01)

#### Legal & Conceptual Clarification
Under the Digital Personal Data Protection Act (DPDPA 2023, Sections 5 & 6) and the EU General Data Protection Regulation (GDPR, Articles 6 & 7):
- **Contractual Necessity vs. Consent:** Accepting the Terms of Service forms the legal agreement between the user and the platform (necessary for service delivery). It must **not** be conflated with consent for distinct personal data processing activities.
- **Privacy Notice Acknowledgement:** Users must be provided an accessible notice describing personal data collected, purposes of processing, user rights, and grievance redressal before processing begins.
- **Granular Consent:** Processing activities that exceed core contract performance (such as transmitting document excerpts to third-party public Cloud AI models or receiving optional marketing communications) must **never** be bundled into a single blanket checkbox.
- **Consent Lifecycle & Auditability:** The platform must record timestamps, policy versions, and an immutable log of consent grants, withdrawals, and revisions.

#### Database Schema Design (`prisma/schema.prisma`)
```prisma
// File: backend/prisma/schema.prisma

model User {
  id                    String    @id @default(uuid())
  email                 String    @unique
  passwordHash          String    @map("password_hash")
  fullName              String?   @map("full_name")
  role                  String    @default("USER")
  isActive              Boolean   @default(true) @map("is_active")
  
  // Consent & Legal Notice Audit Fields
  termsAcceptedAt       DateTime? @map("terms_accepted_at")
  termsVersion          String?   @map("terms_version")
  privacyNoticeAckAt    DateTime? @map("privacy_notice_ack_at")
  privacyPolicyVersion  String?   @map("privacy_policy_version")
  cloudAiConsent        Boolean   @default(false) @map("cloud_ai_consent")
  cloudAiConsentAt      DateTime? @map("cloud_ai_consent_at")
  marketingOptIn        Boolean   @default(false) @map("marketing_opt_in")
  marketingOptInAt      DateTime? @map("marketing_opt_in_at")

  // Consent History Log
  consentLogs           ConsentAuditLog[]

  // ... other existing relations ...
  documents             Document[]
  refreshTokens         RefreshToken[]
  // ...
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
  id           String        @id @default(uuid())
  userId       String        @map("user_id")
  user         User          @relation(fields: [userId], references: [id], onDelete: Cascade)
  consentType  ConsentType   @map("consent_type")
  status       ConsentStatus @map("status")
  policyVersion String       @map("policy_version")
  purpose      String        @map("purpose")
  ipAddress    String?       @map("ip_address")
  userAgent    String?       @map("user_agent")
  createdAt    DateTime      @default(now()) @map("created_at")

  @@index([userId, consentType])
  @@map("consent_audit_logs")
}
```

#### Backend API Changes (`backend/src/schemas/auth.schema.ts` & `auth.service.ts`)
```typescript
// Registration Schema Validation
export const registerSchema = z.object({
  email: z.string().trim().toLowerCase().email("Invalid email format"),
  password: z.string().min(8, "Password must be at least 8 characters long").max(128),
  fullName: z.string().trim().max(100).optional(),
  
  // Contractual & Legal Agreement (Mandatory)
  termsAccepted: z.literal(true, {
    errorMap: () => ({ message: "You must accept the Terms of Service to create an account." }),
  }),
  privacyNoticeAcknowledged: z.literal(true, {
    errorMap: () => ({ message: "You must acknowledge reading the Privacy Notice." }),
  }),
  termsVersion: z.string().min(1),
  privacyPolicyVersion: z.string().min(1),

  // Granular Processing Consents (Optional)
  cloudAiConsent: z.boolean().optional().default(false),
  marketingOptIn: z.boolean().optional().default(false),
});
```

#### Flutter UI Specification (`RegisterScreen`)
- **Structure:**
  1. Input fields: Full Name, Email, Password, Confirm Password.
  2. **Mandatory Agreement 1:** Interactive Checkbox:  
     `[x] I agree to the [Terms of Service] (opens TermsOfServiceScreen).`
  3. **Mandatory Acknowledgment 2:** Interactive Checkbox:  
     `[x] I acknowledge that I have read the [Privacy Notice] (opens PrivacyPolicyScreen).`
  4. **Optional Consent 3 (Unchecked by default):**  
     `[ ] Enable Cloud AI Document Processing (allows processing via Google Gemini / OpenAI for AI Summary, Translation, and Q&A). You can change this anytime in Settings.`
  5. **Optional Consent 4 (Unchecked by default):**  
     `[ ] Send me product feature updates and release announcements via email.`
  6. Submit button remains disabled until Mandatory Checkboxes 1 and 2 are checked.

---

### 3.2. CLOUD AI TRANSMISSION, DISCLOSURE & OFFLINE CONTROLS (PRIV-02)

#### Processing Pipeline Realities
1. **Core PDF Utilities are 100% On-Device:**
   - Standard PDF features (merge, split, crop, compress, watermark, rotate, page reorder, on-device OCR via Google ML Kit) operate entirely within the client application sandbox on Android and iOS. **Zero document bytes are sent over the network.**
   - UI copy must never mislead users into believing standard PDF operations require cloud processing.
2. **Ollama Execution Model:**
   - Ollama is an external server runtime accessed over HTTP (`OLLAMA_BASE_URL`, default `http://localhost:11434` or remote IP/port).
   - Ollama is **not** an on-device mobile model. It runs as a self-hosted backend service. It must **never** be described as "mobile offline" or "device-local". It is accurately described as *"Self-Hosted / Private AI Server (Zero Third-Party Cloud Transmission)"*.
3. **Third-Party Cloud AI Providers (Google Gemini & OpenAI):**
   - When `AI_PROVIDER=gemini` or `AI_PROVIDER=openai`, extracted text chunks (up to 14,000–24,000 characters) are transmitted across public internet APIs (`generativelanguage.googleapis.com` or `api.openai.com`).

#### Required Disclosures and Remediation
1. **Chatbot Dialog Correction (`ai_chat_screen.dart`):**
   - **Immediately remove line 568:** `Text('• Never shared with third parties or public models')`.
   - **Replace with truthful, provider-aware disclosure:**
     ```dart
     Text(
       aiProviderName == 'ollama'
         ? '• Processed via private self-hosted AI engine (zero external cloud transmission)'
         : '• Processed via Google Gemini / OpenAI cloud API according to enterprise data protection standards',
       style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
     )
     ```
2. **Just-In-Time Cloud AI Processing Notice Dialog:**
   - Surfaced on first use in `AiPdfSummarizerScreen`, `AiQuestionGeneratorScreen`, `TranslatePdfScreen`, and `AiChatScreen`:
     - **Title:** *"Cloud AI Document Processing Disclosure"*
     - **Body:** *"To generate summaries, translations, or answers, text extracted from this document will be processed using Google Gemini / OpenAI cloud AI services. Do not submit unredacted sensitive personal records, passwords, or restricted trade secrets."*
     - **Option:** `[x] Remember my choice for this session`.
     - **Actions:** `[Cancel]` and `[Proceed with Cloud AI]`.
3. **Granular AI Settings in `AccountSettingsScreen`:**
   - Add a toggle: *"AI Cloud Processing Permission"*:
     - When toggled OFF, cloud AI features are disabled, and only on-device PDF utilities or private self-hosted Ollama (if configured) operate.

---

### 3.3. FINANCIAL RECORD RETENTION & DE-IDENTIFICATION ARCHITECTURE (PRIV-03)

#### Why `onDelete: SetNull` on `userId` is Inadequate
1. **Query & Ownership Breakage:** Throughout `payment.service.ts` and `subscription.service.ts`, payment verification and subscription grants rely on `where: { userId }` and strict ownership checks (`if (payment.userId !== userId) throw new AppError(403)`). Nullable `userId` creates ambiguity during active transactions.
2. **Incomplete Anonymization:** In `Payment.notes`, metadata contains raw JSON: `{ userId, email, planId, planName }`. A naive SQL `SetNull` leaves the user's email address unscrubbed in the `notes` column.
3. **Loss of Relational Context:** Nulling `userId` destroys the link needed to prove tax jurisdiction or resolve chargebacks.

#### Correct Architectural Approach: Programmatic Retention & Anonymization
1. **Remove Database-Level Cascade Deletion:**
   - In `schema.prisma`, update relations on `Payment` and `SubscriptionTransaction` to `onDelete: Restrict`. This prevents accidental deletion of financial audit trails when a user record is targeted.
2. **Two-Stage Account Deletion Workflow in `profile.service.ts`:**
   - When a user confirms account deletion (`DELETE /api/profile`):
     - **Stage 1: Complete Personal Data Erasure:**
       - Delete all user-owned files from local disk (`./uploads/documents/${userId}/*`) and S3 (`documents/${userId}/*`).
       - Cascade delete all `Document`, `DocumentChunk`, `AiConversation`, `AiMessage`, `RefreshToken`, `PasswordResetToken`, and `Signature` records.
     - **Stage 2: Financial Ledger De-Identification & Archival:**
       - Identify all `Payment` and `SubscriptionTransaction` records for `userId`.
       - Check if the user has completed transactions:
         - Anonymize the `User` record into an immutable tombstone, OR decouple transactions into an isolated `FinancialLedger` record with an anonymized reference (`anonymizedCustomerId = sha256(userId + server_salt)`).
         - Scrub personal data from `Payment.notes`: redact `email` and `fullName` to `[ANONYMIZED_USER]`.
         - Retain immutable financial facts: `orderId`, `paymentId`, `amount`, `currency`, `status`, `planId`, `taxAmount`, `createdAt`.
3. **Statutory Retention Legal Confirmation:**
   - The retention period is **not** hardcoded into software code.
   - It is marked as requiring explicit written advice from Indian corporate and tax legal counsel, balancing:
     - Section 36, Central Goods and Services Tax Act 2017 (72 months / 6 years from annual return date).
     - Section 44AA, Income Tax Act 1961 (6 years).
     - Section 128(5), Companies Act 2013 (8 financial years).
     - Section 12, DPDPA 2023 (erasure of personal data when purpose is served, unless retention is necessary for compliance with any law).

---

### 3.4. DATA ACCESS, PORTABILITY & EXPORT ARCHITECTURE (PRIV-04)

#### Correct Legal Mapping
- **DPDPA 2023 Section 11 (Right to Access Information):**
  - Data Principals have the statutory right to request:
    1. A summary of personal data being processed by the Data Fiduciary and the processing activities undertaken.
    2. The identities of all other Data Fiduciaries and Data Processors with whom the personal data has been shared by the Data Fiduciary, along with a description of the personal data shared.
    3. Any other information as may be prescribed.
- **Customer Feature: "Download My Data":**
  - While DPDPA 2023 does not establish an explicit GDPR-style right to data portability (transmitting data directly between fiduciaries in a structured machine-readable format), providing a user-facing **"Download My Data"** export fulfills and exceeds Section 11 obligations and aligns with global transparency standards.

#### Technical Export Specification
1. **Endpoint:** `GET /api/profile/export` (Authenticated via Bearer JWT).
2. **Authorization & Security Safeguards:**
   - Verifies active user token (`req.user.id`).
   - Rate limiting: strictly **1 export request per 24 hours per account** to prevent server resource exhaustion and scraping.
   - Exclude sensitive security tokens: password hashes, salt rounds, JWT secret signatures, raw refresh tokens.
3. **Export Archive Payload Structure (ZIP Archive containing structured JSON files):**
   - `account_summary.json`: User profile metadata, creation date, role, storage tier, terms/consent timestamps and policy versions.
   - `processing_notice.json`: Formal DPDPA Section 11 summary detailing processing activities and sub-processors with whom data has been shared (Razorpay Software Pvt. Ltd. for billing, Amazon Web Services Inc. for S3 storage, Google LLC / OpenAI LLC for cloud AI if consented).
   - `documents_index.json`: List of all documents uploaded or created (title, filename, size, page count, creation date, storage type).
   - `ai_chat_history.json`: Transcripts of all user AI conversations and messages.
   - `signatures_audit.json`: Log of electronic signatures, signature requests, and verification events.
   - `billing_transactions.json`: Invoice references, payment dates, amounts, currencies, plan IDs, and Razorpay order/payment IDs.
4. **Secure Download Mechanism:**
   - The archive is generated dynamically or streamed with headers:
     ```http
     Content-Type: application/zip
     Content-Disposition: attachment; filename="vertex_docs_data_export_{userId}_{timestamp}.zip"
     Cache-Control: no-store, no-cache, must-revalidate, private
     ```

---

### 3.5. STATUTORY GRIEVANCE REDRESSAL & CONTACT ARCHITECTURE (PRIV-05)

#### Legal & Regulatory Classification
1. **General Grievance Redressal (Mandatory for ALL Data Fiduciaries):**
   - **Section 8(10) & Section 13, DPDPA 2023:** Every Data Fiduciary must establish an effective grievance redressal mechanism and publish the business contact details of a designated officer.
   - **Rule 3(2), Information Technology Rules 2021:** Prominently publish the name and contact details of the Grievance Officer on the website and mobile app, acknowledge complaints within 48 hours, and redress them within one month.
2. **Data Protection Officer (DPO) Distinction:**
   - Under **Section 10 of DPDPA 2023**, appointment of a formal Data Protection Officer (reporting to the board, resident in India) is mandatory **ONLY for entities classified as a "Significant Data Fiduciary" (SDF)** based on factors such as volume of data, risk of harm, and national security.
   - JM Doxs / Vertex Docs is currently a standard Data Fiduciary. It must provide a **Grievance Officer**, not misrepresent a generic employee as a statutory SDF DPO.

#### Implementation Specification
- **Configuration-Driven Contact Fields (Zero Hardcoded / Fake Data):**
  - All company and contact details must be sourced from environment variables or configuration constants:
    - `COMPANY_LEGAL_NAME`: Legal business name of the operating entity.
    - `GRIEVANCE_OFFICER_NAME`: Designated Grievance Officer.
    - `GRIEVANCE_EMAIL`: Official grievance email (e.g. `grievance@...`).
    - `GRIEVANCE_ADDRESS`: Registered physical business address.
- **Mobile UI ("Legal & Privacy" Screen in `AccountSettingsScreen`):**
  - Adds dedicated tile: *"Legal, Privacy & Grievance"*
  - Renders:
    - Link to view *Terms of Service*.
    - Link to view *Privacy Notice*.
    - *Grievance Redressal Mechanism*:
      - Legal Entity Name
      - Grievance Officer Title & Contact Email
      - Statutory response timeframes: *"Acknowledged within 48 hours; resolved within 30 days pursuant to the Digital Personal Data Protection Act 2023."*

---

### 3.6. PRIVACY-MINIMIZING ACTIVE SESSIONS (PRIV-06)

#### Analysis & Codebase Reality
- Codebase inspection confirmed that `AuthApiService.login()` sends only `{ email, password }`. It **never calls** `DeviceMetadataUtils.getDeviceDescription()`.
- Unnecessary hardware identifiers (IMEI, MAC address, hardware serial numbers) are **never collected or transmitted**.
- However, because `deviceInfo` defaults to `"Mobile App"` on the backend, users cannot identify their active sessions in `ActiveSessionsScreen`.

#### Remediation Specification
- **Coarse Platform Labeling:**
  - Update `DeviceMetadataUtils.getDeviceDescription()` to generate a clean, privacy-preserving device tag without hardware fingerprinting:
    - Android: `"Android Device (${info.brand})"` (e.g., `"Android Device (Google)"`)
    - iOS: `"Apple iOS Device"`
    - Web / Desktop: `"Web Browser (${Platform.operatingSystem})"`
- Pass this coarse label in `AuthApiService.login({ email, password, deviceInfo })` so the user can easily audit and revoke individual devices in `ActiveSessionsScreen`.

---

### 3.7. COMPREHENSIVE DEPENDENCY HYGIENE AUDIT (PRIV-07)

A rigorous cross-reference was performed across Flutter Dart source (`mobile/lib/`), Flutter tests (`mobile/test/`), Android configuration (`mobile/android/`), iOS configuration (`mobile/ios/`), and backend source (`backend/src/`).

#### Verified Findings

| Package | Location | Verified Codebase Status | Recommendation |
| :--- | :--- | :--- | :--- |
| **`mobile_scanner`** | `mobile/pubspec.yaml` | **ACTIVELY USED:** Imported in `mobile/lib/features/documents/widgets/qr_scanner_dialog.dart` for scanning document verification QR codes. | **DO NOT REMOVE** |
| **`package_info_plus`** | `mobile/pubspec.yaml` | **ACTIVELY USED:** Imported in `mobile/lib/core/network/dio_client.dart` (lines 7, 84–86) to attach app version and build number headers. | **DO NOT REMOVE** |
| **`flutter_animate`** | `mobile/pubspec.yaml` | **ZERO USAGE:** 0 imports in `lib/`, `test/`, `android/`, `ios/`. | **Remove in hygiene phase** |
| **`flutter_svg`** | `mobile/pubspec.yaml` | **ZERO USAGE:** 0 imports in `lib/`, `test/`, `android/`, `ios/`. (App uses vector icons & Material icons). | **Remove in hygiene phase** |
| **`uuid`** | `mobile/pubspec.yaml` | **ZERO USAGE:** 0 imports in `lib/`, `test/`. (Mobile uses Dart `Random` / crypto generators). | **Remove in hygiene phase** |
| **`cross_file`** | `mobile/pubspec.yaml` | **ZERO DIRECT USAGE:** 0 imports. `XFile` is sourced transitively from `share_plus`. | **Remove in hygiene phase** |
| **`cached_network_image`**| `mobile/pubspec.yaml` | **ZERO USAGE:** 0 imports in `lib/`, `test/`. | **Remove in hygiene phase** |
| **`@types/sharp`** | `backend/package.json` | **MISPLACED:** Listed under `dependencies` instead of `devDependencies`. | **Move to devDependencies** |

---

## 4. PRIORITIZED IMPLEMENTATION SEQUENCE & DEPENDENCY GRAPH

```mermaid
flowchart TD
    subgraph Step1 ["Stage 1: Registration Privacy Foundation"]
        M1["Prisma Migration: User Consent Fields & ConsentAuditLog Table"]
        M1 --> B1["Backend Auth API: Enforce Terms, Notice Ack & Granular Consents"]
        B1 --> U1["Flutter: Offline Legal Notice & Terms Screens"]
        U1 --> U2["Flutter: RegisterScreen Granular Consent Checkboxes"]
    end

    subgraph Step2 ["Stage 2: Cloud AI Disclosure & Controls"]
        U2 --> U3["Flutter: Correct Chatbot False Disclaimers"]
        U3 --> U4["Flutter: Just-in-Time Cloud AI Processing Notice Dialog"]
        U4 --> U5["Flutter: AccountSettings Cloud AI Toggle"]
    end

    subgraph Step3 ["Stage 3: Financial Record Retention Architecture"]
        M2["Prisma Migration: Payment & Subscriptions Set to onDelete: Restrict"]
        M2 --> B2["Backend: ProfileService Two-Stage Deletion & PII Scrubbing"]
    end

    subgraph Step4 ["Stage 4: Data Export & Grievance Redressal"]
        B3["Backend: GET /api/profile/export (Rate-limited, DPDPA Sec 11 Archive)"]
        B3 --> U6["Flutter: AccountSettings 'Download My Data' Action"]
        U6 --> U7["Flutter: Grievance Officer & Statutory Notice Section"]
    end

    subgraph Step5 ["Stage 5: Device Session Privacy & Dependency Hygiene"]
        U8["Flutter: Coarse Platform Label in DeviceMetadataUtils"]
        U8 --> D1["pubspec.yaml: Prune 5 Verified Unused Dependencies"]
        D1 --> D2["package.json: Relocate @types/sharp to devDependencies"]
    end

    subgraph Step6 ["Stage 6: Comprehensive Automated Verification"]
        U7 & D2 --> T1["Backend Test Suite (Consent, Deletion, Export, Payments)"]
        T1 --> T2["Flutter Test Suite (Registration Checkboxes, AI Dialogs, UI)"]
        T2 --> T3["TypeScript Compilation & Flutter Analyze Verification"]
    end
```

---

## 5. MIGRATION AND ROLLBACK STRATEGY

### Migration Strategy
1. **Migration 1: `add_user_consent_and_audit_log`**
   - Non-destructive `ALTER TABLE "users" ADD COLUMN ...` with nullable fields for existing users.
   - Create `consent_audit_logs` table with indexed `(user_id, consent_type)`.
   - Backward compatible: Existing user sessions remain fully functional.
2. **Migration 2: `financial_retention_restrict`**
   - Alter foreign key constraints on `payments` and `subscription_transactions` from `ON DELETE CASCADE` to `ON DELETE RESTRICT`.
   - Ensures no unexpected database-level cascaded purges can occur.

### Rollback Strategy
- Every migration must have an associated SQL downgrade script (`ALTER TABLE DROP COLUMN ...`, restore previous foreign key constraint).
- Database migrations must be verified against shadow database before applying to local/staging PostgreSQL instances.
- Zero data loss guarantee: No existing user, document, or payment rows will be dropped or modified during schema alterations.

---

## 6. COMPREHENSIVE TEST PLAN

1. **Backend Unit & Integration Tests (`backend/src/tests/`):**
   - `auth-consent.test.ts`: Verify registration fails if `termsAccepted` or `privacyNoticeAcknowledged` is false/missing; verify valid registration records timestamps and creates audit log entries.
   - `account-deletion-retention.test.ts`: Verify account deletion erases documents and personal profile data, but retains de-identified `Payment` records with PII scrubbed from `notes`.
   - `data-export.test.ts`: Verify `GET /api/profile/export` returns 200 with structured ZIP archive; verify unauthorized requests return 401; verify rate limiting (429 on second request within 24h).
2. **Flutter Widget & Integration Tests (`mobile/test/`):**
   - `register_screen_consent_test.dart`: Test that the register button is disabled until mandatory checkboxes are selected; test tapping Terms and Privacy Policy links navigates to legal screens.
   - `cloud_ai_notice_dialog_test.dart`: Test that initiating AI summarization triggers the Cloud AI disclosure modal; test that canceling prevents network transmission.
   - `privacy_minimizing_device_label_test.dart`: Test that `DeviceMetadataUtils` outputs coarse platform descriptions without collecting hardware serial numbers.
3. **Compilation & Static Analysis:**
   - Run `npx tsc --noEmit` across backend (Exit code: 0).
   - Run `flutter analyze` across mobile (0 issues).

---

## 7. ITEMS REQUIRING FORMAL LEGAL COUNSEL

The following specific questions are documented for formal review by an Indian legal practitioner specializing in digital privacy and corporate law:

1. **Statutory Accounting Retention Duration:**  
   Confirmation of the exact statutory retention period (e.g. 6 years under CGST Act / Income Tax Act vs 8 years under Companies Act) for financial ledgers, and confirmation that retaining anonymized invoice records detached from the user meets DPDPA 2023 Section 12 erasure requirements.
2. **Multi-lingual Notice Obligations:**  
   Review of Section 5(3) of DPDPA 2023 regarding whether initial production releases must support notice delivery in all 22 Eighth Schedule languages, or if English plus the app's supported regional languages (Tamil, Hindi, Telugu, Malayalam, Kannada) satisfies statutory compliance for the initial launch.
3. **Sub-Processor Contractual Disclosures:**  
   Confirmation of whether Google LLC and OpenAI LLC must be explicitly named in registration consent text, or if general disclosure in the Privacy Notice is sufficient.
4. **Grievance Redressal Officer Particulars:**  
   Formal verification of the operating entity's legal name, designated grievance officer, official postal address, and escalation procedures to be published in the mobile application.

---

## 8. IMPLEMENTATION CHECKLIST

- [ ] **Stage 1: Registration Privacy Foundation**
  - [ ] Write and apply Prisma migration for `User` consent fields and `ConsentAuditLog`.
  - [ ] Update `auth.schema.ts` to validate mandatory agreements and optional consents.
  - [ ] Update `auth.service.ts` to persist consent timestamps and audit records.
  - [ ] Create `TermsOfServiceScreen` and `PrivacyPolicyScreen` in `mobile/lib/features/legal/`.
  - [ ] Update `RegisterScreen` with interactive consent checkboxes and clickable links.
- [ ] **Stage 2: Cloud AI Disclosure & Controls**
  - [ ] Correct misleading disclaimer in `ai_chat_screen.dart`.
  - [ ] Implement `CloudAiNoticeDialog` in `mobile/lib/features/ai_assistant/widgets/`.
  - [ ] Wire notice dialog into `AiPdfSummarizerScreen`, `AiQuestionGeneratorScreen`, and `TranslatePdfScreen`.
  - [ ] Add Cloud AI Processing toggle in `AccountSettingsScreen`.
- [ ] **Stage 3: Financial Record Retention Architecture**
  - [ ] Update `schema.prisma` relations on `Payment` and `SubscriptionTransaction` to `onDelete: Restrict`.
  - [ ] Update `ProfileService.deleteAccount()` with two-stage deletion and PII scrubbing.
- [ ] **Stage 4: Data Export & Grievance Redressal**
  - [ ] Implement `GET /api/profile/export` with rate limiting and ZIP packaging.
  - [ ] Add "Download My Data" button in `AccountSettingsScreen`.
  - [ ] Add "Legal, Privacy & Grievance" section in `AccountSettingsScreen`.
- [ ] **Stage 5: Device Session Privacy & Dependency Hygiene**
  - [ ] Update `DeviceMetadataUtils.dart` for coarse platform labeling.
  - [ ] Wire device label into `AuthApiService.login()`.
  - [ ] Prune verified unused packages from `mobile/pubspec.yaml`.
  - [ ] Move `@types/sharp` to `devDependencies` in `backend/package.json`.
- [ ] **Stage 6: Comprehensive Verification**
  - [ ] Run backend automated test suite.
  - [ ] Run Flutter test suite.
  - [ ] Run `npx tsc --noEmit` and `flutter analyze`.

---

## 9. COMPLETION CONFIRMATION

Phase 2.2 Privacy Remediation Plan Correction is **100% COMPLETE**.

- **Read-Only Verification:** All specifications were constructed and verified strictly through read-only inspection.
- **Git Branch Status:** Maintained on `security/phase-1-critical-remediation`. Working tree clean of accidental modifications.
- **Deliverable Path:** `docs/legal/PHASE_02_2_CORRECTED_PRIVACY_REMEDIATION_PLAN.md`.

**STATUS: STOPPED. Awaiting explicit user approval before beginning any implementation.**
