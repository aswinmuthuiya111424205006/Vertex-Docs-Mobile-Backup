import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';

enum PlacementPreset {
  bottomRight,
  bottomLeft,
  center,
  topRight,
  topLeft,
  custom,
}

/// An interactive PDF page preview that renders the real PDF page raster background
/// and provides bidirectional coordinate transformation between screen pixels
/// and PDF points (72 DPI).
class InteractivePdfOverlayPreview extends StatefulWidget {
  final File? pdfFile;
  final int currentPage; // 1-based index
  final double elementX; // PDF points
  final double elementY; // PDF points
  final double elementWidth; // PDF points
  final double elementHeight; // PDF points
  final double elementRotation; // Degrees
  final Widget? overlayChild;
  final ValueChanged<Rect> onElementChanged;
  final ValueChanged<int>? onPageChanged;
  final int totalPages;
  final String label;

  const InteractivePdfOverlayPreview({
    super.key,
    required this.pdfFile,
    required this.currentPage,
    required this.elementX,
    required this.elementY,
    required this.elementWidth,
    required this.elementHeight,
    this.elementRotation = 0,
    this.overlayChild,
    required this.onElementChanged,
    this.onPageChanged,
    this.totalPages = 1,
    this.label = 'Signature',
  });

  @override
  State<InteractivePdfOverlayPreview> createState() =>
      _InteractivePdfOverlayPreviewState();
}

