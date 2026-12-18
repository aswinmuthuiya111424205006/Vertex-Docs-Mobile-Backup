# Changelog

All notable changes to the **JM Vertex Docs Mobile** project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [1.3.0] - 2026-12-17

### Fixed
- **PDF Annotator Rendering & Coordinate Pipeline**: Replaced blank canvas background with a 3-layer stack rendering real rasterized PDF pages via `PdfPageRenderCache`, transparent vector overlay, and `PdfCoordinateTransform` page-relative coordinate mapping (`mobile/lib/features/pdf_tools/screens/pdf_annotator_screen.dart`).
- **PdfPageRenderCache**: Added `seedPage` helper required by `PdfReaderScreen` for release APK builds.
- **Backend Startup Migrations**: Consolidated Prisma migration execution into fail-closed `backend/src/startup.ts`.
- **Login & Heartbeat Performance**: Increased Flutter login timeout to 30s with wake-up feedback, removed duplicate document/heartbeat calls, and optimized backend login queries.

### Added
- Complete monorepo audit, updated `README.md`, `CONTRIBUTING.md`, `SECURITY.md`, `web-admin/.env.example`, and `.github/` issue/PR templates.
- Updated `.gitignore` to exclude `*.tsbuildinfo`.

---

## [1.2.0] - 2026-11-25

### Added
- **Exact 3-Screen JM Vertex Docs AI Agent UI**:
  - Re-engineered AI dashboard adhering strictly to reference design.
  - Implemented `AiAgentHeader` with custom JM Vertex Docs logo, title, hamburger navigation, and notification badge.
  - Implemented `AiHeroCard` with soft green gradient, intelligent document assistant subtitle, and friendly robot illustration.
  - Implemented 6-card Quick Access Tools grid (Convert PDF, Merge PDFs, Compress PDF, OCR & Extract, Translate, Summary & Insights).
  - Implemented All 74 Tools catalog and bottom sheet with categorized tool matrices.
- **Resilient AI Chat Screen & Components**:
  - Added `ChatBubble` with robust text overflow protection and honest progress bar (indeterminate indicator for unmeasured stages).
  - Integrated `AiToolOrchestrator` for multi-step tool execution with state progression (Pending, In Progress, Completed, Failed).
  - Created theme tokens for dark/light modes using brand colors: Neon Green (`#39FF00`), Primary Green (`#00C853`), Deep Green (`#003B20`), Dark Surface (`#101A14`), and Light Surface (`#F7FAF8`).
- **AWS S3 Cloud Storage Integration**:
  - Installed `@aws-sdk/client-s3` and `@aws-sdk/s3-request-presigner`.
  - Added AWS S3 storage service in `backend/src/services/s3.service.ts` targeting region `ap-south-1` (Mumbai).
  - Implemented private uploads, short-lived presigned download URLs (15-minute TTL), and authenticated deletes.
  - Maintained local filesystem fallback in `backend/uploads/` when running offline.
- **Production Render Deployment Verification**:
  - Verified live deployment at `https://vertex-docs-mobile-app-development.onrender.com/api`.
  - Verified `/health` endpoint returning healthy database status.
- **Android Studio JBR Gradle Fix**:
  - Configured `android/gradle.properties` with `org.gradle.java.installations.auto-detect=false` and `org.gradle.java.home` to resolve JDK image transform (`jlink.exe does not exist`) error.

### Security
- **Credential Sanitization**:
  - Identified and removed exposed AWS credentials from `backend/.env.example`.
  - Replaced with secure placeholder documentation.
  - Added `*.dump`, `*.db` exclusions to root `.gitignore`.

### Changed
- Refactored `backend/src/app.ts` error handler for strict TypeScript safety.
- Cleaned up orphaned prototype files from `backend/src/controllers/`.
- Updated monorepo documentation suite (`README.md`, `ARCHITECTURE.md`, `SETUP_GUIDE.md`, `API_SPECIFICATION.md`, `SECURITY.md`, `DEPLOYMENT.md`, `PROJECT_STATUS.md`).

---

## [1.1.0] - 2026-11-15

### Added
- Comprehensive 72-tool PDF engine suite across organize, convert, edit, and secure categories.
- Local Ollama AI integration with `qwen2.5:1.5b` model on port 11434.
- Razorpay payment gateway integration for monthly and annual Pro subscriptions.
- Dual-vault architecture with offline-first sandbox and cloud sync capability.

---

## [1.0.0] - 2026-10-28

### Added
- Initial project scaffolding for Flutter mobile client and Express 5 TypeScript backend.
- PostgreSQL persistence with Prisma ORM.
- JWT authentication with access and refresh token rotation.
- Baseline document upload, list, download, and delete APIs.
