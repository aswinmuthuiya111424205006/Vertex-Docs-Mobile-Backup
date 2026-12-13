# Phase 5C.1 — Backend Multi-Format WOPI Office Support Report

**Repository:** `C:\Users\aswin\AndroidStudioProjects\Vertex-Docs-Mobile-App-Development`  
**Stage:** Phase 5C.1 (Backend WOPI Extension for Word, Excel & PowerPoint)  
**Date:** 2026-12-12  
**Status:** Complete — awaiting approval before Stage 5C.2 (Flutter `OfficeEditorService` & `OfficeEditorScreen`)

---

## 1. Objective & Scope Compliance

Extended the existing Collabora WOPI host integration from Word-only editing (`.doc`, `.docx`) to all six target Office formats:

- **Word:** `.doc`, `.docx` (preserved existing functionality)
- **Excel:** `.xls`, `.xlsx`
- **PowerPoint:** `.ppt`, `.pptx`

**Strict Boundary Compliance Verified:**
- Zero files modified inside `mobile/` (Flutter UI/services untouched).
- Docker and LibreOffice were not installed or executed.
- Collabora was not deployed; Render production configuration, Razorpay billing, authentication/registration logic, and legal approval flags (`LEGAL_DOCUMENTS_APPROVED`) were untouched.
- Phases 1–6C work remains intact.

---

## 2. Files Changed

| File | Action | Purpose |
| :--- | :--- | :--- |
| `backend/src/services/wopi.service.ts` | Modified | Extended `WopiService` allowlist to `OFFICE_EXTENSIONS` (`.doc`, `.docx`, `.xls`, `.xlsx`, `.ppt`, `.pptx`), MIME & `OfficeDocumentType` mappings, binary signature screening (`hasDisallowedBinaryHeader`), sliding session renewal (`renewSession`, `touchSessionActivity`) bounded by `MAX_SESSION_LIFETIME_MS` (`4h`), revocation tracking (`revokedSessionIds`), `FileExtension` / `SupportsExtendedLockLength` in `getCheckFileInfo`, empty-file guard on `writeFileBuffer`, and `expireSessionForTesting`. |
| `backend/src/routes/wopi.routes.ts` | Modified | Updated `POST /api/office/sessions` to support multipart uploads and authenticated Cloud Vault `documentId` lookup (`DocumentService.getDocumentBuffer(docId, userId)`), returning `extension`, `documentType`, `expiresAt`, and `maxExpiresAt`; added `POST /api/office/sessions/:sessionId/renew`; hardened `GET /api/office/sessions/:sessionId/download` headers (`Cache-Control: no-store`, `X-Content-Type-Options: nosniff`, `X-Vertex-Document-Type`, `X-Vertex-Document-Version`, MIME type); updated `DELETE /api/office/sessions/:sessionId` response (`{ deleted: true, revoked: true }`); fixed `POST /wopi/files/:fileId/contents` `express.raw({ type: () => true, limit: "26mb" })` + `Buffer.alloc(0)` fallback so headerless WOPI `PutFile` requests preserve binary payloads while 0-byte requests still trigger `400 EmptyFile`. |
| `backend/src/tests/phase5c1-wopi-multi-format.test.ts` | Created | Added 5 end-to-end unit + HTTP test groups covering all 6 formats, invalid signatures/extensions, cross-user & Cloud Vault ownership, WOPI lock conflicts & atomic save-back on Excel/PowerPoint, and session renewal / expiration / revocation enforcement. |
| `backend/src/tests/wopi.test.ts` | Modified | Replaced `.xlsx` unsupported-format test fixture with `manual.pdf` and updated Test 10 post-revocation assertion to expect `/revoked/` rather than `/not found/`. |
| `backend/package.json` | Modified | Added `"test:wopi"` and `"test:office-phase5c1"` convenience scripts. |
| `docs/reports/PHASE_5C_1_BACKEND_OFFICE_SUPPORT_REPORT.md` | Created | Stage 5C.1 verification and handoff report. |

