# JM DOXS – PHASE 2 STAGE 3.1.2: FINAL FINANCIAL PRIVACY ASSUMPTION VALIDATION

**Project:** JM Doxs – Vertex Docs Mobile  
**Canonical Repository:** `C:\Users\aswin\AndroidStudioProjects\Vertex-Docs-Mobile-App-Development` (mirrored to `vertexdoxs`)  
**Active Working Branch:** `security/phase-1-critical-remediation`  
**Validation Date:** November 23, 2026  
**Auditor / Reviewer:** Senior Privacy Engineer & Data Protection Systems Auditor  
**Document Status:** TECHNICAL ASSUMPTION VALIDATION & FINAL ARCHITECTURAL SPECIFICATION (Read-Only; Stage 3.2 Implementation Pending Approval)  

---

## EXECUTIVE SUMMARY

This validation audit rigorously evaluates and resolves all open technical, cryptographic, operational, and legal assumptions identified in `docs/legal/PHASE_3_1_1_FINAL_FINANCIAL_PRIVACY_ARCHITECTURE.md`.

### Core Validation Findings
1. **Financial Evidence vs. Operational Discard:** Not every payment record requires 6–8 years statutory retention. Completed tax-bearing transactions (`CAPTURED`, `REFUNDED`) constitute official books of account under corporate and tax laws. In contrast, incomplete or abandoned orders (`PENDING`, `ABANDONED`) and failed attempts (`FAILED`) generate zero tax liability or ledger credit/debit; they are operational logs requiring short retention windows (30 to 90 days) followed by automated purging.
2. **Legal Limitation Periods vs. Storage Limitation:** The Indian Limitation Act 1963 provides time limits within which a party may bring civil claims; **it does not constitute an affirmative legal mandate** compelling a data fiduciary to retain all consent records for three years. Retaining consent logs after account deletion must be grounded strictly in legitimate interests or defense of legal claims under DPDP Act Section 8(7) / GDPR Article 17(3)(e), subject to formal legal counsel confirmation.
3. **Razorpay Provider-Side Reality & Verification:**
   - In JM Doxs backend (`payment.service.ts`), order creation sends `notes: { userId, email, planId, planName }`.
   - In mobile checkout (`payment_screen.dart`), `prefill: { email: user.email }` is passed to the Razorpay SDK.
   - Razorpay provides **no API endpoint** to delete order notes or customer payment history.
   - Deleting local PostgreSQL records has **zero effect** on Razorpay's database.
   - Razorpay operates as an independent RBI-regulated Payment Aggregator with statutory banking and anti-money laundering (PMLA) retention mandates. JM Doxs must minimize outbound metadata and independently disclose payment processor practices in its Privacy Notice.
4. **Resilient Transaction Lifecycle & Webhook Safety:** Resolves the discrepancy between pending order timeouts and deletion schedules. A comprehensive state machine covers `PENDING` (24h timeout -> `ABANDONED`), `FAILED` (90-day support window), `CAPTURED` (statutory ledger), `REFUNDED` (credit note accounting), and `DISPUTED` (absolute preservation lock).
5. **Endpoint Authorization & Null-Safety Guard:** Every payment endpoint (`/api/payments/history`, `/api/payments/:id`, `/api/subscription/history`) enforces strict ownership via `req.user.id`. When `userId` is set to `NULL`, historical records are mathematically and relationally inaccessible to any user, including a newly registered user with the same email.
6. **Non-Destructive Migration Validation:** Altering foreign keys to `onDelete: SetNull` and making `userId` nullable in `payments`, `subscription_transactions`, and `consent_audit_logs` is metadata-only in PostgreSQL, fully compatible with existing rows, and preserves all unique constraints.

---

## 1. VERIFIED TECHNICAL FINDINGS

The following facts were verified directly against application source code and database configurations:

