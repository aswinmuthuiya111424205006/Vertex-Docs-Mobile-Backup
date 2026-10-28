# Vertex Docs Mobile — REST API Specification

Base URL: `http://localhost:5000/api`

---

## 1. System Health

### `GET /health`
Probes API server uptime and PostgreSQL 18 connection status.

**Response `200 OK`**:
```json
{
  "status": "healthy",
  "service": "vertex-docs-backend",
  "timestamp": "2026-10-28T17:15:00.000Z",
  "uptimeSeconds": 142,
  "database": "connected"
}
```

---

## 2. Authentication (Planned Endpoints)

### `POST /auth/register`
Creates a new user account.
- **Request Body**:
  ```json
  {
    "email": "user@example.com",
    "password": "StrongPassword123!",
    "fullName": "Jane Doe"
  }
  ```

### `POST /auth/login`
Authenticates user and issues access and refresh tokens.
- **Response `200 OK`**:
  ```json
  {
    "accessToken": "eyJhbGciOi...",
    "refreshToken": "eyJhbGciOi...",
    "user": {
      "id": "uuid-v4",
      "email": "user@example.com",
      "fullName": "Jane Doe"
    }
  }
  ```

### `POST /auth/refresh`
Rotates refresh tokens and issues a new access token.

---

## 3. Document Management (Planned Endpoints)

All document endpoints require `Authorization: Bearer <access_token>`.

### `GET /documents`
List documents belonging to the authenticated user.

### `POST /documents/upload`
Upload a document (multipart/form-data).
- Saves metadata to PostgreSQL and raw file to private storage.

### `GET /documents/:id/download`
Downloads the requested document after verifying the authenticated user is the owner.

### `DELETE /documents/:id`
Deletes document metadata and removes the underlying file from private storage.
