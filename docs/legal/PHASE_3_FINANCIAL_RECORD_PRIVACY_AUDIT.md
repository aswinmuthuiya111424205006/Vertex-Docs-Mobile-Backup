# JM DOXS – PHASE 2 STAGE 3: FINANCIAL RECORD PRIVACY, RETENTION & ANONYMIZATION AUDIT

**Project:** JM Doxs – Vertex Docs Mobile  
**Canonical Repository:** `C:\Users\aswin\AndroidStudioProjects\Vertex-Docs-Mobile-App-Development` (mirrored to `vertexdoxs`)  
**Active Working Branch:** `security/phase-1-critical-remediation`  
**Audit Date:** November 22, 2026  
**Auditor / Verifier:** Senior Privacy Engineer & Data Protection Systems Auditor  
**Document Classification:** Architectural Audit, Data Flow Analysis & Technical Design Specification  
**Status:** READ-ONLY AUDIT & ARCHITECTURAL SPECIFICATION (Implementation Pending Authorization)  

---

## EXECUTIVE SUMMARY

Under Phase 2 Stage 3, a comprehensive read-only audit of the financial record lifecycle was conducted across the backend, mobile application, Prisma ORM data layer, Razorpay payment gateway integration, and account deletion workflows.

### Core Audit Verdict: **CRITICAL ARCHITECTURAL CONFLICT IDENTIFIED**
The current JM Doxs application exhibits a fundamental conflict between data privacy erasure ("Right to be Forgotten") and statutory financial accounting requirements:
1. **Destructive Cascade on Account Deletion:** When a user triggers account deletion (`DELETE /api/profile`), Prisma executes `prisma.user.delete({ where: { id: userId } })`. Because foreign key relationships on `payments`, `subscription_transactions`, and `consent_audit_logs` are configured with `onDelete: Cascade`, **100% of payment receipts, transaction logs, and consent audit records are permanently purged from the database**.
2. **Statutory Non-Compliance:** Complete destruction of payment records violates statutory tax, accounting, and anti-money laundering preservation mandates across major commercial jurisdictions (e.g., Section 128 of the Indian Companies Act 2013, Section 44AA of the Income Tax Act 1961, Section 36 of the GST Act 2017, EU VAT Directive 2006/112/EC, and IRS 7-year standards).
3. **Personally Identifiable Information (PII) Leakage in Ledgers:** The application currently embeds plaintext email addresses in both `Payment.notes` (`{"userEmail": "..."}`) and `SubscriptionTransaction.notes` (`{"userEmail": "..."}`), as well as transmitting user IDs and email addresses to the Razorpay order creation API.
4. **Webhook & Refund Vulnerabilities Post-Deletion:** If a user deletes their account while a transaction is pending or before a refund is settled, subsequent Razorpay webhook dispatches (`payment.captured`, `payment.failed`, or refund callbacks) fail or orphan financial events because the corresponding payment row and user row no longer exist in the merchant database.
5. **Architectural Resolution Designed:** This specification designs an auditable **Retention & Anonymization Architecture** utilizing `onDelete: SetNull` foreign keys, selective field anonymization, metadata sanitization, and strict re-registration isolation.

---

## 1. EXISTING ARCHITECTURE & DATA FLOW

The application currently manages billing, subscriptions, and financial records across two distinct database tables and two parallel service layers:

```
                           +----------------------------------------+
                           |           Mobile Client (Flutter)      |
                           +----------------------------------------+
                                        |                   |
                       POST /api/subscription/checkout      | POST /api/payments/create-order
                                        |                   |
                                        v                   v
+------------------------------------------------+ +--------------------------------------------+
|         SubscriptionService.createCheckout     | |            PaymentService.createOrder      |
+------------------------------------------------+ +--------------------------------------------+
                        |                                                   |
                        v                                                   v
   Writes to: `subscription_transactions`                      Writes to: `payments`
   (status: "PENDING", notes: JSON with email)                (status: "PENDING", notes: JSON with email)
                        |                                                   |
                        +-----------------------+   +-----------------------+
                                                |   |
                                                v   v
                               +-------------------------------------+
                               |         Razorpay Orders API         |
                               | (receives userId, userEmail in notes)|
                               +-------------------------------------+
                                                |
                               +-------------------------------------+
                               |      Razorpay Payment / Webhook     |
                               +-------------------------------------+
                                                |
                      +-------------------------+-------------------------+
                      |                                                   |
                      v                                                   v
POST /api/subscription/verify                        POST /api/payments/webhook
Updates: `subscription_transactions`                 Updates: `payments` (status: "CAPTURED")
Updates: `users` (storagePlan, subscriptionStatus)   Updates: `users` (storagePlan, subscriptionStatus)
```