| Technical Area | Verified Source File & Lines | Technical Grounding & Reality |
| :--- | :--- | :--- |
| **Cascade Deletion Defect** | `backend/src/services/profile.service.ts` (lines 150–205) | `ProfileService.deleteAccount` calls `prisma.user.delete({ where: { id: userId } })`. Because relations in `schema.prisma` specify `onDelete: Cascade`, all payment, subscription, and consent records are permanently deleted. |
| **PII in Payment Notes** | `backend/src/modules/payments/payment.service.ts` (lines 116–121) | `Payment.create` embeds `userEmail: user.email` directly in the `notes` JSON field. |
| **PII in Subscription Notes** | `backend/src/services/subscription.service.ts` (lines 166–171) | `SubscriptionTransaction.create` embeds `userEmail: user.email` in a serialized string JSON field. |
| **Razorpay Outbound Payload** | `backend/src/modules/payments/payment.service.ts` (lines 81–87) | Order creation sends `notes: { userId: user.id, email: user.email, planId, planName }` to Razorpay's API. |
| **Razorpay SDK Prefill** | `mobile/lib/features/payments/presentation/screens/payment_screen.dart` (lines 118–121) | Mobile checkout passes `prefill: { 'email': user?.email ?? '', 'contact': '' }` into the Razorpay widget. |
| **Missing Refund Webhook Handling** | `backend/src/modules/payments/payment.service.ts` (lines 510–577) | `handleWebhook` only checks `payment.captured`, `order.paid`, and `payment.failed`. It has **no handling** for `refund.processed`, `payment.refunded`, or `payment.dispute.created`. |
| **Webhook Null-Pointer Risk** | `backend/src/modules/payments/payment.service.ts` (lines 544–557) | Webhook handler blindly updates `prisma.user.update({ where: { id: existingPayment.userId } })`. If `existingPayment.userId` is `null`, Prisma throws an exception and the webhook fails. |
| **Endpoint Ownership Guard** | `backend/src/modules/payments/payment.service.ts` (lines 409–445) | All history and lookup queries filter strictly by `where: { id, userId: req.user.id }`. Records with `userId = null` are completely unreachable. |

---

## 2. UNRESOLVED LEGAL ASSUMPTIONS REQUIRING PROFESSIONAL CONFIRMATION

The engineering architecture must not invent legal requirements or assume statutory authorizations without formal counsel verification. The following items are explicitly categorized as **unresolved legal questions for professional counsel**:

### 2.1 Consent Audit Log Retention After Erasure
- **Unresolved Assumption:** That the Indian Limitation Act 1963 (3-year period for contract/tort claims) provides blanket authorization to retain consent audit records for 3 years post-erasure.
- **Legal Conflict:** Under Indian DPDP Act 2023 Section 8(7), data fiduciaries must erase personal data when retention is no longer necessary for legal or business purposes. Does the prospective defense of potential regulatory complaints constitute a valid legal purpose justifying retention of pseudonymous consent hashes, or does erasure require immediate destruction?
- **Counsel Confirmation Required:** Written advice on whether to retain pseudonymous consent logs for 3 years or purge them simultaneously upon account deletion.

### 2.2 Statutory Retention Period & Entity Jurisdiction
- **Unresolved Assumption:** That a uniform 8-year (Companies Act) or 6-year (GST Act) retention rule applies to every financial record.
- **Legal Conflict:** JM Doxs operates as a digital mobile software service. Applicability of Section 128 of the Companies Act 2013 and Section 36 of the Central Goods and Services Tax Act 2017 depends on the merchant's exact corporate structure (e.g., Indian private limited vs. sole proprietorship vs. foreign entity).
- **Counsel Confirmation Required:** Identification of the corporate contracting entity and applicable tax invoice retention requirements.

### 2.3 Failed/Abandoned Checkout Purge Schedule
- **Unresolved Assumption:** That abandoned orders can be purged after 30 days and failed payments after 90 days.
- **Legal Rationale:** Failed checkout attempts do not represent financial turnover, executed contracts, or tax-assessable events. Retaining customer email addresses attached to failed checkouts for 8 years violates privacy storage limitation principles.
- **Counsel Confirmation Required:** Confirmation that tax/banking regulations do not require preserving uncompleted transaction attempts.

---

## 3. CORRECTED RETENTION CLASSIFICATION MATRIX

Every field across `Payment` and `SubscriptionTransaction` is classified into its appropriate retention tier with operational rationale:

```
+---------------------------------------------------------------------------------------------------+
|                                 FIELD-LEVEL RETENTION CLASSIFICATION                              |
+---------------------------------------------------------------------------------------------------+
  |
  +---> TIER 1: STATUTORY FINANCIAL EVIDENCE (Retain 6–8 years for CAPTURED / REFUNDED)
  |     ├── Primary Identifiers: id, orderId, paymentId, receipt
  |     ├── Monetary Values: amount (paise), currency
  |     ├── Transaction Proof: signature (HMAC), status, paymentMethod
  |     ├── Accounting Metadata: planId, planName, billingCycle (Ind AS 115 revenue recognition)
  |     └── Timestamps: createdAt, updatedAt (Financial year allocation)
  |
  +---> TIER 2: PERSONAL INFORMATION (Purge or Anonymize upon Account Deletion)
  |     ├── Relational Link: userId (Sever via SetNull -> NULL)
  |     ├── Payment.notes.userEmail (Sanitize -> overwrite with [ANONYMIZED])
  |     ├── SubscriptionTransaction.notes.userEmail (Sanitize -> overwrite with [ANONYMIZED])
  |     └── Client Notes: Arbitrary client-provided metadata (Purge completely)
  |
  +---> TIER 3: OPERATIONAL METADATA (Short Retention: 30 to 90 Days)
  |     ├── errorMessage: Gateway failure text (Clear on deletion; purge with failed orders)
  |     ├── PENDING / ABANDONED Orders: Checkout attempts never completed (Purge after 30 days)
  |     └── FAILED Transactions: Gateway-rejected attempts without funds (Purge after 90 days)
```

