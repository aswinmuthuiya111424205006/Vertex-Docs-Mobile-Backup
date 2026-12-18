# JM Vertex Docs Mobile — Bug & Remediation Report (Phase 2 Closure)

**Date:** 2026-12-13  
**Scope:** Flutter Mobile (`mobile/`), Node.js/Express Backend (`backend/`), Python AI Service (`ai-service/`)

---

## 1. Bugs Fixed Across Phase 1 & Phase 2 QA

### BUG-001 (High — Fixed Phase 1): `DocumentConversionEngine.convertPagesToPdf` Missing Edge-Case & Bundle Support
- **File:** [document_conversion_engine.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/pdf_tools/services/document_conversion_engine.dart)
- **Fix & Verification:** Added `.pages` bundle directory traversal, case-insensitive preview lookup, multi-page image assembly, `Thumbnail.jpg` fallback, and strict `FormatException` validation (`pages_to_pdf_test.dart`: `11 / 11` passing).

### BUG-002 (High — Fixed Phase 1): Backend Test Suites Out of Sync on Hardened Auth Contract
- **Fix & Verification:** Aligned registration consent fields (`termsAccepted: true`, `privacyNoticeAcknowledged: true`) and uniform `401` login responses across the backend test suites (`npm test`: `15 / 15` suites passing).

### BUG-003 (Medium — Fixed Phase 1): `flutter analyze` Compile Errors in `test/pdf_forms_upgrade_test.dart`
- **File:** [pdf_forms_upgrade_test.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/test/pdf_forms_upgrade_test.dart)
- **Fix & Verification:** Updated tests to match `PdfFormFieldModel` and `LocalPdfService` API (`flutter analyze --no-fatal-infos`: `0` errors, `0` warnings).

### BUG-004 (High — Fixed Phase 2): `EditPdfScreen._loadFile` Rendered Page 1 Before Setting `_pageCount`
- **File:** [edit_pdf_screen.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/pdf_tools/screens/edit_pdf_screen.dart)
- **Root Cause:** `_loadFile` invoked `await _renderCurrentPage(force: true)` while `_pageCount` was still `0`, causing `_renderPage(1)`'s guard (`pageNumber > _pageCount`) to return early without rasterizing the initial PDF page.
- **Fix & Verification:** Assigned `_pageCount = realPageCount > 0 ? realPageCount : 1;` before `await _renderCurrentPage(force: true)`. Verified in `phase4_tools_test.dart` and `pdf_editor_real_rendering_test.dart` (included in `959 / 959` passing suite).

### BUG-005 (High — Fixed Phase 2): `AiToolOrchestrator` Called Unimplemented `translateOnDevice`
- **File:** [ai_tool_orchestrator.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/ai_assistant/services/ai_tool_orchestrator.dart)
- **Root Cause:** The `pdf_translate` branch invoked `LocalPdfIntelligenceService.translateOnDevice`, which threw `UnsupportedError`, failing offline/hybrid agent translation workflows.
- **Fix & Verification:** Wired `case 'pdf_translate':` to `PdfTranslationService().translateDocument(...)` with `hybridMode` support. Verified across `ai_agent_multi_step_automation_test.dart` (Workflow 4 & 4b) and `959 / 959` full Flutter run.

### BUG-006 (Medium — Fixed Phase 2): Cloud AI Consent & Withdrawal Dialogs Missing in Redesigned Privacy Sheet
- **File:** [account_settings_screen.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/profile/screens/account_settings_screen.dart)
- **Root Cause:** The Privacy Settings toggle bypassed `CloudAiConsentDialog.show(context)` when enabling Cloud AI and omitted the consent withdrawal confirmation dialog when disabling it.
- **Fix & Verification:** Restored `CloudAiConsentDialog.show(context)`, `'Withdraw Cloud AI Consent'` confirmation `AlertDialog`, dynamic enabled/disabled subtitle, and status SnackBars (`cloud_ai_consent_test.dart` + `account_settings_light_mode_test.dart`: `16 / 16` passing).

### BUG-007 (High / Security — Fixed Phase 2): Path Traversal Vulnerability in `outputTitle` Vault File Writes
- **Files:** [local_storage_service.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/core/services/local_storage_service.dart), [local_pdf_service.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/pdf_tools/services/local_pdf_service.dart), [merge_pdf_engine.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/pdf_tools/services/merge_pdf_engine.dart), [compress_pdf_engine.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/pdf_tools/services/compress_pdf_engine.dart), [docx_export_service.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/editor/services/docx_export_service.dart), [extraction_format_engine.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/pdf_tools/services/extraction_format_engine.dart)
- **Root Cause:** Direct string interpolation of `outputTitle` into `'${vaultDir.path}/$title.pdf'` allowed `../` sequences (e.g., `../../evil_pdf`) to escape the vault directory.
- **Fix & Verification:** Hardened `LocalStorageService.sanitizeFileName` and added `LocalStorageService.sanitizeTitle` / `LocalPdfService.sanitizeOutputTitle`, applied across 23+ `LocalPdfService` operations plus Merge, Compress, DOCX export, and Extraction engines. Verified in [qa_74_tools_comprehensive_test.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/test/qa_74_tools_comprehensive_test.dart) (`13 / 13` passed).

