# Vertex Docs Mobile — Local Development Setup Guide

This guide walks you through setting up both the Flutter mobile application and the Node.js backend.

---

## Prerequisites

- **Operating System**: Windows 11 / macOS / Linux
- **Flutter**: 3.47.8 or later
- **Node.js**: v20+ (developed with v24.16.0, npm 11.13.0)
- **PostgreSQL**: Version 18.x
- **Android Studio** with Android SDK and Flutter/Dart plugins

---

## 1. Database Configuration (PostgreSQL 18)

1. Open your PostgreSQL administration tool (`psql` or pgAdmin).
2. Create the application database and dedicated non-admin role:

```sql
CREATE DATABASE vertex_docs_db;

CREATE USER vertex_docs_app WITH ENCRYPTED PASSWORD 'YOUR_STRONG_PASSWORD';
GRANT ALL PRIVILEGES ON DATABASE vertex_docs_db TO vertex_docs_app;

-- Grant schema privileges in vertex_docs_db
\c vertex_docs_db
GRANT ALL ON SCHEMA public TO vertex_docs_app;
```

---

## 2. Backend Setup (`backend/`)

1. Navigate to the backend directory:
   ```bash
   cd backend
   ```
2. Install dependencies:
   ```bash
   npm install
   ```
3. Configure environment variables:
   - Copy `.env.example` to `.env`:
     ```powershell
     Copy-Item .env.example .env
     ```
   - Update `DATABASE_URL` with your local password:
     ```env
     DATABASE_URL="postgresql://vertex_docs_app:YOUR_STRONG_PASSWORD@localhost:5432/vertex_docs_db?schema=public"
     ```
4. Verify the database connection:
   ```bash
   npm run verify-db
   ```
5. Run database migrations:
   ```bash
   npx prisma migrate dev --name init
   ```
6. Start the development server:
   ```bash
   npm run dev
   ```
   - Health Check: `http://localhost:5000/api/health`

---

## 3. Mobile Setup (`mobile/`)

1. Navigate to the mobile directory:
   ```bash
   cd mobile
   ```
2. Fetch dependencies:
   ```bash
   flutter pub get
   ```
3. Run static analysis:
   ```bash
   flutter analyze
   ```
4. Launch on an Android Emulator or connected device:
   ```bash
   flutter run
   ```
