import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/jm_editor_theme.dart';
import '../../documents/providers/document_provider.dart';
import '../models/pdf_operation_models.dart';
import '../services/local_pdf_service.dart';
import '../widgets/interactive_pdf_overlay_preview.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/pdf_success_result_sheet.dart';

/// Per-page placement and rotation state for images/stamps
class ImageStampPlacement {
  double x;
  double y;
  double width;
  double height;
  double rotation;
  double opacity;

  ImageStampPlacement({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.rotation,
    required this.opacity,
  });

  ImageStampPlacement copy() => ImageStampPlacement(
    x: x,
    y: y,
    width: width,
    height: height,
    rotation: rotation,
    opacity: opacity,
  );
}

/// Pre-designed stamp definition
class StampTemplate {
  final String label;
  final Color color;
  final String? subtitle;

  const StampTemplate({
    required this.label,
    required this.color,
    this.subtitle,
  });
}

class AddImagePdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const AddImagePdfScreen({super.key, this.initialFile, this.initialFileName});

  /// Generates a high-resolution transparent vector stamp PNG image
  static Future<Uint8List> generateStampPng({
    required String text,
    required Color color,
    double width = 320,
    double height = 100,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, width, height));

    // Outer boundary with rounded rectangle
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(6, 6, width - 12, height - 12),
      const Radius.circular(10),
    );

    // Subtle background tint
    final bgPaint = Paint()
      ..color = color.withValues(alpha: 0.12)
      ..style = PaintingStyle.fill;
    canvas.drawRRect(rrect, bgPaint);

    // Bold outer border
    final outerBorder = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5;
    canvas.drawRRect(rrect, outerBorder);

    // Fine inner border
    final innerRRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(12, 12, width - 24, height - 24),
      const Radius.circular(6),
    );
    final innerBorder = Paint()
      ..color = color.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawRRect(innerRRect, innerBorder);

    // Stamp text
    final textPainter = TextPainter(
      text: TextSpan(
        text: text.toUpperCase(),
        style: TextStyle(
          color: color,
          fontSize: 26,
          fontWeight: FontWeight.w900,
          letterSpacing: 3.5,
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    textPainter.layout(maxWidth: width - 36);
    final textOffset = Offset(
      (width - textPainter.width) / 2,
      (height - textPainter.height) / 2,
    );
    textPainter.paint(canvas, textOffset);

    final picture = recorder.endRecording();
    final img = await picture.toImage(width.toInt(), height.toInt());
    final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }

  @override
  State<AddImagePdfScreen> createState() => _AddImagePdfScreenState();
}

class _AddImagePdfScreenState extends State<AddImagePdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  // Image / Stamp State
  Uint8List? _imageBytes;
  String? _imageName;
  int _targetPage = 1;
  bool _applyToAllPages = false;

  // Active Placement on Current Page
  double _x = 100;
  double _y = 200;
  double _width = 160;
  double _height = 120;
  double _rotation = 0.0; // Degrees: 0 to 360
  double _opacity = 1.0; // 0.1 to 1.0

  // Per-page placement map for independent page configurations
  final Map<int, ImageStampPlacement> _pagePlacements = {};

  bool _isProcessing = false;
  String? _errorMessage;

  static const List<StampTemplate> _builtInStamps = [
    StampTemplate(
      label: 'APPROVED',
      color: Color(0xFF00A844),
      subtitle: 'Verified & Accepted',
    ),
    StampTemplate(
      label: 'CONFIDENTIAL',
      color: Color(0xFFDC2626),
      subtitle: 'Strictly Private',
    ),
    StampTemplate(
      label: 'DRAFT',
      color: Color(0xFFD97706),
      subtitle: 'Work in Progress',
    ),
    StampTemplate(
      label: 'URGENT',
      color: Color(0xFFEF4444),
      subtitle: 'Immediate Action Required',
    ),
    StampTemplate(
      label: 'COMPLETED',
      color: Color(0xFF003B20),
      subtitle: 'Finished & Signed',
    ),
    StampTemplate(
      label: 'REJECTED',
      color: Color(0xFF991B1B),
      subtitle: 'Not Approved',
    ),
    StampTemplate(
      label: 'OFFICIAL',
      color: Color(0xFF2563EB),
      subtitle: 'Authenticated Record',
    ),
    StampTemplate(
      label: 'VERIFIED',
      color: Color(0xFF0D9488),
      subtitle: 'Integrity Confirmed',
    ),
    StampTemplate(
      label: 'COPY',
      color: Color(0xFF475569),
      subtitle: 'Duplicate Copy',
    ),
  ];

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      _loadFile(
        widget.initialFile!,
        widget.initialFileName ?? 'Document.pdf',
        'Local Vault',
      );
    }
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
        _targetPage = 1;
        _pagePlacements.clear();
      });
    }
  }

  Future<void> _pickPdf() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF to Add Images/Stamps',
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

  Future<void> _pickImage() async {
    try {
      final res = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg'],
      );
      if (res.isNotEmpty && res.first.path != null) {
        final f = File(res.first.path!);
        final bytes = await f.readAsBytes();
        setState(() {
          _imageBytes = bytes;
          _imageName = res.first.name;
          _width = 160;
          _height = 120;
          _errorMessage = null;
        });
      }
    } catch (e) {
      setState(() => _errorMessage = 'Failed to load image: ${e.toString()}');
    }
  }

  static Future<Uint8List> generateStampPng({
    required String text,
    required Color color,
    double width = 320,
    double height = 100,
  }) => AddImagePdfScreen.generateStampPng(
    text: text,
    color: color,
    width: width,
    height: height,
  );

  /// Opens the built-in JM Doxs Stamp Picker bottom sheet
  Future<void> _openStampPicker() async {
    final selectedStamp = await showModalBottomSheet<StampTemplate>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Material(
        color: AppColors.surfaceCardColor(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        clipBehavior: Clip.antiAlias,
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.75,
          ),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const Row(
                  children: [
                    Icon(
                      Icons.verified_rounded,
                      color: JmEditorTheme.emerald,
                      size: 22,
                    ),
                    SizedBox(width: 8),
                    Text(
                      'Choose a Document Stamp',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: JmEditorTheme.forestGreen,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'Select from pre-configured legal and organizational stamps with vector border styling.',
                  style: TextStyle(
                    fontSize: 12,
                    color: JmEditorTheme.textMuted,
                  ),
                ),
                const SizedBox(height: 16),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _builtInStamps.length,
                    separatorBuilder: (context, index) =>
                        const Divider(height: 1),
                    itemBuilder: (context, idx) {
                      final stamp = _builtInStamps[idx];
                      return ListTile(
                        key: ValueKey('stamp_${stamp.label}'),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        leading: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: stamp.color.withValues(alpha: 0.12),
                            border: Border.all(color: stamp.color, width: 2),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            stamp.label,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.5,
                              color: stamp.color,
                            ),
                          ),
                        ),
                        title: Text(
                          stamp.label,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                          ),
                        ),
                        subtitle: stamp.subtitle != null
                            ? Text(
                                stamp.subtitle!,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: JmEditorTheme.textMuted,
                                ),
                              )
                            : null,
                        trailing: const Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 14,
                          color: JmEditorTheme.textMuted,
                        ),
                        onTap: () => Navigator.of(ctx).pop(stamp),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (selectedStamp != null) {
      final pngBytes = await generateStampPng(
        text: selectedStamp.label,
        color: selectedStamp.color,
      );
      if (mounted) {
        setState(() {
          _imageBytes = pngBytes;
          _imageName = 'Stamp: ${selectedStamp.label}';
          _width = 160;
          _height = 54;
          _errorMessage = null;
        });
      }
    }
  }

  void _onPageChanged(int newPage) {
    if (newPage == _targetPage || newPage < 1 || newPage > _pageCount) return;

    setState(() {
      if (!_applyToAllPages) {
        // Save placement for current page
        _pagePlacements[_targetPage] = ImageStampPlacement(
          x: _x,
          y: _y,
          width: _width,
          height: _height,
          rotation: _rotation,
          opacity: _opacity,
        );

        // Load placement for new page (or clone from default)
        if (_pagePlacements.containsKey(newPage)) {
          final p = _pagePlacements[newPage]!;
          _x = p.x;
          _y = p.y;
          _width = p.width;
          _height = p.height;
          _rotation = p.rotation;
          _opacity = p.opacity;
        }
      }
      _targetPage = newPage;
    });
  }

  void _setRotation(double degrees) {
    final normalized = (degrees % 360 + 360) % 360;
    setState(() {
      _rotation = normalized;
      if (!_applyToAllPages) {
        _pagePlacements[_targetPage]?.rotation = normalized;
      } else {
        for (final p in _pagePlacements.values) {
          p.rotation = normalized;
        }
      }
    });
  }

  void _rotateClockwise90() {
    _setRotation((_rotation + 90) % 360);
  }

  void _resetRotation() {
    _setRotation(0.0);
  }

  Future<void> _handleApplyImage() async {
    if (_selectedFile == null) {
      setState(() => _errorMessage = 'Please select a PDF document first.');
      return;
    }
    if (_imageBytes == null) {
      setState(() => _errorMessage = 'Please select an image or stamp first.');
      return;
    }

    setState(() {
      _isProcessing = true;
      _errorMessage = null;
    });

    try {
      final overlays = <PdfImageOverlayModel>[];

      if (_applyToAllPages) {
        // Apply uniform configured placement & rotation to all pages
        overlays.add(
          PdfImageOverlayModel(
            id: 'img_${DateTime.now().millisecondsSinceEpoch}',
            imageBytes: _imageBytes!,
            imageName: _imageName,
            pageNumber: 1,
            x: _x,
            y: _y,
            width: _width,
            height: _height,
            rotation: _rotation,
            opacity: _opacity,
            applyToAllPages: true,
          ),
        );
      } else {
        // Save current page state
        _pagePlacements[_targetPage] = ImageStampPlacement(
          x: _x,
          y: _y,
          width: _width,
          height: _height,
          rotation: _rotation,
          opacity: _opacity,
        );

        // Add overlays for all customized pages
        for (final entry in _pagePlacements.entries) {
          final pageNum = entry.key;
          final p = entry.value;
          overlays.add(
            PdfImageOverlayModel(
              id: 'img_${pageNum}_${DateTime.now().millisecondsSinceEpoch}',
              imageBytes: _imageBytes!,
              imageName: _imageName,
              pageNumber: pageNum,
              x: p.x,
              y: p.y,
              width: p.width,
              height: p.height,
              rotation: p.rotation,
              opacity: p.opacity,
              applyToAllPages: false,
            ),
          );
        }
      }

      final outName =
          'Stamped_${_fileName?.replaceAll('.pdf', '') ?? 'document'}';
      final result = await LocalPdfService.addImagesToPdf(
        file: _selectedFile!,
        images: overlays,
        outputTitle: outName,
      );

      if (!mounted) return;
      context.read<DocumentProvider>().loadDocuments();

      await PdfSuccessResultSheet.show(
        context,
        toolTitle: 'Add Images & Stamps',
        document: result.document,
        pageCount: result.pageCount,
        customNote: _applyToAllPages
            ? 'Embedded image/stamp across all ${result.pageCount} pages at ${_rotation.toInt()}° rotation with ${(_opacity * 100).toInt()}% opacity.'
            : 'Embedded image/stamp on page $_targetPage at ${_rotation.toInt()}° rotation with ${(_opacity * 100).toInt()}% opacity.',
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
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(
        title: const Text(
          'Add Images & Stamps',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 18,
            color: Colors.white,
          ),
        ),
        backgroundColor: JmEditorTheme.forestGreen,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_selectedFile == null)
              _buildPickPdfCard()
            else
              PdfFilePickerHeader(
                file: _selectedFile!,
                fileName: _fileName ?? 'Document.pdf',
                fileSize: _fileSize,
                pageCount: _pageCount,
                sourceLabel: _sourceLabel,
                onChangeFile: _pickPdf,
              ),
            const SizedBox(height: 18),

            // Image & Stamp Picker Section
            _buildImagePickerSection(),
            const SizedBox(height: 18),

            // Interactive PDF Overlay Preview
            if (_selectedFile != null && _imageBytes != null) ...[
              InteractivePdfOverlayPreview(
                pdfFile: _selectedFile,
                currentPage: _targetPage,
                elementX: _x,
                elementY: _y,
                elementWidth: _width,
                elementHeight: _height,
                elementRotation: _rotation,
                totalPages: _pageCount,
                label: 'Image / Stamp',
                overlayChild: Opacity(
                  opacity: _opacity,
                  child: Image.memory(_imageBytes!, fit: BoxFit.contain),
                ),
                onElementChanged: (rect) {
                  setState(() {
                    _x = rect.left;
                    _y = rect.top;
                    _width = rect.width;
                    _height = rect.height;
                    if (!_applyToAllPages) {
                      _pagePlacements[_targetPage] = ImageStampPlacement(
                        x: _x,
                        y: _y,
                        width: _width,
                        height: _height,
                        rotation: _rotation,
                        opacity: _opacity,
                      );
                    }
                  });
                },
                onPageChanged: _onPageChanged,
              ),
              const SizedBox(height: 18),

              // Appearance & Controls Card
              _buildAppearanceControlsCard(),
              const SizedBox(height: 18),
            ],

            if (_errorMessage != null)
              Container(
                margin: const EdgeInsets.only(bottom: 16),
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
                          fontSize: 12,
                          color: AppColors.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Submit Button
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                onPressed: _isProcessing ? null : _handleApplyImage,
                style: ElevatedButton.styleFrom(
                  backgroundColor: JmEditorTheme.forestGreen,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: 0,
                ),
                child: _isProcessing
                    ? const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          ),
                          SizedBox(width: 12),
                          Text(
                            'Embedding Image / Stamp...',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                        ],
                      )
                    : const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.layers_rounded, size: 20),
                          SizedBox(width: 8),
                          Text(
                            'Embed to PDF',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPickPdfCard() {
    return GestureDetector(
      onTap: _pickPdf,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
        decoration: BoxDecoration(
          color: AppColors.surfaceCardColor(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.borderColor(context), width: 1.5),
          boxShadow: AppColors.subtleShadow,
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: JmEditorTheme.emerald.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.picture_as_pdf_rounded,
                size: 36,
                color: JmEditorTheme.forestGreen,
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Select PDF Document',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: JmEditorTheme.forestGreen,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Choose from Phone Storage or Local Vault',
              style: TextStyle(fontSize: 12, color: JmEditorTheme.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImagePickerSection() {
    if (_imageBytes == null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppColors.surfaceCardColor(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.borderColor(context)),
          boxShadow: AppColors.subtleShadow,
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: JmEditorTheme.emerald.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.add_photo_alternate_rounded,
                size: 28,
                color: JmEditorTheme.emerald,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Select Image or Choose a Stamp',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.bold,
                color: JmEditorTheme.forestGreen,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Supports PNG with transparency, JPG, and pre-designed stamps',
              style: TextStyle(fontSize: 11, color: JmEditorTheme.textMuted),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickImage,
                    icon: const Icon(Icons.photo_library_outlined, size: 18),
                    label: const Text('Upload Image'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: JmEditorTheme.forestGreen,
                      side: const BorderSide(color: JmEditorTheme.forestGreen),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _openStampPicker,
                    icon: const Icon(
                      Icons.verified_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                    label: const Text('Choose Stamp'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: JmEditorTheme.emerald,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      elevation: 0,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Row(
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: JmEditorTheme.surfaceMuted,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: JmEditorTheme.border),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(_imageBytes!, fit: BoxFit.contain),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _imageName ?? 'Stamp Image',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: JmEditorTheme.black,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${(_imageBytes!.lengthInBytes / 1024).toStringAsFixed(1)} KB • Rotation: ${_rotation.toInt()}°',
                  style: const TextStyle(
                    fontSize: 11,
                    color: JmEditorTheme.textMuted,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(
              Icons.verified_rounded,
              color: JmEditorTheme.emerald,
              size: 20,
            ),
            tooltip: 'Choose Different Stamp',
            onPressed: _openStampPicker,
          ),
          IconButton(
            icon: const Icon(
              Icons.edit_rounded,
              color: JmEditorTheme.forestGreen,
              size: 20,
            ),
            tooltip: 'Upload Different Image',
            onPressed: _pickImage,
          ),
          IconButton(
            icon: const Icon(
              Icons.delete_outline_rounded,
              color: AppColors.error,
              size: 20,
            ),
            tooltip: 'Remove',
            onPressed: () => setState(() => _imageBytes = null),
          ),
        ],
      ),
    );
  }

  Widget _buildAppearanceControlsCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section Header: Multi-Page Mode Toggle
          Row(
            children: [
              const Icon(
                Icons.tune_rounded,
                color: JmEditorTheme.forestGreen,
                size: 20,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Orientation & Placement Controls',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: JmEditorTheme.forestGreen,
                  ),
                ),
              ),
              Switch(
                value: _applyToAllPages,
                activeThumbColor: JmEditorTheme.emerald,
                activeTrackColor: JmEditorTheme.emerald.withValues(alpha: 0.3),
                onChanged: (v) {
                  setState(() {
                    _applyToAllPages = v;
                    if (v) {
                      // Apply current placement to all pages
                      for (int p = 1; p <= max(1, _pageCount); p++) {
                        _pagePlacements[p] = ImageStampPlacement(
                          x: _x,
                          y: _y,
                          width: _width,
                          height: _height,
                          rotation: _rotation,
                          opacity: _opacity,
                        );
                      }
                    }
                  });
                },
              ),
              const Text(
                'All Pages',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // 1. ROTATION CONTROL (Prominent & Real-time)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: JmEditorTheme.surfaceMuted,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: JmEditorTheme.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.rotate_right_rounded,
                          size: 18,
                          color: JmEditorTheme.emerald,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Rotation: ${_rotation.toInt()}°',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: JmEditorTheme.forestGreen,
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        IconButton(
                          icon: const Icon(
                            Icons.refresh_rounded,
                            size: 18,
                            color: JmEditorTheme.textMuted,
                          ),
                          tooltip: 'Reset Orientation to 0°',
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: _resetRotation,
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const Icon(
                            Icons.rotate_90_degrees_cw_rounded,
                            size: 18,
                            color: JmEditorTheme.emerald,
                          ),
                          tooltip: 'Rotate +90° Clockwise',
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: _rotateClockwise90,
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 6),

                // Continuous Rotation Slider (0° to 360°)
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    activeTrackColor: JmEditorTheme.emerald,
                    thumbColor: JmEditorTheme.emerald,
                    inactiveTrackColor: JmEditorTheme.border,
                    trackHeight: 4,
                  ),
                  child: Slider(
                    value: _rotation.clamp(0.0, 360.0),
                    min: 0.0,
                    max: 360.0,
                    onChanged: (v) => _setRotation(v),
                  ),
                ),

                // Quick Angle Preset Chips (0°, 90°, 180°, 270°)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _buildAngleChip(0),
                    _buildAngleChip(90),
                    _buildAngleChip(180),
                    _buildAngleChip(270),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 2. OPACITY CONTROL
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Opacity',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: JmEditorTheme.textMuted,
                    ),
                  ),
                  Text(
                    '${(_opacity * 100).toInt()}%',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: JmEditorTheme.emerald,
                    ),
                  ),
                ],
              ),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: JmEditorTheme.forestGreen,
                  thumbColor: JmEditorTheme.forestGreen,
                  inactiveTrackColor: JmEditorTheme.border,
                  trackHeight: 4,
                ),
                child: Slider(
                  value: _opacity,
                  min: 0.1,
                  max: 1.0,
                  divisions: 9,
                  onChanged: (v) {
                    setState(() {
                      _opacity = v;
                      if (!_applyToAllPages) {
                        _pagePlacements[_targetPage]?.opacity = v;
                      } else {
                        for (final p in _pagePlacements.values) {
                          p.opacity = v;
                        }
                      }
                    });
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // 3. TARGET PAGE SELECTION (when All Pages is OFF)
          if (!_applyToAllPages && _pageCount > 1) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Target Page: $_targetPage of $_pageCount',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: JmEditorTheme.textMuted,
                  ),
                ),
                Text(
                  _pagePlacements.containsKey(_targetPage)
                      ? 'Custom Placement Loaded'
                      : 'Default Placement',
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: JmEditorTheme.emerald,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: JmEditorTheme.forestGreen,
                thumbColor: JmEditorTheme.forestGreen,
                inactiveTrackColor: JmEditorTheme.border,
                trackHeight: 4,
              ),
              child: Slider(
                value: _targetPage.toDouble().clamp(1.0, _pageCount.toDouble()),
                min: 1.0,
                max: _pageCount.toDouble(),
                divisions: _pageCount - 1,
                onChanged: (v) => _onPageChanged(v.toInt()),
              ),
            ),
            const SizedBox(height: 8),
          ],

          // 4. FINE-GRAINED POSITION SLIDERS (X and Y coordinates)
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'X: ${_x.toInt()} pt',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: JmEditorTheme.textMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Slider(
                      value: _x.clamp(0.0, 500.0),
                      min: 0.0,
                      max: 500.0,
                      activeColor: JmEditorTheme.forestGreen,
                      onChanged: (v) => setState(() => _x = v),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Y: ${_y.toInt()} pt',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: JmEditorTheme.textMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Slider(
                      value: _y.clamp(0.0, 800.0),
                      min: 0.0,
                      max: 800.0,
                      activeColor: JmEditorTheme.forestGreen,
                      onChanged: (v) => setState(() => _y = v),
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

  Widget _buildAngleChip(int degrees) {
    final isSelected = (_rotation.round() % 360) == (degrees % 360);
    return InkWell(
      onTap: () => _setRotation(degrees.toDouble()),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? JmEditorTheme.forestGreen : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected
                ? JmEditorTheme.forestGreen
                : JmEditorTheme.border,
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Text(
          '$degrees°',
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
            color: isSelected ? Colors.white : JmEditorTheme.black,
          ),
        ),
      ),
    );
  }
}