### 1.1 Existing Prisma Models (`backend/prisma/schema.prisma`)

#### `User` (Lines 11–66)
```prisma
model User {
  id                    String    @id @default(uuid())
  email                 String    @unique
  fullName              String?   @map("full_name")
  storagePlan           String    @default("FREE") @map("storage_plan")
  subscriptionStatus    String    @default("FREE") @map("subscription_status")
  subscriptionExpiresAt DateTime? @map("subscription_expires_at")
  subscriptionStartDate DateTime? @map("subscription_start_date")
  subscriptionEndDate   DateTime? @map("subscription_end_date")
  paymentProvider       String?   @map("payment_provider")
  paymentReference      String?   @map("payment_reference")
  createdAt             DateTime  @default(now()) @map("created_at")
  updatedAt             DateTime  @updatedAt @map("updated_at")

  subscriptionTransactions SubscriptionTransaction[]
  payments                 Payment[]
  consentLogs              ConsentAuditLog[]
  // ... other relations
  @@map("users")
}
```

#### `SubscriptionTransaction` (Lines 125–147)
```prisma
model SubscriptionTransaction {
  id               String   @id @default(uuid())
  userId           String   @map("user_id")
  user             User     @relation(fields: [userId], references: [id], onDelete: Cascade)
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
  @@index([paymentId])
  @@map("subscription_transactions")
}
```

#### `Payment` (Lines 149–174)
```prisma
model Payment {
  id            String   @id @default(uuid())
  userId        String   @map("user_id")
  user          User     @relation(fields: [userId], references: [id], onDelete: Cascade)
  orderId       String   @unique @map("order_id")
  paymentId     String?  @unique @map("payment_id")
  signature     String?  @map("signature")
  amount        Int      @map("amount") // Amount in paise
  currency      String   @default("INR") @map("currency")
  status        String   @default("PENDING") @map("status") // PENDING, CAPTURED, FAILED, REFUNDED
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
  @@index([paymentId])
  @@index([status])
  @@map("payments")
}
```

#### `ConsentAuditLog` (Lines 609–621)
```prisma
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
```

---

## 2. FINANCIAL DATA INVENTORY

A complete classification of every field stored across financial records:

| Model / Table | Field | Data Type | Classification | Privacy Sensitivity | Purpose / Legal Necessity |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `payments` | `id` | UUID | Internal Identifier | Low | Internal primary key |
| `payments` | `userId` | UUID | Direct Personal Identifier | **High** | Links payment to user profile |
| `payments` | `orderId` | String | Gateway Transaction ID | Medium | Razorpay reconciliation, dispute defense |
| `payments` | `paymentId` | String | Gateway Transaction ID | Medium | Banking settlement reference |
| `payments` | `signature` | String | Cryptographic Proof | Low | Cryptographic proof of authorization |
| `payments` | `amount` | Integer | Financial Fact (Paise) | Statutory Fact | Tax & revenue accounting |
| `payments` | `currency` | String | Financial Fact | Statutory Fact | Tax & revenue accounting |
| `payments` | `status` | String | Transaction State | Statutory Fact | Audit trial (CAPTURED, REFUNDED) |
| `payments` | `planId` / `planName` | String | Product Identification | Low | SKU classification for invoice |
| `payments` | `billingCycle` | String | Commercial Term | Low | Revenue recognition period |
| `payments` | `paymentMethod` | String | Payment Rail | Medium | Requisite for refund routing |
| `payments` | `receipt` | String | Merchant Receipt ID | Low | Statutory invoice sequence |
| `payments` | `errorMessage` | String | Gateway Failure Text | Medium | Troubleshooting failed transactions |
| `payments` | `notes` | JSON | **PII Embedded Payload** | **CRITICAL** | Contains `userEmail`, customer metadata |
| `subscription_transactions` | `notes` | String | **PII Embedded Payload** | **CRITICAL** | Contains `userEmail: user.email` |
| `users` | `paymentReference` | String | Gateway Transaction ID | Medium | Fast lookup for active subscription |

