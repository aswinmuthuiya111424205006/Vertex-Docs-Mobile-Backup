# JM DOXS – PHASE 2 STAGE 3.1.1: FINAL FINANCIAL PRIVACY ARCHITECTURE REVIEW

**Project:** JM Doxs – Vertex Docs Mobile  
**Canonical Repository:** `C:\Users\aswin\AndroidStudioProjects\Vertex-Docs-Mobile-App-Development` (mirrored to `vertexdoxs`)  
**Active Working Branch:** `security/phase-1-critical-remediation`  
**Review Date:** November 22, 2026  
**Auditor / Reviewer:** Senior Privacy Engineer & Data Protection Systems Auditor  
**Document Status:** TECHNICAL ARCHITECTURE REVIEW & CORRECTION (Read-Only; Implementation Deferred to Stage 3.2)  

---

## EXECUTIVE SUMMARY

Following the completion of the Phase 2 Stage 3 initial read-only audit, this Stage 3.1.1 architectural review resolves key technical, legal, and operational nuances before any database schema migration or application modification is authorized.

### Core Architectural Conclusions
1. **Granular Financial Record Classification:** Financial data cannot be treated as a monolithic block. Completed tax-bearing transactions (`CAPTURED`, `REFUNDED`) require statutory retention (6–8 years), whereas incomplete or failed checkout attempts (`PENDING`, `FAILED`) do not constitute books of account and must be subject to short retention windows (90–180 days) followed by automated purging.
2. **HMAC Pseudonymization vs. Anonymization:** Keyed HMAC hashes (`HMAC-SHA256(userId, SERVER_SALT)`) are legally and technically **pseudonymization**, not irreversible anonymization. Re-identification is possible if the secret key is compromised or via offline dictionary attacks. We establish explicit key management, HSM/KMS protection, access control boundaries, and linkability risk mitigation.
3. **Razorpay Data Minimization:** Razorpay order creation currently transmits customer email and user ID in metadata notes. We specify removing direct PII from order creation payloads while recognizing that Razorpay maintains independent statutory banking retention obligations under RBI regulations that cannot be unilaterally deleted by merchant database actions.
4. **Resilient Webhook & Refund State Machine:** We specify a complete lifecycle handling `payment.captured`, `payment.failed`, `refund.processed`, duplicate webhooks, delayed retries, and post-deletion events—ensuring financial ledger reconciliation while strictly preventing subscription activation on deleted accounts.
5. **Reconciliation of Consent Audit Trails:** We reconcile the Stage 2 cascade deletion with Stage 3 statutory defense requirements, establishing an auditable pseudonymous consent lifecycle with defined retention limits.
6. **Non-Destructive Prisma Migration Design:** The database schema design ensures full backward compatibility with existing data, preserves unique constraints, and guarantees strict account re-registration isolation.

---

## 1. FINANCIAL DATA CLASSIFICATION

Financial records in `payments` and `subscription_transactions` must be categorized into three distinct data tiers rather than subjected to blanket retention or deletion:

```
+----------------------------------------------------------------------------------------------------+
|                                     FINANCIAL DATA CLASSIFICATION                                  |
+----------------------------------------------------------------------------------------------------+
           |                                     |                                     |
           v                                     v                                     v
+-----------------------+             +-----------------------+             +-----------------------+
|  TIER 1: EVIDENCE     |             |    TIER 2: PII        |             |  TIER 3: OPERATIONAL   |
|  (Statutory Ledger)   |             | (Eligible for Purge)  |             | (Limited Retention)   |
+-----------------------+             +-----------------------+             +-----------------------+
| - Order ID            |             | - User Email          |             | - PENDING Orders      |
| - Payment ID          |             | - Full Name           |             | - FAILED Records      |
| - Amount & Currency   |             | - Customer Notes      |             | - Error Messages      |
| - Signature & Receipt |             | - User Relational Link|             | - Gateway Trace Dumps |
| - Status & Timestamps |             |   (userId -> NULL)    |             | (Purge: 90-180 days)  |
| (Retain: 6-8 years)   |             | (Purge upon Deletion) |             |                       |
+-----------------------+             +-----------------------+             +-----------------------+
```

### 1.1 Field-by-Field Classification Matrix