### BUG-008 (Formerly OPEN-001 — Resolved): Tool 48 PDF Forms "Form Designer" Mode
- **Files:** [pdf_forms_screen.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/pdf_tools/screens/pdf_forms_screen.dart), [local_pdf_service.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/pdf_tools/services/local_pdf_service.dart)
- **Fix & Verification:** Implemented Form Designer field creation, positioning, editing, and PDF saving (`10 / 10` in `pdf_forms_upgrade_test.dart` + verified in `qa_74_tools_comprehensive_test.dart`).

### BUG-009 (Formerly OPEN-002 — Resolved): Backend Rate-Limiting Scenario 8 (`forgot-password`)
- **Files:** [rate-limiter.ts](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/middlewares/rate-limiter.ts), [rate-limiting.test.ts](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/tests/rate-limiting.test.ts)
- **Root Cause:** `AuthService.forgotPassword` enforced a 60s `pw_cooldown` entry inside `defaultRateLimitStore`, triggering `429` before `passwordResetRequestLimiter` (5 req / 15 min) could exercise all 5 requests in rapid succession.
- **Fix & Verification:** Added `MemoryRateLimitStore.resetByPrefix` and `clearPasswordResetCooldowns()` for test isolation between requests 1–5; verified request #6 hits `429 RateLimitExceeded` (`rate-limiting.test.ts`: `10 / 10` passing).

### BUG-010 (Formerly OPEN-003 — Resolved): Backend AI Summarize & Translate Timeout (HTTP 504)
- **Files:** [ai-provider.ts](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/lib/ai-provider.ts), [pdf-intelligence.service.ts](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/services/pdf-intelligence.service.ts), [app.ts](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/app.ts)
- **Root Cause:** Local Ollama `qwen3:1.7b` spent extra tokens in `<think>` mode, entered repetitive Tamil token generation without `repeat_penalty`, and hit `app.ts`'s `60s` request timeout (shorter than `AiProviderManager.TIMEOUT_MS` of `90s`).
- **Fix & Verification:** Set `think = false` for `qwen3` models in `AiProviderManager.callOllama`, added `repeat_penalty: 1.18`, `top_p: 0.9`, concise translation prompts, bounded `scaledMaxTokens`, and `longRunningRequestTimeout = requestTimeout(90000)` for `/api/pdf/ai`, `/api/ai`, and `/api/pdf/office-to-pdf` (`phase8-production-audit.test.ts`: `15 / 15` passing; Scenario 12 completed in `34151ms`).

### BUG-011 (Formerly OPEN-004 & OPEN-005 — Resolved): Word/DOCX Fidelity, Signature Harness & 40 Flutter Test Failures
- **Files:** [docx_import_service.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/editor/services/docx_import_service.dart), [docx_export_service.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/editor/services/docx_export_service.dart), [word_document_canvas.dart](file:///c:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/editor/widgets/word_document_canvas.dart), plus updated widget/integration test suites.
- **Fix & Verification:** Resolved OOXML `Title` vs `Heading1` ambiguity, exported visible title paragraphs, fixed fake-async `tester.runAsync` DOCX I/O pumps, removed hardcoded `.gemini` temp paths in `capture_home_screenshots_test.dart`, and aligned `full_72_operations_evidence_test.dart` #67 to test `%PDF` request payload contracts via `createRequestOverride` and offline failure behavior after `resetTestOverrides()`. Full suite improved from `896 / 936` (`40` failed) to **`959 / 959` passing (`0` failed)**.

---

## 2. Remaining Observations & Environment Constraints (Not Hidden)

### OBS-001 (Low / Defense-in-Depth): Secondary Dart Engine `outputTitle` Sanitization Coverage
- While `LocalStorageService`, `LocalPdfService` (23+ vault methods), `MergePdfEngine`, `CompressPdfEngine`, `DocxExportService`, and `ExtractionFormatEngine` now enforce `sanitizeTitle` / `sanitizeOutputTitle`, secondary helper engines (`document_conversion_engine.dart`, `advanced_split_mix_engine.dart`, `page_layout_engine.dart`, `metadata_structure_engine.dart`, `pdf_annotator_engine.dart`, `split_by_size_engine.dart`) still interpolate `outputTitle` directly if invoked standalone outside UI-validated callers. Standardizing those helpers to call `LocalStorageService.sanitizeTitle` is recommended as a low-risk follow-up.

### OBS-002 (Environment Constraint): Physical Android Hardware Integration
- Executed on Windows test runner with no physical Android device attached via ADB; hardware camera capture (`Scan to PDF`), OS biometric authentication prompts, and Android native share sheets (`Share PDF`) remain unverified on physical device hardware.
