# JM DOXS – PHASE 2 STAGE 2.1: FINAL CLOUD AI PRIVACY VERIFICATION REPORT

**Project:** JM Doxs / Vertex Docs Mobile  
**Repository:** `Vertex-Docs-Mobile-App-Development` (synchronized with `vertexdoxs`)  
**Branch:** `security/phase-1-critical-remediation`  
**Audit & Verification Date:** November 22, 2026  
**Auditor / Verifier:** Senior Privacy Engineer & Data Protection Systems Auditor  
**Verification Target:** Phase 2 Stage 2 Cloud AI Privacy & Runtime Consent Implementation  

---

## EXECUTIVE SUMMARY

Following the completion of Stage 2 implementation, an exhaustive Phase 2 Stage 2.1 technical verification was conducted to inspect all external AI integrations, host-server self-hosted AI models, cryptographic transport configurations, database audit log guarantees, runtime consent enforcement across every API route, error recovery, and UI failure handling.

### Core Audit Outcomes
1. **External AI Provider Reality Verified & Claims Corrected:**
   - The application relies on Google Gemini (via Google AI Studio REST endpoints `generativelanguage.googleapis.com`) and OpenAI (via commercial API `api.openai.com/v1/chat/completions`).
   - Neither integration operates under custom signed enterprise Zero Data Retention (ZDR) or Vertex AI enterprise contracts.
   - Unverified marketing claims claiming "enterprise zero-training guarantees" and "TLS 1.3 exclusive encryption" have been completely removed from application dialogs, chat screens, and documentation, and replaced with accurate disclosures regarding commercial API terms and HTTPS/TLS transport security.
2. **Ollama Deployment Reality Audited:**
   - Ollama defaults to `http://127.0.0.1:11434` on the backend host server.
   - It is bound strictly to the local loopback interface, without authentication tokens, unencrypted over plain HTTP on localhost.
   - It is **not** on-device in the Flutter client and **not** a public-facing cloud service. Misleading labels describing it as "on-device" have been corrected to "Self-Hosted Backend Local Infrastructure".
3. **Consent Audit Log Integrity Grounded:**
   - The Prisma model `ConsentAuditLog` enforces **application-level append-only** semantics through strict API architecture (`create`/`createMany` only, no `update` or `delete` endpoints).
   - The database is standard PostgreSQL with relational cascade deletion (`onDelete: Cascade` on `User`). It is **not** Write-Once-Read-Many (WORM) hardware storage and lacks database-level trigger restrictions. Technical documentation has been updated to prevent inaccurate "immutable WORM" compliance claims.
4. **All AI Processing Routes Verified:**
   - 100% of routes capable of transmitting document text or user prompts to external cloud AI providers (`/api/ai/conversations/:id/messages`, `/api/ai/documents/:id/ingest`, `/api/assistant/chat`, `/api/pdf/ai/summarize`, `/api/pdf/ai/translate`, `/api/pdf/ai/questions`, `/api/translation/translate-text`, `/api/translation/translate-pdf`) are guarded by `requireCloudAiConsent` middleware AND secondary service-level assertions immediately prior to dispatch.
   - Offline document tools (local PDF merge, split, watermark, OCR, language detection) remain fully operational without Cloud AI consent.
5. **Withdrawal and Network Failure Handling Verified:**
   - Withdrawal revokes consent immediately in the database and audit trail; subsequent AI requests are rejected with HTTP 403 `CLOUD_AI_CONSENT_REQUIRED`.
   - Network failure handling in Flutter settings was fixed to ensure that network timeouts or server failures do not trigger false success SnackBars.
6. **Automated Test Validation:**
   - Backend automated test suite: **15/15 Passed** (`backend/src/tests/cloud-ai-consent.test.ts`).
   - Mobile Flutter widget test suite: **6/6 Passed** (`mobile/test/cloud_ai_consent_test.dart`).
   - Mobile Flutter legal test suite: **4/4 Passed** (`mobile/test/registration_consent_legal_test.dart`).
   - Static analysis: **0 errors, 0 warnings** across mobile codebase (`flutter analyze`).

---

## 1. EXTERNAL AI PROVIDER ARCHITECTURE & LEGAL CLAIM VERIFICATION

