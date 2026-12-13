# Phase 1: PDF Viewer Pinch-to-Zoom Investigation & Implementation Plan

**Project:** JM Vertex Docs (`Vertex-Docs-Mobile-App-Development`)  
**Scope:** Analysis and implementation plan only (no source files or dependencies modified)  
**Date:** 2026-12-10

---

## 1. Current PDF Rendering Architecture

### 1.1 PDF Dependencies (`mobile/pubspec.yaml`)
The Flutter app does **not** use a dedicated interactive PDF viewer package (such as `pdfrx`, `pdfx`, or `syncfusion_flutter_pdfviewer`). Instead, it uses:
- `printing: ^5.14.2` — Used for `Printing.raster(...)` to rasterize individual PDF pages into PNG bytes (`Uint8List`).
- `syncfusion_flutter_pdf: ^35.1.42` — Used for reading page counts, page dimensions (`sf.PdfDocument.pages[i].size`), text extraction/search, AcroForm inspection, and PDF export/saving.
- `pdf: ^3.13.1` — Used for PDF generation and manipulation utilities.

### 1.2 Viewer & Editor Entry Points
- **`EditPdfScreen`** (`mobile/lib/features/pdf_tools/screens/edit_pdf_screen.dart`) is the primary in-app PDF viewer and editor across the application:
  - `UniversalDocumentOpener.openInJmDoxs` (`mobile/lib/core/navigation/universal_document_opener.dart`) routes `.pdf` files directly to `EditPdfScreen`.
  - `MultiPdfViewerScreen` (`mobile/lib/features/pdf_tools/screens/multi_pdf_viewer_screen.dart`) hosts externally opened PDFs (e.g., from WhatsApp) inside an `IndexedStack` of `EditPdfScreen` widgets so each tab preserves independent scroll and zoom state.
  - `PdfPreviewScreen` (`mobile/lib/features/preview/screens/pdf_preview_screen.dart`) displays file metadata and launches `EditPdfScreen`.
  - `PdfToolsScreen` (`mobile/lib/features/pdf_tools/screens/pdf_tools_screen.dart`) opens `EditPdfScreen` (line 970) for PDF editing/viewing, and also exposes standalone `PdfAnnotatorScreen` (line 1391) and `PdfReaderScreen` (line 1409).

### 1.3 How `EditPdfScreen` Renders, Scrolls, and Zooms
1. **Page Sizing & Rasterization:**
   - `_pageCanvasWidth` is fixed at `320.0` logical pixels (`edit_pdf_screen.dart:348`), with height computed from each page's PDF aspect ratio (`_pageCanvasSize`, lines 351–366).
   - `_renderPage(int pageNumber)` (lines 421–483) calls `Printing.raster(_pdfBytes!, pages: [pageIndex], dpi: 150.0)` and caches the PNG bytes in `_pageRasterCache`.
   - `_evictDistantPages(int centerPage)` (lines 403–410) keeps memory bounded on large PDFs by evicting cached page rasters more than 12 pages away from `_currentPage`.
2. **Canvas & Scroll Hierarchy (`_buildInteractivePreviewCanvas`, lines 3910–3956):**
   - An outer `InteractiveViewer` (`minScale: 0.5`, `maxScale: 3.5`, `panEnabled: allowPanZoom`, `scaleEnabled: allowPanZoom`) uses `_transformController` (`TransformationController`).
   - Inside `InteractiveViewer`:
     - **Continuous scroll mode (`_isContinuousScroll == true`):** `ListView.builder(controller: _scrollController, physics: allowPanZoom ? const BouncingScrollPhysics() : const NeverScrollableScrollPhysics(), ...)` lazily builds `_buildSinglePageCard(pageNumber)`.
     - **Single-page mode (`_isContinuousScroll == false`):** `Center(child: SingleChildScrollView(...))` wrapping `_buildSinglePageCard(_currentPage)`.
3. **Current Zoom Triggers:**
   - **Double-tap:** `_buildSinglePageCard` wraps each page in `GestureDetector(onTap: ..., onDoubleTap: _handleDoubleTapZoom)` (lines 3887–3896). `_handleDoubleTapZoom()` (lines 3643–3653) toggles `_transformController.value` between `Matrix4.identity()` (`1.0x`) and `Matrix4.diagonal3Values(2.0, 2.0, 1.0)` (`2.0x` anchored at top-left `(0, 0)`).
   - **Toolbar buttons:** Zoom `-`, `+`, and Reset buttons (lines 4285–4350) step `_zoomLevel` by `0.25` and set `Matrix4.diagonal3Values(_zoomLevel, _zoomLevel, 1.0)`.
   - **Interaction end callback:** `onInteractionEnd` (lines 3921–3926) reads `_transformController.value.getMaxScaleOnAxis()` into `_zoomLevel`.

