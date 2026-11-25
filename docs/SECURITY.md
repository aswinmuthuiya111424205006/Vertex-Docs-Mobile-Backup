# JM Vertex Docs Mobile — Security Policy & Controls

Security, privacy, and data isolation are core principles of the JM Vertex Docs Mobile architecture. This policy details our threat models, defensive implementations, credential safeguards, and continuous auditing controls.

---

## 1. Zero Secrets in Source Control & Sanitization Policy

- **Environment File Isolation**:
  - All `.env`, `.env.local`, `.env.production`, and credential dumps (`*.dump`, `*.db`) are strictly excluded by `.gitignore`.
  - Only template files (`.env.example`) containing non-sensitive, dummy placeholder variables are committed.
- **Automated Pre-Commit Checks**:
  - Repository audits inspect committed blobs for credential patterns, AWS access keys (`AKIA[0-9A-Z]{16}`), and private keys (`BEGIN PRIVATE KEY`).
- **Secret Rotation Standard**:
  - Any access key or token exposed in development logs, commits, or screenshots must be revoked and rotated immediately in the AWS IAM or service console.
  - *Notice*: The historical development key `AKIATQ4X7OVMBQ2HLA6B` previously found in repository draft files has been scrubbed from git tracking and must be rotated in the AWS IAM console.

---

## 2. AWS S3 Storage Security Controls

- **Region**: `ap-south-1` (Mumbai, India).
- **Public Access Block**:
  - All four AWS S3 Public Access Block settings are enabled:
    - `BlockPublicAcls: true`
    - `IgnorePublicAcls: true`
    - `BlockPublicPolicy: true`
    - `RestrictPublicBuckets: true`
- **Short-Lived Presigned URLs**:
  - Documents stored in S3 are never served via public static URLs.
  - Access is provided strictly via AWS Signature Version 4 time-bound presigned URLs (maximum 15 minutes TTL) generated only after verifying user identity and document ownership.
- **Per-User Prefix Isolation**:
  - S3 object keys follow a deterministic tenant-isolated path: `documents/{userId}/{documentId}.{ext}`.
  - S3 delete and read operations verify that the authenticated user matches the object prefix.

---

## 3. Database & Application Layer Hardening

- **Dedicated Least-Privilege Role**:
  - Application connections to PostgreSQL use a dedicated non-superuser role (`vertex_docs_app`).
  - Administrative accounts (`postgres`) are forbidden in production and runtime services.
- **Prisma Parameterized Queries**:
  - All database queries are executed via Prisma ORM 6.4+, preventing SQL injection attacks.
- **Strict Insecure Direct Object Reference (IDOR) Prevention**:
  - Every document query includes an explicit composite filter:
    ```typescript
    const doc = await prisma.document.findFirst({
      where: {
        id: documentId,
        userId: req.user.id
      }
    });
    if (!doc) throw new AppError('Document not found or access denied', 404);
    ```
- **Password & Token Security**:
  - Passwords are salted and hashed using `bcryptjs` with 12 rounds.
  - Access tokens expire after 15 minutes.
  - Refresh tokens are hashed before storage in PostgreSQL and can be revoked individually.

---

## 4. Mobile Client Security (Flutter)

- **Secure Key Storage**:
  - Tokens and sensitive session state are stored using `flutter_secure_storage` (Android Keystore / iOS Keychain).
- **Network Security**:
  - TLS 1.3 enforced on all REST API and WebSocket communication.
  - Cleartext HTTP traffic is disabled in production release builds via Android Network Security Config.
- **ProGuard / R8 Obfuscation**:
  - Production APK/AAB release builds utilize R8 code shrinking, optimization, and obfuscation.
