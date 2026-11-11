# VERTEX DOCS MOBILE – API INTEGRATION REPORT

**End-to-End API Architecture, Client Interceptors, & Endpoint Specification**  
*Date: November 10, 2026*  
*Backend Engine: Node.js, Express, TypeScript, Prisma ORM, PostgreSQL*  
*Frontend Engine: Flutter, Dio, Http, Provider, Flutter Secure Storage*

---

## 1. Network Architecture Overview

Vertex Docs Mobile implements a dual-layer client architecture:
1. **`ApiClient` (`lib/core/network/api_client.dart`)**: Lightweight HTTP client used across baseline feature services, supporting JSON and Multipart forms.
2. **`DioClient` (`lib/core/network/dio_client.dart`)**: Modern production client equipped with:
   - Request and response interceptors.
   - Automatic 401 token refresh queue.
   - Send and receive progress streams for large document transfers.
   - Request cancellation support via `CancelToken`.
   - Offline pre-flight detection using `connectivity_plus`.

### 1.1 Base URL Configuration
- **LAN IPv4 Base**: `http://10.247.211.157:5000/api` (for local development and real-device testing on the local Wi-Fi network).
- **Android Emulator Base**: `http://10.0.2.2:5000/api` (for Android Virtual Devices).
- **Persistence**: Dynamically stored and updated via `PreferenceStorage.saveBaseUrl(url)`.

---

## 2. Authentication & Token Lifecycle

```mermaid
sequenceDiagram
    autonumber
    actor User as Mobile App
    participant Dio as DioClient Interceptor
    participant Backend as Node.js API Gateway
    participant Storage as FlutterSecureStorage

    User->>Backend: POST /api/auth/login (email, password)
    Backend-->>User: 200 OK (accessToken, refreshToken, user)
    User->>Storage: Persist JWT tokens securely
    
    User->>Dio: Request protected resource
    Dio->>Storage: Read accessToken
    Dio->>Backend: Request with Bearer Token
    
    alt Token Valid
        Backend-->>User: 200 OK with payload
    else Token Expired (HTTP 401)
        Backend-->>Dio: 401 Unauthorized
        Note over Dio: Interceptor catches 401 & pauses queue
        Dio->>Storage: Read refreshToken
        Dio->>Backend: POST /api/auth/refresh (refreshToken)
        Backend-->>Dio: 200 OK (new accessToken)
        Dio->>Storage: Store new accessToken
        Dio->>Backend: Retry original queued request
        Backend-->>User: 200 OK with requested payload
    end
```

### 2.1 Refresh Queue Implementation
When multiple asynchronous API requests hit the server simultaneously with an expired token, `DioClient` enqueues pending requests into a `Completer` buffer, triggers a single refresh request, and replays all queued calls once the new token is acquired.

---

## 3. Verified Endpoint Specifications

### 3.1 Authentication & Profile
| Endpoint | Method | Auth Required | Description |
| :--- | :---: | :---: | :--- |
| `/api/auth/register` | `POST` | No | Creates new account, initializes 100 MiB free quota |
| `/api/auth/login` | `POST` | No | Authenticates user; returns Access & Refresh tokens |
| `/api/auth/refresh` | `POST` | No | Re-issues active Access token using stored Refresh token |
| `/api/auth/logout` | `POST` | Yes | Revokes active session tokens from Redis / database |
| `/api/profile` | `GET` | Yes | Retrieves profile, quota usage, subscription status |
| `/api/profile/change-password` | `POST` | Yes | Updates user password with old-password verification |
| `/api/profile/sessions` | `GET` | Yes | Lists active device sessions with IP and user agent |

### 3.2 Document Storage & Vault
| Endpoint | Method | Auth Required | Description |
| :--- | :---: | :---: | :--- |
| `/api/documents` | `GET` | Yes | Lists user's cloud vault documents with metadata |
| `/api/documents/upload-ticket`| `POST` | Yes | Direct-upload presigned ticket verifying quota limits |
| `/api/documents/confirm-upload`| `POST` | Yes | Confirms upload completion and registers document |
| `/api/documents/upload` | `POST` | Yes | Multipart upload fallback with live progress tracking |
| `/api/documents/:id/download` | `GET` | Yes | Binary stream download with Content-Length header |
| `/api/documents/:id` | `DELETE`| Yes | Permanently removes cloud document and frees quota |

### 3.3 Payments & Freemium Subscriptions
| Endpoint | Method | Auth Required | Description |
| :--- | :---: | :---: | :--- |
| `/api/payments/plans` | `GET` | No | Public catalog of available Free and Pro subscription plans |
| `/api/payments/create-order` | `POST` | Yes | Server-side Razorpay order creation (enforces ₹499 pricing) |
| `/api/payments/verify` | `POST` | Yes | Cryptographic HMAC SHA-256 signature verification |
| `/api/payments/verify-store-purchase` | `POST` | Yes | Validates Google Play & App Store purchase receipt tokens |
| `/api/payments/history` | `GET` | Yes | Chronological list of user transactions & invoices |

---

## 4. Error Handling & Resilience Matrix

| Error Scenario | HTTP Code | Client Action | User Experience |
| :--- | :---: | :--- | :--- |
| **No Network** | 0 / Socket | Intercepted by `connectivity_plus` check | "No internet connection. Please check Wi-Fi / cellular." |
| **Expired Access Token** | 401 | Auto-refresh via `/api/auth/refresh` | Transparent retry; zero user disruption |
| **Invalid Refresh Token** | 401 / 403 | Clear `TokenStorage` and navigate to login | "Session expired. Please log in again." |
| **Cloud Quota Exceeded** | 413 | Throws typed `StorageQuotaExceededException` | "Insufficient Cloud Quota. Upgrade to Pro or use Local Storage." |
| **Server Timeout** | 408 / 504 | Triggers exponential retry or CancelToken | "Request timed out. Please try again." |
| **Invalid Signature** | 400 | Throws `PaymentVerificationException` | "Payment verification failed. Please contact support." |