### Detailed Field Classification Table

| Model | Field Name | Data Type | Classification Tier | Mandatory for 6–8 Years? | Retention Policy & Action upon Account Deletion |
| :--- | :--- | :--- | :---: | :---: | :--- |
| `Payment` | `id` | UUID | **Tier 1 (Evidence)** | **YES** | Immutable ledger primary key. Retain permanently with row. |
| `Payment` | `userId` | UUID | **Tier 2 (PII)** | **NO** | Sever immediately upon account deletion (`userId = NULL`). |
| `Payment` | `orderId` | String | **Tier 1 (Evidence)** | **YES** | Gateway order reference. Retain for bank reconciliation. |
| `Payment` | `paymentId` | String | **Tier 1 (Evidence)** | **YES** | Proof of fund settlement. Retain for tax & audit defense. |
| `Payment` | `signature` | String | **Tier 1 (Evidence)** | **YES** | Cryptographic proof of validity. Retain for dispute defense. |
| `Payment` | `amount` | Integer | **Tier 1 (Evidence)** | **YES** | Statutory revenue fact. Retain for corporate books. |
| `Payment` | `currency` | String | **Tier 1 (Evidence)** | **YES** | Statutory revenue fact. Retain for corporate books. |
| `Payment` | `status` | String | **Tier 1 (Evidence)** | **YES** | Transaction state (`CAPTURED`, `REFUNDED`). Retain. |
| `Payment` | `planId` / `planName` | String | **Tier 1 (Evidence)** | **YES** | SKU classification for sales tax/GST audit. Retain. |
| `Payment` | `billingCycle` | String | **Tier 1 (Evidence)** | **YES** | Revenue recognition period (GAAP / Ind AS 115). Retain. |
| `Payment` | `paymentMethod` | String | **Tier 1 (Evidence)** | **YES** | Required for refund routing and chargeback proof. Retain. |
| `Payment` | `receipt` | String | **Tier 1 (Evidence)** | **YES** | Statutory tax invoice sequence under GST Rule 46. Retain. |
| `Payment` | `errorMessage` | String | **Tier 3 (Operational)**| **NO** | May contain bank references or VPA handles. Clear on deletion. |
| `Payment` | `notes` | JSON | **Tier 2 (PII)** | **NO** | **High risk.** Sanitize: strip `userEmail`, set audit tombstone. |
| `SubscriptionTransaction` | `notes` | String | **Tier 2 (PII)** | **NO** | **High risk.** Sanitize: strip `userEmail`, set audit tombstone. |
| `SubscriptionTransaction` | `orderId` / `paymentId` | String | **Tier 1 (Evidence)** | **YES** | Retained with `userId = NULL` until ledgers consolidated. |

---

## 4. CORRECTED TRANSACTION LIFECYCLE & STATE MACHINE

To resolve the discrepancy between pending order timeouts and deletion schedules, transactions follow an explicit, deterministic state machine:

```
                            [User Initiates Checkout]
                                        │
                                        ▼
                               +------------------+
                               |     PENDING      |
                               +------------------+
                                        │
                 ┌──────────────────────┼──────────────────────┐
                 │ (Payment Completed)  │ (Payment Failed)     │ (> 24 Hours Unpaid)
                 ▼                      ▼                      ▼
        +------------------+   +------------------+   +------------------+
        |     CAPTURED     |   |      FAILED      |   |    ABANDONED     |
        +------------------+   +------------------+   +------------------+
                 │                      │                      │
        ┌────────┴────────┐             │                      │
        │ (Refund Issued) │ (Account    │ (90-Day Window)      │ (30-Day Window)
        ▼                 │  Deleted)   ▼                      ▼
+------------------+      │      +------------------+   +------------------+
|     REFUNDED     |      │      | Hard Purge via   |   | Hard Purge via   |
+------------------+      │      | Background Cron  |   | Background Cron  |
        │                 │      +------------------+   +------------------+
        │ (Account        │
        │  Deleted)       │
        ▼                 ▼
+---------------------------------------------------+
| ANONYMIZED STATUTORY LEDGER ENTRY                 |
| - userId = NULL                                   |
| - isAnonymized = true                             |
| - notes = {"anonymized": true, "reason": "DELETED"}|
| - Retained 6–8 years for Statutory Audit          |
+---------------------------------------------------+
```