class _InteractivePdfOverlayPreviewState
    extends State<InteractivePdfOverlayPreview> {
  Uint8List? _pageImageBytes;
  bool _isLoadingRaster = false;
  double _pdfPageWidth = 595.28; // Default A4
  double _pdfPageHeight = 841.89;

  @override
  void initState() {
    super.initState();
    _loadPageDimensionsAndRaster();
  }

  @override
  void didUpdateWidget(covariant InteractivePdfOverlayPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pdfFile?.path != widget.pdfFile?.path ||
        oldWidget.currentPage != widget.currentPage) {
      _loadPageDimensionsAndRaster();
    }
  }

  Future<void> _loadPageDimensionsAndRaster() async {
    if (widget.pdfFile == null || !await widget.pdfFile!.exists()) return;

    setState(() => _isLoadingRaster = true);
    try {
      final bytes = await widget.pdfFile!.readAsBytes();
      if (bytes.isEmpty) return;

      // 1. Get exact page dimensions from Syncfusion PDF
      final doc = sf.PdfDocument(inputBytes: bytes);
      if (doc.pages.count >= widget.currentPage && widget.currentPage >= 1) {
        final page = doc.pages[widget.currentPage - 1];
        _pdfPageWidth = page.size.width;
        _pdfPageHeight = page.size.height;
      }
      doc.dispose();

      // 2. Rasterize page preview image
      Uint8List? rasterBytes;
      try {
        final pageIndex = (widget.currentPage - 1)
            .clamp(0, max(0, widget.totalPages - 1))
            .toInt();
        await for (final page in Printing.raster(
          bytes,
          pages: [pageIndex],
          dpi: 100,
        )) {
          rasterBytes = await page.toPng();
          break;
        }
      } catch (_) {}

      if (mounted) {
        setState(() {
          _pageImageBytes = rasterBytes;
          _isLoadingRaster = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingRaster = false);
    }
  }

  void applyPreset(PlacementPreset preset) {
    const margin = 36.0; // 0.5 inch margins
    double newX = widget.elementX;
    double newY = widget.elementY;

    switch (preset) {
      case PlacementPreset.bottomRight:
        newX = _pdfPageWidth - widget.elementWidth - margin;
        newY = _pdfPageHeight - widget.elementHeight - margin;
        break;
      case PlacementPreset.bottomLeft:
        newX = margin;
        newY = _pdfPageHeight - widget.elementHeight - margin;
        break;
      case PlacementPreset.center:
        newX = (_pdfPageWidth - widget.elementWidth) / 2;
        newY = (_pdfPageHeight - widget.elementHeight) / 2;
        break;
      case PlacementPreset.topRight:
        newX = _pdfPageWidth - widget.elementWidth - margin;
        newY = margin;
        break;
      case PlacementPreset.topLeft:
        newX = margin;
        newY = margin;
        break;
      case PlacementPreset.custom:
        return;
    }

    newX = newX.clamp(0.0, max(0.0, _pdfPageWidth - widget.elementWidth));
    newY = newY.clamp(0.0, max(0.0, _pdfPageHeight - widget.elementHeight));

    widget.onElementChanged(
      Rect.fromLTWH(newX, newY, widget.elementWidth, widget.elementHeight),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header & Quick Presets
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.touch_app_rounded,
                  color: AppColors.primary,
                  size: 18,
                ),
                const SizedBox(width: 6),
                Text(
                  '${widget.label} Placement on Page ${widget.currentPage}',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
            if (widget.totalPages > 1 && widget.onPageChanged != null)
              Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.chevron_left_rounded, size: 20),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: widget.currentPage > 1
                        ? () => widget.onPageChanged!(widget.currentPage - 1)
                        : null,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${widget.currentPage}/${widget.totalPages}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    icon: const Icon(Icons.chevron_right_rounded, size: 20),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: widget.currentPage < widget.totalPages
                        ? () => widget.onPageChanged!(widget.currentPage + 1)
                        : null,
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 8),

        // Presets bar
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _buildPresetPill(
                'Bottom Right',
                () => applyPreset(PlacementPreset.bottomRight),
              ),
              const SizedBox(width: 6),
              _buildPresetPill(
                'Bottom Left',
                () => applyPreset(PlacementPreset.bottomLeft),
              ),
              const SizedBox(width: 6),
              _buildPresetPill(
                'Center',
                () => applyPreset(PlacementPreset.center),
              ),
              const SizedBox(width: 6),
              _buildPresetPill(
                'Top Right',
                () => applyPreset(PlacementPreset.topRight),
              ),
              const SizedBox(width: 6),
              _buildPresetPill(
                'Top Left',
                () => applyPreset(PlacementPreset.topLeft),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Interactive Page Viewport Container
        Container(
          height: 380,
          width: double.infinity,
          decoration: BoxDecoration(
            color: const Color(0xFFF1F3F9),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: LayoutBuilder(
            builder: (ctx, constraints) {
              final containerW = constraints.maxWidth - 24;
              final containerH = constraints.maxHeight - 24;

              final scaleX = containerW / _pdfPageWidth;
              final scaleY = containerH / _pdfPageHeight;
              final scale = min(scaleX, scaleY);

              final renderW = _pdfPageWidth * scale;
              final renderH = _pdfPageHeight * scale;

              // Screen coordinates for element
              final elemScreenX = (widget.elementX * scale).clamp(
                0.0,
                renderW - (widget.elementWidth * scale),
              );
              final elemScreenY = (widget.elementY * scale).clamp(
                0.0,
                renderH - (widget.elementHeight * scale),
              );
              final elemScreenW = max(30.0, widget.elementWidth * scale);
              final elemScreenH = max(20.0, widget.elementHeight * scale);

              return Center(
                child: Container(
                  width: renderW,
                  height: renderH,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(4),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.12),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Stack(
                    children: [
                      // Rendered PDF Page Background
                      if (_pageImageBytes != null)
                        Positioned.fill(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: Image.memory(
                              _pageImageBytes!,
                              fit: BoxFit.contain,
                            ),
                          ),
                        )
                      else if (_isLoadingRaster)
                        const Center(
                          child: SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.primary,
                            ),
                          ),
                        )
                      else
                        Center(
                          child: Text(
                            'Page ${widget.currentPage}\n(${_pdfPageWidth.toInt()} × ${_pdfPageHeight.toInt()} pt)',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ),

                      // Dimension Indicator Top-Left
                      Positioned(
                        top: 6,
                        left: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '${_pdfPageWidth.toInt()} × ${_pdfPageHeight.toInt()} pt',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),

                      // Draggable & Resizable Element Overlay
                      Positioned(
                        left: elemScreenX,
                        top: elemScreenY,
                        width: elemScreenW,
                        height: elemScreenH,
                        child: GestureDetector(
                          onPanUpdate: (details) {
                            final deltaPdfX = details.delta.dx / scale;
                            final deltaPdfY = details.delta.dy / scale;

                            final newX = (widget.elementX + deltaPdfX)
                                .clamp(
                                  0.0,
                                  max(0.0, _pdfPageWidth - widget.elementWidth),
                                )
                                .toDouble();
                            final newY = (widget.elementY + deltaPdfY)
                                .clamp(
                                  0.0,
                                  max(
                                    0.0,
                                    _pdfPageHeight - widget.elementHeight,
                                  ),
                                )
                                .toDouble();

                            widget.onElementChanged(
                              Rect.fromLTWH(
                                newX,
                                newY,
                                widget.elementWidth,
                                widget.elementHeight,
                              ),
                            );
                          },
                          child: Container(
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: AppColors.primary,
                                width: 1.5,
                              ),
                              borderRadius: BorderRadius.circular(4),
                              color: AppColors.primary.withValues(alpha: 0.12),
                            ),
                            child: Stack(
                              children: [
                                // Element Inner Child
                                if (widget.overlayChild != null)
                                  Positioned.fill(
                                    child: Padding(
                                      padding: const EdgeInsets.all(2.0),
                                      child: Transform.rotate(
                                        angle:
                                            widget.elementRotation *
                                            (pi / 180.0),
                                        alignment: Alignment.center,
                                        child: widget.overlayChild!,
                                      ),
                                    ),
                                  )
                                else
                                  Center(
                                    child: Transform.rotate(
                                      angle:
                                          widget.elementRotation * (pi / 180.0),
                                      alignment: Alignment.center,
                                      child: Text(
                                        widget.label,
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: AppColors.primary,
                                        ),
                                      ),
                                    ),
                                  ),

                                // Resize Handle (Bottom-Right)
                                Positioned(
                                  right: 0,
                                  bottom: 0,
                                  child: GestureDetector(
                                    onPanUpdate: (details) {
                                      final deltaW = details.delta.dx / scale;
                                      final deltaH = details.delta.dy / scale;

                                      final newW =
                                          (widget.elementWidth + deltaW).clamp(
                                            40.0,
                                            _pdfPageWidth - widget.elementX,
                                          );
                                      final newH =
                                          (widget.elementHeight + deltaH).clamp(
                                            20.0,
                                            _pdfPageHeight - widget.elementY,
                                          );

                                      widget.onElementChanged(
                                        Rect.fromLTWH(
                                          widget.elementX,
                                          widget.elementY,
                                          newW,
                                          newH,
                                        ),
                                      );
                                    },
                                    child: Container(
                                      width: 18,
                                      height: 18,
                                      decoration: const BoxDecoration(
                                        color: AppColors.primary,
                                        borderRadius: BorderRadius.only(
                                          topLeft: Radius.circular(4),
                                          bottomRight: Radius.circular(4),
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.open_in_full_rounded,
                                        size: 10,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildPresetPill(String title, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.border),
        ),
        child: Text(
          title,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
      ),
    );
  }
}
