# Vertex Docs Mobile — Phase 7: Complete Account & User Management
## Implementation Plan & Architectural Audit

**Date:** November 7, 2026  
**Frontend Workspace:** `c:\Users\aswin\AndroidStudioProjects\vertexdoxs`  
**Backend Workspace:** `c:\Users\aswin\AndroidStudioProjects\vertex-docs-backend`  
**Design System Standards:** Vertex Docs Purple-and-White Theme (`#5425E8`, `#6C35E8`, `#4B1FCB`, `#F0E9FF`, `#F8F6FF`, Surface `#FFFFFF`, Dark Navy `#101638`)

---

## 1. Architectural Audit

### 1.1 What is Already Implemented
- **Authentication Core:**
  - JWT Access Token (15m) + Cryptographic Refresh Token rotation in PostgreSQL (`refresh_tokens` table).
  - Password hashing with PBKDF2/argon2-compatible salt rounds (`utils/password.ts`).
  - Auth routes: `/register`, `/login`, `/refresh`, `/logout`, `/me`, `/forgot-password`, `/reset-password`.
  - Secure storage on mobile via `flutter_secure_storage` (`TokenStorage`).
- **Subscription & Razorpay Engine:**
  - Subscription tier tracking (`FREE`, `PRO_MONTHLY`, `PRO_YEARLY`).
  - Razorpay order creation (`createOrder`), HMAC signature verification (`verifyPayment`), and idempotent webhook handler.
  - Subscription transaction persistence and entitlement enforcement.
  - Flutter screens: `ManageSubscriptionScreen`, `UpgradeToProScreen`, `ComparePlansScreen`, `PaymentHistoryScreen`.
- **Sign PDF Workflow (Phase 5):**
  - High-fidelity visual signature stamping (`SignPdfScreen`) with touch draw, image upload, and digital certificate verification.

### 1.2 What is Partially Implemented
- **Profile Screen (`profile_screen.dart`):**
  - Displays user name, email, subscription badge (PRO/FREE), and storage quota summary.
  - Has menu items pointing to modal bottom sheets (`SignaturesManagementSheet`, `TeamManagementSheet`, `WorkflowsManagementSheet`, `AccountSettingsScreen`).
  - *Limitation:* The current sheets use hardcoded mock lists and local in-memory modifications that do not persist to PostgreSQL.
- **Account Settings (`account_settings_screen.dart`):**
  - Name text field updates local memory only (`authProvider.updateLocalProfileName`); does not make a network call to persist in backend database.
  - Toggles for biometric and cloud sync are local booleans without server sync.
  - Missing active sessions listing and account deletion workflows.

### 1.3 What is Missing
1. **Profile & Account Persistence:**
   - No backend endpoint to update user profile (full name, avatar image upload, preferences).
   - No password change endpoint with old password verification.
   - No account deletion endpoint with cascaded document/token cleanup.
2. **Session Management:**
   - `RefreshToken` table does not store device info (OS, device model, IP address, last active timestamp).
   - No endpoint to list active sessions for a user or revoke individual session tokens.
   - No "Logout from all devices" endpoint.
3. **Team Management:**
   - No Prisma models for `Team`, `TeamMember`, or `TeamInvitation`.
   - No backend endpoints for team CRUD, email invites, token-based invite accept/reject, or role-based member permission updates.
   - Flutter team screens are hardcoded prototype sheets.
4. **Saved Signatures Module:**
   - No Prisma model for persistent user signatures.
   - No backend endpoints to store, list, rename, delete, or mark default signatures.
   - Flutter `SignPdfScreen` does not yet allow picking from persistent saved signatures.
5. **Workflow Management:**
   - No Prisma models for `Workflow` or `WorkflowExecution`.
   - No backend endpoints to create, list, execute, or track document action pipelines.
   - Flutter workflow screens are prototype toggles.

---

## 2. Reusable Files & Components

