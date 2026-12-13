import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/providers/document_provider.dart';
import '../services/scan_to_pdf_engine.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/operation_insight_card.dart';
import '../widgets/pdf_success_result_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

class ScannedPageItem {
  final File file;
  final String originalName;
  final int sizeBytes;
  int rotation; // 0, 90, 180, 270

  ScannedPageItem({
    required this.file,
    required this.originalName,
    required this.sizeBytes,
    this.rotation = 0,
  });
}

class ScanToPdfScreen extends StatefulWidget {
  const ScanToPdfScreen({super.key});

  @override
  State<ScanToPdfScreen> createState() => _ScanToPdfScreenState();
}

class _ScanToPdfScreenState extends State<ScanToPdfScreen> {
  final List<ScannedPageItem> _scannedPages = [];
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _titleController = TextEditingController();

  bool _fitToA4 = true;
  bool _isProcessing = false;
  String _processingStep = 'Preparing images...';
  double _processingProgress = 0.0;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _titleController.text =
        'Scanned_Document_${DateTime.now().millisecondsSinceEpoch % 10000}';
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  int get _totalSizeBytes =>
      _scannedPages.fold(0, (sum, item) => sum + item.sizeBytes);

  Future<void> _captureFromCamera() async {
    try {
      final XFile? photo = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 85,
      );

      if (photo != null) {
        final file = File(photo.path);
        final size = await file.length();
        setState(() {
          _scannedPages.add(
            ScannedPageItem(
              file: file,
              originalName: photo.name,
              sizeBytes: size,
            ),
          );
          _errorMessage = null;
        });
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Camera capture error: $e';
      });
    }
  }

  Future<void> _pickFromGallery() async {
    try {
      final List<XFile> images = await _picker.pickMultiImage(imageQuality: 85);

      if (images.isNotEmpty) {
        final List<ScannedPageItem> newItems = [];
        for (final img in images) {
          final file = File(img.path);
          final size = await file.length();
          newItems.add(
            ScannedPageItem(
              file: file,
              originalName: img.name,
              sizeBytes: size,
            ),
          );
        }
        setState(() {
          _scannedPages.addAll(newItems);
          _errorMessage = null;
        });
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Gallery pick error: $e';
      });
    }
  }

  void _rotatePage(int index) {
    setState(() {
      final it = _scannedPages[index];
      it.rotation = (it.rotation + 90) % 360;
    });
  }

  void _removePage(int index) {
    setState(() {
      _scannedPages.removeAt(index);
    });
  }

  Future<void> _generatePdf() async {
    if (_scannedPages.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please capture or select at least 1 image to convert.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    setState(() {
      _isProcessing = true;
      _processingStep = 'Preparing images...';
      _processingProgress = 0.2;
      _errorMessage = null;
    });

    try {
      final title = _titleController.text.trim().isNotEmpty
          ? _titleController.text.trim()
          : 'Scanned_Document_${DateTime.now().millisecondsSinceEpoch % 10000}';

      final files = _scannedPages.map((p) => p.file).toList();
      final docProvider = context.read<DocumentProvider>();
      final result = await ScanToPdfEngine.process(
        imageFiles: files,
        outputTitle: title,
        fitToA4: _fitToA4,
        currentUsedBytes: docProvider.actualVaultUsageBytes,
        onProgress: (p, s) {
          if (mounted) {
            setState(() {
              _processingProgress = p;
              _processingStep = s;
            });
          }
        },
      );

      if (mounted) {
        await docProvider.addDocument(result.document);
      }

      setState(() => _isProcessing = false);

      if (mounted) {
        PdfSuccessResultSheet.show(
          context,
          document: result.document,
          pageCount: result.pageCount,
          toolTitle: 'Scan to PDF',
          customNote:
              'Created multi-page PDF from ${_scannedPages.length} scanned photos.',
        );
      }
    } catch (e) {
      setState(() {
        _isProcessing = false;
        _errorMessage = e.toString().replaceAll('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: ToolAppBar(
        title: 'Scan to PDF',
        actions: [
          if (_scannedPages.isNotEmpty)
            TextButton(
              onPressed: () => setState(() => _scannedPages.clear()),
              child: const Text(
                'Clear',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: _scannedPages.isNotEmpty
          ? FixedBottomActionBar(
              label: 'Generate ${_scannedPages.length}-Page PDF',
              icon: Icons.picture_as_pdf_rounded,
              onPressed: !_isProcessing ? _generatePdf : null,
              isLoading: _isProcessing,
              summaryText:
                  '${_scannedPages.length} scanned images • ${FileUtils.formatBytes(_totalSizeBytes)}',
            )
          : null,
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildActionButtons(),
                const SizedBox(height: 16),

                if (_scannedPages.isEmpty)
                  _buildEmptyState()
                else ...[
                  OperationInsightCard(
                    title: 'Scan Batch Insights',
                    metrics: [
                      InsightMetricItem(
                        icon: Icons.photo_library_rounded,
                        label: 'Total Images',
                        value: '${_scannedPages.length}',
                      ),
                      InsightMetricItem(
                        icon: Icons.storage_rounded,
                        label: 'Total Size',
                        value: FileUtils.formatBytes(_totalSizeBytes),
                      ),
                      const InsightMetricItem(
                        icon: Icons.picture_as_pdf_rounded,
                        label: 'Target',
                        value: 'PDF',
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _buildSettingsCard(),
                  const SizedBox(height: 16),
                  _buildPagesHeader(),
                  const SizedBox(height: 8),
                  _buildReorderablePagesList(),
                  const SizedBox(height: 16),
                  _buildOutputTitleCard(),
                ],

                if (_errorMessage != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.error.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.error),
                    ),
                    child: Text(
                      _errorMessage!,
                      style: const TextStyle(color: AppColors.error),
                    ),
                  ),
                ],
              ],
            ),
          ),

          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Scan to PDF',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildActionButtons() {
    return Row(
      children: [
        Expanded(
          child: ElevatedButton.icon(
            onPressed: _captureFromCamera,
            icon: const Icon(Icons.camera_alt_rounded),
            label: const Text('Take Photo'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              elevation: 0,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _pickFromGallery,
            icon: const Icon(
              Icons.photo_library_rounded,
              color: AppColors.primary,
            ),
            label: const Text(
              'Add Gallery',
              style: TextStyle(
                color: AppColors.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: AppColors.primary, width: 1.5),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    return Container(
      padding: const EdgeInsets.all(32),
      margin: const EdgeInsets.only(top: 24),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Column(
        children: [
          Icon(
            Icons.document_scanner_rounded,
            size: 54,
            color: AppColors.primary,
          ),
          SizedBox(height: 16),
          Text(
            'No Scanned Pages Yet',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppColors.textColor(context),
            ),
          ),
          SizedBox(height: 8),
          Text(
            'Use your phone camera or select gallery photos to compile a clean multi-page PDF.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.textSecondaryColor(context),
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Fit to Standard A4',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
              Text(
                'Auto-scale and center images within A4 pages',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondaryColor(context),
                ),
              ),
            ],
          ),
          Switch(
            value: _fitToA4,
            activeTrackColor: AppColors.primary,
            onChanged: (val) => setState(() => _fitToA4 = val),
          ),
        ],
      ),
    );
  }

  Widget _buildPagesHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          'Scanned Pages (${_scannedPages.length})',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: AppColors.textColor(context),
          ),
        ),
        Text(
          FileUtils.formatBytes(_totalSizeBytes),
          style: TextStyle(
            fontSize: 12,
            color: AppColors.textSecondaryColor(context),
          ),
        ),
      ],
    );
  }

  Widget _buildReorderablePagesList() {
    return ReorderableListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _scannedPages.length,
      onReorderItem: (oldIndex, newIndex) {
        setState(() {
          final item = _scannedPages.removeAt(oldIndex);
          _scannedPages.insert(newIndex, item);
        });
      },
      itemBuilder: (context, index) {
        final page = _scannedPages[index];
        return Container(
          key: ValueKey(page.file.path),
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.surfaceCardColor(context),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.borderColor(context)),
            boxShadow: AppColors.subtleShadow,
          ),
          child: Row(
            children: [
              Icon(
                Icons.drag_indicator_rounded,
                color: AppColors.textSecondaryColor(context),
              ),
              const SizedBox(width: 8),

              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 50,
                  height: 60,
                  child: Transform.rotate(
                    angle: (page.rotation * 3.1415926535) / 180,
                    child: Image.file(page.file, fit: BoxFit.cover),
                  ),
                ),
              ),
              const SizedBox(width: 12),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Page ${index + 1}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textColor(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${FileUtils.formatBytes(page.sizeBytes)}${page.rotation > 0 ? " • ${page.rotation}°" : ""}',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                  ],
                ),
              ),

              IconButton(
                icon: const Icon(Icons.rotate_right_rounded, size: 20),
                color: AppColors.primary,
                onPressed: () => _rotatePage(index),
              ),

              IconButton(
                icon: const Icon(Icons.close_rounded, size: 20),
                color: AppColors.error,
                onPressed: () => _removePage(index),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildOutputTitleCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Scanned PDF Title',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 14,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _titleController,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.textColor(context),
            ),
            decoration: InputDecoration(
              hintText: 'Enter title for scanned PDF',
              hintStyle: TextStyle(
                color: AppColors.textSecondaryColor(context),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              filled: true,
              fillColor: AppColors.surfaceMutedColor(context),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: AppColors.borderColor(context)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: AppColors.borderColor(context)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(
                  color: AppColors.neonGreen,
                  width: 1.5,
                ),
              ),
              suffixText: '.pdf',
              suffixStyle: const TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.neonGreen,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