---

## 3. Implemented Capabilities & Security Verification

### 3.1 Multi-Format Allowlist & Binary Validation
- `OFFICE_EXTENSIONS` restricts session creation exclusively to `.doc`, `.docx`, `.xls`, `.xlsx`, `.ppt`, and `.pptx`. Unsupported formats (`.pdf`, `.txt`, `.xlsm`, `.exe`, etc.) fail with `400 UnsupportedFormat`.
- `MIME_BY_EXTENSION` and `TYPE_BY_EXTENSION` map each extension to its standard Office MIME type and logical group (`"word"`, `"spreadsheet"`, `"presentation"`).
- `hasDisallowedBinaryHeader` rejects PE/DOS executables (`MZ`) and PDF (`%PDF-`) streams disguised with Office extensions, and verifies OpenXML extensions (`.docx`, `.xlsx`, `.pptx`) start with a valid ZIP (`PK`) or encrypted OOXML OLE2 (`D0 CF 11 E0`) signature.

### 3.2 Authentication, Token Integrity & Ownership
- `/api/office/*` routes remain protected behind `authenticateToken`.
- Cloud Vault session initialization (`POST /api/office/sessions` with `{ documentId }`) delegates to `DocumentService.getDocumentBuffer(documentId, req.user!.id)`, which queries Prisma strictly with `{ id: documentId, userId }` and rejects cross-user access with `404`.
- WOPI tokens use base64url payloads signed with HMAC-SHA256 (`env.JWT_ACCESS_SECRET`) and verified via `crypto.timingSafeEqual`, plus explicit checks that `decoded.sid === expectedSessionId` and `session.userId === decoded.uid`.

### 3.3 Session Renewal, Expiration & Revocation
- `SESSION_TTL_MS = 15 minutes` (idle window), `MAX_SESSION_LIFETIME_MS = 4 hours` (hard ceiling), `LOCK_TTL_MS = 30 minutes`.
- `POST /api/office/sessions/:sessionId/renew` validates ownership and hard ceiling (`maxExpiresAt`), extends `expiresAt`, extends any active WOPI lock window, and issues a fresh signed token (`accessToken`, `accessTokenTtl`) while keeping `expiresAt <= maxExpiresAt`.
- Active WOPI operations (`LOCK`, `REFRESH_LOCK`, `UNLOCK`, `PutFile`) advance the sliding idle window via `touchSessionActivity` without exceeding `maxExpiresAt`.
- `DELETE /api/office/sessions/:sessionId` sets `session.revoked = true`, records the ID in `revokedSessionIds` until `maxExpiresAt`, and removes temporary session files (`cleanupSessionRecord`). Subsequent calls return:
  - `410 SessionRevoked` on `GET /api/office/sessions/:id/download` and `POST /api/office/sessions/:id/renew`
  - `401 Unauthorized` on `/wopi/files/:fileId*`
- Expired sessions (`Date.now() > session.expiresAt`) automatically clean up temporary files and return `404 NotFound` on download, renewal, and WOPI `PutFile` / `CheckFileInfo` / `GetFile`.

### 3.4 Atomic Save-Back & WOPI Locking
- `WopiService.writeFileBuffer` rejects empty payloads (`400 EmptyFile`), enforces the `env.MAX_FILE_SIZE_BYTES` (`25 MB`) cap (`413 FileTooLarge`), verifies `X-WOPI-Lock` against active locks (`409 LockMismatch` + `X-WOPI-Lock` header), and writes to `<filePath>.tmp` before `fs.renameSync` to guarantee atomic file replacement without corrupting existing bytes on failure.
- Resolved an Express raw-body middleware edge case on `POST /wopi/files/:fileId/contents`: `express.raw({ type: () => true, limit: "26mb" })` ensures headerless `PutFile` requests preserve their binary payload as a `Buffer` rather than falling through unparsed with `req.body === undefined`.

