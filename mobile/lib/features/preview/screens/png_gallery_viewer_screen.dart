import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
import '../../../shared/widgets/smart_share_export_sheet.dart';
import '../../pdf_tools/services/extraction_format_engine.dart';

/// Full-featured, responsive in-app PNG Page Viewer and Gallery for JM Doxs.
/// Displays converted PDF-to-PNG pages with smooth swiping, interactive zoom,
/// double-tap zoom, thumbnail navigation strip, page info, and sharing.
class PngGalleryViewerScreen extends StatefulWidget {
  final List<PdfPagePngInfo> imageInfos;
  final int initialIndex;
  final String documentTitle;
  final int dpi;

  const PngGalleryViewerScreen({
    super.key,
    required this.imageInfos,
    this.initialIndex = 0,
    required this.documentTitle,
    required this.dpi,
  });

  @override
  State<PngGalleryViewerScreen> createState() => _PngGalleryViewerScreenState();
}

class _PngGalleryViewerScreenState extends State<PngGalleryViewerScreen> {
  late PageController _pageController;
  late int _currentIndex;
  late List<TransformationController> _transformationControllers;

  bool _showControls = true;
  final ScrollController _thumbnailScrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex.clamp(
      0,
      widget.imageInfos.isNotEmpty ? widget.imageInfos.length - 1 : 0,
    );
    _pageController = PageController(initialPage: _currentIndex);
    _transformationControllers = List.generate(
      widget.imageInfos.length,
      (_) => TransformationController(),
    );
  }

  @override
  void dispose() {
    _pageController.dispose();
    _thumbnailScrollController.dispose();
    for (final controller in _transformationControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _onPageChanged(int index) {
    setState(() {
      _currentIndex = index;
    });
    _scrollToThumbnail(index);
  }

  void _scrollToThumbnail(int index) {
    if (!_thumbnailScrollController.hasClients) return;
    const itemWidth = 64.0;
    final targetOffset = (index * itemWidth) - 100.0;
    _thumbnailScrollController.animateTo(
      targetOffset.clamp(
        0.0,
        _thumbnailScrollController.position.maxScrollExtent,
      ),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  void _goToPage(int index) {
    if (index >= 0 && index < widget.imageInfos.length) {
      setState(() => _currentIndex = index);
      if (_pageController.hasClients) {
        _pageController.animateToPage(
          index,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
        );
      }
      _scrollToThumbnail(index);
    }
  }

  void _resetZoom() {
    if (_currentIndex < _transformationControllers.length) {
      _transformationControllers[_currentIndex].value = Matrix4.identity();
    }
  }

  void _zoomIn() {
    if (_currentIndex < _transformationControllers.length) {
      final current = _transformationControllers[_currentIndex].value;
      final scale = current.getMaxScaleOnAxis();
      if (scale < 4.5) {
        _transformationControllers[_currentIndex].value = Matrix4.copy(current)
          ..multiply(Matrix4.diagonal3Values(1.3, 1.3, 1.0));
      }
    }
  }

  void _zoomOut() {
    if (_currentIndex < _transformationControllers.length) {
      final current = _transformationControllers[_currentIndex].value;
      final scale = current.getMaxScaleOnAxis();
      if (scale > 0.8) {
        _transformationControllers[_currentIndex].value = Matrix4.copy(current)
          ..multiply(Matrix4.diagonal3Values(0.75, 0.75, 1.0));
      } else {
        _resetZoom();
      }
    }
  }

  void _handleDoubleTap() {
    if (_currentIndex >= _transformationControllers.length) return;
    final controller = _transformationControllers[_currentIndex];
    final currentScale = controller.value.getMaxScaleOnAxis();

    if (currentScale > 1.2) {
      controller.value = Matrix4.identity();
    } else {
      controller.value = Matrix4.diagonal3Values(2.5, 2.5, 1.0);
    }
  }

  Future<void> _shareCurrentPage() async {
    if (widget.imageInfos.isEmpty) return;
    final info = widget.imageInfos[_currentIndex];
    await SmartShareExportSheet.show(
      context,
      file: info.file,
      title: '${widget.documentTitle}_Page_${info.pageNumber}',
    );
  }

  Future<void> _shareAllPages() async {
    if (widget.imageInfos.isEmpty) return;
    final first = widget.imageInfos.first.file;
    final extras = widget.imageInfos.skip(1).map((i) => i.file).toList();
    await SmartShareExportSheet.show(
      context,
      file: first,
      extraImages: extras,
      title: widget.documentTitle,
    );
  }

  void _showImageDetailsSheet() {
    if (widget.imageInfos.isEmpty) return;
    final info = widget.imageInfos[_currentIndex];

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(20),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.image_rounded,
                    color: AppColors.primary,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Page ${info.pageNumber} Details',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: AppColors.text,
                        ),
                      ),
                      Text(
                        '${widget.documentTitle} • PNG Image',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ],
            ),
            const Divider(height: 24),
            _buildDetailRow(
              'Page Number',
              '${info.pageNumber} of ${widget.imageInfos.length}',
            ),
            const SizedBox(height: 8),
            _buildDetailRow(
              'Image Dimensions',
              '${info.width} × ${info.height} pixels',
            ),
            const SizedBox(height: 8),
            _buildDetailRow('Raster Resolution', '${info.dpi} DPI'),
            const SizedBox(height: 8),
            _buildDetailRow('File Size', FileUtils.formatBytes(info.sizeBytes)),
            const SizedBox(height: 8),
            _buildDetailRow('Storage Location', 'JM Doxs Local Vault'),
            const SizedBox(height: 8),
            _buildDetailRow('Vault Path', info.file.path),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _shareCurrentPage();
                    },
                    icon: const Icon(Icons.share_rounded, size: 16),
                    label: const Text('Share Page'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      side: const BorderSide(color: AppColors.primary),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(ctx),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    child: const Text('Close'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static Widget _buildDetailRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.text,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.imageInfos.isEmpty) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.surface,
          foregroundColor: AppColors.text,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          title: const Text('Image Gallery'),
        ),
        body: const Center(
          child: Text(
            'No converted pages found.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      extendBodyBehindAppBar: true,
      appBar: _showControls
          ? AppBar(
              backgroundColor: AppColors.surface.withValues(alpha: 0.96),
              foregroundColor: AppColors.text,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              systemOverlayStyle: SystemUiOverlayStyle.dark,
              bottom: const PreferredSize(
                preferredSize: Size.fromHeight(1),
                child: Divider(height: 1, color: AppColors.border),
              ),
              leading: IconButton(
                icon: const Icon(
                  Icons.arrow_back_rounded,
                  color: AppColors.text,
                ),
                tooltip: 'Back to Result Screen',
                onPressed: () => Navigator.of(context).pop(),
              ),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.documentTitle,
                    style: const TextStyle(
                      color: AppColors.text,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    'Page ${_currentIndex + 1} of ${widget.imageInfos.length} • ${widget.dpi} DPI',
                    style: const TextStyle(
                      color: AppColors.primary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: 'Reset Zoom (1:1)',
                  icon: const Icon(
                    Icons.aspect_ratio_rounded,
                    color: AppColors.text,
                  ),
                  onPressed: _resetZoom,
                ),
                IconButton(
                  tooltip: 'Share Page',
                  icon: const Icon(Icons.share_rounded, color: AppColors.text),
                  onPressed: _shareCurrentPage,
                ),
                PopupMenuButton<String>(
                  icon: const Icon(
                    Icons.more_vert_rounded,
                    color: AppColors.text,
                  ),
                  tooltip: 'More Options',
                  onSelected: (val) {
                    if (val == 'share_all') {
                      _shareAllPages();
                    } else if (val == 'details') {
                      _showImageDetailsSheet();
                    }
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: 'share_all',
                      child: Row(
                        children: [
                          Icon(Icons.share_outlined, size: 18),
                          SizedBox(width: 8),
                          Text('Share All PNG Pages'),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'details',
                      child: Row(
                        children: [
                          Icon(Icons.info_outline_rounded, size: 18),
                          SizedBox(width: 8),
                          Text('Page Details'),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            )
          : null,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // PageView for swiping between converted PNG images
          GestureDetector(
            onTap: () => setState(() => _showControls = !_showControls),
            onDoubleTap: _handleDoubleTap,
            behavior: HitTestBehavior.opaque,
            child: PageView.builder(
              controller: _pageController,
              itemCount: widget.imageInfos.length,
              onPageChanged: _onPageChanged,
              itemBuilder: (context, index) {
                final info = widget.imageInfos[index];

                return InteractiveViewer(
                  transformationController: _transformationControllers[index],
                  minScale: 0.5,
                  maxScale: 5.0,
                  boundaryMargin: const EdgeInsets.all(40),
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.only(
                        top: _showControls ? 80.0 : 20.0,
                        bottom: _showControls ? 150.0 : 20.0,
                        left: 12.0,
                        right: 12.0,
                      ),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.5),
                              blurRadius: 16,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.file(
                            info.file,
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.high,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          // Top Quick Floating Controls (when app bar is shown)
          if (_showControls)
            Positioned(
              top: kToolbarHeight + MediaQuery.of(context).padding.top + 8,
              right: 16,
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.surface.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.border),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.zoom_in_rounded,
                        color: AppColors.text,
                        size: 20,
                      ),
                      tooltip: 'Zoom In',
                      onPressed: _zoomIn,
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.zoom_out_rounded,
                        color: AppColors.text,
                        size: 20,
                      ),
                      tooltip: 'Zoom Out',
                      onPressed: _zoomOut,
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.fullscreen_rounded,
                        color: AppColors.text,
                        size: 20,
                      ),
                      tooltip: 'Full Screen Mode',
                      onPressed: () => setState(() => _showControls = false),
                    ),
                  ],
                ),
              ),
            ),

          // Bottom Navigation & Thumbnail Carousel
          if (_showControls)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: EdgeInsets.fromLTRB(
                  16,
                  12,
                  16,
                  MediaQuery.of(context).padding.bottom + 12,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface.withValues(alpha: 0.96),
                  border: const Border(
                    top: BorderSide(color: AppColors.border),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 12,
                      offset: const Offset(0, -3),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Navigation Bar: Prev, Page Indicator, Next (Cleanly Centered)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          icon: const Icon(
                            Icons.chevron_left_rounded,
                            size: 28,
                          ),
                          color: _currentIndex > 0
                              ? AppColors.text
                              : AppColors.textMuted,
                          onPressed: _currentIndex > 0
                              ? () => _goToPage(_currentIndex - 1)
                              : null,
                        ),
                        const SizedBox(width: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.photo_library_rounded,
                                size: 14,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Page ${_currentIndex + 1} of ${widget.imageInfos.length}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        IconButton(
                          icon: const Icon(
                            Icons.chevron_right_rounded,
                            size: 28,
                          ),
                          color: _currentIndex < widget.imageInfos.length - 1
                              ? AppColors.text
                              : AppColors.textMuted,
                          onPressed:
                              _currentIndex < widget.imageInfos.length - 1
                              ? () => _goToPage(_currentIndex + 1)
                              : null,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Horizontal Thumbnail Strip
                    SizedBox(
                      height: 58,
                      child: ListView.separated(
                        controller: _thumbnailScrollController,
                        scrollDirection: Axis.horizontal,
                        itemCount: widget.imageInfos.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, idx) {
                          final info = widget.imageInfos[idx];
                          final isSelected = idx == _currentIndex;

                          return GestureDetector(
                            onTap: () => _goToPage(idx),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              width: 44,
                              height: 56,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: isSelected
                                      ? AppColors.primary
                                      : AppColors.border,
                                  width: isSelected ? 2.5 : 1.0,
                                ),
                                boxShadow: isSelected
                                    ? [
                                        BoxShadow(
                                          color: AppColors.primary.withValues(
                                            alpha: 0.25,
                                          ),
                                          blurRadius: 6,
                                          offset: const Offset(0, 1),
                                        ),
                                      ]
                                    : null,
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Image.file(info.file, fit: BoxFit.cover),
                                    if (isSelected)
                                      Container(
                                        color: AppColors.primary.withValues(
                                          alpha: 0.12,
                                        ),
                                      ),
                                    Positioned(
                                      bottom: 2,
                                      right: 2,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 3,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isSelected
                                              ? AppColors.primary
                                              : AppColors.text,
                                          borderRadius: BorderRadius.circular(
                                            3,
                                          ),
                                        ),
                                        child: Text(
                                          '${info.pageNumber}',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 9,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
