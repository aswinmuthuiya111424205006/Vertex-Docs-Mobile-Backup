# Vertex Docs Mobile — System Architecture

Vertex Docs Mobile is a secure, cross-platform document-management application designed for mobile clients with a dedicated, hardened Node.js/TypeScript backend and a PostgreSQL 18 persistence layer.

## Architecture Diagram

```
+-------------------------------------------------------------+
|               Flutter Mobile Client (vertexdoxs)            |
|       - Material UI, PDF/Doc Viewers, Secure Storage         |
+------------------------------+------------------------------+
                               |
                        HTTPS / JSON REST
                               |
+------------------------------v------------------------------+
|                     Node.js / Express API                   |
|                     (vertex-docs-backend)                   |
|  +--------------------+  +--------------------+  +--------+ |
|  |  Security Helmet   |  |   CORS Middleware  |  | Health | |
|  +--------------------+  +--------------------+  +--------+ |
|  +--------------------+  +--------------------+  +--------+ |
|  | JWT Authentication |  | Ownership Enforcer |  | Zod    | |
|  +--------------------+  +--------------------+  +--------+ |
+------------------------------+------------------------------+
                               |
             +-----------------+-----------------+
             |                                   |
             v                                   v
+----------------------------+     +--------------------------+
|  PostgreSQL 18 Database    |     |  Private File Storage    |
|  - Users                   |     |  - Local / Cloud Store   |
|  - Documents (Metadata)    |     |  - Strict Non-Public     |
|  - Refresh Tokens          |     |  - Obfuscated File Names |
+----------------------------+     +--------------------------+
```

## Security & Isolation Principles

1. **Principle of Least Privilege**:
   - The application connects using a dedicated non-superuser role (`vertex_docs_app`).
   - Superuser accounts (`postgres`) are strictly restricted from normal application workloads.

2. **Per-User Document Ownership**:
   - Every document record in PostgreSQL contains a mandatory `userId` foreign key.
   - All document operations (list, view, download, update, delete) enforce ownership checks using the authenticated user's token identity, preventing IDOR (Insecure Direct Object Reference) vulnerabilities.

3. **Separation of Metadata and Binary Content**:
   - PostgreSQL stores document metadata (file name, original name, MIME type, size in bytes, timestamps, owner UUID).
   - Raw document files are kept in private server-side storage and streamed securely through authenticated endpoints. Document files are never placed in public web root folders.

4. **Authentication & Token Rotation**:
   - Access tokens: Short-lived (15 minutes).
   - Refresh tokens: Long-lived (7 days), stored hashed in PostgreSQL with revocation capabilities (`revoked` flag).
