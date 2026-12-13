import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../documents/providers/document_provider.dart';
import '../services/local_pdf_service.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/operation_insight_card.dart';
import '../widgets/pdf_success_result_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

class JpgToPdfScreen extends StatefulWidget {
  final List<File>? initialImages;

  const JpgToPdfScreen({super.key, this.initialImages});

  @override
  State<JpgToPdfScreen> createState() => _JpgToPdfScreenState();
}

class _JpgToPdfScreenState extends State<JpgToPdfScreen> {
  final List<File> _images = [];
  final ImagePicker _picker = ImagePicker();

  String _orientation = 'portrait';
  String _pageSize = 'a4';
  String _margins = 'small';
  String _fit = 'contain';

  bool _isProcessing = false;
  String _processingStep = 'Preparing images...';
  double _processingProgress = 0.0;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (widget.initialImages != null && widget.initialImages!.isNotEmpty) {
      _images.addAll(widget.initialImages!);
    }
  }

  Future<void> _pickImages() async {
    try {
      final pickedFiles = await _picker.pickMultiImage();
      if (pickedFiles.isNotEmpty) {
        setState(() {
          _images.addAll(pickedFiles.map((x) => File(x.path)));
          _errorMessage = null;
        });
      }
    } catch (_) {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
      );
      if (files.isNotEmpty) {
        setState(() {
          _images.addAll(
            files.where((f) => f.path != null).map((f) => File(f.path!)),
          );
          _errorMessage = null;
        });
      }
    }
  }

  Future<void> _executeConversion() async {
    if (_images.isEmpty) return;

    setState(() {
      _isProcessing = true;
      _processingStep = 'Encoding ${_images.length} images into PDF pages...';
      _processingProgress = 0.3;
      _errorMessage = null;
    });

    try {
      setState(() {
        _processingStep =
            'Applying layout, margins, and raster optimization...';
        _processingProgress = 0.7;
      });

      final docProvider = context.read<DocumentProvider>();
      final result = await LocalPdfService.jpgToPdf(
        _images,
        orientation: _orientation,
        pageSize: _pageSize,
        margins: _margins,
        fit: _fit,
        currentUsedBytes: docProvider.actualVaultUsageBytes,
      );

      setState(() {
        _processingStep = 'Saving to Local Vault...';
        _processingProgress = 0.95;
      });

      if (mounted) {
        await docProvider.addDocument(result.document);
        setState(() => _isProcessing = false);

        if (!mounted) return;
        PdfSuccessResultSheet.show(
          context,
          document: result.document,
          pageCount: result.pageCount,
          toolTitle: 'Images to PDF Converted',
          customNote:
              '${_images.length} images converted into an ${_pageSize.toUpperCase()} document',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceFirst('Exception: ', '');
          _isProcessing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: const ToolAppBar(
        title: 'JPG to PDF',
        subtitle: 'Convert images to a unified PDF document',
      ),
      bottomNavigationBar: _images.isNotEmpty
          ? FixedBottomActionBar(
              label: 'Convert ${_images.length} Image(s) to PDF',
              icon: Icons.picture_as_pdf_rounded,
              onPressed: !_isProcessing ? _executeConversion : null,
              isLoading: _isProcessing,
              summaryText:
                  '${_images.length} image${_images.length == 1 ? '' : 's'} • ${_pageSize.toUpperCase()} • ${_orientation.toUpperCase()}',
            )
          : null,
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_images.isEmpty)
                  DocumentPickerHeroCard(
                    icon: Icons.add_photo_alternate_rounded,
                    title: 'Images to PDF Converter',
                    subtitle: 'Convert photos, screenshots, and visual assets into a crystal-clear PDF document with custom margins.',
                    primaryButtonLabel: 'Select Images',
                    onSelectPressed: _pickImages,
                    highlightPills: const [
                      'A4 & Letter Support',
                      'Drag & Drop Reorder',
                      'Lossless Output',
                    ],
                  ),
                if (_images.isNotEmpty) ...[
                  _buildImageHeaderCard(),
                  const SizedBox(height: 16),
                  OperationInsightCard(
                    title: 'Output PDF Specification',
                    metrics: [
                      InsightMetricItem(
                        icon: Icons.photo_library_rounded,
                        label: 'Images',
                        value: '${_images.length}',
                      ),
                      InsightMetricItem(
                        icon: Icons.aspect_ratio_rounded,
                        label: 'Page Size',
                        value: _pageSize.toUpperCase(),
                      ),
                      InsightMetricItem(
                        icon: Icons.screen_rotation_rounded,
                        label: 'Layout',
                        value: _orientation.toUpperCase(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _buildReorderableImageList(),
                  const SizedBox(height: 16),
                  _buildConfigurationCard(),
                  const SizedBox(height: 16),
                  if (_errorMessage != null)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.error.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.error),
                      ),
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(
                          color: AppColors.error,
                          fontSize: 13,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Converting Images to PDF',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildImageHeaderCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.lightPurple,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.photo_library_rounded,
                  color: AppColors.primary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Selected Images',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      color: AppColors.textColor(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${_images.length} images queued for PDF',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondaryColor(context),
                    ),
                  ),
                ],
              ),
            ],
          ),
          TextButton.icon(
            onPressed: _pickImages,
            icon: const Icon(
              Icons.add_photo_alternate_rounded,
              size: 18,
              color: AppColors.primary,
            ),
            label: const Text(
              'Add More',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
            style: TextButton.styleFrom(
              backgroundColor: AppColors.lightPurple,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReorderableImageList() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.drag_indicator_rounded,
                size: 18,
                color: AppColors.primary,
              ),
              const SizedBox(width: 8),
              Text(
                'Reorder Pages (Drag & Drop)',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14.5,
                  color: AppColors.textColor(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _images.length,
            onReorderItem: (oldIdx, newIdx) {
              setState(() {
                if (newIdx > oldIdx) newIdx--;
                final item = _images.removeAt(oldIdx);
                _images.insert(newIdx, item);
              });
            },
            itemBuilder: (ctx, index) {
              final img = _images[index];
              return Container(
                key: ValueKey(img.path),
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.borderColor(context)),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.drag_handle_rounded,
                      color: AppColors.textSecondaryColor(context),
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.file(
                        img,
                        width: 44,
                        height: 44,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Page ${index + 1}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                          Text(
                            img.path.split(Platform.pathSeparator).last,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textColor(context),
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        color: AppColors.error,
                        size: 20,
                      ),
                      onPressed: () => setState(() => _images.removeAt(index)),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildConfigurationCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Page Layout & Fit Settings',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 14.5,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _orientation,
                  decoration: InputDecoration(
                    labelText: 'Orientation',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'portrait',
                      child: Text('Portrait'),
                    ),
                    DropdownMenuItem(
                      value: 'landscape',
                      child: Text('Landscape'),
                    ),
                    DropdownMenuItem(value: 'auto', child: Text('Auto Detect')),
                  ],
                  onChanged: (v) => setState(() => _orientation = v!),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _pageSize,
                  decoration: InputDecoration(
                    labelText: 'Page Size',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'a4', child: Text('A4 Standard')),
                    DropdownMenuItem(value: 'letter', child: Text('US Letter')),
                  ],
                  onChanged: (v) => setState(() => _pageSize = v!),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _margins,
                  decoration: InputDecoration(
                    labelText: 'Margins',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'none', child: Text('None (0pt)')),
                    DropdownMenuItem(
                      value: 'small',
                      child: Text('Small (18pt)'),
                    ),
                    DropdownMenuItem(
                      value: 'normal',
                      child: Text('Normal (36pt)'),
                    ),
                  ],
                  onChanged: (v) => setState(() => _margins = v!),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _fit,
                  decoration: InputDecoration(
                    labelText: 'Image Fit',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'contain',
                      child: Text('Fit to Page'),
                    ),
                    DropdownMenuItem(value: 'cover', child: Text('Fill Page')),
                    DropdownMenuItem(
                      value: 'original',
                      child: Text('Original Size'),
                    ),
                  ],
                  onChanged: (v) => setState(() => _fit = v!),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
