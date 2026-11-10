# PHASE 2: VERTEX AI ASSISTANT – VOICE RECOGNITION, AGENT USAGE LIMITS & PREMIUM UPGRADE
## Comprehensive Architecture, Implementation & Verification Report

**Milestone:** Phase 2 – Vertex AI Assistant Enhancement  
**Status:** Completed & Verified  
**Date:** November 10, 2026  
**Audience:** Mobile Engineers, Backend Architects, Security Team, Product & Payments  

---

## 1. Executive Summary

Phase 2 builds upon the Smart Feature Recommendation engine delivered in Phase 1, enhancing the Vertex AI Assistant with three major capabilities:
1. **On-Device Voice Recognition & Speech-to-Text:** Enables hands-free natural-language interactions with microphone permission requesting, real-time live preview/editing, multilingual speech support (`en_US`, `en_IN`, `ta_IN`), zero audio persistence, and precision duration accounting.
2. **Centralized Server-Side AI Agent Usage Limits:** Replaces client-side assumptions with strict, atomic PostgreSQL/Prisma transaction-based quota tracking. Features multi-tenant isolation, daily reset at midnight UTC, structured HTTP 429 `USAGE_LIMIT_REACHED` enforcement, and agent safety boundaries (25MB file cap, max 5 workflow steps).
3. **Premium Upgrade & Razorpay Integration:** Seamless integration with Vertex Docs' existing Razorpay subscription engine (Monthly ₹49, Yearly ₹499). Enforces that premium features and elevated quotas (200 msgs/day, 60 min voice/day) are granted exclusively through verified server-side cryptographic signatures (HMAC SHA-256).

---

## 2. Architecture & Component Blueprint

```mermaid
flowchart TD
    subgraph Flutter_App["Flutter Client (vertexdoxs)"]
        UI["AiChatScreen (Purple Theme)"]
        Badge["Plan Badge (FREE • X left / PRO)"]
        Mic["Microphone Input & Live Preview"]
        Wave["Pulsing Recording State (Timer + Locale)"]
        SRService["SpeechRecognitionService (speech_to_text)"]
        Provider["AiAssistantProvider (Quota & State Manager)"]
        ApiClient["ApiClient (HTTP + 429 Exception Mapper)"]
    end

    subgraph Backend_Gateway["Express API Gateway (vertex-docs-backend)"]
        AuthMid["JWT Auth Middleware (req.user)"]
        AssCtrl["AssistantController"]
        UsageService["AssistantUsageService"]
        AssService["AssistantService (Safety Validator)"]
        RecEngine["FeatureRegistry & RecommendationEngine"]
    end

    subgraph Data_Layer["PostgreSQL Storage (Prisma ORM)"]
        DailyUsage[("assistant_daily_usages (Atomic Quota)")]
        UsageEvents[("usage_events (Audit Log)")]
        SubTable[("subscriptions & subscription_plans")]
    end

    subgraph Payments["Payment Infrastructure"]
        Razorpay["Razorpay Gateway (Orders + Webhooks)"]
    end

    UI --> Mic
    Mic --> SRService
    SRService -->|Transcribed Text + Seconds| Provider
    Provider --> ApiClient
    ApiClient -->|POST /api/assistant/chat| AuthMid
    AuthMid --> AssCtrl
    AssCtrl --> UsageService
    UsageService -->|Validate Quota| DailyUsage
    AssCtrl --> AssService
    AssService --> RecEngine
    UsageService -->|Atomic Increment| DailyUsage
    UsageService -->|Audit Log| UsageEvents
    SubTable -->|Active Plan Limits| UsageService
    Razorpay -->|Webhook HMAC SHA-256| Backend_Gateway
```

---

## 3. Database Schema & Migration

Database migrations were cleanly generated and applied to PostgreSQL using Prisma:
`prisma/migrations/20261110135000_add_assistant_usage_and_plans/migration.sql`

### Models Added

