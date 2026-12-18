import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';

import '../../../core/constants/app_colors.dart';

class PdfTranslationPreviewPanel extends StatefulWidget {
  final Uint8List? originalPdfBytes;
  final Uint8List? translatedPdfBytes;
  final String? translatedPdfPath;
  final int totalPages;
  final Widget textSideBySideFallback;
  final Widget translatedTextFallback;
  final Widget originalTextFallback;

  const PdfTranslationPreviewPanel({
    super.key,
    required this.originalPdfBytes,
    required this.translatedPdfBytes,
    required this.translatedPdfPath,
    required this.totalPages,
    required this.textSideBySideFallback,
    required this.translatedTextFallback,
    required this.originalTextFallback,
  });

  @override
  State<PdfTranslationPreviewPanel> createState() =>
      _PdfTranslationPreviewPanelState();
}

class _PdfTranslationPreviewPanelState
    extends State<PdfTranslationPreviewPanel> {
  int _currentPage = 0; // 0-indexed
  int _viewMode = 0; // 0: Side-by-side, 1: Translated, 2: Original
  bool _showTextMode = false;
  double _zoom = 1.0;

  Uint8List? _loadedTranslatedBytes;
  final Map<String, Uint8List> _rasterCache = {};

  @override
  void initState() {
    super.initState();
    _resolveTranslatedBytes();
  }

  @override
  void didUpdateWidget(covariant PdfTranslationPreviewPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.translatedPdfPath != widget.translatedPdfPath ||
        oldWidget.translatedPdfBytes != widget.translatedPdfBytes ||
        oldWidget.originalPdfBytes != widget.originalPdfBytes) {
      _rasterCache.clear();
      _currentPage = 0;
      _resolveTranslatedBytes();
    }
  }

  Future<void> _resolveTranslatedBytes() async {
    if (widget.translatedPdfBytes != null &&
        widget.translatedPdfBytes!.isNotEmpty) {
      if (mounted) {
        setState(() => _loadedTranslatedBytes = widget.translatedPdfBytes);
      }
      return;
    }
    if (widget.translatedPdfPath != null &&
        widget.translatedPdfPath!.isNotEmpty) {
      final f = File(widget.translatedPdfPath!);
      if (await f.exists()) {
        final bytes = await f.readAsBytes();
        if (mounted) {
          setState(() => _loadedTranslatedBytes = bytes);
        }
      }
    }
  }

  Future<Uint8List?> _renderPagePng(
    String kind,
    Uint8List? pdfBytes,
    int pageIndex,
  ) async {
    if (pdfBytes == null || pdfBytes.isEmpty) return null;
    final key = '${kind}_${pdfBytes.length}_$pageIndex';
    if (_rasterCache.containsKey(key)) return _rasterCache[key];

    try {
      await for (final page in Printing.raster(
        pdfBytes,
        pages: [pageIndex],
        dpi: 130,
      )) {
        final png = await page.toPng();
        _rasterCache[key] = png;
        return png;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  Widget _buildPdfPageCard(String label, String kind, Uint8List? bytes) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            color: kind == 'trans'
                ? AppColors.forestGreen.withValues(alpha: 0.1)
                : Colors.grey.shade100,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: kind == 'trans'
                    ? AppColors.forestGreen
                    : Colors.grey.shade800,
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<Uint8List?>(
              future: _renderPagePng(kind, bytes, _currentPage),
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.emeraldGreen,
                    ),
                  );
                }
                final png = snap.data;
                if (png == null) {
                  return Center(
                    child: Text(
                      'PDF page preview unavailable',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  );
                }
                return InteractiveViewer(
                  minScale: 0.8,
                  maxScale: 4.0,
                  child: Transform.scale(
                    scale: _zoom,
                    child: Image.memory(png, fit: BoxFit.contain),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pageCount = widget.totalPages > 0 ? widget.totalPages : 1;
    final hasPdfPreview =
        _loadedTranslatedBytes != null || widget.originalPdfBytes != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // View toggle bar + Text/Visual switch
        Wrap(
          spacing: 6,
          runSpacing: 6,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('Side-by-Side')),
                ButtonSegment(value: 1, label: Text('Translated')),
                ButtonSegment(value: 2, label: Text('Original')),
              ],
              selected: {_viewMode},
              onSelectionChanged: (s) => setState(() => _viewMode = s.first),
              style: ButtonStyle(
                visualDensity: VisualDensity.compact,
                textStyle: WidgetStateProperty.all(
                  const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            if (hasPdfPreview)
              FilterChip(
                label: Text(_showTextMode ? 'PDF View' : 'Text View'),
                selected: _showTextMode,
                onSelected: (v) => setState(() => _showTextMode = v),
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
        const SizedBox(height: 8),

        // Page navigation & Zoom controls when in Visual PDF mode
        if (hasPdfPreview && !_showTextMode) ...[
          Row(
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: _currentPage > 0
                    ? () => setState(() => _currentPage--)
                    : null,
                icon: const Icon(Icons.chevron_left_rounded),
                tooltip: 'Previous Page',
              ),
              Text(
                'Page ${_currentPage + 1} / $pageCount',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: _currentPage + 1 < pageCount
                    ? () => setState(() => _currentPage++)
                    : null,
                icon: const Icon(Icons.chevron_right_rounded),
                tooltip: 'Next Page',
              ),
              const Spacer(),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: _zoom > 0.8
                    ? () => setState(() => _zoom = (_zoom - 0.25).clamp(0.8, 3.0))
                    : null,
                icon: const Icon(Icons.zoom_out_rounded, size: 19),
                tooltip: 'Zoom Out',
              ),
              Text(
                '${(_zoom * 100).round()}%',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: _zoom < 3.0
                    ? () => setState(() => _zoom = (_zoom + 0.25).clamp(0.8, 3.0))
                    : null,
                icon: const Icon(Icons.zoom_in_rounded, size: 19),
                tooltip: 'Zoom In',
              ),
            ],
          ),
          const SizedBox(height: 6),
        ],

        // Preview viewport
        SizedBox(
          height: 360,
          child: (!hasPdfPreview || _showTextMode)
              ? (_viewMode == 0
                    ? widget.textSideBySideFallback
                    : _viewMode == 1
                    ? widget.translatedTextFallback
                    : widget.originalTextFallback)
              : (_viewMode == 0
                    ? Row(
                        children: [
                          Expanded(
                            child: _buildPdfPageCard(
                              'Original PDF',
                              'orig',
                              widget.originalPdfBytes,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _buildPdfPageCard(
                              'Translated PDF',
                              'trans',
                              _loadedTranslatedBytes,
                            ),
                          ),
                        ],
                      )
                    : _viewMode == 1
                    ? _buildPdfPageCard(
                        'Translated PDF (Layout Preserved)',
                        'trans',
                        _loadedTranslatedBytes,
                      )
                    : _buildPdfPageCard(
                        'Original PDF',
                        'orig',
                        widget.originalPdfBytes,
                      )),
        ),
      ],
    );
  }
}
