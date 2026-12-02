import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';

enum WatermarkPreset {
  topLeft,
  topCenter,
  topRight,
  centerLeft,
  center,
  centerRight,
  bottomLeft,
  bottomCenter,
  bottomRight,
  custom,
}

/// An interactive PDF page preview that renders the real PDF page raster background
/// and provides bidirectional coordinate transformation between screen pixels
/// and PDF points (72 DPI) for text and image watermarks.
class InteractiveWatermarkPreview extends StatefulWidget {
  final File? pdfFile;
  final int currentPage; // 1-based index
  final int totalPages;
  final ValueChanged<int>? onPageChanged;

  final bool isImage;
  final String text;
  final double fontSize;
  final Color textColor;
  final Uint8List? imageBytes;
  final File? imageFile;

  final double opacity; // 0.0 - 1.0
  final double rotationDegrees; // -180 to 180 or 0 to 360
  final double elementX; // PDF points
  final double elementY; // PDF points
  final double elementWidth; // PDF points
  final double elementHeight; // PDF points
  final bool maintainAspectRatio;

  final ValueChanged<Rect> onElementChanged;
  final VoidCallback? onResetPosition;

  const InteractiveWatermarkPreview({
    super.key,
    required this.pdfFile,
    this.currentPage = 1,
    this.totalPages = 1,
    this.onPageChanged,
    required this.isImage,
    required this.text,
    required this.fontSize,
    required this.textColor,
    this.imageBytes,
    this.imageFile,
    required this.opacity,
    required this.rotationDegrees,
    required this.elementX,
    required this.elementY,
    required this.elementWidth,
    required this.elementHeight,
    this.maintainAspectRatio = true,
    required this.onElementChanged,
    this.onResetPosition,
  });

  @override
  State<InteractiveWatermarkPreview> createState() =>
      _InteractiveWatermarkPreviewState();
}

