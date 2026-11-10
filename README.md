# Vertex Docs Mobile

[![Flutter](https://img.shields.io/badge/Flutter-3.47+-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.13+-0175C2?logo=dart&logoColor=white)](https://dart.dev)
[![Node.js](https://img.shields.io/badge/Node.js-20+-339933?logo=node.js&logoColor=white)](https://nodejs.org)
[![TypeScript](https://img.shields.io/badge/TypeScript-5.0+-3178C6?logo=typescript&logoColor=white)](https://www.typescriptlang.org)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-18-4169E1?logo=postgresql&logoColor=white)](https://www.postgresql.org)
[![Prisma](https://img.shields.io/badge/Prisma-6.4+-2D3748?logo=prisma&logoColor=white)](https://www.prisma.io)
[![FastAPI](https://img.shields.io/badge/FastAPI-0.115+-009688?logo=fastapi&logoColor=white)](https://fastapi.tiangolo.com)
[![Python](https://img.shields.io/badge/Python-3.14+-3776AB?logo=python&logoColor=white)](https://www.python.org)
[![Razorpay](https://img.shields.io/badge/Razorpay-Test%20Mode-0C2340?logo=razorpay&logoColor=white)](https://razorpay.com)
[![License](https://img.shields.io/badge/License-Proprietary-red)](#license)
[![Automated Tests](https://img.shields.io/badge/Tests-272%20Passed-success)](#testing)

> **Enterprise-grade cross-platform mobile document suite combining local-first offline tools, private cloud vaults, 33 dedicated PDF processing engines, and a retrieval-augmented AI assistant.**

Vertex Docs Mobile is a full-stack mobile application that unifies document drafting, format conversion, PDF manipulation, and intelligent natural language analysis into a single, cohesive experience. Engineered with a Flutter Material 3 client, a hardened Node.js/Express TypeScript backend, a dedicated Python FastAPI AI microservice, and PostgreSQL 18 with Prisma ORM, Vertex Docs provides dual-vault storage isolation and enterprise security for personal and team workflows.

**GitHub Repository**: [https://github.com/Aswin9342373834/Vertex-Docs-Mobile-App-Development](https://github.com/Aswin9342373834/Vertex-Docs-Mobile-App-Development)<br/>
**Project Status**: Active Development — Pre-Release Verification & Local Hardware Testing

---

## Table of Contents

- [Project Overview](#project-overview)
- [System Architecture](#system-architecture)
- [Key Features](#key-features)
- [PDF Tools Catalogue (33 Tools)](#pdf-tools-catalogue-33-tools)
- [AI Architecture & Retrieval Engine](#ai-architecture--retrieval-engine)
- [Technology Stack](#technology-stack)
- [Repository Structure](#repository-structure)
- [Installation and Setup](#installation-and-setup)
- [Environment Variables](#environment-variables)
- [API Documentation](#api-documentation)
- [Subscription Plans & Entitlements](#subscription-plans--entitlements)
- [Security Architecture](#security-architecture)
- [Testing & Quality Assurance](#testing--quality-assurance)
- [Project Status & Roadmap](#project-status--roadmap)
- [Contributors](#contributors)
- [License](#license)

---

## Project Overview

Vertex Docs Mobile solves the fragmentation of document handling on mobile devices by bringing document drafting, full-fidelity PDF conversions, document security, and intelligent document comprehension under one roof.

```mermaid
graph TD
    User([User Device]) -->|Material 3 UI / Voice Input| Client[Flutter Mobile App]

    subgraph StorageEngine["Dual-Vault Storage Architecture"]
        Client -->|Offline / Sandbox| LocalVault["Local Vault<br/>100 MiB Device Filesystem<br/>Encrypted SharedPreferences"]
        Client -->|Authenticated REST / HTTPS| APIGateway["Node.js / Express API Gateway<br/>(Port 5000)"]
    end

    subgraph BackendServices["Backend Infrastructure"]
        APIGateway -->|Prisma ORM| Postgres[(PostgreSQL 18<br/>User Data & Quotas)]
        APIGateway -->|Encrypted Binary Storage| S3Vault["Amazon S3 Cloud Vault<br/>(ap-south-1 Mumbai)"]
        APIGateway -->|HMAC-SHA256 Signature| RazorpayGateway["Razorpay Payments API<br/>(Test Mode)"]
    end

    subgraph IntelligenceEngine["AI Assistant Infrastructure"]
        APIGateway -->|Internal Secret Auth| FastAPIService["Python FastAPI AI Service<br/>(Port 8000)"]
        FastAPIService -->|Local LLM Inference| OllamaService["Ollama Service<br/>Qwen 2.5 1.5B (Port 11434)"]
        FastAPIService -->|Cloud Fallback| OpenAIService["OpenAI API<br/>gpt-4o-mini & embeddings"]
    end
```

### Core Value Pillars

1. **Dual-Tier Storage Isolation**: Users start with an offline-capable, sandbox-isolated **Local Vault** (100 MiB device-local allocation). Upgrading to Pro unlocks the **Cloud Vault** backed by private Amazon S3 storage with presigned URLs and cross-device sync.
2. **Exhaustive 33-Tool PDF Suite**: All operations across organizing, converting, editing, securing, optimizing, and summarizing PDFs are natively supported.
3. **Hardware-Local AI with Cloud Fallback**: Natural language questions about uploaded documents are processed through a local Ollama model (`qwen2.5:1.5b`) with semantic embeddings and citation tracking, backed by an optional OpenAI cloud fallback.
4. **Transparent Freemium Model**: Built-in Razorpay checkout supporting monthly (₹49) and yearly (₹499) tiers with automated daily quota enforcement.

---

## System Architecture

The monorepo is partitioned into three decoupled tiers:

1. **Frontend Mobile Client (`mobile/`)**: Flutter application running Dart 3.13+, providing a 60 FPS Material 3 user interface, on-device document rendering, speech recognition, and offline PDF manipulation engines.
2. **Core API Gateway (`backend/`)**: Node.js and TypeScript service utilizing Express 5, Prisma ORM 6.4.1, PostgreSQL 18, and Razorpay SDK. Handles authentication, tenant data isolation, daily usage limits, and S3 upload pipelines.
3. **AI Intelligence Microservice (`ai-service/`)**: Dedicated Python FastAPI service handling document ingestion, PyMuPDF layout extraction, structural text chunking, vector similarity calculation, and RAG answer synthesis.

---

## Key Features

### 1. Authentication and Account Management
- **Token Security**: Dual-token authentication with short-lived JWT access tokens (15-minute expiration) and cryptographically hashed refresh tokens (7-day expiration).
- **Password Security**: Password hashing with bcrypt (12 rounds) and single-use password reset tokens with time-bound verification codes.
- **Session Control**: Active session tracking with device fingerprinting and remote session revocation (`/api/profile`).
- **Profile Customization**: Editable user profiles, avatar uploads via Multer, and user preference synchronization.

### 2. Dashboard and Document Management
- **Unified Overview**: Real-time overview showing storage metrics, recent documents, and quick action shortcuts.
- **Search & Filtering**: Multi-format document search by title, file extension, and modification date.
- **Document Previews**: On-device high-fidelity PDF rendering and Microsoft Word (.docx) document drafting.

### 3. Local Vault (100 MiB Device-Local Quota)
- **Zero-Network Operation**: Process, annotate, merge, and split sensitive documents without uploading them to external servers.
- **Strict Storage Bounds**: Default 100 MiB sandboxed storage quota per installation.
- **Native Security**: Files reside within the app-private Android `/data/user/0/...` sandbox.

### 4. Cloud Vault (Private S3 Storage)
- **High Availability**: Backed by Amazon S3 in the `ap-south-1` (Mumbai) region.
- **Private Bucket Policy**: Documents are never publicly accessible; downloads are gated through 15-minute expiring presigned S3 URLs.
- **Local Fallback Driver**: Seamlessly falls back to private server disk storage (`./uploads`) when S3 credentials are not configured.

### 5. PDF Tools Suite (33 Specialized Tools)
- 33 independent tools classified into 7 operational categories with full input validation and telemetry.

### 6. Vertex AI Document Assistant
- **Grounded Q&A**: Strict RAG system prompt guarantees answers originate exclusively from ingested document chunks.
- **Page-Accurate Citations**: Citations link directly to exact 1-indexed document page numbers with snippet previews.
- **Multi-Turn Context**: Preserves conversation history with configurable retention windows.

### 7. Voice Recognition
- **Speech-to-Text Integration**: Integrated `speech_to_text` engine enabling voice-directed document querying.
- **Multilingual Support**: Supports English (`en_US`, `en_IN`), Tamil (`ta_IN`), and Hindi (`hi_IN`).
- **Telemetry & Quotas**: Real-time recording duration tracking with daily voice minute quota enforcement.

### 8. Smart Feature Recommendations
- **Intent Recognition**: Backend intent matcher maps natural language queries (e.g., *"How do I shrink this file?"*) to specific platform tools (`/pdf-tools/compress`).
- **Interactive Action Cards**: Recommendation cards rendered in chat allow one-tap navigation directly into the target tool.
- **Feedback Collection**: Built-in 5-star rating and helpfulness metrics (`/api/assistant/feedback`).

### 9. Subscription Management
- **Server-Enforced Quotas**: Daily quotas for messages, voice minutes, document summaries, and multi-step workflows.
- **Graceful Degradation**: Clear in-app warnings when daily quotas are reached, with instant upgrade prompts.

### 10. Razorpay Payment Gateway
- **Verified Test Mode**: Seamless checkout supporting UPI, Credit/Debit cards, Net Banking, and Wallets.
- **Cryptographic Security**: HMAC-SHA256 signature verification performed on the server prior to account upgrades.
- **Webhook Reliability**: Idempotent webhook listener handles asynchronous payment capture notifications.

### 11. Themes and User Preferences
- **Material 3 Design**: Dynamic color harmonization, true dark mode, high contrast palettes, and responsive typography.

---

## PDF Tools Catalogue (33 Tools)

The complete suite of 33 tools is registered in the application registry (`mobile/lib/features/pdf_tools/models/pdf_tool_registry.dart`) and supported by backend processing endpoints (`backend/src/routes/pdf.routes.ts`):

| Category | Tool Name | Scope | Description |
| :--- | :--- | :--- | :--- |
| **1. Organize PDF** | **Merge PDF** | Local / Cloud | Combine multiple PDF files into a single unified document with custom ordering. |
| | **Split PDF** | Local / Cloud | Extract individual pages, separate into equal page chunks, or divide by ranges. |
| | **Remove Pages** | Local / Cloud | Permanently remove selected pages while preserving document bookmark trees. |
| | **Extract Pages** | Local / Cloud | Extract designated pages or odd/even sequences into a new standalone PDF. |
| | **Organize PDF** | Local / Cloud | Visually reorder, rotate, duplicate, or delete pages with drag-and-drop ease. |
| | **Scan to PDF** | Local / Cloud | Capture camera photos or gallery images into a clean multi-page document. |
| **2. Optimize PDF** | **Compress PDF** | Local / Cloud | Optimize stream dictionaries and downsample images with Low/Medium/High presets. |
| | **Repair PDF** | Cloud | Detect corruption, recover damaged cross-reference tables, and rebuild valid trailers. |
| | **OCR PDF** | Cloud | Run OCR on scanned documents to inject an invisible searchable text layer. |
| **3. Convert to PDF** | **JPG to PDF** | Local / Cloud | Convert JPG, JPEG, and PNG images into high-quality A4 or Letter multi-page PDFs. |
| | **Word to PDF** | Cloud | Convert Microsoft Word (.docx, .doc) files into clean, searchable PDF files. |
| | **PowerPoint to PDF** | Cloud | Convert PowerPoint (.pptx, .ppt) presentation slides into 16:9 PDF pages. |
| | **Excel to PDF** | Cloud | Convert Excel spreadsheets (.xlsx, .xls) into cleanly paginated tabular PDFs. |
| | **HTML to PDF** | Cloud | Render HTML documents into PDFs with server-side request forgery (SSRF) guards. |
| **4. Convert from PDF** | **PDF to JPG** | Local / Cloud | Render document pages into high-resolution JPG images packaged in a ZIP archive. |
| | **PDF to Word** | Cloud | Extract text structure, headings, and tables into genuine OpenXML (.docx) files. |
| | **PDF to PowerPoint** | Cloud | Convert PDF pages into editable PowerPoint (.pptx) presentation slides. |
| | **PDF to Excel** | Cloud | Extract tabular data and structured grids from PDF pages directly into .xlsx sheets. |
| | **PDF to PDF/A** | Cloud | Convert PDF files to ISO 19005 archival standards (PDF/A-1b and PDF/A-2b). |
| **5. Edit PDF** | **Rotate PDF** | Local / Cloud | Rotate individual pages or entire documents by 90°, 180°, or 270° non-destructively. |
| | **Add Page Numbers** | Local / Cloud | Position page numbers across 6 screen quadrants with custom formatting. |
| | **Add Watermark** | Local / Cloud | Stamp custom text or graphic image watermarks with precise opacity and rotation. |
| | **Crop PDF** | Local / Cloud | Adjust visible page boundaries by re-specifying /CropBox and /MediaBox dimensions. |
| | **Edit PDF** | Local / Cloud | Apply vector overlays, callouts, drawings, shape highlights, and image stamps. |
| | **PDF Forms** | Local / Cloud | Detect, interactively populate text/checkbox AcroForms, and flatten for archiving. |
| **6. PDF Security** | **Unlock PDF** | Local / Cloud | Remove security restrictions and passwords from authorized protected PDF files. |
| | **Protect PDF** | Local / Cloud | Encrypt documents with AES-256 standard and configure granular permission flags. |
| | **Sign PDF** | Local / Cloud | Draw handwritten signatures, place stored stamps, or sign with certificates. |
| | **Redact PDF** | Local / Cloud | Irreversibly sanitize sensitive text, remove metadata, and apply black redaction bars. |
| | **Compare PDF** | Cloud | Run token diff analysis across two PDFs to highlight additions, deletions, and variance. |
| **7. PDF Intelligence**| **AI PDF Summarizer** | Cloud / AI | Generate executive summaries, key takeaways, and chapter breakdowns via LLMs. |
| | **PDF Translator** | Cloud / AI | Translate document contents into global languages including Tamil and Hindi. |
| | **PDF to Markdown** | Cloud / AI | Convert headings, paragraphs, and tables into structured Markdown with split preview. |

---

## AI Architecture & Retrieval Engine

Vertex Docs Mobile implements an offline-first Retrieval-Augmented Generation (RAG) architecture powered by an asynchronous microservice pattern.

```mermaid
sequenceDiagram
    autonumber
    actor User as Mobile App (Flutter)
    participant Node as Node.js Gateway (:5000)
    participant DB as PostgreSQL 18
    participant PyAI as Python AI Service (:8000)
    participant LLM as Ollama / OpenAI

    User->>Node: POST /api/ai/documents/:id/ingest
    Node->>PyAI: POST /ingest (File Stream + X-Internal-Secret)
    PyAI->>PyAI: Extract text via PyMuPDF4LLM (Page Boundaries)
    PyAI->>PyAI: Semantic Chunking (400-800 tokens, <!-- page: X -->)
    PyAI->>PyAI: Compute Vector Embeddings (1536 dims)
    PyAI-->>Node: Return Chunks & Embeddings
    Node->>DB: Persist Chunks in document_chunks table

    User->>Node: POST /api/ai/conversations/:id/messages (Question)
    Node->>DB: Fetch Document Chunks for Document ID
    Node->>PyAI: POST /rag/query (Question + Chunks)
    PyAI->>PyAI: In-Memory Cosine Similarity (> 0.25 threshold)
    PyAI->>LLM: Prompt LLM with Grounded Context (Ollama / OpenAI)
    LLM-->>PyAI: Grounded Answer with [Page X] markers
    PyAI-->>Node: Structured Response (Answer + Citation Objects)
    Node->>DB: Record Message, Deduct Daily Usage Quota
    Node-->>User: Return Answer with Citation Chips
```

### Retrieval & Ingestion Pipeline

1. **Structural Markdown Extraction**: Utilizes `PyMuPDF4LLM` to extract text while retaining Markdown heading hierarchies (`#`, `##`) and table layouts.
2. **Page-Boundary Preservation**: Injects metadata markers (`<!-- page: X -->`) ensuring chunks never span unknown page boundaries.
3. **Embeddings & Vector Ranking**: Uses 1536-dimensional embeddings. Chunks are filtered using in-memory cosine similarity with a strict relevance threshold ($\ge 0.25$).
4. **Grounded Answer Synthesis**: The system prompt strictly prohibits speculation. The model must cite exact page numbers in the format `[Page X]` and returns structured citation objects with snippet previews.
5. **Dual LLM Provider Configuration**:
   - **Local Inference (Default)**: Ollama running locally at `http://127.0.0.1:11434` with model `qwen2.5:1.5b`.
   - **Cloud Fallback**: OpenAI API (`gpt-4o-mini` and `text-embedding-3-small`) active when an `OPENAI_API_KEY` is supplied.

> [!NOTE]
> Ollama is configured for local workstation execution. In production deployment, the Python microservice can either target a cloud-hosted Ollama instance or utilize OpenAI/Azure OpenAI endpoints.

---

## Technology Stack

### Mobile Frontend (`mobile/`)
- **Framework**: Flutter 3.47+ / Dart 3.13+
- **Architecture**: Provider & Riverpod reactive state management, repository pattern
- **PDF Engines**: `syncfusion_flutter_pdf`, `pdf`, `printing`
- **Voice & Media**: `speech_to_text: ^7.0.0`, `file_picker`, `image_picker`
- **Network & Storage**: `dio`, `flutter_secure_storage`, `shared_preferences`
- **Payments**: `razorpay_flutter` (Test Mode verified)

### Backend API (`backend/`)
- **Runtime**: Node.js 20+ / TypeScript 5.0+
- **Framework**: Express.js 5
- **ORM & Database**: Prisma ORM 6.4.1 targeting PostgreSQL 18
- **Authentication**: JWT (`jsonwebtoken`), bcrypt (12 rounds)
- **Document Processing**: `pdf-lib`, `mammoth`, `docx`, `xlsx`, `pptxgenjs`, `tesseract.js`
- **Security & Validation**: Helmet, CORS, Zod payload validation, express rate limiting

### AI Microservice (`ai-service/`)
- **Framework**: Python 3.14+ / FastAPI / Uvicorn
- **PDF Extraction**: `PyMuPDF` (fitz), `PyMuPDF4LLM`
- **Embeddings & Mathematics**: NumPy, OpenAI SDK
- **Local Model Runtime**: Ollama (`qwen2.5:1.5b`)

### Infrastructure & Cloud
- **Cloud Vault**: Amazon S3 (`ap-south-1` Mumbai) with private ACLs and presigned URLs
- **Local Vault**: Android app-private internal filesystem sandbox
- **Payment Processing**: Razorpay Gateway (Test Mode)

---

## Repository Structure

```text
Vertex-Docs-Mobile-App-Development/
├── mobile/                               # Flutter Mobile Client
│   ├── android/                          # Native Android configuration (API 36 / Material 3)
│   ├── ios/                              # Native iOS Runner configuration
│   ├── lib/
│   │   ├── core/                         # Constants, themes, network clients, exceptions
│   │   ├── features/
│   │   │   ├── ai_assistant/             # Chat UI, speech recognition, citation chips
│   │   │   ├── auth/                     # Register, login, forgot/reset password
│   │   │   ├── dashboard/                # Storage overview, quick actions, recent files
│   │   │   ├── documents/                # Cloud & Local Vault document listings
│   │   │   ├── editor/                   # Word (.docx) drafting & templates
│   │   │   ├── pdf_tools/                # 33 PDF tool screens, engines & tool registry
│   │   │   ├── profile/                  # Account security, sessions, signatures, teams
│   │   │   └── subscription/             # Plan comparisons, Razorpay checkout, status
│   │   └── shared/                       # Buttons, cards, skeletons, empty states
│   └── test/                             # 25 Flutter test suites (223 unit/widget tests)
│
├── backend/                              # Node.js Express TypeScript Backend
│   ├── prisma/
│   │   ├── schema.prisma                 # Prisma schema (16 models, PostgreSQL 18)
│   │   └── migrations/                   # 5 versioned SQL migration directories
│   ├── src/
│   │   ├── config/                       # Environment, Razorpay, subscription plans
│   │   ├── controllers/                  # Route handlers (PDF, AI, Auth, Profile)
│   │   ├── middlewares/                  # JWT auth, upload (Multer), error handler
│   │   ├── modules/
│   │   │   ├── assistant/                # Intent matcher, feature registry, usage limits
│   │   │   └── payments/                 # Razorpay order creation & signature verification
│   │   ├── routes/                       # Express router definitions
│   │   ├── services/                     # Business logic (S3, PDF manipulation, AI client)
│   │   └── tests/                        # Backend test suites (Payments, Assistant, PDF)
│   └── package.json
│
├── ai-service/                           # Python FastAPI AI Microservice
│   ├── app/
│   │   ├── api/                          # Endpoints (/health, /ingest, /rag/query)
│   │   ├── schemas/                      # Pydantic models (Ingestion, RAG, Citations)
│   │   ├── security/                     # Shared secret authentication (X-Internal-Secret)
│   │   ├── services/                     # PyMuPDF4LLM extraction, chunking, embeddings
│   │   └── main.py                       # FastAPI application entrypoint
│   ├── tests/                            # Pytest suites (27 unit & integration tests)
│   ├── Dockerfile                        # Containerized deployment specification
│   └── requirements.txt                  # Python dependencies
│
├── docs/                                 # Architecture, Security & Operational Documentation
│   ├── API_INTEGRATION_REPORT.md         # End-to-end API client specifications
│   ├── PLAY_STORE_READINESS.md           # Google Play Store release checklist
│   ├── PLUGIN_CONFIGURATION_GUIDE.md     # Native Android/iOS permission manual
│   ├── SECURITY_VALIDATION_REPORT.md     # OWASP MASVS v2.0 mobile security audit
│   └── designs/reviews/                  # Phase audits, EGM reports & push certifications
│
├── .gitignore                            # Root-level ignore rules (Secrets & keystores)
└── README.md                             # Monorepo documentation
```

---

## Installation and Setup

### Prerequisites

Ensure the following tools are installed on your Windows development environment:

- **Git**: 2.40+
- **Flutter SDK**: 3.47+ (`flutter --version`)
- **Node.js**: v20.x or v22.x LTS (`node --version`)
- **Python**: 3.11+ or 3.14 (`python --version`)
- **PostgreSQL**: 16, 17, or 18 running locally on port 5432
- **Ollama**: Installed from [ollama.com](https://ollama.com) (for local AI inference)

---

### Step 1: Clone the Repository

```powershell
git clone https://github.com/Aswin9342373834/Vertex-Docs-Mobile-App-Development.git
cd Vertex-Docs-Mobile-App-Development
```

---

### Step 2: Configure and Start PostgreSQL

Create the PostgreSQL database and application role using `psql`:

```sql
CREATE ROLE vertex_docs_app WITH LOGIN PASSWORD 'YOUR_SECURE_PASSWORD';
CREATE DATABASE vertex_docs_db OWNER vertex_docs_app;
CREATE DATABASE vertex_docs_shadow_db OWNER vertex_docs_app;
GRANT ALL PRIVILEGES ON DATABASE vertex_docs_db TO vertex_docs_app;
GRANT ALL PRIVILEGES ON DATABASE vertex_docs_shadow_db TO vertex_docs_app;
```

---

### Step 3: Setup the Backend API (`backend/`)

1. Navigate to the backend directory and install dependencies:
   ```powershell
   cd backend
   npm install
   ```

2. Create your local `.env` configuration file from the template:
   ```powershell
   copy .env.example .env
   ```

3. Open `.env` and configure your database credentials:
   ```env
   DATABASE_URL="postgresql://vertex_docs_app:YOUR_SECURE_PASSWORD@localhost:5432/vertex_docs_db?schema=public"
   SHADOW_DATABASE_URL="postgresql://vertex_docs_app:YOUR_SECURE_PASSWORD@localhost:5432/vertex_docs_shadow_db?schema=public"
   JWT_ACCESS_SECRET="generate_a_minimum_32_byte_random_secret_for_access_tokens"
   JWT_REFRESH_SECRET="generate_a_minimum_32_byte_random_secret_for_refresh_tokens"
   INTERNAL_SERVICE_SECRET="vertex-docs-ai-internal-secret-2026"
   ```

4. Run Prisma schema generation and apply database migrations:
   ```powershell
   npx prisma generate
   npx prisma migrate dev
   ```

5. Build the TypeScript application and start the development server:
   ```powershell
   npm run build
   npm run dev
   ```
   *The backend will start listening at `http://127.0.0.1:5000` (or `http://YOUR_LAN_IP:5000` for physical mobile testing).*

---

### Step 4: Setup the AI Microservice (`ai-service/`)

1. Open a new terminal and navigate to the `ai-service/` directory:
   ```powershell
   cd ai-service
   ```

2. Create and activate a Python virtual environment:
   ```powershell
   python -m venv .venv
   .\.venv\Scripts\Activate.ps1
   ```

3. Install the required Python dependencies:
   ```powershell
   pip install -r requirements.txt
   ```

4. Create your `.env` configuration file:
   ```powershell
   copy .env.example .env
   ```
   *Ensure `INTERNAL_SERVICE_SECRET` matches the value configured in `backend/.env`.*

5. Ensure Ollama is running and pull the default local language model:
   ```powershell
   ollama pull qwen2.5:1.5b
   ```

6. Start the FastAPI microservice:
   ```powershell
   uvicorn app.main:app --host 127.0.0.1 --port 8000 --reload
   ```
   *The AI service will start listening at `http://127.0.0.1:8000`.*

---

### Step 5: Setup and Launch the Flutter App (`mobile/`)

1. Open a third terminal and navigate to the `mobile/` directory:
   ```powershell
   cd mobile
   ```

2. Retrieve Flutter packages:
   ```powershell
   flutter pub get
   ```

3. Verify codebase integrity:
   ```powershell
   flutter analyze
   flutter test
   ```

4. Launch the application:
   - **On Android Emulator / Windows Desktop**:
     ```powershell
     flutter run
     ```
   - **On Physical Android Device over LAN**:
     Update `lib/core/constants/api_endpoints.dart` with your PC's LAN IPv4 address (e.g., `http://192.168.1.X:5000/api`) or configure it dynamically inside the in-app Server Settings dialog on the login screen.

---

## Environment Variables

All sensitive values must remain strictly in `.env` files and must never be committed to Git.

### Backend Environment Variables (`backend/.env`)

| Variable Name | Required | Default / Example | Purpose |
| :--- | :---: | :--- | :--- |
| `PORT` | Optional | `5000` | HTTP listener port for Express API |
| `NODE_ENV` | Required | `development` | Environment mode (`development`, `production`, `test`) |
| `CORS_ORIGIN` | Required | `*` | Allowed CORS origins (e.g. mobile client or web origin) |
| `DATABASE_URL` | **Required** | `postgresql://user:pass@localhost:5432/vertex_docs_db` | Primary PostgreSQL connection string |
| `SHADOW_DATABASE_URL` | Optional | `postgresql://user:pass@localhost:5432/shadow_db` | Prisma migration shadow database |
| `JWT_ACCESS_SECRET` | **Required** | `32+ character random string` | Secret used to sign short-lived access tokens |
| `JWT_REFRESH_SECRET` | **Required** | `32+ character random string` | Secret used to sign rotating refresh tokens |
| `STORAGE_DRIVER` | Required | `local` | Document storage driver (`local` or `s3`) |
| `STORAGE_LOCAL_PATH` | Optional | `./uploads` | Storage directory when `STORAGE_DRIVER=local` |
| `AWS_REGION` | Optional* | `ap-south-1` | AWS S3 region (*required when driver is `s3`*) |
| `AWS_S3_BUCKET` | Optional* | `vertex-docs-production-vault` | Private S3 bucket name |
| `AWS_ACCESS_KEY_ID` | Optional* | `AKIA...` | AWS IAM access key with S3 Put/Get/Delete permissions |
| `AWS_SECRET_ACCESS_KEY`| Optional* | `SecretKey...` | AWS IAM secret key |
| `AI_SERVICE_URL` | Required | `http://127.0.0.1:8000` | Address of the Python FastAPI microservice |
| `INTERNAL_SERVICE_SECRET`| **Required** | `32+ character random string` | Shared HMAC secret for microservice authentication |
| `RAZORPAY_KEY_ID` | Optional* | `rzp_test_...` | Razorpay Key ID (*required for payment checkout*) |
| `RAZORPAY_KEY_SECRET` | Optional* | `Secret...` | Razorpay Key Secret (*required for payment verification*) |
| `RAZORPAY_WEBHOOK_SECRET`| Optional* | `WebhookSecret...` | Secret for validating asynchronous Razorpay webhooks |
| `OLLAMA_BASE_URL` | Optional | `http://127.0.0.1:11434` | Address of the Ollama server |

### AI Microservice Environment Variables (`ai-service/.env`)

| Variable Name | Required | Default / Example | Purpose |
| :--- | :---: | :--- | :--- |
| `HOST` | Optional | `127.0.0.1` | FastApi host binding |
| `PORT` | Optional | `8000` | FastApi port binding |
| `INTERNAL_SERVICE_SECRET`| **Required** | `Same as backend` | Authentication secret validated against `X-Internal-Secret` |
| `OPENAI_API_KEY` | Optional | `sk-...` | OpenAI API key for cloud fallback embeddings/chat |
| `EMBEDDING_MODEL` | Optional | `text-embedding-3-small` | Model name for semantic embeddings |
| `CHAT_MODEL` | Optional | `gpt-4o-mini` | Model name for OpenAI conversational fallback |
| `MAX_FILE_SIZE_BYTES` | Optional | `26214400` (25 MB) | Maximum permitted upload file size |

---

## API Documentation

All routes (except `/api/health` and `/api/auth/register`, `/login`, `/refresh`) require an `Authorization: Bearer <JWT_ACCESS_TOKEN>` header.

### 1. Health & Discovery
- `GET /` — Service identity and root documentation.
- `GET /api/health` — Probes database connection, uptime, and cloud storage provider status.

### 2. Authentication (`/api/auth`)
- `POST /register` — Register a new account (`email`, `password`, `fullName`).
- `POST /login` — Authenticate and receive access token, refresh token, and user profile.
- `POST /refresh` — Submit refresh token to obtain a new access token.
- `POST /logout` — Invalidate the active refresh token.
- `GET /me` — Retrieve profile data and subscription entitlement status.
- `POST /forgot-password` — Request a single-use 6-digit verification code.
- `POST /reset-password` — Submit code and new password to reset account access.

### 3. Document Vault (`/api/documents`)
- `POST /upload` — Upload a document to Cloud Vault (`multipart/form-data`).
- `POST /merge` — Upload multiple PDFs to merge and store in Cloud Vault.
- `GET /` — List user's cloud documents with pagination and search queries.
- `GET /:id` — Retrieve document metadata and checksums.
- `GET /:id/download` — Stream document binary.
- `GET /:id/presigned-url` — Generate a 15-minute temporary download link from S3.
- `DELETE /:id` — Delete document from storage and adjust user quota atomically.

### 4. Storage & Metrics (`/api/storage`)
- `GET /status` — Inspect active storage driver (`local` vs `s3`) and S3 readiness.
- `GET /usage` — Live cloud storage utilization vs subscription limit.

### 5. PDF Tools Processing (`/api/pdf`)
- *Organize*: `POST /merge`, `POST /split`, `POST /remove-pages`, `POST /extract-pages`, `POST /organize`, `POST /scan-to-pdf`
- *Optimize*: `POST /compress`, `POST /repair`, `POST /ocr`
- *Convert to PDF*: `POST /jpg-to-pdf`, `POST /word-to-pdf`, `POST /powerpoint-to-pdf`, `POST /excel-to-pdf`, `POST /html-to-pdf`
- *Convert from PDF*: `POST /pdf-to-jpg`, `POST /pdf-to-word`, `POST /pdf-to-powerpoint`, `POST /pdf-to-excel`, `POST /pdf-to-pdfa`
- *Edit*: `POST /rotate`, `POST /page-numbers`, `POST /watermark`, `POST /crop`, `POST /edit`, `POST /forms/inspect`, `POST /fill-form`
- *Security*: `POST /protect`, `POST /unlock`, `POST /sign`, `POST /redact`, `POST /compare`
- *AI Intelligence*: `POST /ai/summarize`, `POST /ai/translate`, `POST /ai/markdown`, `GET /ai/history`, `GET /ai/jobs/:jobId`

### 6. AI Document Assistant (`/api/ai`)
- `POST /conversations` — Initialize a new document conversation session.
- `GET /conversations` — List active conversation threads.
- `GET /conversations/:id` — Retrieve full conversation message history.
- `POST /conversations/:id/messages` — Submit a question and receive a grounded RAG response.
- `POST /documents/:id/ingest` — Ingest document into vector chunks for Q&A.

### 7. Feature Recommendation Agent (`/api/assistant`)
- `POST /chat` — Submit a natural language problem statement and receive a recommended tool action card.
- `GET /features` — Retrieve the verified catalog of 33 platform tools.
- `GET /usage` — Check daily remaining quotas for messages, voice minutes, and workflows.
- `POST /feedback` — Submit rating and feedback on recommendation accuracy.

### 8. Payments & Billing (`/api/payments`)
- `POST /create-order` — Create a Razorpay order with server-validated pricing.
- `POST /verify` — Validate HMAC-SHA256 signature and upgrade subscription.
- `POST /webhook` — Receive asynchronous payment capture webhooks.
- `GET /history` — View transaction history and payment ledger.

### 9. Account, Teams & Signatures (`/api/profile`, `/api/teams`, `/api/signatures`, `/api/workflows`)
- Full CRUD for team workspaces, member role assignments, stored signature stamps, and automated document workflow pipelines.

---

## Subscription Plans & Entitlements

Configured subscription limits are defined on the backend (`backend/src/config/subscription-plans.ts`):

| Capability / Resource | Free Tier | Pro Monthly Tier | Pro Yearly Tier |
| :--- | :---: | :---: | :---: |
| **Pricing (INR)** | **₹0** | **₹49 / month** | **₹499 / year** *(~15% savings)* |
| **Storage Architecture** | **Local Vault Only** | **5 GB Cloud Vault** | **5 GB Cloud Vault** |
| **Device Storage Limit** | 100 MiB sandboxed | 5 GB S3 Cloud Sync | 5 GB S3 Cloud Sync |
| **AI Assistant Messages** | 20 messages / day | 200 messages / day | 200 messages / day |
| **Voice Query Input** | 5 minutes / day | 60 minutes / day | 60 minutes / day |
| **Feature Recommendations**| 20 requests / day | 200 requests / day | 200 requests / day |
| **AI Document Summaries** | 3 documents / day | 50 documents / day | 50 documents / day |
| **Multi-Step Workflows** | 2 executions / day | 30 executions / day | 30 executions / day |
| **Chat History Retention** | 7 Days | Unlimited | Unlimited |
| **Payment Verification** | None required | Razorpay HMAC Verified | Razorpay HMAC Verified |

> [!IMPORTANT]
> The Free tier operates independently without requiring payment credentials or an active internet connection for Local Vault operations. Pro tier features (Cloud Vault, S3 presigned URLs, priority AI processing) require an active subscription verified through Razorpay.

---

## Security Architecture

Vertex Docs Mobile is designed adhering to the **OWASP Mobile Application Security Verification Standard (MASVS v2.0)**:

1. **Cryptographic Signatures**: Razorpay payments are validated using HMAC-SHA256 signatures generated with the secret key (`crypto.createHmac('sha256', secret)`). No client-side payment success claims are trusted.
2. **Tenant Isolation**: Every database query on `documents`, `ai_conversations`, `document_chunks`, and `signatures` strictly enforces `WHERE user_id = :userId`. Cross-tenant data leakage is prevented at the ORM layer.
3. **Private S3 Buckets**: S3 storage buckets do not allow public read or list operations. Temporary access is granted exclusively through short-lived presigned download URLs.
4. **App Sandbox Storage**: Files saved in Local Vault are stored within the Android internal app storage directory (`/data/user/0/com.jmvertex.vertexdoxs/app_flutter`), inaccessible to other installed applications.
5. **Zero-Trust Microservice Boundary**: The Python FastAPI service rejects any request lacking the valid `X-Internal-Secret` header, preventing direct unauthorized queries.
6. **MIME & Extension Whitelisting**: Strict file verification prevents malicious executable uploads. Only approved extensions (`pdf`, `docx`, `xlsx`, `pptx`, `jpg`, `png`) are processed.

---

## Testing & Quality Assurance

The codebase contains 272 automated test suites across all layers:

### 1. Flutter Mobile Client (`mobile/`)
```powershell
cd mobile
flutter analyze
flutter test
```
- **Static Analysis**: 0 issues found (`flutter analyze`).
- **Test Results**: **223 tests passed** across 25 suites (100% pass rate).
- **Suites Cover**: UI navigation, PDF engines (Merge, Split, Compress, Organize), speech recognition, payment checkout, and AI chat interfaces.

### 2. Node.js Backend API (`backend/`)
```powershell
cd backend
npx prisma validate
npm run build
npm run test:payment
npm run test:assistant
```
- **Type Checking**: Clean TypeScript compilation (`tsc`) with 0 errors.
- **Payment Verification**: 9/9 unit tests passing (order creation, signature validation, tamper rejection).
- **Assistant Verification**: 13/13 unit tests passing (intent parsing, catalog verification, quota resets).

### 3. Python AI Microservice (`ai-service/`)
```powershell
cd ai-service
.\.venv\Scripts\python -m pytest tests/
```
- **Test Results**: **27 tests passed** (100% pass rate).
- **Suites Cover**: Layout-aware text extraction, semantic chunk boundary enforcement, cosine similarity calculations, and citation accuracy.

---

## Project Status & Roadmap

### Completed & Verified
- [x] Flutter Material 3 responsive UI with dark mode support.
- [x] Full catalog of 33 PDF tools implemented across client and backend.
- [x] Local Vault sandboxed document processing (100 MiB quota).
- [x] Cloud Vault architecture with Amazon S3 integration and local disk fallback.
- [x] Razorpay Test Mode checkout and HMAC-SHA256 signature verification.
- [x] Python FastAPI RAG microservice with page citations.
- [x] Local LLM integration with Ollama (`qwen2.5:1.5b`).
- [x] Speech-to-text voice recognition with quota tracking.
- [x] 272 automated unit, widget, and integration tests passing.

### In Progress & Manual Testing Required
- [ ] End-to-end physical device validation of camera document scanning on physical Android hardware.
- [ ] Multi-page OCR benchmark across low-resolution mobile photographs.
- [ ] Real-device testing of speech recognition across varying ambient noise environments.

### External Configuration Dependencies
- **Production Payment Activation**: Transition from Razorpay Test Mode to Live Mode credentials.
- **Production AI Hosting**: Deploying the Python microservice and Ollama cluster onto GPU-accelerated cloud infrastructure (e.g., AWS EC2, GCP, or Azure).
- **Play Store Deployment**: Finalizing app signing with upload keystores (`key.properties`) and completing Google Play Console review requirements.

---

## Contributors

- **Aswin** — *Lead Software Architect, Mobile Application Engineer & Full-Stack Developer* (Vertex Docs Mobile Team)

---

## License

**Proprietary** — All rights reserved.<br/>
Unauthorized copying, modification, distribution, or reproduction of this software, via any medium, is strictly prohibited without explicit written permission from the copyright holder.

---

*For detailed architectural reviews, security audits, and deployment guides, refer to the [docs/](docs/) directory.*
