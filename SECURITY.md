# Security Policy

## Reporting a Vulnerability

If you discover a security vulnerability in **JM Vertex Docs Mobile**, please do not open a public GitHub issue. Report it privately to the repository owner (`aswinmuthuiya111424205006`) with:

- A clear description of the vulnerability and affected component (`mobile/`, `backend/`, `web-admin/`, or `ai-service/`).
- Steps to reproduce or proof-of-concept details.
- Potential impact assessment.

## Security Controls in Place

- **Zero Secrets in Source Control**: `.env*`, `*.pem`, `*.key`, `*.jks`, `*.keystore`, `key.properties`, and database dumps are excluded via `.gitignore`.
- **Authentication & Sessions**: Short-lived JWT access tokens (`15m`), hashed revocable refresh tokens (`7d`), `bcryptjs` password hashing, and optional TOTP Multi-Factor Authentication (`TotpFactor`).
- **Tenant Isolation**: Document queries, S3 object keys (`documents/{userId}/{documentId}.{ext}`), and presigned download URLs enforce strict ownership and `DocumentPermission` checks.
- **WOPI / Office Sessions**: Temporary scoped WOPI access tokens with session expiration and revocation enforcement.
- **Payment Integrity**: Razorpay order verification and webhook signature validation using HMAC-SHA256.

For full implementation details, see [docs/SECURITY.md](docs/SECURITY.md).
