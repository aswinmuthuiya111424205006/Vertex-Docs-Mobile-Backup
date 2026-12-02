import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../../documents/widgets/storage_limit_dialog.dart';
import '../services/local_pdf_service.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/pdf_success_result_sheet.dart';

enum LocalPdfToolType {
  split,
  compress,
  rotate,
  pageNumbers,
  watermark,
  protect,
  unlock,
}

class GenericLocalPdfToolScreen extends StatefulWidget {
  final LocalPdfToolType toolType;

  const GenericLocalPdfToolScreen({super.key, required this.toolType});

  @override
  State<GenericLocalPdfToolScreen> createState() =>
      _GenericLocalPdfToolScreenState();
}

class _GenericLocalPdfToolScreenState extends State<GenericLocalPdfToolScreen> {
  File? _selectedFile;
  String? _selectedFileName;
  int _selectedFileSize = 0;
  int _pageCount = 1;
  String _sourceLabel = 'Phone Storage';

  // Config controllers
  final TextEditingController _paramController = TextEditingController();
  final TextEditingController _titleController = TextEditingController();
  int _rotationDegrees = 90;

  bool _isProcessing = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (widget.toolType == LocalPdfToolType.watermark) {
      _paramController.text = 'CONFIDENTIAL';
    }
  }

  @override
  void dispose() {
    _paramController.dispose();
    _titleController.dispose();
    super.dispose();
  }

  String get _toolTitle {
    switch (widget.toolType) {
      case LocalPdfToolType.split:
        return 'Split PDF';
      case LocalPdfToolType.compress:
        return 'Compress PDF';
      case LocalPdfToolType.rotate:
        return 'Rotate PDF';
      case LocalPdfToolType.pageNumbers:
        return 'Add Page Numbers';
      case LocalPdfToolType.watermark:
        return 'Add Watermark';
      case LocalPdfToolType.protect:
        return 'Protect PDF';
      case LocalPdfToolType.unlock:
        return 'Unlock PDF';
    }
  }

  IconData get _toolIcon {
    switch (widget.toolType) {
      case LocalPdfToolType.split:
        return Icons.call_split_rounded;
      case LocalPdfToolType.compress:
        return Icons.compress_rounded;
      case LocalPdfToolType.rotate:
        return Icons.rotate_right_rounded;
      case LocalPdfToolType.pageNumbers:
        return Icons.format_list_numbered_rounded;
      case LocalPdfToolType.watermark:
        return Icons.branding_watermark_rounded;
      case LocalPdfToolType.protect:
        return Icons.lock_outline_rounded;
      case LocalPdfToolType.unlock:
        return Icons.lock_open_rounded;
    }
  }

  Color get _toolColor {
    switch (widget.toolType) {
      case LocalPdfToolType.split:
        return const Color(0xFF0284C7);
      case LocalPdfToolType.compress:
        return const Color(0xFFD97706);
      case LocalPdfToolType.rotate:
        return const Color(0xFF2563EB);
      case LocalPdfToolType.pageNumbers:
        return const Color(0xFF059669);
      case LocalPdfToolType.watermark:
        return const Color(0xFF9333EA);
      case LocalPdfToolType.protect:
        return const Color(0xFFDC2626);
      case LocalPdfToolType.unlock:
        return const Color(0xFF16A34A);
    }
  }

  Future<void> _choosePdf() async {
    setState(() => _errorMessage = null);
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF for $_toolTitle',
      subtitle: 'Choose from Vertex Docs Local Vault or device files',
    );

    if (choice == null || !mounted) return;

    if (choice == PdfSourceChoice.localVault) {
      final selectedDocs = await LocalVaultPdfPickerModal.show(context);
      if (selectedDocs != null && selectedDocs.isNotEmpty) {
        final doc = selectedDocs.first;
        if (doc.storagePath != null && File(doc.storagePath!).existsSync()) {
          final file = File(doc.storagePath!);
          final pages = await LocalPdfService.getPageCount(file);
          final size = await file.length();
          setState(() {
            _selectedFile = file;
            _selectedFileName = doc.fileName;
            _selectedFileSize = size;
            _pageCount = pages;
            _sourceLabel = 'Local Vault';
            _titleController.text =
                '${doc.title}_${_toolTitle.replaceAll(" ", "_")}';
          });
        }
      }
    } else {
      try {
        final pickedFiles = await FilePicker.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['pdf'],
        );
        if (pickedFiles.isNotEmpty) {
          final pf = pickedFiles.first;
          if (pf.path != null && File(pf.path!).existsSync()) {
            final file = File(pf.path!);
            final pages = await LocalPdfService.getPageCount(file);
            final size = await file.length();
            setState(() {
              _selectedFile = file;
              _selectedFileName = pf.name;
              _selectedFileSize = size;
              _pageCount = pages;
              _sourceLabel = 'Phone Storage';
              _titleController.text =
                  '${pf.name.replaceAll(".pdf", "")}_${_toolTitle.replaceAll(" ", "_")}';
            });
          }
        }
      } catch (e) {
        setState(() => _errorMessage = 'Could not access device storage: $e');
      }
    }
  }

  Future<void> _process() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _errorMessage = null;
    });

    try {
      final docProvider = context.read<DocumentProvider>();

      // Pre-Execution Storage Check (100 MB Limit)
      final estimatedBytes = LocalStorageService.estimateOutputSizeBytes(
        _selectedFile!,
      );
      if (!docProvider.hasLocalVaultSpaceFor(estimatedBytes)) {
        final proceed = await StorageLimitDialog.show(
          context,
          currentUsageBytes: docProvider.actualVaultUsageBytes,
          requiredBytes: estimatedBytes,
          quotaBytes: docProvider.localVaultQuotaBytes,
        );
        if (!proceed) {
          setState(() => _isProcessing = false);
          return;
        }
      }

      final outTitle = _titleController.text.trim().isNotEmpty
          ? _titleController.text.trim()
          : null;

      switch (widget.toolType) {
        case LocalPdfToolType.rotate:
          final res = await LocalPdfService.rotatePdf(
            file: _selectedFile!,
            degrees: _rotationDegrees,
            outputTitle: outTitle,
          );
          await docProvider.addDocument(res.document);
          _showSuccess(res.document, res.pageCount);
          break;

        case LocalPdfToolType.compress:
          final res = await LocalPdfService.compressPdf(
            file: _selectedFile!,
            outputTitle: outTitle,
          );
          await docProvider.addDocument(res.document);
          _showSuccess(res.document, res.pageCount);
          break;

        case LocalPdfToolType.pageNumbers:
          final res = await LocalPdfService.addPageNumbers(
            file: _selectedFile!,
            outputTitle: outTitle,
          );
          await docProvider.addDocument(res.document);
          _showSuccess(res.document, res.pageCount);
          break;

        case LocalPdfToolType.watermark:
          final text = _paramController.text.trim().isNotEmpty
              ? _paramController.text.trim()
              : 'CONFIDENTIAL';
          final res = await LocalPdfService.addWatermark(
            file: _selectedFile!,
            watermarkText: text,
            outputTitle: outTitle,
          );
          await docProvider.addDocument(res.document);
          _showSuccess(res.document, res.pageCount);
          break;

        case LocalPdfToolType.protect:
          final pass = _paramController.text.trim();
          if (pass.isEmpty) {
            throw Exception('Please enter a password to protect the document.');
          }
          final res = await LocalPdfService.protectPdf(
            file: _selectedFile!,
            password: pass,
            outputTitle: outTitle,
          );
          await docProvider.addDocument(res.document);
          _showSuccess(res.document, res.pageCount);
          break;

        case LocalPdfToolType.unlock:
          final pass = _paramController.text.trim();
          if (pass.isEmpty) {
            throw Exception(
              'Please enter the password to unlock this document.',
            );
          }
          final res = await LocalPdfService.unlockPdf(
            file: _selectedFile!,
            password: pass,
            outputTitle: outTitle,
          );
          await docProvider.addDocument(res.document);
          _showSuccess(res.document, res.pageCount);
          break;

        case LocalPdfToolType.split:
          final docs = await LocalPdfService.splitPdf(file: _selectedFile!);
          for (final doc in docs) {
            await docProvider.addDocument(doc);
          }
          if (mounted && docs.isNotEmpty) {
            _showSuccess(
              docs.first,
              1,
              customNote:
                  'Split into ${docs.length} separate PDF documents in Local Vault.',
            );
          }
          break;
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceAll('Exception: ', '');
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
      }
    }
  }

  void _showSuccess(DocumentModel doc, int pages, {String? customNote}) {
    final docProvider = context.read<DocumentProvider>();
    final postCheck = docProvider.verifyPostProcessingStorage();
    if (postCheck.isExceeded) {
      StorageLimitDialog.show(
        context,
        currentUsageBytes: postCheck.actualUsedBytes,
        requiredBytes: doc.fileSizeBytes,
        quotaBytes: postCheck.quotaBytes,
        isPostExecutionWarning: true,
      );
    }

    PdfSuccessResultSheet.show(
      context,
      document: doc,
      pageCount: pages,
      toolTitle: _toolTitle,
      originalFileName: _selectedFileName,
      customNote: customNote,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(title: Text(_toolTitle)),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.all(20),
            children: [
              // Tool Banner Header
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surfaceCardColor(context),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.borderColor(context)),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _toolColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(_toolIcon, color: _toolColor, size: 28),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _toolTitle,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          const Row(
                            children: [
                              Icon(
                                Icons.offline_pin_rounded,
                                size: 13,
                                color: AppColors.success,
                              ),
                              SizedBox(width: 4),
                              Text(
                                'Local-First On-Device Tool (Free)',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.success,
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
              const SizedBox(height: 16),

              if (_errorMessage != null)
                Container(
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: AppColors.errorSoft,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AppColors.error.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        color: AppColors.error,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              // Selected PDF Card or Pick Button
              if (_selectedFile == null) ...[
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceCardColor(context),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: _toolColor.withValues(alpha: 0.3),
                      style: BorderStyle.solid,
                    ),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        Icons.file_open_rounded,
                        size: 48,
                        color: _toolColor,
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Select a PDF Document',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Choose from your Local Vault or browse phone files',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondaryColor(context),
                        ),
                      ),
                      const SizedBox(height: 20),
                      ElevatedButton.icon(
                        onPressed: _choosePdf,
                        icon: const Icon(
                          Icons.add_photo_alternate_outlined,
                          size: 18,
                        ),
                        label: const Text('Choose PDF'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _toolColor,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ] else ...[
                // Selected file summary card
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceCardColor(context),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.borderColor(context)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.pdfRedLight,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(
                          Icons.picture_as_pdf_rounded,
                          color: AppColors.pdfRed,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _selectedFileName ?? 'Selected File',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${FileUtils.formatBytes(_selectedFileSize)} • $_pageCount pages • $_sourceLabel',
                              style: TextStyle(
                                fontSize: 11,
                                color: AppColors.textSecondaryColor(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.change_circle_outlined,
                          color: AppColors.accentViolet,
                        ),
                        tooltip: 'Change file',
                        onPressed: _choosePdf,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Tool Config Options
                _buildToolConfigOptions(),
                const SizedBox(height: 24),

                ElevatedButton.icon(
                  onPressed: _isProcessing ? null : _process,
                  icon: Icon(_toolIcon, size: 18),
                  label: Text('Process $_toolTitle'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _toolColor,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
            ],
          ),

          if (_isProcessing)
            Container(
              color: Colors.black.withValues(alpha: 0.4),
              child: const Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
    );
  }

  Widget _buildToolConfigOptions() {
    switch (widget.toolType) {
      case LocalPdfToolType.rotate:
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
              const Text(
                'Rotation Angle',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _buildRotationOption(90, '90° Clockwise'),
                  const SizedBox(width: 10),
                  _buildRotationOption(180, '180° Half Turn'),
                  const SizedBox(width: 10),
                  _buildRotationOption(270, '270° Counter-CW'),
                ],
              ),
            ],
          ),
        );

      case LocalPdfToolType.watermark:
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
              const Text(
                'Watermark Text',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              TextField(
                style: TextStyle(color: AppColors.textColor(context)),
                controller: _paramController,
                decoration: InputDecoration(
                  hintText: 'e.g. CONFIDENTIAL, DRAFT, INTERNAL',
                  filled: true,
                  fillColor: AppColors.inputFillColor(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ],
          ),
        );

      case LocalPdfToolType.protect:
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
              const Text(
                'Set Protection Password',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              TextField(
                style: TextStyle(color: AppColors.textColor(context)),
                controller: _paramController,
                obscureText: true,
                decoration: InputDecoration(
                  hintText: 'Enter secure password',
                  filled: true,
                  fillColor: AppColors.inputFillColor(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ],
          ),
        );

      case LocalPdfToolType.unlock:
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
              const Text(
                'Document Password',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              TextField(
                style: TextStyle(color: AppColors.textColor(context)),
                controller: _paramController,
                obscureText: true,
                decoration: InputDecoration(
                  hintText: 'Enter password to unlock',
                  filled: true,
                  fillColor: AppColors.inputFillColor(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ],
          ),
        );

      case LocalPdfToolType.compress:
        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surfaceCardColor(context),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.borderColor(context)),
          ),
          child: Row(
            children: [
              Icon(Icons.bolt_rounded, color: Color(0xFFD97706)),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Best compression: Optimizes streams and subsets fonts to achieve smallest file size without visual quality degradation.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
              ),
            ],
          ),
        );

      case LocalPdfToolType.pageNumbers:
        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surfaceCardColor(context),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.borderColor(context)),
          ),
          child: Row(
            children: [
              Icon(
                Icons.format_list_numbered_rounded,
                color: Color(0xFF059669),
              ),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Numbered layout: Formats and stamps "Page X of Y" at the bottom center of each page.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
              ),
            ],
          ),
        );

      case LocalPdfToolType.split:
        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surfaceCardColor(context),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.borderColor(context)),
          ),
          child: Row(
            children: [
              Icon(Icons.call_split_rounded, color: Color(0xFF0284C7)),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Automatic page splitting: Divides the document into individual 1-page PDF files saved directly to Local Vault.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
              ),
            ],
          ),
        );
    }
  }

  Widget _buildRotationOption(int degrees, String label) {
    final isSelected = _rotationDegrees == degrees;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _rotationDegrees = degrees),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: isSelected
                ? _toolColor.withValues(alpha: 0.1)
                : AppColors.surfaceMutedColor(context),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected ? _toolColor : AppColors.borderColor(context),
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: Column(
            children: [
              Text(
                '$degrees°',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: isSelected ? _toolColor : AppColors.primary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                degrees == 90
                    ? 'Right'
                    : degrees == 180
                    ? 'Flip'
                    : 'Left',
                style: TextStyle(
                  fontSize: 10,
                  color: isSelected
                      ? _toolColor
                      : AppColors.textSecondaryColor(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
