# JM Vertex Docs Mobile

[![Flutter](https://img.shields.io/badge/Flutter-3.47+-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.13+-0175C2?logo=dart&logoColor=white)](https://dart.dev)
[![Node.js](https://img.shields.io/badge/Node.js-20+-339933?logo=node.js&logoColor=white)](https://nodejs.org)
[![TypeScript](https://img.shields.io/badge/TypeScript-6.0-3178C6?logo=typescript&logoColor=white)](https://www.typescriptlang.org)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-Supabase%20%2F%20Neon-4169E1?logo=postgresql&logoColor=white)](https://www.postgresql.org)
[![Prisma](https://img.shields.io/badge/Prisma-6.4+-2D3748?logo=prisma&logoColor=white)](https://www.prisma.io)
[![React](https://img.shields.io/badge/React-19%20%2B%20Vite-61DAFB?logo=react&logoColor=black)](https://react.dev)
[![AWS S3](https://img.shields.io/badge/AWS%20S3-ap--south--1-FF9900?logo=amazons3&logoColor=white)](https://aws.amazon.com/s3/)

> **Full-stack mobile document workspace combining offline-first PDF & Office editing, 74 document processing tools, dual-vault cloud storage, multi-user electronic signatures, and AI-powered document intelligence.**

---

## Table of Contents

1. [Introduction & Overview](#1-introduction--overview)
2. [Problem Statement & Objectives](#2-problem-statement--objectives)
3. [Main Features](#3-main-features)
4. [System Architecture](#4-system-architecture)
5. [Flutter Frontend Architecture](#5-flutter-frontend-architecture)
6. [Backend Architecture](#6-backend-architecture)
7. [Database Architecture](#7-database-architecture)
8. [Authentication & Security Workflow](#8-authentication--security-workflow)
9. [PDF Viewer, Editor & Annotator](#9-pdf-viewer-editor--annotator)
10. [Office Document Editing & Collabora/WOPI](#10-office-document-editing--collaborawopi)
11. [File Upload, Download, Sharing & Export](#11-file-upload-download-sharing--export)
12. [Technology Stack](#12-technology-stack)
13. [Project Directory Structure](#13-project-directory-structure)
14. [System Requirements](#14-system-requirements)
15. [Installation & Setup Instructions](#15-installation--setup-instructions)
16. [Environment Variable Configuration](#16-environment-variable-configuration)
17. [Running & Building](#17-running--building)
18. [API Configuration & Endpoints](#18-api-configuration--endpoints)
19. [Deployment Instructions](#19-deployment-instructions)
20. [Security Best Practices](#20-security-best-practices)
21. [Troubleshooting](#21-troubleshooting)
22. [Known Limitations & Future Improvements](#22-known-limitations--future-improvements)
23. [Contributing, License & Team](#23-contributing-license--team)

---

## 1. Introduction & Overview

**JM Vertex Docs Mobile** (`vertexdoxs` / `com.jmvertex.vertexdoxs`) is a modern document management and editing mobile application developed by **JM Vertex Technologies**, built with **Flutter (Material 3)**, an **Express 5 + TypeScript + Prisma** REST API, a **React 19 + Vite** Web Admin Control Center, and a **Python FastAPI** AI microservice.

It unifies offline-first local document processing with authenticated cloud synchronization, dual-vault storage (Local Vault + AWS S3 / server storage), electronic signatures, and AI document analysis.

---

## 2. Problem Statement & Objectives

### Problem Statement
Mobile users frequently rely on fragmented, ad-heavy utilities to read PDFs, annotate documents, convert Office formats, sign contracts, and manage cloud files—often uploading sensitive documents to untrusted third-party services.

### Project Objectives
- Deliver an **offline-capable, light-mode-first** mobile document suite with **74 integrated PDF and document tools**.
- Enforce **strict multi-tenant isolation** and **zero-trust document access** using short-lived JWTs, revocable refresh tokens, optional TOTP MFA, and private S3 presigned URLs.
- Preserve **original document integrity** during PDF annotation, editing, signing, and Office round-trips.
- Provide a **unified Web Admin Control Center** for RBAC, audit logging, presence monitoring, and user support.

---

## 3. Main Features

- **74 Document & PDF Tools**: Organize (merge, split, rotate, reorder, extract), optimize (compress, flatten), convert (PDF ↔ DOCX/XLSX/PPTX/Images/TXT/HTML), edit, secure (encrypt/decrypt/redact/watermark), and AI intelligence.
- **Full-Screen PDF Viewer & Editor**: Google Drive-style continuous/single-page viewer with `PdfPageRenderCache`, search, pinch-to-zoom, inline text/image placement, and non-destructive Save As Copy.
- **PDF Annotator**: 3-layer stack rendering real rasterized PDF pages under vector annotations (highlight, underline, strikeout, pen, arrow, rectangle, circle, sticky note) with PDF-point coordinate mapping (`PdfCoordinateTransform`).
- **Office Document Editors**: Native mobile Word (`.docx` OOXML import/export), Spreadsheet (`.xlsx`/`.csv`), Presentation (`.pptx`), and Plain Text/Markdown editors, plus optional **Collabora CODE / WOPI** integration (`mobile/lib/features/office/`, `backend/src/routes/wopi.routes.ts`).
- **Multi-User Electronic Signatures**: Sequential/parallel signature requests with recipient tokens, field placement, audit logs (`SignatureRequest`, `SignatureRecipient`, `SignatureField`, `SignatureAuditLog`), and PKCS#12 cryptographic signing support.
- **Smart Share & Export**: Automatic format detection and conversion matrix across PDF, DOCX, XLSX, PPTX, TXT, and images.
- **AI Document Intelligence**: Summarization, grounded Q&A generation, layout-preserving PDF translation, OCR (`google_mlkit_text_recognition` + `tesseract.js`), and local Ollama / Gemini / OpenAI / FastAPI RAG integration.
- **Web Admin Control Center (`web-admin/`)**: Super Admin & scoped Admin RBAC, live SSE presence, audit logs, login history, support tickets, and announcements.
- **Subscriptions & Payments**: Razorpay order verification and HMAC-SHA256 webhook processing (`backend/src/routes/payment.routes.ts`).

---

## 4. System Architecture

```mermaid
graph TD
    User([Mobile User]) -->|Material 3 Light UI| Mobile[Flutter App<br/>mobile/]
    Admin([Admin User]) -->|React 19 + Vite| WebAdmin[Web Admin Control Center<br/>web-admin/]

    Mobile -->|Offline / Local Vault| LocalFS[Device Filesystem &<br/>Secure Storage]
    Mobile -->|HTTPS REST| Backend[Express 5 TypeScript API<br/>backend/]
    WebAdmin -->|HTTPS REST / SSE| Backend

    Backend -->|Prisma ORM| Postgres[(PostgreSQL<br/>Supabase / Neon)]
    Backend -->|AWS SDK v3 Presigned URLs| S3[(Amazon S3<br/>ap-south-1)]
    Backend -->|HMAC-SHA256| Razorpay[Razorpay Gateway]
    Backend -->|WOPI Protocol| Collabora[Collabora CODE<br/>Optional]
    Backend -->|Internal HTTP| AIService[FastAPI AI Microservice<br/>ai-service/]
    Mobile -->|Local HTTP 11434| Ollama[Local Ollama<br/>Optional]
```

---

## 5. Flutter Frontend Architecture

Located in `mobile/lib/`:

- `core/`:
  - `config/api_config.dart`: Production Render URL default (`https://vertex-docs-mobile-app-development.onrender.com/api`) in release mode, with debug-only USB (`127.0.0.1:5000`), Emulator (`10.0.2.2:5000`), Wi-Fi LAN, and custom URL modes.
  - `network/api_client.dart`: Shared HTTP client with automatic JWT access-token refresh, retry handling, and wake-up timeout handling.
  - `storage/`: `token_storage.dart` (`flutter_secure_storage`), `local_storage_service.dart`, `preference_storage.dart`.
  - `navigation/universal_document_opener.dart`: Unified file router opening PDFs, DOCX, XLSX, PPTX, TXT, and images in their dedicated viewers/editors.
- `features/`:
  - `auth/` — Login, OTP-verified registration (gated by `LEGAL_DOCUMENTS_APPROVED`), TOTP MFA, Google Sign-In, forgot password.
  - `documents/` — Cloud & Local Vault file management, sharing permissions (`manage_access_sheet.dart`).
  - `pdf_tools/` — `full_screen_pdf_viewer_screen.dart`, `edit_pdf_screen.dart`, `pdf_annotator_screen.dart`, `pdf_page_render_cache.dart`, `pdf_annotator_engine.dart`, and 74-tool engines.
  - `editor/`, `spreadsheet/`, `presentation/`, `text_editor/`, `office/` — Rich document, spreadsheet, slide, text, and Collabora WOPI editors.
  - `pdf_intelligence/` & `ai_assistant/` — Summarizer, Question Generator, Layout Translator, AI Chat orchestrator.
  - `profile/`, `subscription/`, `notifications/`, `legal/` — Account settings, Razorpay checkout, notifications, Terms & Privacy.

State management uses **Provider** (`AuthProvider`, `DocumentProvider`, `NotificationProvider`, etc.). Light theme is enforced globally (`ThemeMode.light`).

---

## 6. Backend Architecture

Located in `backend/src/`:

- `startup.ts` & `server.ts`: Fail-closed startup runner executing `prisma migrate deploy` once before HTTP traffic is served, with graceful shutdown handling.
- `app.ts`: Express 5 app with `helmet`, CORS allowlist, `compression`, global & conversion rate limiters, and centralized error handling (`errors/app-error.ts`).
- `config/environment.ts`: Strict `zod` schema validating required secrets (`DATABASE_URL`, `JWT_ACCESS_SECRET`, `JWT_REFRESH_SECRET`, `INTERNAL_SERVICE_SECRET`, and `OTP_HMAC_SECRET` in production).
- `routes/` → `controllers/` → `services/` → `prisma`: Clean layered separation across 17 route modules.

---

## 7. Database Architecture

Managed with **Prisma 6.4+** (`backend/prisma/schema.prisma`) against **PostgreSQL** (with 23 versioned migrations in `backend/prisma/migrations/`).

Key model groups:
- **Identity & Security**: `User`, `RefreshToken`, `PasswordResetToken`, `PasswordResetOtp`, `EmailVerificationOtp`, `EmailVerificationTicket`, `TotpFactor`, `SecurityAuditEvent`, `ConsentAuditLog`.
- **Documents & Permissions**: `Document`, `DocumentPermission`, `DocumentOperationLog`, `DocumentChunk`.
- **Signatures & Workflows**: `Signature`, `SignatureRequest`, `SignatureRecipient`, `SignatureField`, `SignatureAuditLog`, `SignatureEvent`, `Workflow`, `WorkflowExecution`.
- **AI & Assistant**: `AiConversation`, `AiMessage`, `AiJob`, `AssistantConversation`, `AssistantMessage`, `AssistantFeedback`, `AssistantDailyUsage`, `UsageEvent`.
- **Billing & Teams**: `SubscriptionPlan`, `SubscriptionTransaction`, `Payment`, `Team`, `TeamMember`, `TeamInvitation`.
- **Admin Control Center**: `UserPresence`, `AdminAuditLog`, `AdminLoginHistory`, `AdminSseTicket`, `SupportTicket`, `SupportTicketMessage`, `Announcement`, `UserNotification`.

---

## 8. Authentication & Security Workflow

```mermaid
sequenceDiagram
    participant App as Flutter / Web Admin
    participant API as Express Backend
    participant DB as PostgreSQL

    App->>API: POST /api/auth/login (email, password)
    API->>DB: Lookup User & verify bcryptjs hash
    alt MFA Enabled
        API-->>App: 200 { mfaRequired: true, mfaChallengeToken }
        App->>API: POST /api/auth/mfa/verify (code)
    end
    API->>DB: Store hashed RefreshToken + UserPresence + Audit
    API-->>App: 200 { accessToken (15m), refreshToken (7d), user }
    App->>API: Protected request (Authorization: Bearer accessToken)
    alt Access Token Expired (401)
        App->>API: POST /api/auth/refresh (refreshToken)
        API->>DB: Rotate & revoke old RefreshToken
        API-->>App: 200 { newAccessToken, newRefreshToken }
    end
```

- **Public Registration**: Protected by `LEGAL_DOCUMENTS_APPROVED` environment flag (`backend/src/config/environment.ts`) and email OTP verification (`EmailVerificationOtp` + `EmailVerificationTicket`).

---

## 9. PDF Viewer, Editor & Annotator

- **Full-Screen PDF Viewer** (`full_screen_pdf_viewer_screen.dart`): Renders pages via `PdfPageRenderCache` (`Printing.raster` with text-extracted fallback), supports continuous/single-page modes, thumbnails, bookmarks, search, and OCR banner for scanned PDFs.
- **PDF Editor** (`edit_pdf_screen.dart`): Adds/edits text, images, shapes, signatures, and organizes pages; saves non-destructive collision-safe copies in Local Vault.
- **PDF Annotator** (`pdf_annotator_screen.dart`): Uses a 3-layer `Stack`:
  1. Rasterized original PDF page (`PdfPageRenderCache` + `Image.memory`).
  2. Transparent `_AnnotationCanvasPainter` overlay mapped via `PdfCoordinateTransform`.
  3. `GestureDetector` for drawing, highlight/underline/strikeout, sticky notes, and Select/Move mode.
- **Export** (`pdf_annotator_engine.dart`): Embeds annotations into original PDF bytes via `syncfusion_flutter_pdf` and writes a new Vault file without altering the source PDF.

---

## 10. Office Document Editing & Collabora/WOPI

JM Vertex Docs supports two complementary Office editing paths:
1. **Offline-First Native Mobile Editors**:
   - Word (`.docx`) via `word_editor_screen.dart`, `docx_import_service.dart`, and `docx_export_service.dart`.
   - Spreadsheets (`.xlsx`/`.csv`) via `mobile/lib/features/spreadsheet/`.
   - Presentations (`.pptx`) via `mobile/lib/features/presentation/`.
2. **Collabora CODE / WOPI Integration** *(Implemented in `backend/src/routes/wopi.routes.ts`, `backend/src/services/wopi.service.ts`, `mobile/lib/features/office/`, and `dev-office/collabora/`)*:
   - Authenticated clients call `POST /api/office/sessions` to obtain a short-lived WOPI session URL (`WOPISrc` + scoped `access_token`) for `.doc`, `.docx`, `.xls`, `.xlsx`, `.ppt`, `.pptx`.
   - Requires a running Collabora CODE server (`COLLABORA_CODE_URL` and `WOPI_BACKEND_URL` configured).

---

## 11. File Upload, Download, Sharing & Export

```mermaid
flowchart LR
    Device[Local Device / Vault] -->|Multipart Upload| API[POST /api/documents/upload]
    API -->|STORAGE_DRIVER=s3| S3[(AWS S3 Private Bucket)]
    API -->|STORAGE_DRIVER=local| Disk[backend/uploads/]
    API -->|Metadata + Owner ID| DB[(PostgreSQL)]
    Client[Authorized Client] -->|GET /api/documents/:id/download| API
    API -->|15m Presigned URL or Stream| Client
```

- **Smart Share & Export** (`mobile/lib/features/pdf_tools/services/pdf_share_engine.dart` & `document_conversion_engine.dart`): Detects MIME/magic bytes and offers valid conversions before invoking the Android system share sheet (`share_plus`).

---

## 12. Technology Stack

| Layer | Technologies |
| :--- | :--- |
| **Mobile App** | Flutter (SDK ^3.13.7), Dart, Provider, Dio/HTTP, Syncfusion Flutter PDF, `printing`, `pdf`, `archive`, `xml`, `razorpay_flutter`, `google_sign_in`, `local_auth`, Google ML Kit |
| **Backend API** | Node.js, Express 5, TypeScript 6, Prisma 6.4, Zod, `bcryptjs`, `jsonwebtoken`, `@aws-sdk/client-s3`, `@google/genai`, `pdf-lib`, `docx`, `mammoth`, `xlsx`, `pptxgenjs`, `tesseract.js`, Razorpay SDK |
| **Web Admin** | React 19, TypeScript 5.7, Vite 6, Tailwind CSS 4, Recharts, Lucide React, Vitest |
| **Database** | PostgreSQL (Supabase / Neon / Local) |
| **AI Microservice** | Python, FastAPI (`ai-service/`) |

---

## 13. Project Directory Structure

```text
Vertex-Docs-Mobile-App-Development/
├── mobile/                     # Flutter Android/iOS application
│   ├── lib/                    # Core config, network, storage, and feature modules
│   ├── test/                   # Unit, widget, and rendering tests
│   └── android/                # Gradle, AndroidManifest, ProGuard config
├── backend/                    # Express 5 + TypeScript + Prisma REST API
│   ├── src/                    # Config, controllers, middlewares, routes, services, tests
│   ├── prisma/                 # schema.prisma and 23 migrations
│   └── package.json            # Scripts and dependencies
├── web-admin/                  # React 19 + Vite Admin Control Center
│   ├── src/                    # AuthContext, pages, components, tests
│   └── vite.config.ts          # Dev proxy (/api -> backend) & Vitest config
├── ai-service/                 # Python FastAPI RAG & layout translation service
├── dev-office/collabora/       # Local Collabora CODE Docker Compose setup
├── office-converter/           # Optional isolated LibreOffice conversion worker
├── docs/                       # Architecture, API spec, security, and audit reports
├── .github/                    # Issue and PR templates
├── .env.example                # Monorepo environment setup guide (see module .env.example files)
├── .gitignore                  # Protects .env*, keystores, dumps, and build outputs
├── CHANGELOG.md                # Version history
├── CONTRIBUTING.md             # Contribution and verification guidelines
├── DEPLOYMENT.md               # Production deployment guide
├── SECURITY.md                 # Security policy and reporting instructions
└── README.md                   # This documentation
```

---

## 14. System Requirements

- **Flutter SDK**: 3.x (`dart` SDK `^3.13.7`) & Android Studio / Android SDK
- **Java JDK**: JDK 17 or 21 (Android Studio JBR recommended in `mobile/android/gradle.properties`)
- **Node.js**: 20+ and npm
- **PostgreSQL**: 15+ (local PostgreSQL, Supabase, or Neon)
- **Python**: 3.11+ (optional, only if running `ai-service/`)
- **Docker**: Optional, for local Collabora CODE (`dev-office/collabora/`)

---

## 15. Installation & Setup Instructions

### 1. Clone the Repository
```bash
git clone https://github.com/aswinmuthuiya111424205006/Vertex-Docs-Mobile-Backup.git
cd Vertex-Docs-Mobile-Backup
```

### 2. Backend & Database Setup
```bash
cd backend
npm install
cp .env.example .env
# Edit backend/.env with your local DATABASE_URL, JWT secrets, and optional S3/AI/Razorpay keys
npx prisma generate
npx prisma migrate deploy
```

### 3. Flutter Mobile Setup
```bash
cd ../mobile
flutter pub get
```

### 4. Web Admin Setup
```bash
cd ../web-admin
npm install
cp .env.example .env.local
```

---

## 16. Environment Variable Configuration

Sanitized templates are provided per module (never commit real `.env` files):

| Module | Template File | Key Variables |
| :--- | :--- | :--- |
| **Backend** | [backend/.env.example](backend/.env.example) | `DATABASE_URL`, `DIRECT_URL`, `JWT_ACCESS_SECRET`, `JWT_REFRESH_SECRET`, `INTERNAL_SERVICE_SECRET`, `OTP_HMAC_SECRET`, `STORAGE_DRIVER`, `AWS_*`, `RAZORPAY_*`, `LEGAL_DOCUMENTS_APPROVED` |
| **Web Admin** | [web-admin/.env.example](web-admin/.env.example) | `VITE_API_BASE_URL` |
| **AI Service** | [ai-service/.env.example](ai-service/.env.example) | `HOST`, `PORT`, `INTERNAL_SERVICE_SECRET`, `OPENAI_API_KEY` |
| **Collabora** | [dev-office/collabora/.env.example](dev-office/collabora/.env.example) | `COLLABORA_ADMIN_USER`, `COLLABORA_ADMIN_PASSWORD` |

---

## 17. Running & Building

### Run Backend
```bash
cd backend
npm run dev
# Health check: http://localhost:5000/api/health
```

### Run Web Admin
```bash
cd web-admin
npm run dev
# Opens at http://localhost:5173
```

### Run Flutter App
```bash
cd mobile
flutter run
```

### Build Android Release APK
```bash
cd mobile
flutter build apk --release
# Output: mobile/build/app/outputs/flutter-apk/app-release.apk
```

### Run Tests
```bash
# Backend
cd backend
npx tsc --noEmit
npm run build
npm test

# Web Admin
cd ../web-admin
npm run build
npm test

# Flutter
cd ../mobile
flutter analyze
flutter test
```

---

## 18. API Configuration & Endpoints

All API routes are mounted under `/api` (plus `/wopi` for Collabora WOPI callbacks) in `backend/src/app.ts`:

| Prefix | Purpose |
| :--- | :--- |
| `/api/health` | Service, database, and storage readiness checks |
| `/api/auth` | Login, OTP registration, token refresh, TOTP MFA, Google OAuth, password reset |
| `/api/profile` | User profile, preferences, and account deletion |
| `/api/documents` | Upload, list, download, rename, delete, and document sharing permissions |
| `/api/pdf` | Server-side PDF merge, split, compress, conversion, and watermark tools |
| `/api/storage` | Storage quota and S3/local vault diagnostics |
| `/api/subscription` & `/api/payments` | Subscription plans, Razorpay order verification, and webhooks |
| `/api/ai`, `/api/assistant`, `/api/ocr`, `/api/ollama` | AI summarization, Q&A, translation, OCR, and local Ollama bridge |
| `/api/signatures` & `/api/signature-requests` | Visual/cryptographic signatures and multi-user signing workflows |
| `/api/teams`, `/api/workflows`, `/api/notifications` | Team collaboration, automated workflows, and user notifications |
| `/api/office` & `/wopi` | Collabora CODE / WOPI editing sessions and file locks |
| `/api/admin` | Super Admin & scoped Admin RBAC, presence, audit logs, tickets, announcements |

---

## 19. Deployment Instructions

See [DEPLOYMENT.md](DEPLOYMENT.md) for Render deployment, PostgreSQL/Supabase migration setup (`prisma migrate deploy` via `backend/src/startup.ts`), AWS S3 bucket policy configuration, and Android release signing (`mobile/android/key.properties`, kept untracked).

---

## 20. Security Best Practices

- Never commit `.env`, `.env.local`, `.env.production`, `key.properties`, `*.jks`, `*.keystore`, `*.pem`, or `*.dump` files.
- Rotate any credential immediately if exposed locally or in logs.
- Keep `LEGAL_DOCUMENTS_APPROVED="false"` until final legal documents are published.
- Ensure `OTP_HMAC_SECRET`, `JWT_ACCESS_SECRET`, `JWT_REFRESH_SECRET`, and `INTERNAL_SERVICE_SECRET` are each ≥ 32 random bytes in production.

---

## 21. Troubleshooting

- **`jlink.exe does not exist` during Android Gradle build**: Configure `org.gradle.java.home` in `mobile/android/gradle.properties` to point to Android Studio's JBR.
- **Backend tests fail with `POST /api/auth/register -> 400`**: Verify `LEGAL_DOCUMENTS_APPROVED=true` in local test `.env` if testing open registration, or use OTP-verified registration flows.
- **Web Admin local CORS errors**: Run `npm run dev` in `web-admin/` so Vite proxies `/api` cleanly without browser CORS blocks.

---

## 22. Known Limitations & Future Improvements

- **Known Limitations**:
  - Public registration in production remains paused while `LEGAL_DOCUMENTS_APPROVED=false`.
  - Full `flutter analyze` currently reports 85 lint `info` items across legacy files (0 compile errors; release APK builds cleanly).
  - Collabora CODE server is optional and requires separate Docker/HTTPS hosting for live WOPI editing.
- **Planned Improvements**:
  - Resolve remaining `flutter analyze` info lints and 10 pre-existing Flutter widget/timeout test assertions.
  - Enable CI/CD GitHub Actions workflows for automated PR validation.

---

## 23. Contributing, License & Team

- **Contributing**: See [CONTRIBUTING.md](CONTRIBUTING.md).
- **Security**: See [SECURITY.md](SECURITY.md).
- **License**: No OSI open-source `LICENSE` file is currently configured in this repository; all rights reserved by the project owner unless a license is explicitly added.
- **Maintainer / Contributors**: JM Vertex Technologies (`aswinmuthuiya111424205006`).