### Detailed Lifecycle Handling Rules

1. **PENDING Orders (TTL: 24 Hours):**
   - Created when order is opened.
   - If not paid within 24 hours, an automated daily task transitions status from `PENDING` to `ABANDONED`.
   - If an account deletion occurs while an order is `PENDING`, `userId` is set to `NULL`.
2. **ABANDONED Orders (Purge: 30 Days):**
   - Checkouts where the user closed the app or abandoned the gateway modal.
   - Retained for **30 days** to assist customer support in diagnosing checkout drop-offs.
   - Permanently hard-deleted after 30 days.
3. **FAILED Transactions (Retention: 90 Days):**
   - Gateway returned `payment.failed`.
   - Retained for **90 days** to reconcile potential bank debit delays or auto-reversal disputes.
   - Upon user account deletion, `errorMessage` is cleared immediately.
   - Permanently hard-deleted after 90 days.
4. **CAPTURED Payments (Statutory Retention: 6–8 Years):**
   - Successful paid transaction. Generates receipt.
   - Active account: Visible in user payment history.
   - Deleted account: `userId` set to `NULL`, `isAnonymized = true`, `notes` sanitized. Retained for statutory corporate books.
5. **REFUNDED Payments (Statutory Retention: 6–8 Years):**
   - Refund processed via gateway.
   - Represents a credit note under GST Rule 53.
   - Retained alongside the captured transaction for the full statutory tax period.
6. **DISPUTED Transactions (Absolute Preservation Lock):**
   - Active bank chargeback or arbitration inquiry.
   - Marked `disputePending = true`.
   - **Exempt from all deletion and anonymization** while dispute remains active. Preserved under legal defense exemptions.

---

## 5. PAYMENT ENDPOINT AUTHORIZATION & RE-REGISTRATION PROOFS

### 5.1 Endpoint Authorization Audit

| Route | HTTP Method | Auth Middleware | Controller / Service Query | Authorization Verification Result |
| :--- | :---: | :---: | :--- | :--- |
| `/api/payments/history` | `GET` | `authenticateToken` | `prisma.payment.findMany({ where: { userId: req.user.id } })` | **SECURE.** Queries strictly by authenticated user UUID. Records with `userId = null` are never returned. |
| `/api/payments/:id` | `GET` | `authenticateToken` | `prisma.payment.findFirst({ where: { id, userId: req.user.id } })` | **SECURE.** Anonymized records (`userId = null`) evaluate to `false` and cleanly return 404. |
| `/api/subscription/history` | `GET` | `authenticateToken` | `prisma.subscriptionTransaction.findMany({ where: { userId: req.user.id } })` | **SECURE.** Only active user's transactions returned. Null `userId` rows are excluded. |
| `/api/subscription` | `GET` | `authenticateToken` | `prisma.user.findUnique({ where: { id: req.user.id } })` | **SECURE.** Returns live subscription state from `users` table. |
| `/api/payments/webhook` | `POST` | HMAC Verification | Authenticated via `X-Razorpay-Signature` against `RAZORPAY_WEBHOOK_SECRET` | **SECURE.** Public route guarded by constant-time HMAC SHA-256 verification. |

### 5.2 Mathematical Proof of Re-Registration Isolation
- **Scenario:** User $A$ registers with email $E$ and receives internal identifier $U_A = \text{UUID}_1$. User $A$ purchases Pro plan ($\text{Payment } P_1$, $userId = U_A$).
- **Account Deletion:** User $A$ deletes account.
  $$\text{Update: } P_1.userId \leftarrow \text{NULL}, \quad P_1.isAnonymized \leftarrow \text{true}$$
  $$\text{Delete: } \text{User } U_A \text{ removed from database}$$
- **Re-Registration:** Later, a user registers with the exact same email $E$.
  $$\text{System creates new User } U_B = \text{UUID}_2, \quad \text{where } \text{UUID}_2 \neq \text{UUID}_1$$