---

## 2. Why Pinch-to-Zoom Is Not Working Correctly

1. **Gesture Arena Conflict Between `InteractiveViewer` and `ListView.builder` / `SingleChildScrollView`:**
   - `InteractiveViewer` relies on an internal `ScaleGestureRecognizer` (which handles both 1-finger pan and 2-finger pinch/scale).
   - Its child `ListView.builder` (and `SingleChildScrollView`) registers a `VerticalDragGestureRecognizer`.
   - On Android, two-finger pinches rarely have both fingers land in the exact same frame; the first finger's slight vertical motion causes the inner `ListView.builder` `VerticalDragGestureRecognizer` to win the gesture arena before the second finger establishes a scale gesture, **locking out `InteractiveViewer`**.
2. **1-Finger Scroll vs. 1-Finger Pan Conflict:**
   - `InteractiveViewer` has `panEnabled: true` even at `1.0x` zoom. When `InteractiveViewer` wins a 1-finger gesture at `1.0x`, it consumes pan instead of scrolling pages; when `ListView` wins, `InteractiveViewer` cannot pan horizontally or zoom cleanly.
3. **No Midpoint Focal-Point Anchoring on Double-Tap / Toolbar Zoom:**
   - `_handleDoubleTapZoom()` uses `Matrix4.diagonal3Values(2.0, 2.0, 1.0)`, which zooms toward `(0, 0)` (top-left) instead of the tap coordinates, and resets any existing pan offset.
4. **Full-Widget `setState` Overhead & Fixed 150 DPI Rasterization:**
   - Calling `setState` on `_EditPdfScreenState` during zoom rebuilds the entire editor scaffold. Additionally, `Printing.raster` is locked to `150.0` DPI for a `320.0`-wide card, causing softness when zoomed to `2.5x–3.5x`.
5. **Secondary Viewer (`PdfReaderScreen`) Lacks Pinch-to-Zoom Entirely:**
   - `PdfReaderScreen` (`mobile/lib/features/pdf_tools/screens/pdf_reader_screen.dart`, lines 686–690) only scales `canvasW`/`canvasH` via toolbar `+`/`-` buttons and has no `InteractiveViewer` or pinch gesture support.

---

## 3. Exact Files and Widgets Involved

| File | Symbol / Widget | Role |
|---|---|---|
| `mobile/lib/features/pdf_tools/screens/edit_pdf_screen.dart` | `_EditPdfScreenState._buildInteractivePreviewCanvas` (L3910–3956) | `InteractiveViewer` + `ListView.builder` / `SingleChildScrollView` hierarchy |
| `mobile/lib/features/pdf_tools/screens/edit_pdf_screen.dart` | `_EditPdfScreenState._buildSinglePageCard` (L3683–3908) | Page card, `GestureDetector` for `onDoubleTap`, drawing/eraser pan handlers, overlay stack |
| `mobile/lib/features/pdf_tools/screens/edit_pdf_screen.dart` | `_EditPdfScreenState._handleDoubleTapZoom` (L3643–3653) | Double-tap `1.0x` / `2.0x` toggle |
| `mobile/lib/features/pdf_tools/screens/edit_pdf_screen.dart` | `_EditPdfScreenState._renderPage` (L421–483) | `Printing.raster(..., dpi: 150.0)` and `_pageRasterCache` |
| `mobile/lib/features/pdf_tools/screens/edit_pdf_screen.dart` | `_EditPdfScreenState._buildOverlayWidget` (L3958–3989) | Draggable text, signature, shape, highlight, and form overlays |
| `mobile/lib/features/pdf_tools/screens/multi_pdf_viewer_screen.dart` | `MultiPdfViewerScreen` (L12–165) | `IndexedStack` hosting `EditPdfScreen` tabs for external PDFs |
| `mobile/lib/features/preview/screens/pdf_preview_screen.dart` | `PdfPreviewScreen` (L15–496) | Document summary screen launching `EditPdfScreen` |
| `mobile/lib/core/navigation/universal_document_opener.dart` | `UniversalDocumentOpener.openInJmDoxs` (L29–60) | Global PDF opener routing to `EditPdfScreen` |
| `mobile/lib/features/pdf_tools/screens/pdf_reader_screen.dart` | `_PdfReaderScreenState._buildReaderCanvas` (L677–770) | Standalone PDF reader tool (button-only zoom, no pinch) |
| `mobile/android/app/src/main/kotlin/com/jmvertex/vertexdoxs/MainActivity.kt` | `MainActivity` | Native Android host (`FlutterFragmentActivity`), handles intents only; no custom touch interception |

