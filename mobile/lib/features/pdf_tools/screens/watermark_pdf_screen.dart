import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/page_range_parser.dart';
import '../../documents/providers/document_provider.dart';
import '../services/local_pdf_service.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/operation_insight_card.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/pdf_success_result_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

class WatermarkPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const WatermarkPdfScreen({
    super.key,
    this.initialFile,
    this.initialFileName,
  });

  @override
  State<WatermarkPdfScreen> createState() => _WatermarkPdfScreenState();
}

class _WatermarkPdfScreenState extends State<WatermarkPdfScreen> with SingleTickerProviderStateMixin {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  late TabController _tabController;
  final TextEditingController _textController = TextEditingController(text: 'CONFIDENTIAL');
  File? _watermarkImageFile;

  final double _fontSize = 36;
  final Color _color = const Color(0xFF7138F0);
  double _opacity = 0.25;
  double _rotationDegrees = 45;
  bool _applyToAll = true;
  final TextEditingController _rangeController = TextEditingController();

  bool _isProcessing = false;
  String _processingStep = 'Preparing watermark overlay...';
  double _processingProgress = 0.0;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    if (widget.initialFile != null) {
      _loadFile(widget.initialFile!, widget.initialFileName ?? 'Document.pdf', 'Local Vault');
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _textController.dispose();
    _rangeController.dispose();
    super.dispose();
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _errorMessage = null;
    });

    final size = await file.length();
    final pages = await LocalPdfService.getPageCount(file);

    if (mounted) {
      setState(() {
        _fileSize = size;
        _pageCount = pages;
      });
    }
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF Document',
    );
    if (choice == null || !mounted) return;

    if (choice == PdfSourceChoice.localVault) {
      final docs = await LocalVaultPdfPickerModal.show(context);
      if (docs != null && docs.isNotEmpty && docs.first.storagePath != null) {
        final f = File(docs.first.storagePath!);
        if (await f.exists()) {
          await _loadFile(f, docs.first.fileName, 'Local Vault');
        }
      }
    } else {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (files.isNotEmpty && files.first.path != null) {
        final f = File(files.first.path!);
        await _loadFile(f, files.first.name, 'Phone Storage');
      }
    }
  }

  Future<void> _pickWatermarkImage() async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: ImageSource.gallery);
      if (picked != null) {
        setState(() => _watermarkImageFile = File(picked.path));
      }
    } catch (_) {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg'],
      );
      if (files.isNotEmpty && files.first.path != null) {
        setState(() => _watermarkImageFile = File(files.first.path!));
      }
    }
  }

  Future<void> _executeWatermark() async {
    if (_selectedFile == null) return;

    final isImage = _tabController.index == 1;
    if (isImage && _watermarkImageFile == null) {
      setState(() => _errorMessage = 'Please choose a watermark image stamp.');
      return;
    }

    if (!isImage && _textController.text.trim().isEmpty) {
      setState(() => _errorMessage = 'Please enter watermark text.');
      return;
    }

    setState(() {
      _isProcessing = true;
      _processingStep = 'Preparing watermark overlay...';
      _processingProgress = 0.25;
      _errorMessage = null;
    });

    try {
      List<int>? targetPages;
      if (!_applyToAll && _rangeController.text.trim().isNotEmpty) {
        targetPages = PageRangeParser.parse(_rangeController.text.trim(), _pageCount);
      }

      final config = WatermarkConfig(
        isImage: isImage,
        text: _textController.text.trim(),
        imageFile: _watermarkImageFile,
        fontSize: _fontSize,
        color: _color,
        opacity: _opacity,
        rotationDegrees: _rotationDegrees,
        pages: targetPages,
      );

      setState(() {
        _processingStep = 'Stamping vector watermarks into PDF graphics stream...';
        _processingProgress = 0.70;
      });

      final result = await LocalPdfService.addWatermarkAdvanced(
        file: _selectedFile!,
        config: config,
        outputTitle: '${_fileName?.replaceAll('.pdf', '')}_Watermarked',
      );

      setState(() {
        _processingStep = 'Saving to Local Vault...';
        _processingProgress = 0.95;
      });

      if (!mounted) return;
      context.read<DocumentProvider>().addDocument(result.document);

      await PdfSuccessResultSheet.show(
        context,
        document: result.document,
        pageCount: result.pageCount,
        toolTitle: 'Document Watermarked',
        customNote: 'Watermark stamped securely across designated document pages.',
      );
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = e.toString().replaceAll('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isImage = _tabController.index == 1;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const ToolAppBar(
        title: 'Add Watermark',
        subtitle: 'Stamp text or image watermarks onto PDF',
      ),
      bottomNavigationBar: _selectedFile != null
          ? FixedBottomActionBar(
              label: 'Apply Watermark to PDF',
              icon: Icons.branding_watermark_rounded,
              onPressed: !_isProcessing ? _executeWatermark : null,
              isLoading: _isProcessing,
              summaryText: '$_pageCount pages • ${isImage ? "Image Stamp" : "Text Stamp"} • ${(_opacity * 100).toInt()}% Opacity',
            )
          : null,
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_selectedFile == null)
                  DocumentPickerHeroCard(
                    icon: Icons.branding_watermark_rounded,
                    title: 'Stamp Watermark',
                    subtitle: 'Protect your documents with customized text or brand logo watermarks with variable transparency and angle.',
                    primaryButtonLabel: 'Select PDF Document',
                    onSelectPressed: _pickFile,
                    highlightPills: const ['Text & Image Watermarks', 'Custom Opacity & Angle', 'Page Range Control'],
                  ),
                if (_selectedFile != null) ...[
                  PdfFilePickerHeader(
                    file: _selectedFile!,
                    fileName: _fileName ?? 'Document.pdf',
                    fileSize: _fileSize,
                    pageCount: _pageCount,
                    sourceLabel: _sourceLabel,
                    onChangeFile: _pickFile,
                  ),
                  const SizedBox(height: 16),
                  OperationInsightCard(
                    title: 'Watermark Specification',
                    metrics: [
                      InsightMetricItem(
                        icon: Icons.pages_rounded,
                        label: 'Total Pages',
                        value: '$_pageCount',
                      ),
                      InsightMetricItem(
                        icon: Icons.opacity_rounded,
                        label: 'Opacity',
                        value: '${(_opacity * 100).toInt()}%',
                      ),
                      InsightMetricItem(
                        icon: Icons.rotate_90_degrees_cw_rounded,
                        label: 'Angle',
                        value: '${_rotationDegrees.toInt()}°',
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _buildTabSelector(),
                  const SizedBox(height: 16),
                  _buildLivePreviewCard(),
                  const SizedBox(height: 16),
                  _buildControlsCard(),
                  const SizedBox(height: 16),
                  _buildPageRangeCard(),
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
                        style: const TextStyle(color: AppColors.error, fontSize: 13),
                      ),
                    ),
                ],
              ],
            ),
          ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Stamping Watermark',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildTabSelector() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.border.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: TabBar(
        controller: _tabController,
        indicator: BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(10),
        ),
        indicatorSize: TabBarIndicatorSize.tab,
        labelColor: Colors.white,
        unselectedLabelColor: AppColors.text,
        labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        onTap: (_) => setState(() {}),
        tabs: const [
          Tab(icon: Icon(Icons.text_fields_rounded, size: 18), text: 'Text Watermark'),
          Tab(icon: Icon(Icons.image_outlined, size: 18), text: 'Image Watermark'),
        ],
      ),
    );
  }

  Widget _buildLivePreviewCard() {
    final isImage = _tabController.index == 1;

    return Container(
      height: 150,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Background placeholder lines
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(
              4,
              (i) => Container(
                margin: const EdgeInsets.symmetric(horizontal: 28, vertical: 6),
                height: 8,
                decoration: BoxDecoration(
                  color: AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
          // Watermark overlay
          Transform.rotate(
            angle: _rotationDegrees * (3.141592653589793 / 180),
            child: Opacity(
              opacity: _opacity,
              child: isImage
                  ? (_watermarkImageFile != null
                      ? Image.file(_watermarkImageFile!, height: 64)
                      : const Icon(Icons.image_rounded, size: 64, color: AppColors.primary))
                  : Text(
                      _textController.text.isNotEmpty ? _textController.text : 'SAMPLE',
                      style: TextStyle(
                        fontSize: _fontSize * 0.7,
                        fontWeight: FontWeight.w900,
                        color: _color,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildControlsCard() {
    final isImage = _tabController.index == 1;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.tune_rounded, size: 18, color: AppColors.primary),
              SizedBox(width: 8),
              Text(
                'Watermark Settings',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: AppColors.text),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (!isImage) ...[
            TextField(
              controller: _textController,
              decoration: InputDecoration(
                labelText: 'Watermark Text',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
          ] else ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    _watermarkImageFile != null
                        ? _watermarkImageFile!.path.split(Platform.pathSeparator).last
                        : 'No image selected',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: _watermarkImageFile != null ? AppColors.text : AppColors.textSecondary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _pickWatermarkImage,
                  icon: const Icon(Icons.upload_file_rounded, size: 16, color: AppColors.primary),
                  label: const Text('Pick Image', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary)),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppColors.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Opacity: ${(_opacity * 100).toInt()}%', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.text)),
                    Slider(
                      value: _opacity,
                      min: 0.05,
                      max: 1.0,
                      divisions: 19,
                      activeColor: AppColors.primary,
                      onChanged: (v) => setState(() => _opacity = v),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Rotation: ${_rotationDegrees.toInt()}°', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.text)),
                    Slider(
                      value: _rotationDegrees,
                      min: -90,
                      max: 90,
                      divisions: 18,
                      activeColor: AppColors.primary,
                      onChanged: (v) => setState(() => _rotationDegrees = v),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPageRangeCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.filter_list_rounded, size: 18, color: AppColors.primary),
              SizedBox(width: 8),
              Text(
                'Page Selection',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: AppColors.text),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Material(
            color: Colors.transparent,
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Apply to All Pages', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.text)),
              value: _applyToAll,
              activeThumbColor: AppColors.primary,
              onChanged: (val) => setState(() => _applyToAll = val),
            ),
          ),
          if (!_applyToAll) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _rangeController,
              decoration: InputDecoration(
                labelText: 'Page Ranges (e.g. 1-2, 4)',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                hintText: '1-3, 5',
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