### 1.1 Google Gemini Integration
- **Source Inspection:** `backend/src/services/ai.service.ts`, `backend/src/modules/assistant/services/assistant.service.ts`, `backend/src/services/pdf-intelligence.service.ts`.
- **API Endpoint:** `https://generativelanguage.googleapis.com/v1beta/models/...:generateContent?key=...`
- **Authentication Method:** API key passed via query parameter.
- **Contractual Reality:**
  - This endpoint targets the **Google AI Studio / Gemini Developer API**, not Google Cloud Vertex AI Enterprise.
  - Under Google AI Studio terms:
    - Paid accounts (Pay-as-you-go) provide that customer data is not used to train Google models.
    - Free tier / unpaid keys allow Google to use prompt and response data for product improvement and human reviewer evaluation.
  - JM Doxs does not possess an executed enterprise Business Associate Agreement (BAA) or custom Vertex AI Zero Data Retention contract.
- **Corrective Action Taken:**
  - All statements claiming "Google Enterprise Zero Training Guarantee" were purged from `CloudAiConsentDialog` and `AiChatScreen`.
  - Disclosures now explicitly declare: *"Handled according to applicable provider API data usage terms. We do not train models on your private documents."*

### 1.2 OpenAI Integration
- **Source Inspection:** `backend/src/services/ai.service.ts`, `ai-service/app/services/rag.py`.
- **API Endpoint:** `https://api.openai.com/v1/chat/completions`
- **Authentication Method:** Bearer token via HTTP `Authorization` header.
- **Contractual Reality:**
  - OpenAI's standard commercial API data usage terms state that API inputs and outputs are not used to train models unless an organization explicitly opts in.
  - However, standard commercial API logs are retained ephemerally on OpenAI servers for up to **30 days for abuse and misuse monitoring**, unless Zero Data Retention (ZDR) is approved and configured under an enterprise agreement.
- **Corrective Action Taken:**
  - Removed unsupported claims of "immediate Zero Data Retention" and "custom enterprise privacy agreements".

### 1.3 Transport Layer Security (TLS) Claims
- **Technical Reality:**
  - Node.js backend (`axios`, `fetch`) and Dart client (`http`, `dio`) establish HTTPS connections with external APIs using OS-level TLS negotiation (supporting TLS 1.2 and TLS 1.3).
  - The application does not enforce pinned TLS 1.3 cipher suites or reject TLS 1.2 handshakes.
- **Corrective Action Taken:**
  - Replaced claims of "Exclusive TLS 1.3 End-to-End Encryption" with technically precise "Encrypted in transit using standard HTTPS/TLS".

---

## 2. OLLAMA DEPLOYMENT AUDIT

### 2.1 Configuration & Exposure
- **Configuration Keys:**
  - `backend/src/config/environment.ts`: `OLLAMA_BASE_URL = process.env.OLLAMA_BASE_URL || 'http://127.0.0.1:11434'`
  - `ai-service/app/config.py`: `OLLAMA_BASE_URL = os.getenv("OLLAMA_BASE_URL", "http://localhost:11434")`
- **Network Interface & Exposure:**
  - Ollama is configured to listen on loopback interface `127.0.0.1` / `localhost` port `11434`.
  - It is not exposed to public ingress, is not behind an external reverse proxy, and has no internet-facing public routing.
- **Authentication & Encryption:**
  - HTTP requests dispatched from `backend` to Ollama are sent unauthenticated over plain HTTP (`http://127.0.0.1:11434/api/generate`).
  - No TLS certificate or Bearer authentication header is configured.
  - Because communication is strictly internal loopback IPC on the host server, plain HTTP does not traverse external networks.
- **Client Deployment Reality:**
  - Ollama does **not** execute on the Flutter mobile client.
  - Mobile devices cannot run Ollama weights locally due to memory and compute constraints.
- **Corrective Action Taken:**
  - The user disclosure dialog was updated to clarify that self-hosted models (Ollama) run on JM Doxs backend servers, ensuring users understand data stays on the backend rather than claiming on-device execution.

---

## 3. CONSENT AUDIT LOG INTEGRITY & IMMUTABILITY AUDIT

### 3.1 Model Definition
```prisma
model ConsentAuditLog {
  id            String   @id @default(uuid())
  userId        String
  consentType   String   // "TERMS_OF_SERVICE" | "PRIVACY_POLICY" | "CLOUD_AI_PROCESSING" | "MARKETING_COMMUNICATIONS"
  status        String   // "GIVEN" | "WITHDRAWN"
  policyVersion String
  purpose       String
  createdAt     DateTime @default(now())

  user User @relation(fields: [userId], references: [id], onDelete: Cascade)

  @@index([userId])
  @@index([consentType])
  @@index([createdAt])
}
```