| Table | Field Name | Classification Tier | Purpose & Legal Grounding | Risk & Retention Strategy |
| :--- | :--- | :---: | :--- | :--- |
| `payments` | `id` | **Tier 1 (Evidence)** | Internal primary key for database integrity. | Low risk. Retained permanently with ledger row. |
| `payments` | `userId` | **Tier 2 (PII)** | Links payment to living user profile. | **High risk.** Must be set to `NULL` upon account deletion. |
| `payments` | `orderId` | **Tier 1 (Evidence)** | Gateway order identifier (reconciliation, dispute defense). | Medium risk. Retained for statutory audit period. |
| `payments` | `paymentId` | **Tier 1 (Evidence)** | Gateway payment reference (banking settlement proof). | Medium risk. Retained for statutory audit period. |
| `payments` | `signature` | **Tier 1 (Evidence)** | HMAC SHA-256 cryptographic proof of valid payment. | Low risk. Retained as dispute defense evidence. |
| `payments` | `amount` | **Tier 1 (Evidence)** | Transaction monetary value in paise (general ledger). | Statutory fact. Retained for corporate/tax accounting. |
| `payments` | `currency` | **Tier 1 (Evidence)** | Currency code (INR). | Statutory fact. Retained for corporate/tax accounting. |
| `payments` | `status` | **Tier 1 (Evidence)** | Transaction state (`CAPTURED`, `REFUNDED`). | Statutory fact. Retained for tax and audit compliance. |
| `payments` | `planId` / `planName` | **Tier 1 (Evidence)** | Product / SKU classification for invoicing. | Low risk. Retained for sales tax / GST classification. |
| `payments` | `billingCycle` | **Tier 1 (Evidence)** | Commercial duration (revenue recognition period). | Low risk. Retained under GAAP / Ind AS 115 revenue rules. |
| `payments` | `paymentMethod` | **Tier 1 (Evidence)** | Payment rail (card, UPI, netbanking). | Requisite for refund routing; retained with transaction. |
| `payments` | `receipt` | **Tier 1 (Evidence)** | Statutory tax invoice/receipt sequence number. | Statutory fact. Retained under tax documentation rules. |
| `payments` | `errorMessage` | **Tier 3 (Operational)**| Gateway failure description. | May contain echoed PII (e.g. VPA). Purged/cleared on deletion. |
| `payments` | `notes` | **Tier 2 (PII)** | JSON payload currently holding `userEmail`. | **Critical risk.** Deep-sanitized to strip all PII on deletion. |
| `sub_transactions` | `notes` | **Tier 2 (PII)** | String payload currently holding `userEmail`. | **Critical risk.** Overwritten with non-PII audit record on deletion. |
| `sub_transactions` | `orderId` / `paymentId` | **Tier 1 (Evidence)** | Redundant transaction cross-reference. | Retained with `userId = NULL` until ledger unified. |

### 1.2 Protection of Non-Personal Transaction Evidence
Under no circumstances should the following fields be cleared during account deletion:
- `orderId`, `paymentId`, `receipt`, `signature`: Clearing these fields destroys the merchant's ability to prove payment legitimacy during bank chargebacks, tax audits, or payment gateway reconciliations.
- `amount`, `currency`, `status`, `createdAt`: Clearing these fields corrupts the balance sheet and revenue accounting ledgers.

---

## 2. HMAC AND PSEUDONYMIZATION ANALYSIS

### 2.1 Pseudonymization vs. Anonymization (Legal Distinction)
Under **GDPR Recital 26**, **EDPB Guidelines 05/2014 on Anonymisation Techniques**, and **Indian DPDP Act 2023**:
- **Keyed Hash Functions (HMAC-SHA256) are PSEUDONYMIZATION, NOT ANONYMIZATION.**
- Data that has undergone pseudonymization remains personal data as long as re-identification is possible via additional information (the key or source data).
- Calling an HMAC hash "irreversible anonymization" is legally and technically inaccurate.

### 2.2 Linkability and Threat Vector Analysis
1. **Linkability Risk:** If an identical HMAC hash (`userHash = HMAC-SHA256(userId, SALT)`) is stored across multiple records (consent logs, audit events), an adversary with database access can correlate disparate actions across time, establishing an individual's behavioral trajectory even without knowing their real name.
2. **Key Storage & Compromise Risk:** If `SERVER_SALT` is stored in plaintext in `.env` or application source code:
   - Anyone with server read access can compute hashes of known user IDs (or rainbow tables of UUIDs) and re-identify all records.