### Backend (`vertex-docs-backend`)
- `src/middlewares/auth.middleware.ts`: `authenticateToken` middleware for user identity validation.
- `src/middlewares/validate.middleware.ts`: `validateBody`, `validateQuery`, `validateParams` using Zod schemas.
- `src/middlewares/upload.middleware.ts`: Multer file upload for avatar and signature PNG uploads.
- `src/utils/token.ts` & `src/utils/password.ts`: Token signing, hashing, and password verification.
- `src/services/s3.service.ts` & `src/services/storage.service.ts`: Local and cloud file storage abstractions.
- `src/config/subscription-plans.ts`: Plan definitions and quota attributes.

### Frontend (`vertexdoxs`)
- `lib/core/network/api_client.dart`: Centralized authenticated HTTP requests and multipart uploads.
- `lib/core/constants/app_colors.dart` & `lib/core/theme/app_theme.dart`: Design system palette and styles.
- `lib/shared/widgets/primary_button.dart` & `custom_text_field.dart`: Standard form controls.
- `lib/features/auth/providers/auth_provider.dart`: Global user session and auth state.
- `lib/features/pdf_tools/screens/sign_pdf_screen.dart`: Visual signature stamping canvas and placement.

---

## 3. Required Database Schema & Migrations

### Prisma Schema Updates (`prisma/schema.prisma`)

1. **User Model Extensions:**
   ```prisma
   avatarUrl    String?   @map("avatar_url")
   preferences  Json?     // { themeMode: "light"|"dark"|"system", notifications: boolean, autoSync: boolean }
   ```
2. **RefreshToken Model Extensions (Session Tracking):**
   ```prisma
   deviceInfo   String?   @map("device_info")
   ipAddress    String?   @map("ip_address")
   lastActiveAt DateTime  @default(now()) @map("last_active_at")
   ```
3. **Team Management Models:**
   - `Team`: `id`, `name`, `description`, `ownerId`, `avatarUrl`, `createdAt`, `updatedAt`
   - `TeamMember`: `id`, `teamId`, `userId`, `role` (`OWNER`, `ADMIN`, `EDITOR`, `VIEWER`), `joinedAt`
   - `TeamInvitation`: `id`, `teamId`, `email`, `role`, `inviterId`, `tokenHash`, `status` (`PENDING`, `ACCEPTED`, `REJECTED`, `EXPIRED`), `expiresAt`, `createdAt`
4. **Saved Signatures Model:**
   - `Signature`: `id`, `userId`, `title`, `signatureType` (`DRAWN`, `IMAGE`), `storagePath`, `storageKey`, `isDefault`, `createdAt`, `updatedAt`
5. **Workflows Model:**
   - `Workflow`: `id`, `userId`, `teamId` (optional), `name`, `description`, `status` (`DRAFT`, `ACTIVE`, `PAUSED`, `COMPLETED`, `FAILED`), `steps` (Json array of actions), `createdAt`, `updatedAt`
   - `WorkflowExecution`: `id`, `workflowId`, `triggeredById`, `documentId` (optional), `status` (`RUNNING`, `COMPLETED`, `FAILED`), `currentStepIndex`, `logs` (Json), `startedAt`, `completedAt`

---

## 4. API Specification & Routes

### A. Profile & Account Settings (`/api/profile` & `/api/auth`)
- `GET /api/profile` — Get full authenticated user profile & preferences.
- `PATCH /api/profile` — Update user profile (name, preferences).
- `POST /api/profile/avatar` — Upload and update avatar image (multipart/form-data, max 5MB, jpeg/png/webp).
- `POST /api/auth/change-password` — Change password (requires `oldPassword`, `newPassword`).
- `GET /api/auth/sessions` — List active login sessions.
- `DELETE /api/auth/sessions/:id` — Revoke a specific active session.
- `POST /api/auth/logout-all` — Revoke all sessions except optionally the current one.
- `DELETE /api/profile` — Permanently delete user account and cascade private assets with confirmation.

### B. Team Management (`/api/teams`)
- `POST /api/teams` — Create team (creator becomes `OWNER`).
- `GET /api/teams` — List teams user belongs to.
- `GET /api/teams/:id` — Get team details & member list.
- `PATCH /api/teams/:id` — Update team name/description (`OWNER` or `ADMIN`).
- `DELETE /api/teams/:id` — Delete team (`OWNER` only).
- `POST /api/teams/:id/invitations` — Invite member by email.
- `GET /api/teams/invitations/pending` — List pending invitations for the logged-in user.
- `POST /api/teams/invitations/:id/respond` — Accept or reject an invitation.
- `PATCH /api/teams/:id/members/:memberId` — Update member role (`OWNER` or `ADMIN`, no escalation).
- `DELETE /api/teams/:id/members/:memberId` — Remove member from team.
- `POST /api/teams/:id/leave` — Leave team (owner must transfer ownership before leaving).