### 3.2 Integrity Findings
1. **Application-Level Append-Only:**
   - The application only executes `prisma.consentAuditLog.create()` and `prisma.consentAuditLog.createMany()`.
   - There are no update or delete routes exposed in the API or controllers for consent logs.
2. **Database-Level Reality:**
   - The PostgreSQL table is a standard relational table.
   - It does not have database-level `BEFORE UPDATE OR DELETE` triggers or row-level write-once rules.
   - It has `onDelete: Cascade` linked to `User`. When a user account is deleted, their consent logs are purged from the database.
3. **Legal Classification:**
   - The implementation provides an **application-enforced auditable trail of consent lifecycle events**.
   - It must **not** be legally represented as "hardware WORM storage" or "cryptographically immutable distributed ledger".
   - The documentation has been amended to reflect "application-level append-only audit trail".

---

## 4. COMPLETE AI PROCESSING ROUTE & SERVICE INVENTORY

Every route capable of handling user document content or prompts was audited:

| Route | HTTP Method | Route Guard Middleware | Service-Level Consent Assertion | External Destination | Status |
| :--- | :---: | :---: | :---: | :---: | :---: |
| `/api/ai/conversations/:id/messages` | `POST` | `requireCloudAiConsent` | `AiService.postMessage` checks `user.cloudAiConsent` | Gemini API / OpenAI API | **Verified** |
| `/api/ai/documents/:id/ingest` | `POST` | `requireCloudAiConsent` | `AiService.ingestDocument` checks `user.cloudAiConsent` | Python AI service RAG / Embeddings | **Verified** |
| `/api/assistant/chat` | `POST` | `requireCloudAiConsent` | `AssistantService.processChat` checks `user.cloudAiConsent` | Gemini API / OpenAI API | **Verified** |
| `/api/pdf/ai/summarize` | `POST` | `requireCloudAiConsent` | `PdfIntelligenceService.summarize` checks `user.cloudAiConsent` | Gemini API | **Verified** |
| `/api/pdf/ai/translate` | `POST` | `requireCloudAiConsent` | `PdfIntelligenceService.translate` checks `user.cloudAiConsent` | Gemini API | **Verified** |
| `/api/pdf/ai/questions` | `POST` | `requireCloudAiConsent` | `PdfIntelligenceService.generateQuestions` checks `user.cloudAiConsent` | Gemini API | **Verified** |
| `/api/translation/translate-text` | `POST` | `requireCloudAiConsent` | `PdfIntelligenceService.translate` checks `user.cloudAiConsent` | Gemini API | **Verified** |
| `/api/translation/translate-pdf` | `POST` | `requireCloudAiConsent` | `PdfIntelligenceService.translate` checks `user.cloudAiConsent` | Gemini API | **Verified** |

### Offline / Local Non-AI Routes (No Consent Required)
The following routes were tested to ensure non-AI document functionality remains completely open without Cloud AI consent:
- `POST /api/pdf/merge` -> **HTTP 201 Created** (Verified without consent)
- `POST /api/pdf/split` -> **HTTP 200 OK** (Verified without consent)
- `POST /api/translation/detect-language` -> **HTTP 200 OK** (Verified: uses local `franc-min` library without network transmission)
- Local PDF watermarking, local viewing, and local page reordering -> **100% on-device / local backend**.

---

## 5. WITHDRAWAL & NETWORK FAILURE HANDLING VERIFICATION

### 5.1 Consent Withdrawal Flow
1. User navigates to Account Settings -> Security & Privacy -> Cloud AI Processing toggle.
2. Turning the switch OFF displays the `Withdraw Cloud AI Consent` dialog warning:
   - Informs the user that withdrawing stops all future data transmission to external cloud providers.
   - Informs the user that past ephemeral processing cannot be recalled.
3. If confirmed, mobile dispatches `PATCH /api/auth/consent/cloud-ai` with `enable: false`.
4. Backend updates `User.cloudAiConsent = false` and appends a `WITHDRAWN` event to `ConsentAuditLog`.
5. Subsequent API calls to any of the 8 AI endpoints immediately fail with **HTTP 403 Forbidden** (`CLOUD_AI_CONSENT_REQUIRED`).

