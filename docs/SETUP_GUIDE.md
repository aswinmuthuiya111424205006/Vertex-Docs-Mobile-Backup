# JM Vertex Docs Mobile — Local Development Setup Guide

This guide walks you through setting up and running the complete JM Vertex Docs monorepo: the Flutter mobile app, the Node.js/TypeScript backend, PostgreSQL 18, AWS S3 storage, and local Ollama AI services.

---

## Prerequisites

| Requirement | Minimum Version | Tested Version | Notes |
| :--- | :--- | :--- | :--- |
| **Operating System** | Windows 10/11 / macOS / Linux | Windows 11 64-bit | |
| **Flutter SDK** | 3.47.0+ | 3.47.8 | Channel stable |
| **Dart SDK** | 3.13.0+ | 3.13.3 | Included with Flutter |
| **Node.js** | 20.x+ LTS | 24.16.0 LTS | npm 11.13.0 |
| **PostgreSQL** | 16.x - 18.x | 18.0 | Local or Neon serverless |
| **JDK (Java)** | JDK 17 or 21 | Android Studio JBR 21 | Mandatory for Gradle toolchain |
| **Ollama** | 0.3.0+ | 0.5.0+ | For local AI inference |

---

## 1. Database Setup (PostgreSQL 18)

1. Open `psql` or pgAdmin and run:
   ```sql
   CREATE DATABASE vertex_docs_db;
   CREATE USER vertex_docs_app WITH ENCRYPTED PASSWORD 'YOUR_STRONG_PASSWORD';
   GRANT ALL PRIVILEGES ON DATABASE vertex_docs_db TO vertex_docs_app;

   \c vertex_docs_db
   GRANT ALL ON SCHEMA public TO vertex_docs_app;
   ```

2. If using Neon or Render PostgreSQL, obtain your direct connection string:
   `postgresql://user:password@ep-sample.ap-south-1.aws.neon.tech/vertex_docs_db?sslmode=require`

---

## 2. Backend Setup (`backend/`)

1. Change directory to the backend workspace:
   ```bash
   cd backend
   ```

2. Install dependencies:
   ```bash
   npm install
   ```

3. Create the local `.env` file from `.env.example`:
   ```bash
   cp .env.example .env
   ```

4. Populate `.env` with your local values:
   ```env
   NODE_ENV=development
   PORT=5000
   DATABASE_URL="postgresql://vertex_docs_app:YOUR_STRONG_PASSWORD@localhost:5432/vertex_docs_db?schema=public"

   JWT_SECRET="generate-a-secure-random-64-char-string"
   JWT_EXPIRES_IN="15m"
   JWT_REFRESH_SECRET="generate-another-secure-random-64-char-string"
   JWT_REFRESH_EXPIRES_IN="7d"

   # Storage Configuration (AWS S3)
   STORAGE_PROVIDER=s3
   AWS_REGION=ap-south-1
   AWS_S3_BUCKET=vertex-docs-storage-mumbai
   AWS_ACCESS_KEY_ID=YOUR_AWS_ACCESS_KEY_ID
   AWS_SECRET_ACCESS_KEY=YOUR_AWS_SECRET_ACCESS_KEY

   # AI / Ollama Service
   OLLAMA_BASE_URL=http://localhost:11434
   OLLAMA_MODEL=qwen2.5:1.5b
   ```

5. Push Prisma schema to database and generate client:
   ```bash
   npx prisma generate
   npx prisma db push
   ```

6. Verify database and S3 connectivity:
   ```bash
   npm run verify-db
   npm run test:s3
   ```

7. Start the backend in development mode:
   ```bash
   npm run dev
   ```
   Verify health: [http://localhost:5000/api/health](http://localhost:5000/api/health)

---

## 3. Flutter Mobile App Setup (`mobile/`)

### Important: Android Studio JBR Java Setup
To prevent Gradle compilation failures with `:connectivity_plus:compileDebugJavaWithJavac` (`jlink.exe does not exist`), ensure `mobile/android/gradle.properties` specifies a complete JDK containing `bin/jlink.exe` (such as the bundled Android Studio JBR):

```properties
org.gradle.java.installations.auto-detect=false
org.gradle.java.home=C:/Program Files/Android/Android Studio/jbr
```

### Steps:
1. Change directory to `mobile/`:
   ```bash
   cd ../mobile
   ```

2. Install Flutter packages:
   ```bash
   flutter pub get
   ```

3. Run static analysis:
   ```bash
   flutter analyze
   ```

4. Run unit and widget tests:
   ```bash
   flutter test test/ai_agent_theme_and_screens_test.dart test/ai_agent_multi_step_automation_test.dart test/flutter_ollama_integration_test.dart test/vertex_ai_dashboard_test.dart test/ai_chat_screen_test.dart
   ```

5. Build debug APK:
   ```bash
   flutter build apk --debug
   ```
   The generated APK will be at: `mobile/build/app/outputs/flutter-apk/app-debug.apk`.

---

## 4. Local Ollama AI Setup

1. Install Ollama from [https://ollama.ai](https://ollama.ai).
2. Start the Ollama daemon:
   ```bash
   ollama serve
   ```
3. Pull the Qwen model:
   ```bash
   ollama pull qwen2.5:1.5b
   ```
4. Verify by running a quick prompt:
   ```bash
   ollama run qwen2.5:1.5b "Hello, Vertex Docs!"
   ```
