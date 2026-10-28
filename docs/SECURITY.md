# Vertex Docs Mobile — Security Policy & Guidelines

Security is foundational to Vertex Docs Mobile. The following controls and practices are strictly enforced:

---

## 1. Credential Management & Secret Rotation

- **Zero Secrets in Source Control**:
  - All `.env` files are excluded by `.gitignore`.
  - Only template files (`.env.example`) containing non-functional placeholders are committed.
- **Credential Rotation**:
  - Any credentials or connection strings exposed during local development or screenshots must be rotated immediately prior to production deployment.

---

## 2. Database Hardening

- **Dedicated Least-Privilege Role**:
  - The application communicates with PostgreSQL exclusively via `vertex_docs_app`.
  - Administrative accounts (`postgres`) are never used by runtime services.
- **ORM Parameterization**:
  - Prisma ORM is utilized for all database transactions, ensuring all query parameters are automatically sanitized and immune to SQL injection.

---

## 3. Storage & Document Privacy

- **Private File Storage**:
  - Raw files are stored outside the public HTTP root directory in private storage (`uploads/`).
  - No direct static file hosting is enabled.
- **Owner Verification**:
  - Document access is verified by comparing the authenticated token's `userId` with the record's `userId` before streaming binary content.

---

## 4. Authentication Security

- **Password Hashing**:
  - Passwords are encrypted using salted bcrypt hashes (`bcryptjs`).
- **Token Hardening**:
  - Short token lifetimes (15 minutes for access tokens).
  - Refresh tokens are hashed upon storage and can be revoked individually.