---

## 4. Build & Test Results (Post-Final Edit)

All commands executed inside `backend/` after the final code edit:

| Check | Command | Exit Code | Observed Result |
| :--- | :--- | :---: | :--- |
| TypeScript build | `npm run build` (`tsc`) | `0` | Clean compilation with 0 errors |
| Existing WOPI suite | `npm run test:wopi` (`tsx src/tests/wopi.test.ts`) | `0` | **All 10 WOPI Office Editor tests (unit + HTTP) passed** |
| Phase 5C.1 multi-format suite | `npm run test:office-phase5c1` (`tsx src/tests/phase5c1-wopi-multi-format.test.ts`) | `0` | **5 passed, 0 failed** (all 6 formats, invalid signatures/empty/unauth, cross-user & Cloud Vault ownership, lock/conflict/atomic save, renewal/expiration/revocation) |
| Phase 6C Office-to-PDF suite | `npm run test:pdf-phase6c` (`tsx src/tests/phase6c-office-to-pdf.test.ts`) | `0` | **6 passed, 0 failed** |
| Admin Control Center RBAC & SSE | `npm run test:admin` (`tsx src/tests/admin-control-center.test.ts`) | `0` | **All 13 Admin Control Center security & RBAC tests passed** |
| Startup migrations | `npm run test:startup` (`tsx src/tests/startup-migrations.test.ts`) | `0` | **7 passed, 0 failed** |
| Presence SSE suite | `npx tsx src/tests/presence-sse.test.ts` | `0` | **9 passed, 0 failed** |
| Auth regression suite *(pre-existing drift)* | `npm run test:auth` (`tsx src/tests/auth.test.ts`) | `1` | **10 passed, 4 failed** (pre-existing expectation mismatch unrelated to WOPI: #2 duplicate email returned `400` instead of `409`; #4/#13 wrong password returned hardened anti-enumeration `"Invalid email or password."`; #5 unknown email returned `401` instead of `404`) |
| Diff hygiene | `git diff --check` on WOPI + `package.json` changes | `0` | No trailing whitespace or conflict markers |

---

## 5. Known Limitations & Remaining Work

### Known Limitations
1. **Process-Local Session Store:** `WopiService.sessions` and `revokedSessionIds` live in single-process memory. Deploying multiple load-balanced Node API instances in the future will require externalizing session metadata/revocation state into Redis or PostgreSQL.
2. **Legacy `.doc` / `.xls` / `.ppt` Binary Deep Parsing:** Signature validation rejects `MZ` executables and `%PDF-` files on legacy formats without full OLE2 CFBF stream parsing; full rendering fidelity relies on Collabora Online / LibreOffice Core when connected.
3. **No Live Collabora Engine Execution Yet:** Docker and LibreOffice were intentionally kept out of Stage 5C.1, so live browser-based Calc/Impress editing against Collabora CODE remains deferred to Stage 5C.4.

### Remaining Work (Awaiting Explicit Approval)
1. **Stage 5C.2 — Flutter `OfficeEditorService` & `OfficeEditorScreen`:** Generalize `OfficeEditorService` for Word/Excel/PowerPoint sessions (`<= 25 MB`), add upload consent prompt, quota check + atomic overwrite vs Save as Copy, session heartbeat renewal calling `POST /api/office/sessions/:sessionId/renew`, and Android `setOnShowFileSelector` image picker support in `OfficeEditorScreen`.
2. **Stage 5C.3 — App Navigation & Tab Integration:** Wire `FileTypeRegistry`, `UniversalDocumentOpener`, `OfficeDocumentViewerScreen`, `DocumentDetailSheet`, and `MultiPdfViewerScreen` (including active WebView session caps and unsaved-change guards).
3. **Stage 5C.4 — Live Staging Verification:** End-to-end testing with a Collabora CODE container/Linux host and physical Android device via `adb reverse`.