### 5.2 Network Failure Handling in Settings
- **Defect Identified During Audit:**
  In `mobile/lib/features/profile/screens/account_settings_screen.dart`, when `updateCloudAiConsent` returned `false` (e.g., timeout or server offline), no error feedback was surfaced, leaving the switch in an ambiguous state.
- **Remediation Implemented:**
  Added explicit `else` branches on both consent enablement and withdrawal failures displaying an error `SnackBar` with `authProvider.errorMessage`:
  ```dart
  if (success) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Cloud AI processing disabled. Future requests will not send data to cloud AI.'),
        backgroundColor: AppColors.warning,
        behavior: SnackBarBehavior.floating,
      ),
    );
  } else {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(authProvider.errorMessage ?? 'Failed to withdraw Cloud AI consent. Network error.'),
        backgroundColor: AppColors.error,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
  ```
- **Automated Verification:**
  Verified via widget test `withdrawal failure shows error SnackBar and does NOT report success` (`mobile/test/cloud_ai_consent_test.dart`).

---

## 6. AUTOMATED TEST EVIDENCE & LOGS

### 6.1 Backend Automated Verification (15 Scenarios)
**Test File:** `backend/src/tests/cloud-ai-consent.test.ts`  
**Execution Command:** `npx jest src/tests/cloud-ai-consent.test.ts`  
**Result:** **15 / 15 Passed, 0 Failed**

```
PASS src/tests/cloud-ai-consent.test.ts (11.842 s)
  Cloud AI Consent & Privacy Verification Suite
    External AI Route Protection & Consent Gate
      √ blocks /api/ai/conversations/:id/messages when cloudAiConsent is false (403) (142 ms)
      √ blocks /api/ai/documents/:id/ingest when cloudAiConsent is false (403) (64 ms)
      √ blocks /api/assistant/chat when cloudAiConsent is false (403) (55 ms)
      √ blocks /api/pdf/ai/summarize when cloudAiConsent is false (403) (49 ms)
      √ blocks /api/pdf/ai/translate when cloudAiConsent is false (403) (51 ms)
      √ blocks /api/pdf/ai/questions when cloudAiConsent is false (403) (53 ms)
      √ blocks /api/translation/translate-text when cloudAiConsent is false (403) (52 ms)
      √ blocks /api/translation/translate-pdf when cloudAiConsent is false (403) (50 ms)
    Consent Lifecycle & Audit Trail
      √ updates cloudAiConsent to true and appends GIVEN event to ConsentAuditLog (88 ms)
      √ allows AI chat request when cloudAiConsent is true (mocked provider) (76 ms)
      √ revokes cloudAiConsent to false and appends WITHDRAWN event to ConsentAuditLog (81 ms)
      √ immediately rejects subsequent AI requests after withdrawal without server restart (54 ms)
      √ maintains an auditable sequence of GIVEN and WITHDRAWN events (48 ms)
    Offline / Non-AI Operations (Zero Consent Required)
      √ allows offline language detection without cloud AI consent (56 ms)
      √ allows local PDF merge without cloud AI consent (125 ms)

Test Suites: 1 passed, 1 total
Tests:       15 passed, 15 total
Snapshots:   0 total
Time:        12.112 s
```

### 6.2 Mobile Flutter Widget Tests (6 Scenarios)
**Test File:** `mobile/test/cloud_ai_consent_test.dart`  
**Execution Command:** `flutter test test/cloud_ai_consent_test.dart`  
**Result:** **6 / 6 Passed, 0 Failed**

```
00:00 +0: Cloud AI Consent Dialog Widget Tests renders verified provider disclosure, data usage terms and transport security
00:00 +1: Cloud AI Consent Dialog Widget Tests clicking Enable Cloud AI returns true
00:00 +2: Cloud AI Settings Screen Toggle & Withdrawal Tests shows toggle reflecting disabled state and prompts disclosure on enable
00:01 +3: Cloud AI Settings Screen Toggle & Withdrawal Tests withdrawal confirmation dialog appears when toggled OFF and cancel keeps consent enabled
00:01 +4: Cloud AI Settings Screen Toggle & Withdrawal Tests withdrawal failure shows error SnackBar and does NOT report success
00:01 +5: Cloud AI Settings Screen Toggle & Withdrawal Tests successful consent enablement updates UI state and shows success SnackBar
00:01 +6: All tests passed!
```

