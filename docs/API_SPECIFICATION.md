# JM Vertex Docs Mobile — REST API Specification

**Base Production URL**: `https://vertex-docs-mobile-app-development.onrender.com/api`  
**Base Local Development URL**: `http://localhost:5000/api`

All authenticated endpoints require an HTTP `Authorization` header formatted as:  
`Authorization: Bearer <access_token>`

---

## 1. System & Health

### `GET /health`
Returns API uptime, current environment, and database connectivity.
- **Authentication**: None
- **Response `200 OK`**:
```json
{
  "status": "healthy",
  "service": "vertex-docs-backend",
  "timestamp": "2026-11-25T14:10:00.000Z",
  "uptimeSeconds": 1420,
  "database": "connected"
}
```

---

## 2. Authentication

### `POST /auth/register`
Creates a new account and returns initial tokens.
- **Request Body**:
```json
{
  "email": "user@example.com",
  "password": "StrongPassword123!",
  "fullName": "Jane Doe"
}
```
- **Response `201 Created`**:
```json
{
  "success": true,
  "accessToken": "eyJhbGciOi...",
  "refreshToken": "d0f98a2...",
  "user": {
    "id": "uuid-v4",
    "email": "user@example.com",
    "fullName": "Jane Doe",
    "role": "USER",
    "createdAt": "2026-11-25T10:00:00.000Z"
  }
}
```

### `POST /auth/login`
Authenticates existing user with email and password.
- **Request Body**:
```json
{
  "email": "user@example.com",
  "password": "StrongPassword123!"
}
```
- **Response `200 OK`**: Same schema as register response.

### `POST /auth/refresh`
Rotates the refresh token and issues a fresh 15-minute access token.
- **Request Body**:
```json
{
  "refreshToken": "d0f98a2..."
}
```
- **Response `200 OK`**:
```json
{
  "success": true,
  "accessToken": "eyJhbGciOi...",
  "refreshToken": "new-refresh-token..."
}
```

### `POST /auth/logout`
Revokes the provided refresh token in PostgreSQL.
- **Authentication**: Bearer Token
- **Request Body**: `{ "refreshToken": "d0f98a2..." }`
- **Response `200 OK`**: `{ "success": true, "message": "Logged out successfully" }`

---

## 3. Document Management & Private S3 Storage

### `GET /documents`
Lists documents belonging to the authenticated user with pagination and sorting.
- **Authentication**: Bearer Token
- **Query Parameters**:
  - `page` (default: 1)
  - `limit` (default: 20)
  - `search` (optional search query for filename)
- **Response `200 OK`**:
```json
{
  "success": true,
  "documents": [
    {
      "id": "doc-uuid-1",
      "name": "Project_Proposal.pdf",
      "mimeType": "application/pdf",
      "size": 245120,
      "storageProvider": "s3",
      "s3Key": "documents/user-uuid/doc-uuid-1.pdf",
      "createdAt": "2026-11-25T11:00:00.000Z",
      "updatedAt": "2026-11-25T11:00:00.000Z"
    }
  ],
  "total": 1,
  "page": 1,
  "totalPages": 1
}
```

### `POST /documents/upload`
Uploads a document to private S3 storage (or local vault fallback) and registers metadata.
- **Authentication**: Bearer Token
- **Content-Type**: `multipart/form-data`
- **Form Fields**:
  - `file`: Binary file stream
  - `name`: (Optional) Custom document display name
- **Response `201 Created`**:
```json
{
  "success": true,
  "document": {
    "id": "doc-uuid-1",
    "name": "Project_Proposal.pdf",
    "mimeType": "application/pdf",
    "size": 245120,
    "storageProvider": "s3",
    "s3Key": "documents/user-uuid/doc-uuid-1.pdf",
    "createdAt": "2026-11-25T11:00:00.000Z"
  }
}
```

### `GET /documents/:id/download`
Generates a short-lived presigned AWS S3 download URL (or streams the local file).
- **Authentication**: Bearer Token
- **Response `200 OK`**:
```json
{
  "success": true,
  "downloadUrl": "https://vertex-docs-storage-mumbai.s3.ap-south-1.amazonaws.com/documents/user-uuid/doc-uuid-1.pdf?X-Amz-Algorithm=AWS4-HMAC-SHA256&...",
  "expiresInSeconds": 900
}
```

### `DELETE /documents/:id`
Permanently deletes the document from S3 storage and removes metadata from PostgreSQL.
- **Authentication**: Bearer Token
- **Response `200 OK`**:
```json
{
  "success": true,
  "message": "Document deleted successfully"
}
```

---

## 4. AI Assistant & Ollama Endpoints

### `POST /ai/chat`
Sends a prompt with document context and tool state to the AI assistant.
- **Authentication**: Bearer Token
- **Request Body**:
```json
{
  "prompt": "Summarize the key deliverables from the uploaded contract",
  "documentId": "doc-uuid-1",
  "stream": false,
  "model": "qwen2.5:1.5b"
}
```
- **Response `200 OK`**:
```json
{
  "success": true,
  "response": "Here is a summary of the key deliverables:\n1. Mobile application release by Q4...",
  "model": "qwen2.5:1.5b",
  "tokensUsed": 245
}
```

### `GET /ai/status`
Checks availability and latency of Ollama and fallback AI services.
- **Authentication**: Optional
- **Response `200 OK`**:
```json
{
  "status": "ready",
  "primary": "ollama",
  "model": "qwen2.5:1.5b",
  "fallbackAvailable": true
}
```

---

## 5. Subscription & Payment Endpoints (Razorpay)

### `POST /payments/razorpay/create-order`
Creates a Razorpay payment order for Pro subscription.
- **Authentication**: Bearer Token
- **Request Body**:
```json
{
  "planId": "pro_monthly",
  "amount": 4900,
  "currency": "INR"
}
```
- **Response `200 OK`**:
```json
{
  "success": true,
  "orderId": "order_Hk819zKq123",
  "amount": 4900,
  "currency": "INR",
  "keyId": "rzp_test_sampleKey"
}
```

### `POST /payments/razorpay/verify`
Verifies Razorpay HMAC-SHA256 signature and upgrades user account to Pro.
- **Authentication**: Bearer Token
- **Request Body**:
```json
{
  "razorpayOrderId": "order_Hk819zKq123",
  "razorpayPaymentId": "pay_Hk821sLp456",
  "razorpaySignature": "9a3f..."
}
```
- **Response `200 OK`**:
```json
{
  "success": true,
  "message": "Payment verified. Subscription active.",
  "tier": "PRO"
}
```