### Critical Finding on `notes` Fields
- In `backend/src/services/subscription.service.ts` (lines 166–171):
  ```typescript
  notes: JSON.stringify({
    planId: plan.id,
    userEmail: user.email, // <--- DIRECT PII STORED IN FINANCIAL LEDGER
    storageQuotaBytes: plan.storageQuotaBytes,
    durationDays: plan.durationDays,
  })
  ```
- In `backend/src/modules/payments/payment.service.ts` (lines 116–120):
  ```typescript
  notes: {
    planId: plan.id,
    planName: plan.name,
    userEmail: user.email, // <--- DIRECT PII STORED IN FINANCIAL LEDGER
    ...(clientNotes || {}),
  }
  ```
- In Razorpay order dispatch (lines 81–87):
  ```typescript
  notes: {
    userId: user.id,
    email: user.email, // <--- TRANSMITTED EXTERNALLY TO GATEWAY
    planId: plan.id,
    planName: plan.name,
  }
  ```

---

## 3. CURRENT ACCOUNT DELETION BEHAVIOR

### 3.1 Execution Flow Inspection
When a user initiates account deletion from the mobile client (`AccountSecurityScreen` -> `ProfileApiService.deleteAccount()`), the backend executes `ProfileService.deleteAccount(userId)` (`backend/src/services/profile.service.ts`, lines 150–210):

```
1. Validate User existence in Database.
2. Query user's documents and unlink physical files from local storage and AWS S3.
3. Remove user's local directory: `uploads/documents/:userId`.
4. Execute: `prisma.user.delete({ where: { id: userId } })`
   |
   +---> Relational Cascade in PostgreSQL:
         - documents                  --> CASCADE DELETED
         - refresh_tokens             --> CASCADE DELETED
         - password_reset_tokens      --> CASCADE DELETED
         - subscription_transactions  --> CASCADE DELETED (Financial Destruction)
         - payments                   --> CASCADE DELETED (Financial Destruction)
         - consent_audit_logs         --> CASCADE DELETED (Statutory Evidence Destruction)
         - ai_conversations           --> CASCADE DELETED
         - document_chunks            --> CASCADE DELETED
         - signatures                 --> CASCADE DELETED
```

### 3.2 Impact Analysis of Hard Deletion

| Component | Current State Upon Account Deletion | Legal / Architectural Impact |
| :--- | :--- | :--- |
| **Payment Records (`payments`)** | **Hard Deleted** | Destroys general ledger, preventing tax audit compliance, VAT/GST filing, and dispute defense. |
| **Subscription Records (`subscription_transactions`)** | **Hard Deleted** | Eliminates contract duration and recurring billing evidence. |
| **Consent Records (`consent_audit_logs`)** | **Hard Deleted** | Destroys historical proof that processing was consensual while the account was active. |
| **Razorpay Gateway Orders** | **Retained on Gateway** | Gateway maintains transaction records, but merchant database has zero corresponding records (permanent reconciliation mismatch). |
| **Chargeback Defense** | **Impossible** | Bank disputes cannot be verified against internal merchant records. |
| **Webhook Retries** | **Failed / Orphaned** | Webhook retries for `payment.captured` or `payment.failed` return 404 or drop silently without recording financial state. |

---

## 4. SECURITY AND PRIVACY FINDINGS

