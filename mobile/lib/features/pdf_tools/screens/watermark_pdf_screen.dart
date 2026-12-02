import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/page_range_parser.dart';
import '../../documents/providers/document_provider.dart';
import '../services/local_pdf_service.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/interactive_watermark_preview.dart';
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

  const WatermarkPdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<WatermarkPdfScreen> createState() => _WatermarkPdfScreenState();
}

class _WatermarkPdfScreenState extends State<WatermarkPdfScreen>
    with SingleTickerProviderStateMixin {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  double _pdfPageWidth = 595.28;
  double _pdfPageHeight = 841.89;
  int _currentPage = 1;

  late TabController _tabController;
  final TextEditingController _textController = TextEditingController(
    text: 'CONFIDENTIAL',
  );

  // Text watermark state
  double _fontSize = 36;
  Color _textColor = const Color(0xFF003B20); // JM Doxs Forest Green

  // Image watermark state
  File? _watermarkImageFile;
  Uint8List? _watermarkImageBytes;
  String? _watermarkImageName;
  int? _watermarkImageSize;
  double? _imageNaturalAspect; // height / width

  // Placement & Transformation state (PDF points)
  double _opacity = 0.30; // 30% default
  double _rotationDegrees = 45;
  double _elementX = 167.0;
  double _elementY = 390.0;
  double _elementWidth = 260.0;
  double _elementHeight = 60.0;
  double _scalePercent = 100.0;
  bool _maintainAspectRatio = true;

  // Page selection
  bool _applyToAll = true;
  final TextEditingController _rangeController = TextEditingController();

  // Processing state
  bool _isProcessing = false;
  String _processingStep = 'Preparing watermark overlay...';
  double _processingProgress = 0.0;
  String? _errorMessage;

  static const List<Color> _presetColors = [
    Color(0xFF003B20), // Forest Green
    Color(0xFF00A844), // Emerald Green
    Color(0xFF020B07), // Deep Black
    Color(0xFFDC2626), // Crimson
    Color(0xFFD97706), // Amber
    Color(0xFF2563EB), // Royal Blue
    Color(0xFF475569), // Slate
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (mounted) {
        setState(() {
          _updateDefaultDimensionsForMode();
        });
      }
    });

    if (widget.initialFile != null) {
      _loadFile(
        widget.initialFile!,
        widget.initialFileName ?? 'Document.pdf',
        'Local Vault',
      );
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _textController.dispose();
    _rangeController.dispose();
    super.dispose();
  }

  void _updateDefaultDimensionsForMode() {
    final isImage = _tabController.index == 1;
    if (isImage) {
      if (_watermarkImageBytes != null && _imageNaturalAspect != null) {
        _elementWidth = _pdfPageWidth * 0.40 * (_scalePercent / 100.0);
        _elementHeight = _elementWidth * _imageNaturalAspect!;
      } else {
        _elementWidth = 180.0;
        _elementHeight = 120.0;
      }
    } else {
      _elementWidth = 260.0 * (_scalePercent / 100.0);
      _elementHeight = 60.0 * (_scalePercent / 100.0);
    }
    _centerElement();
  }

  void _centerElement() {
    _elementX = (_pdfPageWidth - _elementWidth) / 2;
    _elementY = (_pdfPageHeight - _elementHeight) / 2;
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _errorMessage = null;
    });

    final size = await file.length();
    int pages = 1;
    double pW = 595.28;
    double pH = 841.89;

    try {
      final bytes = await file.readAsBytes();
      final doc = sf.PdfDocument(inputBytes: bytes);
      pages = doc.pages.count;
      if (pages > 0) {
        pW = doc.pages[0].size.width;
        pH = doc.pages[0].size.height;
      }
      doc.dispose();
    } catch (_) {
      pages = await LocalPdfService.getPageCount(file);
    }

    if (mounted) {
      setState(() {
        _fileSize = size;
        _pageCount = pages;
        _currentPage = 1;
        _pdfPageWidth = pW;
        _pdfPageHeight = pH;
        _updateDefaultDimensionsForMode();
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
    // Show modal choice: Gallery vs File Picker
    final source = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Text(
                'Upload Watermark Logo / Image',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: AppColors.textColor(context),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Supports transparent PNG, JPG, JPEG, and WebP (up to 25 MB)',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondaryColor(context),
                ),
              ),
              const SizedBox(height: 18),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF00A844).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.photo_library_rounded,
                    color: Color(0xFF00A844),
                  ),
                ),
                title: const Text(
                  'Choose from Photo Gallery',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                ),
                subtitle: const Text(
                  'Pick logo from camera roll or albums',
                  style: TextStyle(fontSize: 12),
                ),
                onTap: () => Navigator.pop(ctx, 'gallery'),
              ),
              const Divider(height: 1),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF003B20).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.folder_open_rounded,
                    color: Color(0xFF003B20),
                  ),
                ),
                title: const Text(
                  'Browse Device Files',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                ),
                subtitle: const Text(
                  'Pick PNG, SVG/raster or vector assets',
                  style: TextStyle(fontSize: 12),
                ),
                onTap: () => Navigator.pop(ctx, 'files'),
              ),
            ],
          ),
        ),
      ),
    );

    if (source == null || !mounted) return;

    File? selectedImage;
    String? name;

    try {
      if (source == 'gallery') {
        final picker = ImagePicker();
        final picked = await picker.pickImage(source: ImageSource.gallery);
        if (picked != null) {
          selectedImage = File(picked.path);
          name = picked.name;
        }
      } else {
        final result = await FilePicker.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
        );
        if (result.isNotEmpty && result.first.path != null) {
          selectedImage = File(result.first.path!);
          name = result.first.name;
        }
      }

      if (selectedImage != null && await selectedImage.exists()) {
        final bytes = await selectedImage.readAsBytes();
        if (bytes.lengthInBytes > 25 * 1024 * 1024) {
          setState(
            () => _errorMessage = 'Image exceeds 25 MB maximum allowed limit.',
          );
          return;
        }

        // Decode natural dimensions for aspect ratio preservation
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        final naturalWidth = frame.image.width.toDouble();
        final naturalHeight = frame.image.height.toDouble();
        final aspect = naturalWidth > 0 ? (naturalHeight / naturalWidth) : 1.0;

        setState(() {
          _watermarkImageFile = selectedImage;
          _watermarkImageBytes = bytes;
          _watermarkImageName =
              name ?? selectedImage!.path.split(Platform.pathSeparator).last;
          _watermarkImageSize = bytes.lengthInBytes;
          _imageNaturalAspect = aspect;

          _elementWidth = (_pdfPageWidth * 0.40 * (_scalePercent / 100.0))
              .clamp(40.0, _pdfPageWidth - 40);
          _elementHeight = _elementWidth * aspect;
          _centerElement();
          _errorMessage = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Failed to load image: ${e.toString()}');
      }
    }
  }

  void _removeWatermarkImage() {
    setState(() {
      _watermarkImageFile = null;
      _watermarkImageBytes = null;
      _watermarkImageName = null;
      _watermarkImageSize = null;
      _imageNaturalAspect = null;
      _updateDefaultDimensionsForMode();
    });
  }

  Future<void> _executeWatermark() async {
    if (_selectedFile == null) return;

    final isImage = _tabController.index == 1;
    if (isImage &&
        (_watermarkImageBytes == null && _watermarkImageFile == null)) {
      setState(
        () => _errorMessage = 'Please choose a watermark image or logo stamp.',
      );
      return;
    }

    if (!isImage && _textController.text.trim().isEmpty) {
      setState(() => _errorMessage = 'Please enter watermark text.');
      return;
    }

    setState(() {
      _isProcessing = true;
      _processingStep = 'Preparing advanced watermark overlay...';
      _processingProgress = 0.20;
      _errorMessage = null;
    });

    try {
      List<int>? targetPages;
      if (!_applyToAll && _rangeController.text.trim().isNotEmpty) {
        targetPages = PageRangeParser.parse(
          _rangeController.text.trim(),
          _pageCount,
        );
      }

      final config = WatermarkConfig(
        isImage: isImage,
        text: _textController.text.trim(),
        imageFile: _watermarkImageFile,
        imageBytes: _watermarkImageBytes,
        fontSize: _fontSize,
        color: _textColor,
        opacity: _opacity,
        rotationDegrees: _rotationDegrees,
        position: 'custom',
        pages: targetPages,
        x: _elementX,
        y: _elementY,
        width: _elementWidth,
        height: _elementHeight,
        scale: 1.0, // Scale is already baked into width and height
        maintainAspectRatio: _maintainAspectRatio,
      );

      setState(() {
        _processingStep =
            'Stamping vector watermarks with ${(_opacity * 100).toInt()}% opacity...';
        _processingProgress = 0.65;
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
        customNote:
            'Watermark stamped with ${(_opacity * 100).toInt()}% opacity at ${_rotationDegrees.toInt()}° rotation across ${targetPages?.length ?? result.pageCount} pages.',
      );
    } catch (e) {
      if (mounted) {
        setState(
          () => _errorMessage = e.toString().replaceAll('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isImage = _tabController.index == 1;

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: const ToolAppBar(
        title: 'Add Watermark',
        subtitle: 'Drag, resize and stamp text or image watermarks onto PDF',
      ),
      bottomNavigationBar: _selectedFile != null
          ? FixedBottomActionBar(
              label: 'Apply Watermark to PDF',
              icon: Icons.branding_watermark_rounded,
              onPressed: !_isProcessing ? _executeWatermark : null,
              isLoading: _isProcessing,
              summaryText:
                  '$_pageCount pages • ${isImage ? "Image" : "Text"} • ${(_opacity * 100).toInt()}% Opacity',
            )
          : null,
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_selectedFile == null)
                  DocumentPickerHeroCard(
                    icon: Icons.branding_watermark_rounded,
                    title: 'Stamp Watermark',
                    subtitle: 'Protect your documents with customized text or brand logo watermarks. Drag anywhere on the page, adjust transparency, angle and scale.',
                    primaryButtonLabel: 'Select PDF Document',
                    onSelectPressed: _pickFile,
                    highlightPills: const [
                      'Interactive Drag & Resize',
                      '0%–100% Real Opacity',
                      'Logo & Image Upload',
                      'Preset Grid & Snap Guides',
                    ],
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

                  // Real Interactive PDF Page Canvas Preview
                  InteractiveWatermarkPreview(
                    pdfFile: _selectedFile,
                    currentPage: _currentPage,
                    totalPages: _pageCount,
                    onPageChanged: (newPage) =>
                        setState(() => _currentPage = newPage),
                    isImage: isImage,
                    text: _textController.text.trim(),
                    fontSize: _fontSize,
                    textColor: _textColor,
                    imageBytes: _watermarkImageBytes,
                    imageFile: _watermarkImageFile,
                    opacity: _opacity,
                    rotationDegrees: _rotationDegrees,
                    elementX: _elementX,
                    elementY: _elementY,
                    elementWidth: _elementWidth,
                    elementHeight: _elementHeight,
                    maintainAspectRatio: _maintainAspectRatio,
                    onElementChanged: (newRect) {
                      setState(() {
                        _elementX = newRect.left;
                        _elementY = newRect.top;
                        _elementWidth = newRect.width;
                        _elementHeight = newRect.height;
                      });
                    },
                    onResetPosition: () {
                      setState(() {
                        _centerElement();
                        _rotationDegrees = 45;
                        _opacity = 0.30;
                      });
                    },
                  ),
                  const SizedBox(height: 16),

                  // Watermark Settings Card (Text / Image)
                  _buildWatermarkSettingsCard(isImage),
                  const SizedBox(height: 16),

                  // Real Opacity & Rotation Controls
                  _buildOpacityAndRotationCard(),
                  const SizedBox(height: 16),

                  // Advanced Position & Size Section
                  _buildPositionAndSizeCard(),
                  const SizedBox(height: 16),

                  // Page Selection Card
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
                      child: Row(
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            color: AppColors.error,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: const TextStyle(
                                color: AppColors.error,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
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
        color: AppColors.borderColor(context).withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: TabBar(
        controller: _tabController,
        indicator: BoxDecoration(
          color: const Color(0xFF003B20), // JM Doxs Forest Green
          borderRadius: BorderRadius.circular(10),
        ),
        indicatorSize: TabBarIndicatorSize.tab,
        labelColor: Colors.white,
        unselectedLabelColor: AppColors.textColor(context),
        labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        unselectedLabelStyle: const TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
        tabs: const [
          Tab(
            icon: Icon(Icons.text_fields_rounded, size: 18),
            text: 'Text Watermark',
          ),
          Tab(
            icon: Icon(Icons.image_outlined, size: 18),
            text: 'Image Watermark',
          ),
        ],
      ),
    );
  }

  Widget _buildWatermarkSettingsCard(bool isImage) {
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
                Icons.tune_rounded,
                size: 18,
                color: Color(0xFF00A844),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isImage ? 'Image & Logo Settings' : 'Text Watermark Content',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                    color: AppColors.textColor(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          if (!isImage) ...[
            TextField(
              style: TextStyle(color: AppColors.textColor(context)),
              controller: _textController,
              decoration: InputDecoration(
                labelText: 'Watermark Text',
                hintText: 'e.g. CONFIDENTIAL, DRAFT, INTERNAL USE',
                prefixIcon: const Icon(
                  Icons.edit_note_rounded,
                  color: Color(0xFF00A844),
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 14),

            // Font Size & Quick Pills
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Font Size: ${_fontSize.toInt()} pt',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textColor(context),
                    ),
                  ),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [24, 36, 48, 64].map((sz) {
                      final selected = _fontSize.toInt() == sz;
                      return Padding(
                        padding: const EdgeInsets.only(left: 4.0),
                        child: InkWell(
                          onTap: () =>
                              setState(() => _fontSize = sz.toDouble()),
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? const Color(0xFF00A844)
                                  : Colors.grey.shade100,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: selected
                                    ? const Color(0xFF00A844)
                                    : Colors.grey.shade300,
                              ),
                            ),
                            child: Text(
                              '$sz',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: selected
                                    ? Colors.white
                                    : AppColors.textColor(context),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
            Slider(
              value: _fontSize,
              min: 16,
              max: 72,
              divisions: 28,
              activeColor: const Color(0xFF00A844),
              onChanged: (v) => setState(() => _fontSize = v),
            ),
            const SizedBox(height: 10),

            // Color Palette Selector
            Text(
              'Watermark Color',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.textColor(context),
              ),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _presetColors.map((c) {
                  final selected = _textColor.toARGB32() == c.toARGB32();
                  return Padding(
                    padding: const EdgeInsets.only(right: 8.0),
                    child: InkWell(
                      onTap: () => setState(() => _textColor = c),
                      customBorder: const CircleBorder(),
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selected
                                ? const Color(0xFF39FF14)
                                : Colors.grey.shade300,
                            width: selected ? 3 : 1,
                          ),
                          boxShadow: selected
                              ? [
                                  BoxShadow(
                                    color: const Color(0xFF00A844)
                                        .withValues(alpha: 0.4),
                                    blurRadius: 6,
                                  ),
                                ]
                              : null,
                        ),
                        child: selected
                            ? const Icon(
                                Icons.check,
                                size: 16,
                                color: Colors.white,
                              )
                            : null,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ] else ...[
            // Image Mode Area
            if (_watermarkImageBytes == null && _watermarkImageFile == null)
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.grey.shade300,
                    style: BorderStyle.solid,
                  ),
                ),
                child: Column(
                  children: [
                    const Icon(
                      Icons.cloud_upload_outlined,
                      size: 40,
                      color: Color(0xFF00A844),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'No Watermark Image Selected',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: AppColors.textColor(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Select a transparent company logo or stamp image to overlay onto your PDF document.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                    const SizedBox(height: 14),
                    ElevatedButton.icon(
                      onPressed: _pickWatermarkImage,
                      icon: const Icon(
                        Icons.add_photo_alternate_rounded,
                        size: 18,
                        color: Colors.white,
                      ),
                      label: const Text(
                        'Choose Image / Logo',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF003B20),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              // Selected Image Thumbnail & Details Card
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF7FAF8),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: const Color(0xFF00A844).withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  children: [
                    // Image thumbnail
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceCardColor(context),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.grey.shade300),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: _watermarkImageBytes != null
                            ? Image.memory(
                                _watermarkImageBytes!,
                                fit: BoxFit.contain,
                              )
                            : Image.file(
                                _watermarkImageFile!,
                                fit: BoxFit.contain,
                              ),
                      ),
                    ),
                    const SizedBox(width: 12),

                    // Details
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _watermarkImageName ?? 'watermark_logo.png',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: AppColors.textColor(context),
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Size: ${((_watermarkImageSize ?? 0) / 1024).toStringAsFixed(1)} KB • Aspect: ${_imageNaturalAspect?.toStringAsFixed(2) ?? "1.00"}',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondaryColor(context),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              InkWell(
                                onTap: _pickWatermarkImage,
                                child: const Text(
                                  'Replace Image',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF00A844),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 16),
                              InkWell(
                                onTap: _removeWatermarkImage,
                                child: const Text(
                                  'Remove',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.error,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildOpacityAndRotationCard() {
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
                Icons.opacity_rounded,
                size: 18,
                color: Color(0xFF00A844),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Transparency & Rotation',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                    color: AppColors.textColor(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Opacity Slider with percentage readout & quick pills
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Watermark Opacity',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textColor(context),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF003B20).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${(_opacity * 100).toInt()}%',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF003B20),
                  ),
                ),
              ),
            ],
          ),
          Slider(
            value: _opacity,
            min: 0.0,
            max: 1.0,
            divisions: 100,
            activeColor: const Color(0xFF00A844),
            onChanged: (v) => setState(() => _opacity = v),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [0.0, 0.10, 0.25, 0.30, 0.50, 0.75, 1.0].map((val) {
                final selected =
                    (_opacity * 100).round() == (val * 100).round();
                return Padding(
                  padding: const EdgeInsets.only(right: 6.0),
                  child: InkWell(
                    onTap: () => setState(() => _opacity = val),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? const Color(0xFF003B20)
                            : Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: selected
                              ? const Color(0xFF003B20)
                              : Colors.grey.shade300,
                        ),
                      ),
                      child: Text(
                        '${(val * 100).toInt()}%',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: selected
                              ? Colors.white
                              : AppColors.textColor(context),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 16),

          // Rotation Slider with degree readout & quick pills
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Rotation Angle',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textColor(context),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF003B20).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${_rotationDegrees.toInt()}°',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF003B20),
                  ),
                ),
              ),
            ],
          ),
          Slider(
            value: _rotationDegrees,
            min: -180,
            max: 180,
            divisions: 72,
            activeColor: const Color(0xFF00A844),
            onChanged: (v) => setState(() => _rotationDegrees = v),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [-90, -45, 0, 45, 90, 180].map((deg) {
                final selected = _rotationDegrees.toInt() == deg;
                return Padding(
                  padding: const EdgeInsets.only(right: 6.0),
                  child: InkWell(
                    onTap: () =>
                        setState(() => _rotationDegrees = deg.toDouble()),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? const Color(0xFF003B20)
                            : Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: selected
                              ? const Color(0xFF003B20)
                              : Colors.grey.shade300,
                        ),
                      ),
                      child: Text(
                        '$deg°',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: selected
                              ? Colors.white
                              : AppColors.textColor(context),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPositionAndSizeCard() {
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    const Icon(
                      Icons.open_with_rounded,
                      size: 18,
                      color: Color(0xFF00A844),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Position & Dimensions',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                          color: AppColors.textColor(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              InkWell(
                onTap: () {
                  setState(() {
                    _centerElement();
                  });
                },
                child: const Row(
                  children: [
                    Icon(
                      Icons.center_focus_strong_rounded,
                      size: 14,
                      color: Color(0xFF00A844),
                    ),
                    SizedBox(width: 4),
                    Text(
                      'Re-Center',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF00A844),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Coordinates Info
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Position X / Y',
                        style: TextStyle(
                          fontSize: 10,
                          color: AppColors.textSecondaryColor(context),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${_elementX.toInt()} pt, ${_elementY.toInt()} pt',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textColor(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Width × Height',
                        style: TextStyle(
                          fontSize: 10,
                          color: AppColors.textSecondaryColor(context),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${_elementWidth.toInt()} × ${_elementHeight.toInt()} pt',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textColor(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Scale Slider
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Watermark Scale',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textColor(context),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF003B20).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${_scalePercent.toInt()}%',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF003B20),
                  ),
                ),
              ),
            ],
          ),
          Slider(
            value: _scalePercent,
            min: 20,
            max: 200,
            divisions: 36,
            activeColor: const Color(0xFF00A844),
            onChanged: (v) {
              setState(() {
                _scalePercent = v;
                _updateDefaultDimensionsForMode();
              });
            },
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [50, 75, 100, 125, 150, 200].map((sc) {
                final selected = _scalePercent.toInt() == sc;
                return Padding(
                  padding: const EdgeInsets.only(right: 6.0),
                  child: InkWell(
                    onTap: () {
                      setState(() {
                        _scalePercent = sc.toDouble();
                        _updateDefaultDimensionsForMode();
                      });
                    },
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? const Color(0xFF003B20)
                            : Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: selected
                              ? const Color(0xFF003B20)
                              : Colors.grey.shade300,
                        ),
                      ),
                      child: Text(
                        '$sc%',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: selected
                              ? Colors.white
                              : AppColors.textColor(context),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),

          if (_tabController.index == 1) ...[
            Material(
              color: Colors.transparent,
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(
                  'Lock Aspect Ratio for Image',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textColor(context),
                  ),
                ),
                value: _maintainAspectRatio,
                activeThumbColor: const Color(0xFF00A844),
                onChanged: (val) => setState(() => _maintainAspectRatio = val),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPageRangeCard() {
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
                Icons.filter_list_rounded,
                size: 18,
                color: Color(0xFF00A844),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Page Application Scope',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                    color: AppColors.textColor(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Material(
            color: Colors.transparent,
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                'Apply to All Document Pages',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textColor(context),
                ),
              ),
              subtitle: Text(
                _applyToAll
                    ? 'Watermark will be stamped across all $_pageCount pages'
                    : 'Watermark will only be stamped on specific pages',
                style: TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondaryColor(context),
                ),
              ),
              value: _applyToAll,
              activeThumbColor: const Color(0xFF00A844),
              onChanged: (val) => setState(() => _applyToAll = val),
            ),
          ),
          if (!_applyToAll) ...[
            const SizedBox(height: 8),
            TextField(
              style: TextStyle(color: AppColors.textColor(context)),
              controller: _rangeController,
              decoration: InputDecoration(
                labelText: 'Specific Page Ranges (e.g. 1-2, 4)',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                hintText: '1-3, 5',
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