---

## 4. Recommended Gesture Implementation

Implement a **pointer-aware, scale-aware `InteractiveViewer` + `ListView.builder` coordination** inside `EditPdfScreen` (with zero package updates required):

1. **Track Active Pointer Count (`Listener`):**
   - Wrap `_buildInteractivePreviewCanvas` in a `Listener` tracking `_activePointers` (`Set<int>` via `onPointerDown`, `onPointerUp`, `onPointerCancel`).
   - **2+ fingers (`_activePointers.length >= 2`):** Immediately disable `ListView.builder` / `SingleChildScrollView` scrolling (`NeverScrollableScrollPhysics`) and ensure `InteractiveViewer` has `scaleEnabled: true` and `panEnabled: true` (when not in drawing/eraser mode). `InteractiveViewer` natively zooms around the **exact midpoint between the two fingers** (`ScaleUpdateDetails.focalPoint`).
   - **1 finger at `1.0x` (`_zoomLevel <= 1.02`):** Set `InteractiveViewer` `panEnabled: false` and keep `ListView.builder` scroll physics active (`BouncingScrollPhysics` / `ClampingScrollPhysics`). One-finger movement scrolls pages naturally with **zero accidental zoom**.
   - **1 finger while zoomed (`_zoomLevel > 1.02`):** Allow `InteractiveViewer` panning horizontally and vertically within the zoomed viewport. When vertical pan reaches the top/bottom boundary of the zoomed `InteractiveViewer` viewport, forward excess vertical delta to `_scrollController.jumpTo(...)` (clamped) so users can still move across pages without resetting zoom.
2. **Smooth Animated Focal-Point Double-Tap (Secondary Interaction):**
   - Capture `onDoubleTapDown` `localPosition` on the page/canvas, and animate `_transformController` via `AnimationController` + `Matrix4Tween` around the tapped point to `2.0x` (or back to `Matrix4.identity()` when `_zoomLevel > 1.05`).
3. **Avoid Rebuilding the Whole Screen at 60–120fps:**
   - Replace `setState(() => _zoomLevel = ...)` during active pinch with a `ValueNotifier<double> _zoomNotifier` bound only to the toolbar zoom percentage `Text` widget (`ValueListenableBuilder`), committing state only if needed on `onInteractionEnd`.
4. **Maintain Large-PDF Performance & Crisp Rendering:**
   - Keep `ListView.builder` + `_evictDistantPages` (`±12` pages) so 100+ page PDFs never cause OOM.
   - Optionally upgrade `_renderPage` DPI from `150.0` to `200.0` (or dynamically re-render only `_currentPage` at `240.0` DPI when `_zoomLevel > 1.6` settles on `onInteractionEnd`) while keeping distant pages evicted.
5. **Clamp Minimum Scale to `1.0` (or `0.85`–`3.5` with snap-back to `1.0`):**
   - Pinching in zooms out smoothly back to `1.0x` fit-width; clamping `minScale: 1.0` (or snapping gently to `1.0` if `< 1.0`) prevents the page from shrinking into a tiny unscrollable island.

---

## 5. Risks to Scrolling, Annotation, and Text Selection

