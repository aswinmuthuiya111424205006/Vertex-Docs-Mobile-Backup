import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../documents/providers/document_provider.dart';
import '../models/pdf_operation_models.dart';
import '../services/local_pdf_service.dart';
import '../widgets/interactive_pdf_overlay_preview.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/pdf_success_result_sheet.dart';

class AddImagePdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const AddImagePdfScreen({
    super.key,
    this.initialFile,
    this.initialFileName,
  });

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
  double _x = 100;
  double _y = 200;
  double _width = 160;
  double _height = 120;
  double _rotation = 0;
  double _opacity = 1.0;

  bool _isProcessing = false;
  String? _errorMessage;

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
          _errorMessage = null;
        });
      }
    } catch (e) {
      setState(() => _errorMessage = 'Failed to load image: ${e.toString()}');
    }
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
      final overlay = PdfImageOverlayModel(
        id: 'img_${DateTime.now().millisecondsSinceEpoch}',
        imageBytes: _imageBytes!,
        imageName: _imageName,
        pageNumber: _targetPage,
        x: _x,
        y: _y,
        width: _width,
        height: _height,
        rotation: _rotation,
        opacity: _opacity,
        applyToAllPages: _applyToAllPages,
      );

      final outName = 'Stamped_${_fileName?.replaceAll('.pdf', '') ?? 'document'}';
      final result = await LocalPdfService.addImagesToPdf(
        file: _selectedFile!,
        images: [overlay],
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
            ? 'Embedded image across all ${result.pageCount} pages with ${(_opacity * 100).toInt()}% opacity.'
            : 'Embedded image on page $_targetPage with ${(_opacity * 100).toInt()}% opacity.',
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
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text(
          'Add Images & Stamps',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18, color: Colors.white),
        ),
        backgroundColor: AppColors.darkNavy,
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

            // Image Picker Section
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
                  child: Image.memory(
                    _imageBytes!,
                    fit: BoxFit.contain,
                  ),
                ),
                onElementChanged: (rect) {
                  setState(() {
                    _x = rect.left;
                    _y = rect.top;
                    _width = rect.width;
                    _height = rect.height;
                  });
                },
                onPageChanged: (page) {
                  setState(() => _targetPage = page);
                },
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
                    const Icon(Icons.error_outline_rounded, color: AppColors.error, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(fontSize: 12, color: AppColors.error, fontWeight: FontWeight.w600),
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
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  elevation: 0,
                ),
                child: _isProcessing
                    ? const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          ),
                          SizedBox(width: 12),
                          Text('Embedding Image...', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        ],
                      )
                    : const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.layers_rounded, size: 20),
                          SizedBox(width: 8),
                          Text(
                            'Embed Image to PDF',
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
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
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.border, width: 1.5),
          boxShadow: AppColors.subtleShadow,
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.picture_as_pdf_rounded, size: 36, color: Color(0xFF2563EB)),
            ),
            const SizedBox(height: 16),
            const Text(
              'Select PDF Document',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.text),
            ),
            const SizedBox(height: 6),
            const Text(
              'Choose from Phone Storage or Local Vault',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImagePickerSection() {
    if (_imageBytes == null) {
      return GestureDetector(
        onTap: _pickImage,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border, style: BorderStyle.solid),
          ),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.08),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.add_photo_alternate_rounded, size: 30, color: AppColors.primary),
              ),
              const SizedBox(height: 10),
              const Text(
                'Select Image or Stamp to Embed',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
              ),
              const SizedBox(height: 4),
              const Text(
                'Supports PNG (transparent), JPG, and JPEG',
                style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: const Color(0xFFF3F4F6),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.border),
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
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.textPrimary),
                ),
                const SizedBox(height: 4),
                Text(
                  '${(_imageBytes!.lengthInBytes / 1024).toStringAsFixed(1)} KB',
                  style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.edit_rounded, color: AppColors.primary, size: 20),
            tooltip: 'Change Image',
            onPressed: _pickImage,
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline_rounded, color: AppColors.error, size: 20),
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
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.tune_rounded, color: AppColors.primary, size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Opacity & Multi-Page Settings',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.textPrimary),
                ),
              ),
              Switch(
                value: _applyToAllPages,
                activeThumbColor: AppColors.primary,
                onChanged: (v) => setState(() => _applyToAllPages = v),
              ),
              const Text('All Pages', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 12),

          // Opacity Slider
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Opacity', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
                  Text('${(_opacity * 100).toInt()}%', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.primary)),
                ],
              ),
              Slider(
                value: _opacity,
                min: 0.1,
                max: 1.0,
                divisions: 9,
                activeColor: AppColors.primary,
                onChanged: (v) => setState(() => _opacity = v),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Rotation & Fine-Tuning
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Rotation: ${_rotation.toInt()}°', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                    Slider(
                      value: _rotation,
                      min: 0,
                      max: 270,
                      divisions: 3,
                      activeColor: AppColors.primary,
                      onChanged: (v) => setState(() => _rotation = v),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Target Page: $_targetPage of ${_pageCount > 0 ? _pageCount : 1}', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                    Slider(
                      value: _targetPage.toDouble().clamp(1.0, (_pageCount > 0 ? _pageCount : 1).toDouble()),
                      min: 1.0,
                      max: (_pageCount > 0 ? _pageCount : 1).toDouble(),
                      divisions: _pageCount > 1 ? _pageCount - 1 : 1,
                      activeColor: AppColors.primary,
                      onChanged: _pageCount > 1
                          ? (v) => setState(() => _targetPage = v.toInt())
                          : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('X: ${_x.toInt()} pt', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                    Slider(
                      value: _x.clamp(0, 500),
                      min: 0,
                      max: 500,
                      activeColor: AppColors.primary,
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
                    Text('Y: ${_y.toInt()} pt', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                    Slider(
                      value: _y.clamp(0, 800),
                      min: 0,
                      max: 800,
                      activeColor: AppColors.primary,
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
}