class _InteractiveWatermarkPreviewState
    extends State<InteractiveWatermarkPreview> {
  Uint8List? _pageImageBytes;
  bool _isLoadingRaster = false;
  double _pdfPageWidth = 595.28; // Standard A4 width
  double _pdfPageHeight = 841.89; // Standard A4 height
  bool _isSelected = true;

  bool _isSnappedH = false;
  bool _isSnappedV = false;

  @override
  void initState() {
    super.initState();
    _loadPageDimensionsAndRaster();
  }

  @override
  void didUpdateWidget(covariant InteractiveWatermarkPreview oldWidget) {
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

      // Read exact page dimensions from Syncfusion PDF
      final doc = sf.PdfDocument(inputBytes: bytes);
      if (doc.pages.count >= widget.currentPage && widget.currentPage >= 1) {
        final page = doc.pages[widget.currentPage - 1];
        _pdfPageWidth = page.size.width;
        _pdfPageHeight = page.size.height;
      }
      doc.dispose();

      // Rasterize page preview image if printing service is available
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

  void applyPreset(WatermarkPreset preset) {
    const margin = 36.0; // 0.5 inch margins
    double newX = widget.elementX;
    double newY = widget.elementY;

    switch (preset) {
      case WatermarkPreset.topLeft:
        newX = margin;
        newY = margin;
        break;
      case WatermarkPreset.topCenter:
        newX = (_pdfPageWidth - widget.elementWidth) / 2;
        newY = margin;
        break;
      case WatermarkPreset.topRight:
        newX = _pdfPageWidth - widget.elementWidth - margin;
        newY = margin;
        break;
      case WatermarkPreset.centerLeft:
        newX = margin;
        newY = (_pdfPageHeight - widget.elementHeight) / 2;
        break;
      case WatermarkPreset.center:
        newX = (_pdfPageWidth - widget.elementWidth) / 2;
        newY = (_pdfPageHeight - widget.elementHeight) / 2;
        break;
      case WatermarkPreset.centerRight:
        newX = _pdfPageWidth - widget.elementWidth - margin;
        newY = (_pdfPageHeight - widget.elementHeight) / 2;
        break;
      case WatermarkPreset.bottomLeft:
        newX = margin;
        newY = _pdfPageHeight - widget.elementHeight - margin;
        break;
      case WatermarkPreset.bottomCenter:
        newX = (_pdfPageWidth - widget.elementWidth) / 2;
        newY = _pdfPageHeight - widget.elementHeight - margin;
        break;
      case WatermarkPreset.bottomRight:
        newX = _pdfPageWidth - widget.elementWidth - margin;
        newY = _pdfPageHeight - widget.elementHeight - margin;
        break;
      case WatermarkPreset.custom:
        return;
    }

    newX = newX.clamp(0.0, max(0.0, _pdfPageWidth - widget.elementWidth));
    newY = newY.clamp(0.0, max(0.0, _pdfPageHeight - widget.elementHeight));

    setState(() {
      _isSnappedH =
          (preset == WatermarkPreset.topCenter ||
          preset == WatermarkPreset.center ||
          preset == WatermarkPreset.bottomCenter);
      _isSnappedV =
          (preset == WatermarkPreset.centerLeft ||
          preset == WatermarkPreset.center ||
          preset == WatermarkPreset.centerRight);
    });

    widget.onElementChanged(
      Rect.fromLTWH(newX, newY, widget.elementWidth, widget.elementHeight),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Interactive Controls Header
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Row(
                children: [
                  const Icon(
                    Icons.touch_app_rounded,
                    color: AppColors.primary,
                    size: 18,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Page ${widget.currentPage} Live Canvas',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: AppColors.textPrimary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'Drag & Resize',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Row(
              children: [
                if (widget.onResetPosition != null)
                  IconButton(
                    icon: const Icon(
                      Icons.restart_alt_rounded,
                      size: 19,
                      color: AppColors.textSecondary,
                    ),
                    tooltip: 'Reset to Center',
                    onPressed: () {
                      applyPreset(WatermarkPreset.center);
                      widget.onResetPosition?.call();
                    },
                  ),
                if (widget.totalPages > 1 && widget.onPageChanged != null)
                  Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.chevron_left_rounded, size: 20),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onPressed: widget.currentPage > 1
                            ? () =>
                                  widget.onPageChanged!(widget.currentPage - 1)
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
                            ? () =>
                                  widget.onPageChanged!(widget.currentPage + 1)
                            : null,
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),

        // Quick Presets Bar
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _buildPresetPill(
                'Center',
                () => applyPreset(WatermarkPreset.center),
              ),
              const SizedBox(width: 6),
              _buildPresetPill(
                'Top Left',
                () => applyPreset(WatermarkPreset.topLeft),
              ),
              const SizedBox(width: 6),
              _buildPresetPill(
                'Top Center',
                () => applyPreset(WatermarkPreset.topCenter),
              ),
              const SizedBox(width: 6),
              _buildPresetPill(
                'Top Right',
                () => applyPreset(WatermarkPreset.topRight),
              ),
              const SizedBox(width: 6),
              _buildPresetPill(
                'Center Left',
                () => applyPreset(WatermarkPreset.centerLeft),
              ),
              const SizedBox(width: 6),
              _buildPresetPill(
                'Center Right',
                () => applyPreset(WatermarkPreset.centerRight),
              ),
              const SizedBox(width: 6),
              _buildPresetPill(
                'Bottom Left',
                () => applyPreset(WatermarkPreset.bottomLeft),
              ),
              const SizedBox(width: 6),
              _buildPresetPill(
                'Bottom Center',
                () => applyPreset(WatermarkPreset.bottomCenter),
              ),
              const SizedBox(width: 6),
              _buildPresetPill(
                'Bottom Right',
                () => applyPreset(WatermarkPreset.bottomRight),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Live Interactive Canvas Viewport
        Container(
          height: 380,
          width: double.infinity,
          decoration: BoxDecoration(
            color: const Color(
              0xFF0F1E17,
            ), // Deep slate-dark background for high contrast
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
          ),
          child: LayoutBuilder(
            builder: (ctx, constraints) {
              final containerW = constraints.maxWidth - 28;
              final containerH = constraints.maxHeight - 28;

              final scaleX = containerW / _pdfPageWidth;
              final scaleY = containerH / _pdfPageHeight;
              final scale = min(scaleX, scaleY);

              final renderW = _pdfPageWidth * scale;
              final renderH = _pdfPageHeight * scale;

              // Screen coordinates for element
              final elemScreenX = (widget.elementX * scale)
                  .clamp(0.0, max(0.0, renderW - (widget.elementWidth * scale)))
                  .toDouble();
              final elemScreenY = (widget.elementY * scale)
                  .clamp(
                    0.0,
                    max(0.0, renderH - (widget.elementHeight * scale)),
                  )
                  .toDouble();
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
                        color: Colors.black.withValues(alpha: 0.35),
                        blurRadius: 14,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // Rendered PDF Page Background or Document Mockup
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
                        // Clean Document Canvas Mockup
                        Positioned.fill(
                          child: Padding(
                            padding: const EdgeInsets.all(16.0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: renderW * 0.45,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: Colors.grey.shade300,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                                const SizedBox(height: 14),
                                for (int i = 0; i < 7; i++) ...[
                                  Container(
                                    width: (i % 2 == 0)
                                        ? renderW * 0.85
                                        : renderW * 0.70,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: Colors.grey.shade200,
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                ],
                              ],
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
                            color: Colors.black.withValues(alpha: 0.6),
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

                      // Snap-to-Center Horizontal Guideline
                      if (_isSnappedH)
                        Positioned(
                          left: renderW / 2,
                          top: 0,
                          bottom: 0,
                          child: Container(
                            width: 1,
                            color: const Color(0xFF39FF14)
                                .withValues(alpha: 0.8),
                          ),
                        ),

                      // Snap-to-Center Vertical Guideline
                      if (_isSnappedV)
                        Positioned(
                          top: renderH / 2,
                          left: 0,
                          right: 0,
                          child: Container(
                            height: 1,
                            color: const Color(0xFF39FF14)
                                .withValues(alpha: 0.8),
                          ),
                        ),

                      // Draggable & Resizable Element Overlay
                      Positioned(
                        left: elemScreenX,
                        top: elemScreenY,
                        width: elemScreenW,
                        height: elemScreenH,
                        child: GestureDetector(
                          onTap: () {
                            setState(() => _isSelected = !_isSelected);
                          },
                          onPanUpdate: (details) {
                            final deltaPdfX = details.delta.dx / scale;
                            final deltaPdfY = details.delta.dy / scale;

                            double newX = widget.elementX + deltaPdfX;
                            double newY = widget.elementY + deltaPdfY;

                            // Snap-to-center logic
                            final centerX = newX + widget.elementWidth / 2;
                            final centerY = newY + widget.elementHeight / 2;
                            final targetCenterX = _pdfPageWidth / 2;
                            final targetCenterY = _pdfPageHeight / 2;

                            bool snappedH = false;
                            bool snappedV = false;

                            if ((centerX - targetCenterX).abs() < 12.0) {
                              newX = targetCenterX - widget.elementWidth / 2;
                              snappedH = true;
                            }
                            if ((centerY - targetCenterY).abs() < 12.0) {
                              newY = targetCenterY - widget.elementHeight / 2;
                              snappedV = true;
                            }

                            newX = newX.clamp(
                              0.0,
                              max(0.0, _pdfPageWidth - widget.elementWidth),
                            );
                            newY = newY.clamp(
                              0.0,
                              max(0.0, _pdfPageHeight - widget.elementHeight),
                            );

                            setState(() {
                              _isSnappedH = snappedH;
                              _isSnappedV = snappedV;
                            });

                            widget.onElementChanged(
                              Rect.fromLTWH(
                                newX,
                                newY,
                                widget.elementWidth,
                                widget.elementHeight,
                              ),
                            );
                          },
                          onPanEnd: (_) {
                            setState(() {
                              _isSnappedH = false;
                              _isSnappedV = false;
                            });
                          },
                          child: Container(
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: _isSelected
                                    ? const Color(0xFF00A844)
                                    : Colors.transparent,
                                width: _isSelected ? 2.0 : 0.0,
                              ),
                              borderRadius: BorderRadius.circular(4),
                              color: _isSelected
                                  ? const Color(0xFF00A844)
                                        .withValues(alpha: 0.08)
                                  : Colors.transparent,
                            ),
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                // Inner Watermark Content with Rotation and Opacity
                                Positioned.fill(
                                  child: Center(
                                    child: Transform.rotate(
                                      angle:
                                          widget.rotationDegrees * (pi / 180.0),
                                      alignment: Alignment.center,
                                      child: Opacity(
                                        opacity: widget.opacity.clamp(0.0, 1.0),
                                        child: _buildWatermarkInnerChild(scale),
                                      ),
                                    ),
                                  ),
                                ),

                                // Selection Handles (Corners)
                                if (_isSelected) ...[
                                  _buildCornerHandle(top: -4, left: -4),
                                  _buildCornerHandle(top: -4, right: -4),
                                  _buildCornerHandle(bottom: -4, left: -4),

                                  // Active Resize Handle (Bottom-Right)
                                  Positioned(
                                    right: -8,
                                    bottom: -8,
                                    child: GestureDetector(
                                      onPanUpdate: (details) {
                                        final deltaW = details.delta.dx / scale;
                                        final deltaH = details.delta.dy / scale;

                                        double newW =
                                            (widget.elementWidth + deltaW)
                                                .clamp(
                                                  30.0,
                                                  _pdfPageWidth -
                                                      widget.elementX,
                                                );
                                        double newH;
                                        if (widget.isImage &&
                                            widget.maintainAspectRatio) {
                                          final aspect = widget.elementWidth > 0
                                              ? (widget.elementHeight /
                                                    widget.elementWidth)
                                              : 1.0;
                                          newH = (newW * aspect).clamp(
                                            20.0,
                                            _pdfPageHeight - widget.elementY,
                                          );
                                        } else {
                                          newH = (widget.elementHeight + deltaH)
                                              .clamp(
                                                20.0,
                                                _pdfPageHeight -
                                                    widget.elementY,
                                              );
                                        }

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
                                        width: 22,
                                        height: 22,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF00A844),
                                          shape: BoxShape.circle,
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black.withValues(
                                                alpha: 0.3,
                                              ),
                                              blurRadius: 4,
                                            ),
                                          ],
                                        ),
                                        child: const Icon(
                                          Icons.open_in_full_rounded,
                                          size: 12,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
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

  Widget _buildWatermarkInnerChild(double scale) {
    if (widget.isImage) {
      if (widget.imageBytes != null && widget.imageBytes!.isNotEmpty) {
        return Image.memory(widget.imageBytes!, fit: BoxFit.contain);
      } else if (widget.imageFile != null && widget.imageFile!.existsSync()) {
        return Image.file(widget.imageFile!, fit: BoxFit.contain);
      } else {
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.image_outlined,
              size: 36 * scale,
              color: const Color(0xFF00A844),
            ),
            const SizedBox(height: 4),
            Text(
              'IMAGE LOGO',
              style: TextStyle(
                fontSize: 10 * scale,
                fontWeight: FontWeight.bold,
                color: const Color(0xFF00A844),
              ),
            ),
          ],
        );
      }
    } else {
      return Text(
        widget.text.isNotEmpty ? widget.text : 'CONFIDENTIAL',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: max(8.0, widget.fontSize * scale),
          fontWeight: FontWeight.w900,
          color: widget.textColor,
          letterSpacing: 2.0 * scale,
        ),
      );
    }
  }

  Widget _buildCornerHandle({
    double? top,
    double? bottom,
    double? left,
    double? right,
  }) {
    return Positioned(
      top: top,
      bottom: bottom,
      left: left,
      right: right,
      child: Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: const Color(0xFF00A844), width: 1.5),
          shape: BoxShape.rectangle,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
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