| Area | Risk | Mitigation |
|---|---|---|
| **Drawing & Eraser Modes** (`_isDrawingMode`, `_isEraserMode`) | 2-finger pinch could accidentally draw a stray stroke across the page if `GestureDetector.onPanStart` fires on the first finger. | When `_activePointers.length >= 2`, cancel/discard any in-progress `_activeStrokePoints` (`< 2` points or multi-touch detected) and disable drawing pan while pinching; keep `allowPanZoom = false` for 1-finger drawing/erasing. |
| **Overlay Dragging** (`_buildOverlayWidget`) | Dragging a text/signature/shape overlay uses `GestureDetector.onPanUpdate` with `details.delta`. At `2.0x` zoom, `details.delta` is already in local child coordinates if inside `InteractiveViewer`, **but** `.clamp(0, 260)` / `.clamp(0, 400)` in `edit_pdf_screen.dart:3971–3972` can restrict elements on larger/rotated pages. | Keep overlay `GestureDetector` inside `_buildSinglePageCard` (inside `InteractiveViewer`'s transformed child) so hit-testing and `localPosition` stay aligned with the zoomed page. |
| **Continuous Page Detection** (`_onVerticalScroll`) | `_scrollOffsetForPage` and `probeY` assume unscaled item heights; when zoomed via `InteractiveViewer` matrix, `ListView` item extents remain unscaled while `InteractiveViewer` translates/scales the viewport. | When forwarding vertical boundary overflow or jumping to pages via page controls (`_changePage`), reset or adjust vertical matrix translation consistently so `_currentPage` stays accurate. |
| **Text Selection** | `EditPdfScreen` renders pages as rasterized `Image.memory` PNGs (not selectable text layers). | No native text-selection gesture exists to break in `EditPdfScreen`; text search uses `sf.PdfTextExtractor` in memory. |
| **Multi-Tab External PDFs** (`MultiPdfViewerScreen`) | Switching tabs in `IndexedStack` must preserve each tab's `_transformController` and `_pointerCount`. | Keep `_activePointers` local to `_EditPdfScreenState` and clear `_activePointers` on `deactivate()` / `PointerCancelEvent` so a tab switch never leaves a stuck pointer count. |

---

## 6. Test Plan for Physical Android Devices

1. **Gesture & Pinch Accuracy (Small 1–3 page PDF & Large 50+ page PDF):**
   - Pinch out with two fingers centered on top-left, center, and bottom-right of a page: verify zoom expands smoothly around the finger midpoint without jumping to `(0, 0)`.
   - Pinch in from `3.0x` back to `1.0x`: verify smooth zoom-out and clean snap/clamp at `1.0x`.
   - Rapidly place two fingers asynchronously (thumb first, index finger ~50ms later): verify pinch still engages reliably and does not get hijacked by vertical scroll.
2. **One-Finger Scroll Isolation:**
   - Perform fast flicks, slow drags, and diagonal 1-finger scrolls at `1.0x`: verify zero accidental zoom changes (`_zoomLevel` remains `100%`).
   - Verify 1-finger panning at `2.0x` moves smoothly in X and Y, and transitioning across page boundaries works without losing zoom.
3. **Double-Tap Secondary Interaction:**
   - Double-tap near the bottom-right corner of a page: verify animated zoom focuses on that corner; double-tap again to return smoothly to `1.0x`.
4. **Editing & Annotation Compatibility:**
   - Enable Draw mode: verify 1-finger draws strokes accurately at both `1.0x` and `2.0x` zoom, and 2-finger pinch does not leave stray ink dots.
   - Select and drag Text, Signature, Highlight, and Sticky Note overlays while zoomed in: verify overlays stay aligned with the page content.
   - Verify Eraser mode, Undo/Redo, Rotate Page, and Continuous/Single-Page toggle.
5. **External PDF & Large File Stress Test:**
   - Open a WhatsApp PDF via `MultiPdfViewerScreen` (multiple tabs) and switch tabs while one tab is zoomed to `2.5x`.
   - Scroll rapidly through a 50+ page PDF while zooming in/out: verify no OOM crashes and smooth frame rate.

---

## 7. Expected Files to Change During Implementation

- **Primary:** `mobile/lib/features/pdf_tools/screens/edit_pdf_screen.dart` (`_buildInteractivePreviewCanvas`, `_buildSinglePageCard`, `_handleDoubleTapZoom`, `_zoomNotifier`, pointer tracking, and optional adaptive DPI rendering).
- **Optional (for consistency across tools, if approved in Phase 2):** `mobile/lib/features/pdf_tools/screens/pdf_reader_screen.dart` (add matching pinch-to-zoom `InteractiveViewer` support to the standalone Reader tool).
- **Tests:** `mobile/test/` widget test covering pinch-scale, pointer-count scroll locking, and focal double-tap behavior on `EditPdfScreen`.