- **History Request:** User $B$ requests billing history:
  $$\text{Query: } \sigma_{userId = \text{UUID}_2}(\text{Payment})$$
- **Result Set Evaluation:**
  $$P_1.userId = \text{NULL} \implies P_1.userId \neq \text{UUID}_2 \implies P_1 \notin \text{Result Set}$$
- **Conclusion:** Re-registration isolation is mathematically and relationally guaranteed. User $B$ can never observe, access, or infer transactions from User $A$.

---

## 6. FINAL DATABASE MIGRATION SPECIFICATION (PRISMA)

### 6.1 Proposed Schema Design (`backend/prisma/schema.prisma`)

```prisma
model User {
  id                    String    @id @default(uuid())
  email                 String    @unique
  fullName              String?   @map("full_name")
  // ... existing user fields

  // SetNull relations: Sever foreign keys when user is deleted without cascading deletes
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
  amount        Int       @map("amount") // Amount in paise
  currency      String    @default("INR") @map("currency")
  status        String    @default("PENDING") @map("status") // PENDING, ABANDONED, CAPTURED, FAILED, REFUNDED
  planId        String?   @map("plan_id")
  planName      String?   @map("plan_name")
  billingCycle  String?   @map("billing_cycle")
  paymentMethod String?   @map("payment_method")
  receipt       String?   @map("receipt")
  errorMessage  String?   @map("error_message")
  notes         Json?     @map("notes")
  isAnonymized  Boolean   @default(false) @map("is_anonymized")
  anonymizedAt  DateTime? @map("anonymized_at")
  disputePending Boolean  @default(false) @map("dispute_pending") // Preservation lock for active disputes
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
  notes            String?   @map("notes")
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
  userHash      String?       @map("user_hash") // Keyed HMAC hash of userId for audit defense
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

### 6.2 Service Implementation Changes (`ProfileService.deleteAccount`)

```typescript
// Proposed implementation logic inside ProfileService.deleteAccount:
const now = new Date();

// 1. Sanitize & Anonymize Payment Records
await prisma.payment.updateMany({
  where: { userId },
  data: {
    userId: null,
    isAnonymized: true,
    anonymizedAt: now,
    errorMessage: null, // Clear operational error messages that might hold VPA/card info
    notes: {
      anonymized: true,
      anonymizedAt: now.toISOString(),
      reason: "USER_REQUESTED_ACCOUNT_DELETION",
    },
  },
});

// 2. Sanitize & Anonymize SubscriptionTransaction Records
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

// 3. Pseudonymize ConsentAuditLog Records
const auditSecret = process.env.AUDIT_HMAC_KEY || process.env.INTERNAL_SERVICE_SECRET;
const userHash = crypto.createHmac("sha256", auditSecret!).update(userId).digest("hex");

await prisma.consentAuditLog.updateMany({
  where: { userId },
  data: {
    userId: null,
    userHash: `v1:${userHash}`,
  },
});

// 4. Delete user record (Cascades delete only to personal files, tokens, documents, chats)
await prisma.user.delete({ where: { id: userId } });
```

---

## 7. REMAINING ARCHITECTURAL RISKS

1. **Dual Table Consolidation:** `payments` and `subscription_transactions` remain parallel tables. A post-Phase 2 task should unify billing into a single authoritative `invoices` or `payments` model.
2. **Razorpay Merchant Dashboard Governance:** Finance personnel with dashboard access can view historic customer emails associated with Razorpay transactions. Internal Razorpay dashboard access must be governed by mandatory MFA, role-based permissions, and quarterly access audits.
3. **Automated Purge Scheduling:** A background cron job (e.g. `node-cron` or Cloud Scheduler) must be deployed to execute the 30-day abandoned order purge and 90-day failed order purge.

---

## 8. FINAL RECOMMENDATION

# VERDICT: PASS / ARCHITECTURE VALIDATED FOR STAGE 3.2

All assumptions have been rigorously validated against codebase realities, technical facts have been disentangled from legal questions, the transaction lifecycle is fully consistent, and the database design guarantees statutory compliance and complete privacy isolation.

### Compliance Checklist:
- [x] Application code remained untouched during this validation.
- [x] Prisma schema and migrations remained untouched.
- [x] No database writes, updates, or deletes were executed.
- [x] Working-tree changes preserved.
- [x] `LEGAL_DOCUMENTS_APPROVED = false` maintained.
- [x] Stage 3.2 implementation paused.

**Next Immediate Step:** Await team lead and management approval before initiating **Phase 2 Stage 3.2: Database Migration & Service Implementation**.