```prisma
model AssistantDailyUsage {
  id                   String   @id @default(uuid())
  userId               String   @map("user_id")
  date                 String   // YYYY-MM-DD (UTC date)
  messagesCount        Int      @default(0) @map("messages_count")
  voiceSeconds         Int      @default(0) @map("voice_seconds")
  recommendationsCount Int      @default(0) @map("recommendations_count")
  summariesCount       Int      @default(0) @map("summaries_count")
  workflowsCount       Int      @default(0) @map("workflows_count")
  createdAt            DateTime @default(now()) @map("created_at")
  updatedAt            DateTime @updatedAt @map("updated_at")

  user User @relation(fields: [userId], references: [id], onDelete: Cascade)

  @@unique([userId, date])
  @@index([userId, date])
  @@map("assistant_daily_usages")
}

model UsageEvent {
  id        String   @id @default(uuid())
  userId    String   @map("user_id")
  eventType String   @map("event_type") // MESSAGE, VOICE, RECOMMENDATION, SUMMARY, WORKFLOW
  units     Float    @default(1)
  metadata  Json?
  createdAt DateTime @default(now()) @map("created_at")

  user User @relation(fields: [userId], references: [id], onDelete: Cascade)

  @@index([userId, eventType])
  @@index([createdAt])
  @@map("usage_events")
}
```

---

## 4. Plan Entitlements & Safety Boundaries

| Feature / Limit | Free Plan (Default) | Vertex Pro (Monthly: ₹49 / Yearly: ₹499) |
| :--- | :---: | :---: |
| **Daily AI Chat Messages** | 20 messages / day | 200 messages / day |
| **Voice Input Recognition** | 5 minutes / day | 60 minutes / day |
| **Smart Tool Recommendations** | 20 / day | 200 / day |
| **Document Summaries** | 3 / day | 50 / day |
| **Automated Workflows** | 2 / day | 30 / day |
| **Chat History Retention** | 7 days | Unlimited |
| **Max File Size for AI** | 25 MB | 25 MB (Safety limit) |
| **Max Workflow Steps** | 5 steps (Safety limit) | 5 steps (Safety limit) |
| **Reset Cycle** | Midnight UTC (5:30 AM IST) | Midnight UTC (5:30 AM IST) |

---

## 5. Voice Recognition Implementation Details

### Client-Side Engine (`SpeechRecognitionService`)
- Implemented with `speech_to_text: ^7.5.0` and `permission_handler: ^12.0.1`.
- **Explicit Permission Workflow:** Permissions are requested strictly on-demand when the user activates voice input. If denied or permanently denied, an informative non-blocking explanation is surfaced.
- **Multilingual Recognition:** Supports English (`en_US`, `en_IN`) and Tamil (`ta_IN`). Users can tap the language pill to toggle between locales.
- **Dynamic Text Preview & Editing:** Recognized words stream directly into `TextEditingController` with cursor tracking, allowing users to pause, edit, add punctuation, or rephrase before sending.
- **Audio Privacy Guarantee:** Raw audio streams are processed entirely on-device via Android Speech Services and immediately discarded. Never is raw audio transmitted across the network or stored in databases.
- **Duration Accounting:** Measures elapsed speech time and transmits `voiceDurationSeconds`, incrementing the user's daily consumption in PostgreSQL.

---

## 6. Rate Limiting & Quota APIs

### 1. `GET /api/assistant/usage`
Retrieves the user's active tier, daily consumption, remaining allowances, and exact UTC reset timestamp.

**Sample Response:**
```json
{
  "success": true,
  "data": {
    "plan": "FREE",
    "tierName": "Free Tier",
    "date": "2026-11-10",
    "usage": {
      "messagesUsed": 12,
      "messagesRemaining": 8,
      "dailyMessageLimit": 20,
      "messageLimitReached": false,
      "voiceMinutesUsed": 2.1,
      "voiceMinutesRemaining": 2.9,
      "dailyVoiceMinutes": 5.0,
      "voiceLimitReached": false,
      "recommendationsUsed": 12,
      "dailyRecommendations": 20,
      "summariesUsed": 1,
      "dailySummaries": 3,
      "workflowsUsed": 0,
      "dailyWorkflows": 2
    },
    "resetAt": "2026-11-11T00:00:00.000Z",
    "upgradeAvailable": true
  }
}
```

### 2. Quota Reached Handling (HTTP 429)
When a quota is exhausted, the server rejects requests with HTTP 429:
```json
{
  "code": "USAGE_LIMIT_REACHED",
  "message": "Daily AI message quota exceeded (20/20 messages). Upgrade to Pro for 200 messages/day.",
  "limitType": "MESSAGES",
  "used": 20,
  "limit": 20,
  "resetAt": "2026-11-11T00:00:00.000Z",
  "upgradeAvailable": true
}
```
In Flutter, `ApiClient` maps this to `UsageLimitReachedException`, rendering a graceful, non-crashing upgrade banner with direct deep links to `/subscription/upgrade`.

