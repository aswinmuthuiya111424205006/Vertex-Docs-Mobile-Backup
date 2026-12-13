# JM Vertex Docs — Phase 7A: Login & App Performance Analysis

**Date:** 2026-12-12  
**Scope:** Read-only technical analysis of login performance, mobile application startup, backend response times, database performance, Flutter runtime performance, and local baseline measurements.  
**Status:** Analysis complete — no source files, dependencies, schemas, or configurations modified.

---

## 1. Executive Summary

Across the JM Vertex Docs Flutter mobile app (`mobile/`) and Node.js/Prisma backend (`backend/`), login and startup latency are driven by **compound sequential initialization on the client**, **unnecessary startup request bursts**, **repeated per-request database lookups on the server**, and **unoptimized aggregation/compression patterns**:

1. **Mobile Startup (`mobile/lib/main.dart`, `splash_screen.dart`):**
   - `main()` awaits 4 plugin/storage calls **sequentially** before calling `runApp()`, delaying the first Flutter frame.
   - `SplashScreen` enforces a hardcoded minimum `350 ms` delay (`Future.delayed(const Duration(milliseconds: 350))`) even when the cached session is already ready.
   - `app.dart` eagerly instantiates 9 `ChangeNotifierProvider`s at root startup.
2. **Warm & Cold Login Flow (`auth_provider.dart`, `login_screen.dart`, `document_provider.dart`, `dashboard_screen.dart`):**
   - Warm startup (`initializeAuth()`) fires `POST /auth/heartbeat` and `GET /auth/me` immediately, followed by `DocumentProvider.setUserId()` -> `loadDocuments()` -> `DocumentApiService.getStorageUsage()` (and `fetchUserDocuments()` for paid accounts), plus `DashboardScreen` calling `refreshStorageMetrics()` and `_syncSearchIndex()`.
   - `LoginScreen` fires `docProvider.setUserId(user.id)` unawaited before navigating to `/dashboard`, where `DashboardScreen.initState` also checks `currentUserId != user.id` and triggers storage metrics.
3. **Backend Authentication & Hot Paths (`auth.middleware.ts`, `password.ts`, `profile.service.ts`, `admin.service.ts`, `app.ts`):**
   - `authenticateToken` executes `prisma.user.findUnique(...)` on **every** authenticated request (~`6.97 ms` locally, higher over network/pooled DB), including `/auth/me`, `/auth/heartbeat`, `/documents`, and `/admin/*`.
   - `password.ts` uses pure-JavaScript `bcryptjs` (`SALT_ROUNDS = 10`), taking `123.86 ms` per `verifyPassword` and `142.79 ms` per `hashPassword` on the Node.js event loop (`login1Ms = 366.59 ms`, `login2Ms = 173.70 ms` locally).
   - `ProfileService.getProfile()` (`/api/auth/me`) re-fetches the user row already queried by `authenticateToken` and runs 4 `count()` queries (`24.08 ms` first call, `14.72 ms` warm).
   - `AdminService.getDashboardOverview()` fires **24 concurrent Prisma queries** in a single `Promise.all(...)` (`423.43 ms` even on a small local DB) and fetches raw rows (`usersInRange`, `paymentsInRange`, `docOpsInRange`, `aiMessagesInRange`) into Node memory instead of SQL aggregation.
   - `app.ts` has **no HTTP response compression (`compression()`)** middleware for JSON list/dashboard payloads.

---

## 2. Current Login & Startup Architecture

### 2.1 Mobile Cold Start & Session Restoration
1. `mobile/lib/main.dart` (`main()`):
   - Calls `WidgetsFlutterBinding.ensureInitialized()`.
   - Sequentially `await`s:
     1. `ExternalPdfIntentService.instance.initialize()`
     2. `NotificationService.initialize()`
     3. `PreferenceStorage.enforceLightModeMigration()`
     4. `PreferenceStorage.getLanguageCode()`
   - Calls `runApp(VertexDocsApp(...))`.
2. `mobile/lib/app.dart` (`VertexDocsApp`):
   - Wraps the app in a root `MultiProvider` with 9 `ChangeNotifierProvider`s (`LocaleProvider`, `ThemeProvider`, `AuthProvider`, `DocumentProvider`, `SearchProvider`, `AdminProvider`, `SettingsProvider`, `NotificationProvider`, `AiChatProvider`).
   - Renders `MaterialApp` starting at `SplashScreen`.