### Finding 1: Conflict Between Right to Erasure and Statutory Tax Mandates
- **Severity:** CRITICAL
- **Grounding:** Under GDPR Article 17(3)(b) and Indian DPDP Act 2023 Section 12(2), the right to erasure does **not** apply to the extent that processing is necessary for compliance with a legal obligation which requires processing by applicable law.
- **Defect:** JM Doxs currently applies blanket cascading deletion to all rows, destroying statutory financial accounting records.

### Finding 2: Plaintext Email Embedded in Financial `notes`
- **Severity:** HIGH
- **Grounding:** In both `Payment.notes` and `SubscriptionTransaction.notes`, `user.email` is persisted in JSON fields.
- **Defect:** If financial records are simply preserved without anonymization, personal email addresses remain in the database indefinitely, defeating the core privacy purpose of account deletion.

### Finding 3: Database Foreign Key Constraint Rigidly Enforces Cascade
- **Severity:** HIGH
- **Grounding:** In `schema.prisma`, `Payment.userId` and `SubscriptionTransaction.userId` are marked `String` (mandatory, non-nullable) with `onDelete: Cascade`.
- **Defect:** PostgreSQL cannot delete a `User` row without deleting the corresponding `Payment` rows unless the foreign key is migrated to `onDelete: SetNull` with a nullable `userId: String?`.

### Finding 4: Dual Ledger Desynchronization
- **Severity:** MEDIUM
- **Grounding:** Two parallel financial tables (`payments` and `subscription_transactions`) track similar Razorpay transactions with differing schemas (`notes` is JSON in `Payment`, but String in `SubscriptionTransaction`).
- **Defect:** Maintaining two uncoordinated financial models increases the risk of partial anonymization where one table is cleaned but the other retains identifying data.

### Finding 5: Re-Registration Account Isolation Risk
- **Severity:** MEDIUM
- **Grounding:** If historical payment records were retained using the original `userId` or linked by email, a user re-registering with the same email could potentially view historical invoices.
- **Defect:** Anonymization must sever the `userId` relational link completely (`userId = NULL`) so newly registered users with recycled or re-used email addresses never inherit historical transactions.

---

## 5. RECOMMENDED RETENTION AND ANONYMIZATION ARCHITECTURE

To reconcile data minimization with statutory financial accounting laws, JM Doxs must implement a **Two-Tier Privacy & Retention Architecture**:

```
+---------------------------------------------------------------------------------------------------+
|                                  USER INITIATES ACCOUNT DELETION                                  |
+---------------------------------------------------------------------------------------------------+
                                                  |
                  +-------------------------------+-------------------------------+
                  |                                                               |
                  v                                                               v
  +-------------------------------+                               +-------------------------------+
  |       TIER 1: PURGE PII       |                               |      TIER 2: ANONYMIZE LEDGER |
  +-------------------------------+                               +-------------------------------+
  | - Full Name, Email, Password  |                               | - Retain Order ID, Payment ID |
  | - Refresh & Password Tokens   |                               | - Retain Amount, Currency     |
  | - S3 Documents & Local Files  |                               | - Retain Timestamp, Receipt   |
  | - AI Conversations & Chunks   |                               | - Set userId = NULL (SetNull) |
  | - Saved Signatures & Workflows|                               | - Sanitize notes (strip email)|
  | - Delete User Database Row    |                               | - Set isAnonymized = true     |
  +-------------------------------+                               +-------------------------------+
```

### 5.1 Architectural Principles
1. **Preserve Financial Facts, Purge Direct PII:**
   - Retain: `orderId`, `paymentId`, `amount`, `currency`, `status`, `planId`, `planName`, `billingCycle`, `paymentMethod`, `receipt`, `createdAt`, `updatedAt`.
   - Purge: `user.email`, `user.fullName`, `user.passwordHash`, client notes containing personal details.
2. **Sever Foreign Key Linkage (`userId = NULL`):**
   - Alter foreign keys on `payments` and `subscription_transactions` to `onDelete: SetNull`.
   - When the user account is deleted, the relational link is severed. The payment row remains an unlinked, immutable ledger entry.
