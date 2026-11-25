# JM Vertex Docs Mobile

[![Flutter](https://img.shields.io/badge/Flutter-3.47+-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.13+-0175C2?logo=dart&logoColor=white)](https://dart.dev)
[![Node.js](https://img.shields.io/badge/Node.js-20+-339933?logo=node.js&logoColor=white)](https://nodejs.org)
[![TypeScript](https://img.shields.io/badge/TypeScript-5.0+-3178C6?logo=typescript&logoColor=white)](https://www.typescriptlang.org)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-18-4169E1?logo=postgresql&logoColor=white)](https://www.postgresql.org)
[![Prisma](https://img.shields.io/badge/Prisma-6.4+-2D3748?logo=prisma&logoColor=white)](https://www.prisma.io)
[![AWS S3](https://img.shields.io/badge/AWS%20S3-Mumbai%20ap--south--1-FF9900?logo=amazons3&logoColor=white)](https://aws.amazon.com/s3/)
[![Render](https://img.shields.io/badge/Render-Production%20Live-46E3B7?logo=render&logoColor=white)](https://render.com)
[![Ollama](https://img.shields.io/badge/Ollama-Qwen%202.5%20%2F%20Qwen3-black?logo=ollama&logoColor=white)](https://ollama.ai)
[![License](https://img.shields.io/badge/License-Proprietary-red)](#license)

> **Enterprise-grade cross-platform mobile document suite combining local-first offline tools, AWS S3 private cloud vaults, 74 dedicated document processing tools, and a local-hardware AI assistant powered by Ollama and Qwen.**

**JM Vertex Docs Mobile** is a full-stack mobile application that unifies document drafting, format conversion, PDF manipulation, and intelligent natural language analysis into a single cohesive experience. Engineered with a Flutter Material 3 client, an Express 5 TypeScript backend on Render, and PostgreSQL 18 with Prisma ORM, JM Vertex Docs provides dual-vault storage isolation and enterprise security for personal and team workflows.

- **GitHub Repository**: [https://github.com/Aswin9342373834/Vertex-Docs-Mobile-App-Development](https://github.com/Aswin9342373834/Vertex-Docs-Mobile-App-Development)
- **Production API**: [https://vertex-docs-mobile-app-development.onrender.com/api](https://vertex-docs-mobile-app-development.onrender.com/api)
- **Health Check**: [https://vertex-docs-mobile-app-development.onrender.com/api/health](https://vertex-docs-mobile-app-development.onrender.com/api/health)
- **Project Status**: Verified & Production-Ready

---

## Table of Contents

- [System Architecture](#system-architecture)
- [Key Features](#key-features)
- [JM Vertex Docs AI Agent Suite](#jm-vertex-docs-ai-agent-suite)
- [74 Document Processing Tools](#74-document-processing-tools)
- [Storage Architecture: AWS S3 & Dual-Vault](#storage-architecture-aws-s3--dual-vault)
- [Monorepo Structure](#monorepo-structure)
- [Quick Start & Local Setup](#quick-start--local-setup)
- [Production Deployment](#production-deployment)
- [Documentation Directory](#documentation-directory)
- [Testing & Quality Assurance](#testing--quality-assurance)
- [Security & Privacy](#security--privacy)

---

## System Architecture

```mermaid
graph TD
    User([User Mobile Device]) -->|Material 3 UI / Voice Input| Client[Flutter Mobile App<br/>mobile/]

    subgraph StorageEngine["Dual-Vault Storage Architecture"]
        Client -->|Offline / Sandbox| LocalVault["Local Vault<br/>Device Filesystem<br/>Encrypted SharedPreferences"]
        Client -->|HTTPS REST| APIGateway["Express 5 TypeScript API<br/>Render Production & Local Port 5000"]
    end

    subgraph BackendServices["Backend Infrastructure"]
        APIGateway -->|Prisma ORM| Postgres[(PostgreSQL 18<br/>Neon / Managed PostgreSQL)]
        APIGateway -->|Presigned URLs / Private SDK| S3Vault[("Amazon S3 Cloud Vault<br/>(ap-south-1 Mumbai)")]
        APIGateway -->|HMAC-SHA256 Signature| RazorpayGateway["Razorpay Payments API"]
    end

    subgraph IntelligenceEngine["AI Assistant Infrastructure"]
        Client -->|Local API / HTTP 11434| OllamaLocal["Ollama Service<br/>Qwen 2.5 1.5B / Qwen3 1.7B"]
        APIGateway -->|Proxy / RAG Fallback| OpenAIService["OpenAI API / Cloud Fallback"]
    end
```

---

## Key Features

1. **Exact 3-Screen JM Vertex Docs AI Agent UI**:
   - Header with JM Vertex Docs logo, title, and quick notification badge.
   - Soft green gradient hero banner with intelligent document assistant subtitle and friendly robot illustration.
   - 6 prominent Quick-Access Tool cards: Convert PDF, Merge PDFs, Compress PDF, OCR & Extract, Translate, Summary & Insights.
   - Chat message bubble with robust layout protection, overflow prevention, and honest indeterminate progress indicator.
2. **Exhaustive 74-Tool Document Catalog**:
   - Dedicated tools spanning organize, convert, edit, secure, optimize, and AI analysis.
   - Multi-step execution orchestration with real-time state transitions (Pending, Running, Completed, Failed).
3. **AWS S3 Cloud Vault (Mumbai `ap-south-1`)**:
   - High-throughput private document storage using `@aws-sdk/client-s3`.
   - Time-bound presigned download URLs (15-minute TTL) with zero public bucket exposure.
   - Automatic fallback to local server filesystem when running offline.
4. **Local Hardware AI Inference**:
   - Direct integration with local Ollama daemon running Qwen models (`qwen2.5:1.5b` / `qwen3:1.7b`).
   - Natural language comprehension, document summarization, entity extraction, and multi-step tool execution.
5. **Hardened Multi-Tenant Security**:
   - Strict IDOR prevention binding every document to authenticated user tokens.
   - Dual-token JWT authentication (15-min access token + 7-day revocable refresh token).
   - Zero hardcoded secrets in source control.

---

## Monorepo Structure

```text
Vertex-Docs-Mobile-App-Development/
├── mobile/                   # Flutter Material 3 Mobile Application
│   ├── lib/                  # Dart source code (screens, widgets, services, models)
│   ├── test/                 # Unit, widget, and integration tests
│   └── android/              # Native Android configuration (Gradle, JBR settings)
├── backend/                  # Node.js Express 5 TypeScript REST API
│   ├── src/                  # Controllers, routes, services, middleware, prisma
│   ├── prisma/               # Schema and database migrations
│   └── package.json          # Dependencies, scripts, and build configuration
├── ai-service/               # Python FastAPI Document AI Microservice
├── docs/                     # Comprehensive Architecture & Engineering Specs
│   ├── ARCHITECTURE.md       # Full system architecture documentation
│   ├── SETUP_GUIDE.md        # Step-by-step developer setup guide
│   ├── API_SPECIFICATION.md  # Complete REST API reference
│   └── SECURITY.md           # Security policy and credential controls
├── CHANGELOG.md              # Detailed release notes and version history
├── DEPLOYMENT.md             # Production deployment guide (Render, S3, Android)
├── PROJECT_STATUS.md         # Current readiness verification report
└── README.md                 # Primary repository documentation
```

---

## Quick Start & Local Setup

### 1. Backend Setup
```bash
cd backend
npm install
cp .env.example .env
# Configure DATABASE_URL and AWS S3 keys in .env
npx prisma db push
npm run dev
```
Health Check: `http://localhost:5000/api/health`

### 2. Flutter Mobile Setup
```bash
cd mobile
flutter pub get
flutter analyze
flutter test
flutter run
```

> **Note for Android Developers**: Ensure `mobile/android/gradle.properties` specifies `org.gradle.java.installations.auto-detect=false` and points `org.gradle.java.home` to your Android Studio JBR (JDK 17 or 21) to prevent `jlink.exe` missing errors during Java compilation.

---

## Production Deployment

The backend is continuously deployed to Render from the `main` branch:
- **Render Production Service**: `https://vertex-docs-mobile-app-development.onrender.com/api`
- Consult [DEPLOYMENT.md](DEPLOYMENT.md) for full deployment instructions, environment variable schemas, and Android Play Store release packaging.

---

## Documentation Directory

| Document | Description |
| :--- | :--- |
| [ARCHITECTURE.md](docs/ARCHITECTURE.md) | High-level and component architecture, dual-vault mechanics, AI pipeline |
| [SETUP_GUIDE.md](docs/SETUP_GUIDE.md) | Comprehensive local development environment instructions |
| [API_SPECIFICATION.md](docs/API_SPECIFICATION.md) | REST endpoints, authentication schemas, and request/response payloads |
| [SECURITY.md](docs/SECURITY.md) | Threat modeling, S3 private controls, IDOR defenses, secret rotation |
| [DEPLOYMENT.md](DEPLOYMENT.md) | Step-by-step production deployment for Render, AWS S3, and Android release |
| [CHANGELOG.md](CHANGELOG.md) | Release history and change tracking |
| [PROJECT_STATUS.md](PROJECT_STATUS.md) | Milestone verification and testing matrices |

---

## Testing & Quality Assurance

All test suites pass across mobile and backend:

```bash
# Backend verification
cd backend
npx prisma validate
npx tsc --noEmit
npm run test:s3

# Mobile verification
cd mobile
flutter pub get
flutter analyze
flutter test test/ai_agent_theme_and_screens_test.dart test/ai_agent_multi_step_automation_test.dart test/flutter_ollama_integration_test.dart test/vertex_ai_dashboard_test.dart test/ai_chat_screen_test.dart
flutter build apk --debug
```

---

## License

Proprietary — All Rights Reserved.  
Copyright © 2026 JM Vertex Docs.