3. `mobile/lib/features/splash/screens/splash_screen.dart`:
   - `initState` schedules `_checkAuthAndNavigate()`, which enforces a `350 ms` minimum timer (`minDelay`), awaits `authProvider.initializeAuth()`, optionally awaits `BiometricService.isBiometricLockEnabled()` + `BiometricService.authenticate()`, calls `unawaited(docProvider.setUserId(user.id))`, navigates via `Navigator.pushReplacementNamed` to `/admin` or `/dashboard`, and calls `ExternalPdfIntentService.instance.markNavigationReady()`.

### 2.2 Mobile Login Flow (`login_screen.dart` -> `auth_provider.dart` -> `auth_api_service.dart`)
1. `LoginScreen._handleLogin()` starts a `Timer(Duration(seconds: 3))` to show a Render cold-start wakeup banner (`_showWakeupMessage`).
2. `AuthProvider.login()` calls `AuthApiService.login()` -> `ApiClient.post('/auth/login', requiresAuth: false, timeout: 30s)`.
3. `AuthApiService.login()` awaits `TokenStorage.saveTokens(...)` (2 parallel secure-storage writes).
4. `AuthProvider.login()` awaits `PreferenceStorage.saveUserCache(user)`, starts the 45-second presence heartbeat (`_startHeartbeat(sendImmediately: false)`), and returns `true`.
5. `LoginScreen` calls `docProvider.updateSubscriptionStatus(...)`, `unawaited(docProvider.setUserId(user.id))`, and navigates to `/admin` or `/dashboard`.

### 2.3 Backend Login & Authenticated Request Flow
1. `app.ts` runs `helmet()`, `timeoutMiddleware` (60s standard / 90s office-to-pdf), `globalApiLimiter`, `cors()`, request logger + `adminEventsBus.emitDomainEvent`, and `express.json({ limit: '10mb' })`.
2. `AuthService.login()` queries `prisma.user.findUnique({ where: { email } })`, runs `verifyPassword()` (`bcryptjs`, 10 rounds), signs a JWT access token, and runs `Promise.all(postLoginWrites)` (creating `refreshToken`, updating `user.lastLoginAt`, recording `AdminAuditService.recordLoginAttempt`, calling `PresenceService.recordHeartbeat(user.id, { skipSessionTouch: true })`, and optional admin audit log).
3. Subsequent authenticated requests pass through `authenticateToken` (`auth.middleware.ts`), which verifies the JWT and runs `prisma.user.findUnique(...)` before reaching route handlers.

---

## 3. Login Performance Bottlenecks