3. **Deep Sanitization of Metadata (`notes`):**
   - Upon deletion, execute a targeted sanitization update on `Payment.notes` and `SubscriptionTransaction.notes`:
     - Overwrite `userEmail` with `[ANONYMIZED]`.
     - Strip any arbitrary `clientNotes` or customer address details.
     - Add explicit audit flags: `{"anonymized": true, "anonymizedAt": "<ISO-TIMESTAMP>"}`.
4. **Consent Audit Trail Pseudonymization:**
   - Do not cascade-delete `ConsentAuditLog`.
   - Update `ConsentAuditLog` records by replacing `userId` with a one-way cryptographic SHA-256 hash (`userHash = HMAC-SHA256(userId, SERVER_SALT)`) and set `userId = NULL`.
   - This maintains verifiable statutory proof that terms and privacy notices were accepted without storing direct identifiers.
5. **Post-Deletion Webhook Resilience:**
   - Webhook handlers (`payment.service.ts`) must support `payment.userId === null`.
   - If Razorpay dispatches a late `payment.captured` or `payment.failed` event for an anonymized order:
     - The financial status in `payments` is updated idempotently.
     - The handler checks `if (payment.userId) { ... }` and safely skips subscription activation without crashing or attempting to query a non-existent user.
6. **Strict Re-Registration Isolation:**
   - `GET /api/payments/history` and `GET /api/subscription/history` filter strictly by `where: { userId: req.user.id }`.
   - Because historical records have `userId = NULL`, a user re-registering with the same email receives an entirely blank payment history, preventing information disclosure.

---

## 6. PROPOSED DATABASE CHANGES (TECHNICAL DESIGN ONLY)

> [!IMPORTANT]
> The following schema modifications are **architectural design proposals only**. In accordance with the prompt constraints, no Prisma migrations or schema edits have been executed.

### 6.1 Proposed Prisma Schema Changes (`schema.prisma`)

```prisma
model Payment {
  id            String    @id @default(uuid())
  userId        String?   @map("user_id") // CHANGED: Made nullable
  user          User?     @relation(fields: [userId], references: [id], onDelete: SetNull) // CHANGED: SetNull
  orderId       String    @unique @map("order_id")
  paymentId     String?   @unique @map("payment_id")
  signature     String?   @map("signature")
  amount        Int       @map("amount")
  currency      String    @default("INR") @map("currency")
  status        String    @default("PENDING") @map("status")
  planId        String?   @map("plan_id")
  planName      String?   @map("plan_name")
  billingCycle  String?   @map("billing_cycle")
  paymentMethod String?   @map("payment_method")
  receipt       String?   @map("receipt")
  errorMessage  String?   @map("error_message")
  notes         Json?     @map("notes")
  isAnonymized  Boolean   @default(false) @map("is_anonymized") // ADDED: Audit flag
  anonymizedAt  DateTime? @map("anonymized_at") // ADDED: Timestamp of anonymization
  createdAt     DateTime  @default(now()) @map("created_at")
  updatedAt     DateTime  @updatedAt @map("updated_at")

  @@index([userId])
  @@index([orderId])
  @@index([paymentId])
  @@index([status])
  @@index([isAnonymized])
  @@map("payments")
}

model SubscriptionTransaction {
  id               String    @id @default(uuid())
  userId           String?   @map("user_id") // CHANGED: Made nullable
  user             User?     @relation(fields: [userId], references: [id], onDelete: SetNull) // CHANGED: SetNull
  planId           String    @map("plan_id")
  planName         String    @map("plan_name")
  billingCycle     String    @map("billing_cycle")
  amount           Int       @map("amount")
  currency         String    @default("INR") @map("currency")
  status           String    @default("PENDING") @map("status")
  orderId          String    @unique @map("order_id")
  paymentId        String?   @map("payment_id")
  paymentSignature String?   @map("payment_signature")
  paymentProvider  String    @default("RAZORPAY") @map("payment_provider")
  notes            String?   @map("notes")
  isAnonymized     Boolean   @default(false) @map("is_anonymized") // ADDED: Audit flag
  anonymizedAt     DateTime? @map("anonymized_at") // ADDED: Timestamp of anonymization
  createdAt        DateTime  @default(now()) @map("created_at")
  updatedAt        DateTime  @updatedAt @map("updated_at")

  @@index([userId])
  @@index([orderId])
  @@index([paymentId])
  @@index([isAnonymized])
  @@map("subscription_transactions")
}

model ConsentAuditLog {
  id            String        @id @default(uuid())
  userId        String?       @map("user_id") // CHANGED: Made nullable
  user          User?         @relation(fields: [userId], references: [id], onDelete: SetNull) // CHANGED: SetNull
  userHash      String?       @map("user_hash") // ADDED: One-way HMAC hash of userId for audit defense
  consentType   ConsentType   @map("consent_type")
  status        ConsentStatus @map("status")
  policyVersion String        @map("policy_version")
  purpose       String        @map("purpose")
  createdAt     DateTime      @default(now()) @map("created_at")

  @@index([userId, consentType])
  @@index([userHash])
  @@map("consent_audit_logs")
}
```