---

## 7. Verification & Test Outcomes

### Backend Test Suites (`vertex-docs-backend`)

#### Phase 1: Smart Recommendations (13/13 Passed)
```
✔ PASS : 1. PDF compression recommendation (/pdf_tools/compress, confidence 0.98)
✔ PASS : 2. PDF merge recommendation (/pdf_tools/merge, confidence 0.9)
✔ PASS : 3. Word to PDF recommendation (/pdf_tools/word_to_pdf, confidence 0.98)
✔ PASS : 4. Document summarization recommendation (/pdf_intelligence/summarize)
✔ PASS : 5. Document translation recommendation (/pdf_intelligence/translate)
✔ PASS : 6. Local Vault recommendation (/documents?filter=local)
✔ PASS : 7. Cloud Vault recommendation (/documents?filter=cloud)
✔ PASS : 8. Unknown requests handling (confidence 0, null recommendation)
✔ PASS : 9. Ambiguous requests detection (needsClarification: true, 4 questions)
✔ PASS : 10. Multi-step workflows sequencing (Scan -> Merge -> Compress -> Protect)
✔ PASS : 11. Invalid JWT rejection (HTTP 401)
✔ PASS : 12. Multi-tenant conversation isolation & feedback
✔ PASS : 13. Feature registry integrity (41 verified tools, 0 unbacked features)
```

#### Phase 2: Agent Limits & Voice Quotas (11/11 Passed)
```
✔ PASS : 1. GET /api/assistant/usage defaults to Free plan limits (20 msgs, 5 min voice)
✔ PASS : 2. POST /api/assistant/chat increments usage and returns entitlement status
✔ PASS : 3. Voice recognition duration accounting (minutes consumed & remaining)
✔ PASS : 4. Daily AI message quota limit enforcement (HTTP 429 USAGE_LIMIT_REACHED)
✔ PASS : 5. Voice input quota limit enforcement (5 minutes max on Free plan)
✔ PASS : 6. Multi-tenant quota isolation between distinct users
✔ PASS : 7. Premium plan upgrade unlocks 200 messages, 60 min voice, 50 summaries
✔ PASS : 8. Expired subscription auto-downgrades to Free plan limits
✔ PASS : 9. Agent safety execution limit: Rejects files > 25MB with HTTP 400
✔ PASS : 10. Agent safety execution limit: Workflow steps bounded to max 5 steps
✔ PASS : 11. Daily quota reset timestamp calculation (Midnight UTC)
```

### Flutter Test Suites (`vertexdoxs`)

#### Phase 2 Flutter Suite (`phase2_assistant_voice_limits_test.dart`): 7/7 Passed
```
✔ PASS : AssistantUsageModel parses full backend payload correctly
✔ PASS : AssistantUsageModel parses PRO plan correctly
✔ PASS : AssistantUsageModel initialFree factory has safe defaults
✔ PASS : UsageLimitReachedException parses from ApiException rawBody
✔ PASS : SpeechRecognitionService singleton initializes with default locale
✔ PASS : Provider tracks voice recording state and quota flags
✔ PASS : AiMessageModel handles workflow steps and navigation routes
```

#### Existing AI Chat Tests (`ai_chat_screen_test.dart`): 8/8 Passed
```
✔ PASS : PageCitationModel parses JSON correctly
✔ PASS : AiMessageModel parses User and Assistant messages correctly
✔ PASS : AiConversationModel parses metadata and message count
✔ PASS : CitationChip renders page badge and opens detail modal on tap
✔ PASS : ChatBubble displays user message with right alignment and dark navy styling
✔ PASS : ChatBubble displays assistant message with avatar and citations
✔ PASS : AttachedDocumentCard renders document name and handles detach
✔ PASS : AiChatScreen renders empty state, starter prompts, and message input
```

#### Static Analysis & Compilation
- `flutter analyze`: **0 issues found** (100% clean).
- `assembleDebug`: Verified build compatibility with Android API 34+.

---

## 8. External Configuration & Next Steps

> [!IMPORTANT]
> **Razorpay Production Credentials:**  
> The backend contains complete Razorpay order checkout, signature verification (HMAC SHA-256), and webhook processing. In the `.env` file, `RAZORPAY_KEY_ID` and `RAZORPAY_KEY_SECRET` are currently configured as placeholders. For live end-to-end payment processing on devices, inject active Razorpay test/production API keys.