### C. Saved Signatures (`/api/signatures`)
- `GET /api/signatures` — List user's saved signatures.
- `POST /api/signatures` — Save new signature (drawn PNG or uploaded PNG image, title, isDefault).
- `PATCH /api/signatures/:id` — Update signature title or set as default.
- `DELETE /api/signatures/:id` — Delete saved signature.

### D. Workflows (`/api/workflows`)
- `GET /api/workflows` — List user/team workflows.
- `POST /api/workflows` — Create workflow with structured action steps (e.g. Compress $\rightarrow$ Watermark $\rightarrow$ Save).
- `GET /api/workflows/:id` — Get workflow details, steps, and execution history.
- `PATCH /api/workflows/:id` — Edit workflow details or step configuration.
- `DELETE /api/workflows/:id` — Delete workflow.
- `POST /api/workflows/:id/execute` — Execute workflow against a document.

---

## 5. Security & Isolation Strategy

1. **Strict Tenant Isolation:**
   - Every team, signature, workflow, and session operation verifies ownership (`userId: req.user.id`) or explicit team membership.
   - Invitation tokens are hashed with SHA-256 before storing; invitations expire after 7 days.
2. **Role-Based Access Control (RBAC):**
   - Team roles strictly enforced: `OWNER` > `ADMIN` > `EDITOR` > `VIEWER`.
   - Prevent unauthorized role escalation: Admins cannot promote anyone to Owner or modify the Owner's role.
3. **Safe Account Deletion:**
   - Permanently deletes only the user's private documents and refresh tokens.
   - For teams owned by the user, if members exist, user is prompted to transfer ownership or the team is cleanly archived.
4. **Credential & Asset Protection:**
   - Profile avatar and signature uploads validate MIME types (`image/png`, `image/jpeg`) and size limits.
   - Signatures are scoped strictly to the creating user and never exposed publicly.

---

## 6. Implementation Stages & Sequence

```mermaid
flowchart LR
    S1["Stage 1: DB Schema & Migration"] --> S2["Stage 2: Backend Profile & Sessions"]
    S2 --> S3["Stage 3: Backend Teams & Signatures & Workflows"]
    S3 --> S4["Stage 4: Backend Automated Tests"]
    S4 --> S5["Stage 5: Flutter Models & Services"]
    S5 --> S6["Stage 6: Flutter Screens & Navigation"]
    S6 --> S7["Stage 7: Flutter Tests & Device Run"]
    S7 --> S8["Stage 8: Final Report"]
```

- **Stage 1:** Update Prisma schema (`prisma/schema.prisma`), apply migration with `npx prisma db push`, generate Prisma client.
- **Stage 2:** Implement Profile & Session controllers, routes, and services (`src/controllers/profile.controller.ts`, `src/routes/profile.routes.ts`, session revocation).
- **Stage 3:** Implement Teams (`src/controllers/team.controller.ts`), Signatures (`src/controllers/signature.controller.ts`), and Workflows (`src/controllers/workflow.controller.ts`).
- **Stage 4:** Write comprehensive backend tests (`src/tests/account-phase7.test.ts`) and run `npm test`.
- **Stage 5:** Implement Flutter models and API services (`account_api_service.dart`, `team_api_service.dart`, `signature_api_service.dart`, `workflow_api_service.dart`).
- **Stage 6:** Build/upgrade all 18 UI screens in `lib/features/profile/` and `lib/features/teams/`, `lib/features/signatures/`, `lib/features/workflows/`.
- **Stage 7:** Run `flutter analyze`, `flutter test`, build debug APK, deploy to OnePlus Nord CE4 (`CPH2717`).
- **Stage 8:** Compile `PHASE7_ACCOUNT_MANAGEMENT_REPORT.md`.