### 6.2 Proposed Service-Level Anonymization Logic (`ProfileService.deleteAccount`)

```typescript
// Proposed Step 2.5 inside ProfileService.deleteAccount:
const now = new Date();

// 1. Anonymize Payment records
await prisma.payment.updateMany({
  where: { userId },
  data: {
    userId: null,
    isAnonymized: true,
    anonymizedAt: now,
    notes: {
      anonymized: true,
      anonymizedAt: now.toISOString(),
      reason: "USER_REQUESTED_ACCOUNT_DELETION",
    },
    errorMessage: null, // Clear any failure messages that might contain bank details
  },
});

// 2. Anonymize SubscriptionTransaction records
await prisma.subscriptionTransaction.updateMany({
  where: { userId },
  data: {
    userId: null,
    isAnonymized: true,
    anonymizedAt: now,
    notes: JSON.stringify({
      anonymized: true,
      anonymizedAt: now.toISOString(),
      reason: "USER_REQUESTED_ACCOUNT_DELETION",
    }),
  },
});

// 3. Pseudonymize ConsentAuditLog records
const salt = process.env.INTERNAL_SERVICE_SECRET || "default_audit_salt";
const userHash = crypto.createHmac("sha256", salt).update(userId).digest("hex");

await prisma.consentAuditLog.updateMany({
  where: { userId },
  data: {
    userId: null,
    userHash: userHash,
  },
});
```

---

## 7. MIGRATION AND ROLLBACK RISKS

### 7.1 Database Migration Risks
1. **Foreign Key Constraint Alteration:**
   - Modifying PostgreSQL constraints from `ON DELETE CASCADE` to `ON DELETE SET NULL` requires dropping and recreating foreign key constraints on `payments`, `subscription_transactions`, and `consent_audit_logs`.
   - On production tables with active write traffic, `ALTER TABLE ... DROP CONSTRAINT ... ADD CONSTRAINT ...` acquires an `ACCESS EXCLUSIVE` lock.
   - *Mitigation:* Ensure migration scripts run during low-traffic windows or use Prisma standard migration transaction blocks.
2. **Column Nullability Alteration:**
   - Converting `user_id` from `NOT NULL` to `NULLABLE` is an instantaneous metadata change in PostgreSQL (does not rewrite table rows).
3. **Application Type Discrepancies:**
   - In TypeScript, Prisma Client will generate `userId: string | null` for `Payment` and `SubscriptionTransaction`.
   - Any backend service accessing `payment.userId` without null-checking (e.g., `payment.userId.toLowerCase()`) will cause runtime `TypeError`.
   - *Mitigation:* Comprehensive code audit of `payment.service.ts`, `subscription.service.ts`, and payment controllers prior to migration.

### 7.2 Rollback Strategy
1. **Schema Rollback:**
   - Reverting to `onDelete: Cascade` would require updating any `NULL` `user_id` values before adding back the `NOT NULL` constraint.
   - If records have been anonymized (`user_id = NULL`), they cannot be restored to non-null unless mapped to a synthetic dummy user (`e.g., deleted_user_placeholder`).
