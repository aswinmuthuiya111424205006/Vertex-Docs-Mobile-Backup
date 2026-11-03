import 'dart:io';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:provider/provider.dart';
import 'package:open_filex/open_filex.dart';

import '../../../core/constants/app_colors.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../services/local_pdf_service.dart';

class ImageToPdfScreen extends StatefulWidget {
  const ImageToPdfScreen({super.key});

  @override
  State<ImageToPdfScreen> createState() => _ImageToPdfScreenState();
}

class _ImageToPdfScreenState extends State<ImageToPdfScreen> {
  final List<PlatformFile> _selectedImages = [];
  final _pdfTitleController = TextEditingController(
    text: 'Scanned_Images_Document',
  );
  bool _isGenerating = false;
  String? _generatedPdfPath;

  @override
  void dispose() {
    _pdfTitleController.dispose();
    super.dispose();
  }

  Future<void> _pickImages() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.image,
      );

      if (files.isNotEmpty) {
        setState(() {
          _selectedImages.addAll(files);
        });
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error picking images: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  Future<void> _convertToPdf() async {
    if (_selectedImages.isEmpty) return;

    setState(() {
      _isGenerating = true;
    });

    try {
      final pdf = pw.Document();

      for (final img in _selectedImages) {
        if (img.path != null) {
          final file = File(img.path!);
          final imageBytes = await file.readAsBytes();
          final image = pw.MemoryImage(imageBytes);

          pdf.addPage(
            pw.Page(
              pageFormat: PdfPageFormat.a4,
              build: (pw.Context context) {
                return pw.Center(
                  child: pw.Image(image, fit: pw.BoxFit.contain),
                );
              },
            ),
          );
        }
      }

      final dir = await LocalPdfService.getLocalVaultDirectory();
      final title = _pdfTitleController.text.trim().isEmpty
          ? 'Image_Document'
          : _pdfTitleController.text.trim();
      final filePath =
          '${dir.path}/${title.replaceAll(' ', '_')}_${DateTime.now().millisecondsSinceEpoch}.pdf';
      final file = File(filePath);
      await file.writeAsBytes(await pdf.save());

      // Register in library
      final newDoc = DocumentModel(
        id: 'img-pdf-${DateTime.now().millisecondsSinceEpoch}',
        title: title,
        fileName: file.path.split(RegExp(r'[\\/]')).last,
        mimeType: 'application/pdf',
        fileSizeBytes: await file.length(),
        storagePath: file.path,
        description: 'Compiled from ${_selectedImages.length} image page(s).',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        isLocalDraft: false,
        content:
            'Compiled image PDF document with ${_selectedImages.length} page(s).',
      );

      if (mounted) {
        await context.read<DocumentProvider>().addDocument(newDoc);
      }

      setState(() {
        _isGenerating = false;
        _generatedPdfPath = filePath;
      });

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('PDF created with ${_selectedImages.length} page(s)!'),
          backgroundColor: AppColors.navyPrimary,
          action: SnackBarAction(
            label: 'Open',
            textColor: Colors.white,
            onPressed: () {
              OpenFilex.open(filePath);
            },
          ),
        ),
      );
    } catch (e) {
      setState(() {
        _isGenerating = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to generate PDF: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Image to PDF Converter')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Info Header Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.photo_library_rounded,
                    color: AppColors.royalBlue,
                    size: 28,
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Genuine Client-Side Compilation',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navyPrimary,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Converts your chosen photos and document scans into a multi-page PDF on your device.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Document Title
            TextField(
              controller: _pdfTitleController,
              decoration: const InputDecoration(
                labelText: 'Resulting PDF Name',
                hintText: 'e.g. Scanned_Receipts_Oct',
                prefixIcon: Icon(
                  Icons.picture_as_pdf_rounded,
                  color: AppColors.pdfRed,
                ),
              ),
            ),
            const SizedBox(height: 20),

            // Image Picker Button
            OutlinedButton.icon(
              onPressed: _isGenerating ? null : _pickImages,
              icon: const Icon(Icons.add_photo_alternate_rounded, size: 20),
              label: Text(
                _selectedImages.isEmpty
                    ? 'Select Images / Scans'
                    : 'Add More Images (${_selectedImages.length} selected)',
              ),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
              ),
            ),
            const SizedBox(height: 16),

            // Selected Images List Preview
            if (_selectedImages.isNotEmpty) ...[
              const Text(
                'Pages to Include:',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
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
                  return Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: AppColors.royalBlueSoft,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${i + 1}',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: AppColors.royalBlue,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            img.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.remove_circle_outline,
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
                _isGenerating ? 'Compiling PDF...' : 'Generate PDF Document',
              ),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: AppColors.navyPrimary,
              ),
            ),

            if (_generatedPdfPath != null) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () => OpenFilex.open(_generatedPdfPath!),
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: const Text('Open Generated PDF'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