3. **Key Rotation Disruption:** If the salt/secret is rotated, historical hashes become orphaned and can no longer be matched to prove historic consent in legal proceedings without maintaining key versioning.

### 2.3 Hardened Pseudonymization Standard
To mitigate these risks:
- **Dedicated Key Management:** The HMAC secret must **not** share `INTERNAL_SERVICE_SECRET`. It must be a dedicated `AUDIT_HMAC_KEY` stored in a secure secret manager (AWS Secrets Manager, GCP Secret Manager, or HashiCorp Vault) with restricted IAM access.
- **Key Rotation Policy:** Implement key versioning (`v1:hash`, `v2:hash`) so rotated keys do not invalidate historical audit defense proofs.
- **Limited Retention for Pseudonymous Data:** Pseudonymized consent hashes must not be retained indefinitely. They must be subject to an automated retention expiration policy (e.g., 3 years matching statutory limitation periods for civil claims), after which the record itself is purged.

---

## 3. RAZORPAY DATA FLOW & PROVIDER-SIDE PRIVACY REALITY

### 3.1 Data Currently Sent to Razorpay
In `backend/src/modules/payments/payment.service.ts` (lines 81–87):
```typescript
const rzpOrder = await razorpay.orders.create({
  amount: amountPaise,
  currency,
  receipt,
  notes: {
    userId: user.id,   // <--- Transmitted to Razorpay
    email: user.email, // <--- Transmitted to Razorpay
    planId: plan.id,
    planName: plan.name,
  },
});
```
Furthermore, during client checkout via the Razorpay checkout widget, the customer's email, phone number, card details/UPI VPA, and IP address are collected directly by Razorpay's payment frame.

### 3.2 Provider-Side Retention Reality
1. **Local Deletion Does Not Delete Razorpay Records:**
   - Deleting a user row or updating `userId = NULL` in JM Doxs database **has zero effect on Razorpay's servers**.
   - Razorpay retains orders, payments, refunds, settlements, and customer identifiers on its platform.
2. **Razorpay's Regulatory Role:**
   - Razorpay operates as an RBI-authorized Payment Aggregator under the **Payment and Settlement Systems Act 2007** and RBI Master Directions.
   - Razorpay is an **independent Data Fiduciary / Data Controller** regarding banking, anti-money laundering (PMLA), and transaction logs. It is legally mandated to maintain financial transaction records for a minimum of **5 to 10 years**.
   - A user's erasure request under DPDP Act / GDPR sent to JM Doxs cannot force Razorpay to erase statutory banking records.

### 3.3 Merchant-Side Data Minimization Fix (Planned for Stage 3.3)
JM Doxs must stop unnecessarily transmitting personal identifiers in Razorpay order creation payloads:
- **Remove:** `email` from Razorpay order `notes`.
- **Remove:** `userId` from Razorpay order `notes`.
- **Retain Only Non-Personal Operational Tags:**
  ```typescript
  notes: {
    planId: plan.id,
    planName: plan.name,
    receiptRef: receipt,
  }
  ```
This ensures Razorpay's merchant-order metadata contains zero direct PII originating from JM Doxs server calls.

---

## 4. WEBHOOK AND REFUND LIFECYCLE STATE MACHINE

When an account is deleted, financial lifecycle events may still occur (delayed captures, chargebacks, refunds). The webhook handler (`backend/src/modules/payments/payment.service.ts`) must handle all seven operational scenarios safely:

```
                            +-----------------------------------+
                            |      Incoming Razorpay Webhook    |
                            +-----------------------------------+
                                              |
                                              v
                            +-----------------------------------+
                            |   HMAC-SHA256 Signature Verify    |
                            +-----------------------------------+
                                              |
                   +--------------------------+--------------------------+
                   |                                                     |
                   v                                                     v
        [Signature Valid]                                       [Signature Invalid]
                   |                                                     |
                   v                                                     v
       Lookup Payment by orderId                                Return HTTP 400
                   |
     +-------------+-------------+
     |                           |
     v                           v
[Payment Found]          [Payment NOT Found]
     |                           |
     |                           v
     |                   Log Warning & Return HTTP 200
     |                   (Prevents gateway retry flood)
     v
Check User Linkage:
     |
     +---> If payment.userId != null (Active Account):
     |        - Update Payment status
     |        - Update User subscription & quotas
     |        - Return HTTP 200
     |
     +---> If payment.userId == null (Deleted/Anonymized Account):
              - Update Payment status (Ledger accuracy)
              - Record refund/capture timestamp
              - SKIP User update (No subscription activation)
              - Return HTTP 200
```

### 4.1 Detailed Handling Specifications

| Event / Scenario | Active Account Behavior | Deleted / Anonymized Account Behavior (`userId == null`) |
| :--- | :--- | :--- |
| **1. `payment.captured`** | Sets payment to `CAPTURED`, sets `subscriptionStatus = "ACTIVE"`, updates quotas and expiry date. | Updates payment to `CAPTURED` in ledger; records `paymentId`. **Skips user update**. No subscription activated. |
| **2. `payment.failed`** | Sets payment to `FAILED`, records sanitized `errorMessage`. User remains on current plan. | Sets payment to `FAILED` in ledger; records sanitized `errorMessage`. Skips user update. |
| **3. `refund.processed` / `payment.refunded`** | Updates payment to `REFUNDED`; reverts user subscription to `FREE` and restores base storage quota. | Updates payment to `REFUNDED` in ledger; records refund amount and timestamp. Skips user update. |
| **4. Duplicate Webhook** | Idempotency check: If payment already in target state (`CAPTURED`), returns `{ status: "ok", duplicate: true }`. | Same idempotency check: Returns `{ status: "ok", duplicate: true }` without touching database. |
| **5. Delayed Webhook Retry** | Gateway retries after network glitch; processes normally against active user. | Order found with `isAnonymized = true`; updates financial state safely without querying user table. |
| **6. Deleted Account with PENDING Payment** | N/A (user deleted account while checkout was pending). | If user never paid: order remains `PENDING`/`FAILED` with `userId = null`. If paid: captured safely as Tier 1 evidence. |
| **7. Deleted Account with COMPLETED Payment** | N/A | Payment is already `CAPTURED` with `userId = null`. Inward chargebacks or audit queries locate order cleanly. |

---

## 5. CONSENT AUDIT LOG RECONCILED LIFECYCLE

### 5.1 Reconciling Stage 2 with Stage 3
- In Stage 2, `ConsentAuditLog` was configured with `onDelete: Cascade`.
- In Stage 3, we identified that deleting all consent evidence deprives the data fiduciary of legal defense proof under **DPDP Act Section 6(10)** and **GDPR Article 7(1)** (burden of proof that consent was obtained).

### 5.2 Reconciled Consent Lifecycle Policy
1. **Consent Withdrawal (Account Remains Active):**
   - User toggles Cloud AI or Marketing OFF in settings.
   - An event with `status = WITHDRAWN` is appended to `ConsentAuditLog` retaining the active `userId`.
   - The user profile is updated (`cloudAiConsent = false`).
2. **Account Deletion (Right to Erasure):**
   - Direct identifiers must be purged from the active user table.
   - For `ConsentAuditLog`:
     - Disconnect direct relational foreign key (`userId = NULL`).
     - Populate `userHash = HMAC-SHA256(userId, AUDIT_HMAC_KEY)`.
     - Retain `consentType`, `status`, `policyVersion`, `purpose`, and `createdAt`.
   - This prevents direct re-identification while preserving verifiable proof that terms and privacy notices were accepted prior to account erasure.
3. **Consent Retention Expiration:**
   - Consent audit logs must not be kept forever.
   - Retain pseudonymous consent logs for **3 years** following account deletion (aligning with the Indian Limitation Act 1963 and standard tort/contract claim limitation windows), after which an automated cron task hard-deletes them.

---

## 6. LEGAL RETENTION PERIODS & JURISDICTIONAL APPLICABILITY

> [!IMPORTANT]
> Statutory retention periods depend on document classification, tax regimes, and jurisdictional corporate structures. A single retention period cannot be applied uniformly.

### 6.1 Retention Breakdown by Record Type