2. **Data Integrity Guarantee:**
   - Anonymization is intentionally irreversible. Once personal identifiers are overwritten with `[ANONYMIZED]`, they cannot be reconstructed.

---

## 8. LEGAL QUESTIONS REQUIRING PROFESSIONAL REVIEW

> [!NOTE]
> The following items represent critical legal and jurisdictional questions that must be submitted to qualified legal counsel. Technical teams must not make unilateral legal assumptions.

1. **Statutory Retention Windows Across Operational Jurisdictions:**
   - *Question for Legal:* What is the legally binding financial retention period for JM Doxs?
     - India: Section 128 of the Companies Act 2013 (8 financial years), Section 44AA of Income Tax Act 1961 (6 years), Section 36 of GST Act (72 months / 6 years).
     - European Union / UK: 6 to 10 years depending on jurisdiction.
     - United States: 7 years (IRS Rule).
   - *Recommendation:* Legal counsel must specify the exact data retention policy duration to document in terms and privacy notices.
2. **Payment Aggregator (Razorpay) Data Controller Status:**
   - *Question for Legal:* Under the Indian Digital Personal Data Protection (DPDP) Act 2023 and RBI Master Directions for Payment Aggregators, is Razorpay classified as an independent Data Fiduciary (Data Controller) or a Data Processor for customer payment credentials?
   - *Context:* When an erasure request is executed by JM Doxs, is JM Doxs legally obligated to instruct Razorpay to erase customer payment methods, or does Razorpay retain them under independent statutory banking mandates?
3. **GST Tax Invoice Compliance vs. Data Erasure:**
   - *Question for Legal:* In B2B or consumer transactions where statutory tax invoices are generated with customer details, does the statutory obligation to preserve invoices in their original issued form override a consumer's right to erasure?
4. **Consent Audit Record Retention Period:**
   - *Question for Legal:* What is the applicable statute of limitations for consumer contract disputes or regulatory investigations under which pseudonymized `ConsentAuditLog` records must be retained?

---

## 9. IMPLEMENTATION STAGES

Following architectural review and formal approval, implementation will proceed in four structured stages:

```
[STAGE 3.1] Architectural Audit & Design Approval (CURRENT - COMPLETED)
     │
     ▼
[STAGE 3.2] Prisma Schema Migration
     ├── Make `userId` nullable in `Payment`, `SubscriptionTransaction`, `ConsentAuditLog`
     ├── Change `onDelete: Cascade` to `onDelete: SetNull`
     ├── Add `isAnonymized` and `anonymizedAt` fields
     └── Generate and verify additive Prisma migration
     │
     ▼
[STAGE 3.3] Backend Service Hardening
     ├── Update `ProfileService.deleteAccount` with selective metadata anonymization
     ├── Update `PaymentService` webhook handlers with null-user guards
     └── Decouple re-registration query paths
     │
     ▼
[STAGE 3.4] Automated Test Suite & Final Verification
     ├── Test account deletion preserves anonymized financial records
     ├── Test webhook resilience on anonymized payments
     ├── Test re-registration history isolation
     └── Publish Stage 3 Verification Report
```

---

## 10. AUDIT RECOMMENDATION

# VERDICT: PASS / ARCHITECTURE APPROVED FOR PLANNING

The audit conclusively identifies that the current account deletion workflow destroys statutory financial ledgers, and proposes a complete, privacy-compliant **Retention & Anonymization Architecture**.

### Safety Check:
- [x] Application code remained untouched during this audit.
- [x] Database schema and migrations remained untouched.
- [x] No destructive SQL statements were executed.
- [x] No existing user or payment records were modified.
- [x] Working-tree changes preserved.
- [x] `LEGAL_DOCUMENTS_APPROVED = false` maintained.

**Next Immediate Step:** Await team lead and legal review approval before proceeding to **Stage 3.2 – Prisma Schema Migration & Service Implementation**.