| # | Location | Bottleneck | Impact |
|---|---|---|---|
| L1 | `backend/src/utils/password.ts:1-17` | Pure-JS `bcryptjs` (`SALT_ROUNDS = 10`) executes on the single-threaded Node.js event loop (`123.86 ms` verify / `142.79 ms` hash measured locally). | Blocks the event loop during concurrent logins and adds ~124 ms CPU floor to every login. |
| L2 | `mobile/lib/features/auth/providers/auth_provider.dart:96-107` | Warm session restore (`initializeAuth()`) immediately triggers **both** `POST /auth/heartbeat` and `GET /auth/me`, while `SplashScreen`/`DashboardScreen` simultaneously trigger `DocumentProvider.loadDocuments()` -> `GET /api/documents/usage` (+ `GET /api/documents` for paid users). | 3–4 concurrent authenticated requests at startup/login, each hitting `authenticateToken` DB lookup + Render cold-start contention. |
| L3 | `backend/src/services/profile.service.ts:84-118` | `GET /api/auth/me` executes `prisma.user.findUnique` (duplicating `auth.middleware.ts`'s lookup) plus 4 separate `count()` queries (`document`, `teamMember`, `signature`, `workflow`). | Adds 5 extra DB queries (`14.7–24.1 ms` locally) on every `/auth/me` verification. |
| L4 | `mobile/lib/core/network/api_client.dart:19-21, 600+` | `loginTimeout = 30s`; idempotent retries (`400ms`, `800ms`) apply to 502/503/504 GETs; `LoginScreen` shows wakeup banner only after `3s`. | On Render cold starts, sequential `/auth/me` or retryable calls compound wait times when backend is waking up. |
| L5 | `mobile/lib/features/auth/providers/auth_provider.dart:90-115` | If `TokenStorage.hasAccessToken()` is true **without** `PreferenceStorage.getUserCache()`, `initializeAuth()` blocks up to `3s` on `AuthApiService.getMe()` before leaving splash. | Delays navigation on first launch after cache clear or token-only restore. |

*Note:* `AuthService.login()` (`backend/src/services/auth.service.ts:329-373`) already parallelizes `postLoginWrites` with `Promise.all`, which is good.

---

## 4. Mobile Application Startup Bottlenecks

| # | Location | Bottleneck | Impact |
|---|---|---|---|
| S1 | `mobile/lib/main.dart:14-29` | 4 sequential `await` calls (`ExternalPdfIntentService.initialize()`, `NotificationService.initialize()`, `PreferenceStorage.enforceLightModeMigration()`, `PreferenceStorage.getLanguageCode()`) before `runApp()`. | Delays first rendered frame by the sum of platform-channel + SharedPreferences latencies. `enforceLightModeMigration` and `getLanguageCode` are independent and can run concurrently (`Future.wait`), and `NotificationService.initialize()` can be deferred post-first-frame if no notification launch payload is pending. |
| S2 | `mobile/lib/features/splash/screens/splash_screen.dart:61-65` | Hardcoded minimum `350 ms` splash wait (`Future.delayed(const Duration(milliseconds: 350))`) even when `initializeAuth()` completes from local cache in <50 ms. | Unconditional 350 ms UX tax on every warm/cached cold start. |
| S3 | `mobile/lib/app.dart:48-84` | Root `MultiProvider` eagerly creates all 9 `ChangeNotifierProvider`s (including `AdminProvider`, `AiChatProvider`, `NotificationProvider`, `SearchProvider`) before login/dashboard. | Unnecessary startup allocations and initializers for providers unused on the initial screen. |
| S4 | `mobile/lib/features/documents/providers/document_provider.dart:335-384` | `loadDocuments()` calls `PreferenceStorage.getLocalDrafts`, `getLocalUploadedDocs`, synchronous `File(doc.storagePath!).existsSync()` in a loop, `LocalStorageService.syncVaultWithDisk()`, and `refreshStorageMetrics()` before clearing `_isLoading`. | Synchronous `existsSync()` per document and full disk directory reconciliation run on the UI isolate before dashboard document readiness. |
| S5 | `mobile/lib/features/dashboard/screens/dashboard_screen.dart:80-115` | Post-frame callback checks `docProvider.currentUserId != user.id` and triggers `_syncSearchIndex()` hashing the top 20 documents. | Extra post-frame work immediately after landing on Dashboard. |

---

## 5. Backend & Database Performance Bottlenecks

| # | Location | Bottleneck | Impact |
|---|---|---|---|
| B1 | `backend/src/middlewares/auth.middleware.ts:32-42` | `authenticateToken` queries `prisma.user.findUnique(...)` on **every** authenticated request (including 45s presence heartbeats). | Adds 1 DB round-trip (`~6.97 ms` local; higher on remote/pooled DB) to every API call. |
| B2 | `backend/src/services/admin.service.ts:54-145` | `getDashboardOverview()` launches **24 concurrent Prisma queries** in one `Promise.all` and pulls raw rows (`usersInRange`, `paymentsInRange`, `docOpsInRange`, `aiMessagesInRange`) into Node.js for JS bucketing. | `423.43 ms` locally on a nearly empty DB; risks Prisma connection-pool exhaustion and high memory/CPU under real production data volume. |
| B3 | `backend/src/app.ts` | No `compression()` middleware (gzip/brotli) registered on Express responses. | Larger JSON payloads (`/api/documents`, `/api/admin/dashboard`, `/api/admin/users`) over mobile networks. |
| B4 | `backend/src/services/document.service.ts:370-392` | `getUserDocuments()` runs `prisma.document.findMany` with no pagination (`take`/`cursor`) and no `select` column projection. | Unbounded payload and DB row transfer as a user's cloud library grows. |
| B5 | `backend/src/lib/prisma.ts:9-13` | `log: ["query", "error", "warn"]` in `NODE_ENV === "development"` logs every SQL query to stdout; no explicit connection pool tuning documented. | Noisy stdout and measurable I/O overhead during heavy endpoints (e.g., 24+ SQL logs on admin overview) in local staging/dev. |
| B6 | `backend/src/services/presence.service.ts:71-140` | Every 45s mobile heartbeat runs 2 reads (`userPresence.findUnique`, `refreshToken.findFirst`) + `userPresence.upsert` + optional `refreshToken.update`. | Steady background DB write load proportional to active mobile clients. |

---

## 6. Flutter Runtime & UI Performance Bottlenecks

1. **`IndexedStack` in `DashboardScreen` (`dashboard_screen.dart:262-286`):** Keeps all 5 tabs (`_buildHomeTab()`, `VertexAiDashboardScreen`, `SizedBox`, `PdfToolsScreen`, `ProfileScreen`) mounted simultaneously in the widget tree. While preserving tab state, it increases initial Dashboard build cost and keeps 74-tool grids and AI dashboard listeners alive in memory even when unvisited.
2. **Synchronous File I/O on UI Isolate (`document_provider.dart:353-364`):** `File(doc.storagePath!).existsSync()` runs synchronously inside `loadDocuments()` for every cached document.
3. **`app.dart:85-106` Rebinding Callback in `build()`:** `authProvider.onUserLoggedOut = ...` is reassigned inside `build()` whenever `LocaleProvider` rebuilds `MaterialApp`.
4. **Broad `Consumer<LocaleProvider>` at Root (`app.dart:112`):** Rebuilds the entire `MaterialApp` tree on locale changes (acceptable since locale changes are rare, but should stay scoped).
5. **APK Size Baseline:** Verified Phase 5C.4 debug APK (`mobile/build/app/outputs/flutter-apk/app-debug.apk`) is `279,961,989` bytes (~`267.0 MiB`), primarily due to debug symbols/universal ABIs and bundled PDF/WebView/native plugins (release split-per-ABI builds will be significantly smaller, though not measured here).

---

## 7. Baseline Measurements & Environment Limitations

### 7.1 Local Backend & DB Measurements (Executed 2026-12-12)
Measured in-process via `npx tsx` against the local PostgreSQL database configured in `backend/.env`, using an ephemeral test user deleted in `finally` (zero persistent DB changes):

| Operation | Measured Latency | Notes |
|---|---|---|
| Cold Prisma `SELECT 1` | `212.84 ms` | Initial connection + pool handshake |
| `hashPassword` (`bcryptjs`, 10 rounds) | `142.79 ms` | Pure-JS CPU work |
| `verifyPassword` (`bcryptjs`, 10 rounds) | `123.86 ms` | Pure-JS CPU work |
| `AuthService.login` (1st warm call) | `366.59 ms` | Includes first user/presence/token queries + `bcrypt` |
| `AuthService.login` (2nd warm call) | `173.70 ms` | ~`124 ms` bcrypt + ~`50 ms` DB |
| `authenticateToken` user lookup (`findUnique`) | `6.97 ms` | Executed on every authenticated request |
| `ProfileService.getProfile` (`/auth/me`, 1st / 2nd) | `24.08 ms` / `14.72 ms` | 1 `findUnique` + 4 `count()` queries |
| `PresenceService.recordHeartbeat` | `23.04 ms` | 2 reads + upsert (+ session touch) |
| `DocumentService.getUserDocuments` | `5.08 ms` | Empty document list (0 rows) |
| `AdminService.getDashboardOverview({ days: 7 })` | `423.43 ms` | 24 concurrent Prisma queries on small local DB |

### 7.2 Environment Limitations (Explicitly Untested)
- **No physical Android device connected** (`adb devices` empty) and no standalone local HTTP server running on `:5000`; Flutter frame timings (`flutter run --profile` / DevTools timeline) and live Android network RTT to Render were **not** measured.
- **Render production cold-start latency** was **not** measured in this read-only local phase.

---

## 8. Prioritized Optimization Recommendations (P0 – P3)

### P0 — High Impact, Low Risk (Quick Wins)
1. **Parallelize independent `main.dart` startup futures & drop/reduce artificial `350 ms` splash floor** when cached auth is ready (`mobile/lib/main.dart`, `splash_screen.dart`).
2. **Eliminate duplicate `user.findUnique` in `ProfileService.getProfile()`** or reuse user fields already loaded, and consolidate `/auth/me` startup calls so warm boot doesn't fire redundant overlapping requests (`auth_provider.dart`, `profile.service.ts`).
3. **Add `compression()` middleware** in `backend/src/app.ts` for JSON API responses (especially `/api/documents`, `/api/admin/*`).
4. **Move `existsSync()` in `DocumentProvider.loadDocuments()`** to async `await file.exists()` (or `Future.wait` in batches) to avoid blocking the UI isolate.

### P1 — High Impact, Moderate Scope
5. **Short-TTL in-memory auth user cache (e.g., 15–30s with explicit invalidation on role/permission/active status/password changes)** in `auth.middleware.ts` — eliminates per-request `prisma.user.findUnique` on heartbeats and burst calls while preserving immediate revocation/suspension invalidation.
6. **Optimize `AdminService.getDashboardOverview()`**: replace the 24-query `Promise.all` + full-row JS bucketing (`usersInRange`, `paymentsInRange`, `docOpsInRange`, `aiMessagesInRange`) with SQL `DATE_TRUNC` / `GROUP BY` queries and consolidated status counts.
7. **Switch `bcryptjs` to native `bcrypt` (or worker-thread offload)** in `backend/src/utils/password.ts`, keeping `SALT_ROUNDS = 10` and existing `$2b$10$` hash compatibility intact.

### P2 — Medium Impact
8. **Paginate & project `DocumentService.getUserDocuments()`** (`select` only serialized fields, optional `limit`/`cursor` with backward-compatible default).
9. **Defer non-critical `MultiProvider` / `DashboardScreen` tab construction** (lazy-init `VertexAiDashboardScreen` / `PdfToolsScreen` on first visit instead of building all 5 `IndexedStack` children upfront).

### P3 — Low Impact / Long-Term Hygiene
10. **Gate `PrismaClient` `"query"` logging** behind an explicit `PRISMA_LOG_QUERIES=true` env flag rather than all `NODE_ENV === "development"` runs (`backend/src/lib/prisma.ts`).
11. **Batch/debounce presence heartbeat session touches** or throttle heartbeat frequency when app is backgrounded.

---

## 9. Risk Assessment & Security Invariants

All proposed optimizations **must preserve**:
- **Zero weakened auth/RBAC:** Any short-TTL cache in `authenticateToken` MUST be invalidated immediately on user suspension, role change, custom permission update, password reset, or logout/session revocation, and must NEVER cache `passwordHash` or tokens.
- **Exact bcrypt compatibility:** Switching `bcryptjs` -> native `bcrypt` preserves `$2a$`/`$2b$` verification with zero password migration.
- **Multi-tenant document isolation:** `DocumentProvider` per-user partitioning (`_currentUserId`) and backend `userId` scoping must remain untouched.
- **Legal/registration & payment safeguards:** `LEGAL_DOCUMENTS_APPROVED=false`, Razorpay, and WOPI security remain completely untouched.

---

## 10. Proposed Implementation Stages

- **Phase 7B (Quick Wins — Mobile Startup + Compression + `/auth/me`):** Parallelize `main.dart` init, remove/trim artificial `350 ms` splash delay for cached sessions, async `file.exists()` in `DocumentProvider`, add `compression()` in `app.ts`, and eliminate duplicate user lookup in `getProfile()`.
- **Phase 7C (Backend Auth & Password Throughput):** Native `bcrypt` (or worker-thread) + short-TTL invalidated user cache in `auth.middleware.ts`.
- **Phase 7D (Admin Dashboard & Document Query Optimization):** Consolidate `getDashboardOverview()` 24-query burst into SQL aggregations and add field projection/pagination to `getUserDocuments()`.

---

## 11. Likely Files to Modify in Future Phases

- **Mobile:** `mobile/lib/main.dart`, `mobile/lib/features/splash/screens/splash_screen.dart`, `mobile/lib/features/auth/providers/auth_provider.dart`, `mobile/lib/features/documents/providers/document_provider.dart`, `mobile/lib/features/dashboard/screens/dashboard_screen.dart`
- **Backend:** `backend/src/app.ts`, `backend/src/middlewares/auth.middleware.ts`, `backend/src/utils/password.ts`, `backend/src/services/profile.service.ts`, `backend/src/services/admin.service.ts`, `backend/src/services/document.service.ts`, `backend/src/lib/prisma.ts`

---

## 12. Testing & Verification Plan for Implementation Phases

1. **Backend:** `npm run build`, `npm run test:startup`, `npm run test:admin`, `npm run test:wopi`, auth/login/suspension invalidation unit tests, plus re-running the local timing script to compare before/after ms.
2. **Flutter:** `flutter analyze`, auth/splash/document provider widget & unit tests, plus physical-device `flutter run --profile` DevTools frame/startup timeline verification once a device is connected.
