import 'dart:io';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../documents/providers/document_provider.dart';
import '../services/offline_image_pdf_service.dart';
import '../widgets/pdf_success_result_sheet.dart';

class ImageToPdfScreen extends StatefulWidget {
  final List<File>? initialImages;

  const ImageToPdfScreen({super.key, this.initialImages});

  @override
  State<ImageToPdfScreen> createState() => _ImageToPdfScreenState();
}

class _ImageToPdfScreenState extends State<ImageToPdfScreen> {
  final List<File> _selectedImages = [];
  final _pdfTitleController = TextEditingController(
    text: 'Scanned_Images_Document',
  );
  final ImagePicker _picker = ImagePicker();

  String _pageSize = 'a4';
  String _orientation = 'portrait';
  bool _isGenerating = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (widget.initialImages != null && widget.initialImages!.isNotEmpty) {
      _selectedImages.addAll(widget.initialImages!);
    }
  }

  @override
  void dispose() {
    _pdfTitleController.dispose();
    super.dispose();
  }

  Future<void> _pickImages() async {
    try {
      final pickedFiles = await _picker.pickMultiImage();
      if (pickedFiles.isNotEmpty) {
        setState(() {
          _selectedImages.addAll(pickedFiles.map((x) => File(x.path)));
          _errorMessage = null;
        });
      }
    } catch (_) {
      try {
        final files = await FilePicker.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
        );
        if (files.isNotEmpty) {
          setState(() {
            _selectedImages.addAll(
              files.where((f) => f.path != null).map((f) => File(f.path!)),
            );
            _errorMessage = null;
          });
        }
      } catch (e) {
        setState(() => _errorMessage = 'Failed to pick images: $e');
      }
    }
  }

  Future<void> _convertToPdf() async {
    if (_selectedImages.isEmpty) return;

    setState(() {
      _isGenerating = true;
      _errorMessage = null;
    });

    try {
      final docProvider = context.read<DocumentProvider>();
      int totalInputBytes = 0;
      for (final imgFile in _selectedImages) {
        if (await imgFile.exists()) {
          totalInputBytes += await imgFile.length();
        }
      }
      await LocalStorageService.ensureQuotaForOperation(
        estimatedBytes: (totalInputBytes * 0.5).round().clamp(
          1024,
          100 * 1024 * 1024,
        ),
        currentUsedBytes: docProvider.actualVaultUsageBytes,
      );

      final pdf = pw.Document();
      final pageFormat = _pageSize == 'letter'
          ? (_orientation == 'landscape'
                ? PdfPageFormat.letter.landscape
                : PdfPageFormat.letter)
          : (_orientation == 'landscape'
                ? PdfPageFormat.a4.landscape
                : PdfPageFormat.a4);

      for (final imgFile in _selectedImages) {
        if (await imgFile.exists()) {
          final prepared = await OfflineImagePdfService.prepareImageForPdf(
            imgFile,
          );
          final image = pw.MemoryImage(prepared.bytes);

          pdf.addPage(
            pw.Page(
              pageFormat: pageFormat,
              margin: const pw.EdgeInsets.all(20),
              build: (pw.Context context) {
                return pw.Center(
                  child: pw.Image(image, fit: pw.BoxFit.contain),
                );
              },
            ),
          );
        }
      }

      final title = _pdfTitleController.text.trim().isEmpty
          ? 'Image_Document'
          : _pdfTitleController.text.trim();
      final baseName = title.replaceAll(
        RegExp(r'\.pdf$', caseSensitive: false),
        '',
      );
      final pdfBytes = await pdf.save();

      final writeRes = await LocalStorageService.writeBytesToManagedVault(
        targetFileName: '$baseName.pdf',
        bytes: pdfBytes,
        currentUsedBytes: docProvider.actualVaultUsageBytes,
        sourceFileToPreserveCheck: _selectedImages.first,
      );

      final newDoc = writeRes.toDocumentModel(
        id: 'img-pdf-${DateTime.now().millisecondsSinceEpoch}',
        title: baseName,
        mimeType: 'application/pdf',
        fileExtension: 'pdf',
        originalFileName: '$baseName.pdf',
        description: 'Compiled from ${_selectedImages.length} image page(s).',
        content:
            'Compiled image PDF document with ${_selectedImages.length} page(s).',
      );

      if (mounted) {
        await docProvider.addDocument(newDoc);
        if (!mounted) return;
        setState(() => _isGenerating = false);

        PdfSuccessResultSheet.show(
          context,
          document: newDoc,
          pageCount: _selectedImages.length,
          toolTitle: 'Images to PDF Complete',
          customNote:
              '${_selectedImages.length} photos converted into a ${_pageSize.toUpperCase()} document',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isGenerating = false;
          _errorMessage = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(
        title: Text(
          'Image to PDF',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.textColor(context),
          ),
        ),
        backgroundColor: Colors.white,
        foregroundColor: AppColors.textColor(context),
        elevation: 0.5,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Info Header Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surfaceCardColor(context),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.borderColor(context)),
                boxShadow: AppColors.subtleShadow,
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.lightPurple,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.photo_library_rounded,
                      color: AppColors.primary,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Client-Side Image Compilation',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                        SizedBox(height: 3),
                        Text(
                          'Converts device photos and scans into a clean multi-page PDF on your phone.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondaryColor(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Document Title Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surfaceCardColor(context),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.borderColor(context)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Resulting PDF Title',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondaryColor(context),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    style: TextStyle(color: AppColors.textColor(context)),
                    controller: _pdfTitleController,
                    decoration: InputDecoration(
                      hintText: 'e.g. Scanned_Receipts_Oct',
                      prefixIcon: const Icon(
                        Icons.picture_as_pdf_rounded,
                        color: AppColors.primary,
                        size: 22,
                      ),
                      filled: true,
                      fillColor: AppColors.inputFillColor(context),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Format Options Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surfaceCardColor(context),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.borderColor(context)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Page Setup',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondaryColor(context),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _buildChoiceChip(
                          label: 'A4 Size',
                          isSelected: _pageSize == 'a4',
                          onTap: () => setState(() => _pageSize = 'a4'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildChoiceChip(
                          label: 'US Letter',
                          isSelected: _pageSize == 'letter',
                          onTap: () => setState(() => _pageSize = 'letter'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _buildChoiceChip(
                          label: 'Portrait',
                          isSelected: _orientation == 'portrait',
                          onTap: () =>
                              setState(() => _orientation = 'portrait'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildChoiceChip(
                          label: 'Landscape',
                          isSelected: _orientation == 'landscape',
                          onTap: () =>
                              setState(() => _orientation = 'landscape'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Pick Images Button
            ElevatedButton.icon(
              onPressed: _isGenerating ? null : _pickImages,
              icon: const Icon(Icons.add_photo_alternate_rounded, size: 20),
              label: Text(
                _selectedImages.isEmpty
                    ? 'Select Images / Photos'
                    : 'Add More Images (${_selectedImages.length} selected)',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.lightPurple,
                foregroundColor: AppColors.primary,
                elevation: 0,
                side: const BorderSide(color: AppColors.primary),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Selected Images List Preview
            if (_selectedImages.isNotEmpty) ...[
              Text(
                'Selected Pages (${_selectedImages.length}):',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondaryColor(context),
                ),
              ),
              const SizedBox(height: 8),
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _selectedImages.length,
                separatorBuilder: (ctx, i) => const SizedBox(height: 8),
                itemBuilder: (ctx, i) {
                  final img = _selectedImages[i];
                  final name = img.path.split(RegExp(r'[\\/]')).last;
                  return Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceCardColor(context),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.borderColor(context)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: AppColors.lightPurple,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${i + 1}',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textColor(context),
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            color: AppColors.error,
                            size: 20,
                          ),
                          onPressed: () {
                            setState(() {
                              _selectedImages.removeAt(i);
                            });
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 20),
            ],

            if (_errorMessage != null) ...[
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
              const SizedBox(height: 16),
            ],

            // Action Button
            ElevatedButton.icon(
              onPressed: (_selectedImages.isEmpty || _isGenerating)
                  ? null
                  : _convertToPdf,
              icon: _isGenerating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.picture_as_pdf_rounded, size: 20),
              label: Text(
                _isGenerating ? 'Compiling PDF...' : 'Convert to PDF Now',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChoiceChip({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.primary
              : AppColors.surfaceMutedColor(context),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected
                ? Colors.white
                : AppColors.textSecondaryColor(context),
          ),
        ),
      ),
    );
  }
}