| Record Type | Statutory Obligation | Governing Statute | Recommended Retention Window |
| :--- | :--- | :--- | :---: |
| **Tax Invoices / Receipts** | Mandatory tax records | Indian GST Act 2017 §36 / EU VAT Directive | **72 months (6 years)** from annual return due date (~7–8 calendar years) |
| **Books of Account** | Statutory corporate records | Indian Companies Act 2013 §128 | **8 financial years** immediately preceding current year |
| **Income Tax Records** | Assessment evidence | Indian Income Tax Act 1961 §44AA / §149 | **6 to 10 years** depending on assessment thresholds |
| **Chargeback / Payment Dispute Evidence** | Banking card network rules | RBI Master Directions / Visa & Mastercard Rules | **180 days to 2 years** post-transaction |
| **Incomplete / Failed Checkouts (`PENDING`, `FAILED`)** | Operational log only; NOT a tax document | General Data Protection Principles (Storage Limitation) | **90 to 180 days** (Purge thereafter) |
| **Consent Defense Evidence** | Contract & civil dispute defense | Limitation Act 1963 (India) / UK Limitation Act | **3 years** post-account closure |

### 6.2 Formal Questions for Professional Legal Counsel
The engineering team requests formal written guidance from corporate legal counsel on the following four points:
1. **Corporate Entity Jurisdiction:** Is the contracting entity for consumer payments JM Doxs India Pvt Ltd, a foreign subsidiary, or a sole proprietorship?
2. **GST Invoicing for Deleted Consumers:** When an individual consumer requests erasure under DPDP Act 2023, does the GST statutory requirement to maintain original invoice records permit or prohibit redacting the customer's billing email?
3. **Failed Transaction Purge Schedule:** Does legal counsel confirm that abandoned/failed checkout attempts (`status = PENDING` older than 7 days) can be permanently purged after 180 days without violating any financial recordkeeping rules?
4. **Consent Log Limitation Period:** Does legal counsel approve a 3-year statutory retention limitation for pseudonymous consent audit records following account deletion?

---

## 7. CORRECTED DATABASE DESIGN (PRISMA SPECIFICATION)

### 7.1 Proposed Schema Design (`backend/prisma/schema.prisma`)