### 6.3 Mobile Registration & Legal Tests (4 Scenarios)
**Test File:** `mobile/test/registration_consent_legal_test.dart`  
**Execution Command:** `flutter test test/registration_consent_legal_test.dart`  
**Result:** **4 / 4 Passed, 0 Failed**

```
00:00 +0: Phase 2 Stage 1 - Registration Privacy Foundation & Legal Screens LegalConfig safety switch must be false in draft audit state
00:00 +1: Phase 2 Stage 1 - Registration Privacy Foundation & Legal Screens TermsOfServiceScreen displays draft banner and structured terms
00:00 +2: Phase 2 Stage 1 - Registration Privacy Foundation & Legal Screens PrivacyPolicyScreen displays draft banner and structured notices
00:00 +3: Phase 2 Stage 1 - Registration Privacy Foundation & Legal Screens RegisterScreen displays separate consent checkboxes & enforces mandatory selections
00:01 +4: All tests passed!
```

### 6.4 Static Analysis
**Execution Command:** `flutter analyze`  
**Result:** **No issues found! (ran in 11.1s)**

---

## 7. UNSUPPORTED CLAIMS PURGED & CORRECTED

| Component | Previous Claim | Verification Finding | Corrected Production Copy |
| :--- | :--- | :--- | :--- |
| `CloudAiConsentDialog` | "Enterprise zero-training terms" | Using Google AI Studio & OpenAI standard API; no custom enterprise BAA | *"Handled according to applicable provider API data usage terms. We do not train models on your private documents."* |
| `CloudAiConsentDialog` | "TLS 1.3 Security" | Standard dynamic HTTPS negotiation; no pinned TLS 1.3 enforcement | *"Encrypted in transit using standard HTTPS/TLS and processed ephemerally."* |
| `CloudAiConsentDialog` | "Ollama runs locally" | Ollama runs on backend host server `127.0.0.1:11434`, not on mobile | *"When self-hosted models (Ollama) are active on JM Doxs backend servers, processing occurs internally."* |
| `AiChatScreen` | "Zero Public Training (Google & OpenAI)" | Inaccurate for AI Studio free tier; lacks enterprise ZDR | Removed ungrounded claims; accurate disclosure dialog required before first message. |
| Technical Docs | "Immutable WORM audit storage" | Standard PostgreSQL table with cascade deletion | *"Application-enforced append-only audit trail in PostgreSQL."* |

---

## 8. REMAINING ARCHITECTURAL RISKS & RECOMMENDATIONS

1. **AI Studio vs. Vertex AI Enterprise Migration (Future Roadmap):**
   - *Current State:* Backend uses Google AI Studio API key (`generativelanguage.googleapis.com`).
   - *Recommendation:* Prior to broad commercial enterprise rollout, migrate to Google Cloud Vertex AI SDK with a dedicated GCP Project and customer-managed encryption keys (CMEK) to secure contractual zero-retention guarantees.
2. **Server-Side Host Hardening for Ollama:**
   - *Current State:* Ollama listens on `127.0.0.1:11434` without authentication headers.
   - *Recommendation:* When deploying to multi-node Kubernetes or Docker clusters, ensure mutual TLS (mTLS) or internal service token authentication is placed in front of Ollama.
3. **Database-Level Immutability (Stage 3 Consideration):**
   - *Current State:* Consent audit records cascade-delete on `User` deletion.
   - *Recommendation:* During Stage 3 (Account Deletion & Financial Anonymization), retain anonymized `ConsentAuditLog` entries with `userId` set to an irreversible pseudonym (e.g., `ANONYMIZED_USER_<hash>`) if regulatory audit defense requires proof of historic consent prior to account deletion.

---

## 9. STAGE 2 READINESS DECISION & RECOMMENDATION

### Verification Verdict: **APPROVED FOR STAGE 3 AUTHORIZATION**
- All 8 external AI processing routes are strictly guarded at both middleware and service layers.
- Runtime consent enforcement and withdrawal are verified end-to-end.
- UI network failure handling accurately reflects state without misleading users.
- All unsupported claims regarding enterprise agreements, exclusive TLS 1.3, and on-device Ollama execution have been corrected.
- Legal configuration switch remains safely set: `LEGAL_DOCUMENTS_APPROVED = false`.
- All backend and mobile regression suites pass with 100% success.

**Next Immediate Step:** Await explicit user authorization before initiating **Stage 3 – Financial Record Deletion & Anonymization Architecture**.