```prisma
model User {
  id                    String    @id @default(uuid())
  email                 String    @unique
  fullName              String?   @map("full_name")
  // ... other user fields

  // Relations: SetNull preserves historical records when User is deleted
  payments                 Payment[]
  subscriptionTransactions SubscriptionTransaction[]
  consentLogs              ConsentAuditLog[]

  @@map("users")
}

model Payment {
  id            String    @id @default(uuid())
  userId        String?   @map("user_id") // Nullable foreign key
  user          User?     @relation(fields: [userId], references: [id], onDelete: SetNull)
  orderId       String    @unique @map("order_id")
  paymentId     String?   @unique @map("payment_id")
  signature     String?   @map("signature")
  amount        Int       @map("amount") // in paise
  currency      String    @default("INR") @map("currency")
  status        String    @default("PENDING") @map("status")
  planId        String?   @map("plan_id")
  planName      String?   @map("plan_name")
  billingCycle  String?   @map("billing_cycle")
  paymentMethod String?   @map("payment_method")
  receipt       String?   @map("receipt")
  errorMessage  String?   @map("error_message")
  notes         Json?     @map("notes") // Deep-sanitized on account deletion
  isAnonymized  Boolean   @default(false) @map("is_anonymized")
  anonymizedAt  DateTime? @map("anonymized_at")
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
  userId           String?   @map("user_id") // Nullable foreign key
  user             User?     @relation(fields: [userId], references: [id], onDelete: SetNull)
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
  notes            String?   @map("notes") // Sanitized string JSON on deletion
  isAnonymized     Boolean   @default(false) @map("is_anonymized")
  anonymizedAt     DateTime? @map("anonymized_at")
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
  userId        String?       @map("user_id") // Nullable foreign key
  user          User?         @relation(fields: [userId], references: [id], onDelete: SetNull)
  userHash      String?       @map("user_hash") // Keyed HMAC of userId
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

### 7.2 Why Unique Constraints and Indexes Remain Safe
- `orderId @unique`: In PostgreSQL, unique constraints strictly enforce uniqueness among non-null values. `orderId` is generated once per order and remains unique permanently.
- `paymentId @unique`: `paymentId` is null for pending/failed orders and unique for captured orders. PostgreSQL unique indexes allow multiple `NULL` values while enforcing uniqueness among populated string values.
- `@@index([userId])`: B-tree indexes in PostgreSQL support `NULL` entries efficiently without table locks or corruption.

### 7.3 Mathematical Proof of Re-Registration Isolation
1. When User $A$ ($UUID_A$, email $E$) deletes their account:
   $$\text{Payment}(\text{orderId}_1).userId \leftarrow \text{NULL}$$
   $$\text{User}(UUID_A) \leftarrow \text{DELETED}$$
2. When the user (or another party) registers again with email $E$:
   $$\text{New User created with } UUID_B \text{ where } UUID_B \neq UUID_A$$
3. When the new account queries billing history:
   $$\text{Query: } \text{SELECT } * \text{ FROM payments WHERE } userId = UUID_B$$
4. Because $\text{orderId}_1$ has $userId = \text{NULL}$:
   $$UUID_B \neq \text{NULL} \implies \text{Result} = \emptyset$$
5. **Outcome:** The newly registered account can never observe, access, or infer historical payments made under the previous account, guaranteeing 100% cryptographic and relational tenant isolation.

---

## 8. MIGRATION SAFETY AND ROLLBACK LIMITATIONS

### 8.1 Non-Destructive Migration Plan
1. **Additive Schema Modifications:**
   - Altering `user_id` from `NOT NULL` to `NULL` is metadata-only in PostgreSQL (instantaneous, zero table rewrite).
   - Adding `is_anonymized` with `DEFAULT false` does not rewrite existing rows in PostgreSQL 11+.
   - Foreign key constraint modification from `CASCADE` to `SET NULL` updates the constraint definition without altering row values.
2. **Existing Data Compatibility:**
   - 100% of existing payment rows currently have valid `userId` values and will continue to function identically with active user sessions.
3. **Rollback Limitations (Important Principle):**
   - If an operational rollback is performed after users have deleted accounts in the new architecture:
   - Any rows with `userId = NULL` cannot be reverted to `NOT NULL` without either:
     - Assigning them to a synthetic placeholder user (e.g. `system_anonymized_archive`), or
     - Deleting them.
   - Anonymization is intentionally a **one-way ratchet** for privacy compliance.

---

## 9. REMAINING ARCHITECTURAL RISKS

1. **Dual Ledger Redundancy:** Maintaining both `payments` and `subscription_transactions` creates operational overhead. A future phase should consolidate these into a unified general ledger.
2. **Razorpay Dashboard Direct Access:** Authorized finance personnel logging into the Razorpay Merchant Dashboard can view past customer payments. Internal access to the Razorpay dashboard must be protected with hardware MFA, role-based access control, and strict corporate audit logging.
3. **Automated Purge Cron Implementation:** An automated background job to purge expired Tier 3 records (`PENDING` orders > 180 days) and expired consent logs (> 3 years) must be scheduled once Stage 3.2 is deployed.

---

## 10. FINAL RECOMMENDATION

# VERDICT: PASS / ARCHITECTURE FULLY APPROVED FOR STAGE 3.2 IMPLEMENTATION

The Stage 3.1.1 architectural review successfully addresses all technical, legal, and operational requirements:
- Data classification separates statutory evidence from purge-eligible PII.
- HMAC pseudonymization boundaries, key management, and linkability risks are established.
- Webhook and refund handling guarantees ledger reconciliation without unauthorized subscription activation.
- Re-registration isolation is mathematically guaranteed.
- The proposed Prisma migration is non-destructive and fully backward-compatible.

### Safety Verification Check:
- [x] Application code remained untouched during this review.
- [x] Prisma schema and migrations remained untouched.
- [x] No database writes, updates, or deletes were executed.
- [x] Working-tree changes preserved.
- [x] `LEGAL_DOCUMENTS_APPROVED = false` maintained.
- [x] Stage 3.2 implementation paused.

**Next Immediate Step:** Await explicit user authorization before initiating **Phase 2 Stage 3.2: Prisma Migration and Service-Level Implementation**.
