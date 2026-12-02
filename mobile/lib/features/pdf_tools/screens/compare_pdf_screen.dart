import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../documents/providers/document_provider.dart';
import '../services/local_pdf_service.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/pdf_success_result_sheet.dart';
import '../widgets/tool_app_bar.dart';

class ComparePdfScreen extends StatefulWidget {
  final File? initialFileA;
  final String? initialFileNameA;
  final File? initialFileB;
  final String? initialFileNameB;

  const ComparePdfScreen({
    super.key,
    this.initialFileA,
    this.initialFileNameA,
    this.initialFileB,
    this.initialFileNameB,
  });

  @override
  State<ComparePdfScreen> createState() => _ComparePdfScreenState();
}

class _ComparePdfScreenState extends State<ComparePdfScreen> {
  // Document A (Baseline)
  File? _fileA;
  String? _fileNameA;
  int _sizeA = 0;
  int _pagesA = 0;
  String _sourceLabelA = 'Phone Storage';

  // Document B (Revision)
  File? _fileB;
  String? _fileNameB;
  int _sizeB = 0;
  int _pagesB = 0;
  String _sourceLabelB = 'Phone Storage';

  PdfCompareResult? _compareResult;
  bool _isComparing = false;
  bool _isExporting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (widget.initialFileA != null) {
      _loadFile(
        widget.initialFileA!,
        widget.initialFileNameA ?? 'DocumentA.pdf',
        'Local Vault',
        isA: true,
      );
    }
    if (widget.initialFileB != null) {
      _loadFile(
        widget.initialFileB!,
        widget.initialFileNameB ?? 'DocumentB.pdf',
        'Local Vault',
        isA: false,
      );
    }
  }

  Future<void> _loadFile(
    File file,
    String name,
    String source, {
    required bool isA,
  }) async {
    final size = await file.length();
    final pages = await LocalPdfService.getPageCount(file);
    if (mounted) {
      setState(() {
        if (isA) {
          _fileA = file;
          _fileNameA = name;
          _sizeA = size;
          _pagesA = pages;
          _sourceLabelA = source;
        } else {
          _fileB = file;
          _fileNameB = name;
          _sizeB = size;
          _pagesB = pages;
          _sourceLabelB = source;
        }
        _compareResult = null;
        _errorMessage = null;
      });
    }
  }

  Future<void> _pickFile({required bool isA}) async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: isA
          ? 'Select Baseline PDF (Doc A)'
          : 'Select Revision PDF (Doc B)',
    );
    if (choice == null || !mounted) return;

    if (choice == PdfSourceChoice.localVault) {
      final docs = await LocalVaultPdfPickerModal.show(context);
      if (docs != null && docs.isNotEmpty && docs.first.storagePath != null) {
        final f = File(docs.first.storagePath!);
        if (await f.exists()) {
          await _loadFile(f, docs.first.fileName, 'Local Vault', isA: isA);
        }
      }
    } else {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (files.isNotEmpty && files.first.path != null) {
        final f = File(files.first.path!);
        await _loadFile(f, files.first.name, 'Phone Storage', isA: isA);
      }
    }
  }

  Future<void> _runComparison() async {
    if (_fileA == null || _fileB == null) {
      setState(
        () => _errorMessage = 'Please select both Baseline (Doc A) and Revision (Doc B) documents.',
      );
      return;
    }

    setState(() {
      _isComparing = true;
      _errorMessage = null;
      _compareResult = null;
    });

    try {
      final result = await LocalPdfService.comparePdfs(
        fileA: _fileA!,
        fileB: _fileB!,
      );

      if (mounted) {
        setState(() {
          _compareResult = result;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _errorMessage = e.toString().replaceAll('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _isComparing = false);
    }
  }

  Future<void> _exportReport() async {
    if (_compareResult == null || _fileA == null || _fileB == null) return;

    setState(() => _isExporting = true);
    try {
      final outName =
          'ComparisonReport_${DateTime.now().millisecondsSinceEpoch % 10000}';
      final report = await LocalPdfService.generateComparisonReport(
        result: _compareResult!,
        docAName: _fileNameA ?? 'Document_A.pdf',
        docBName: _fileNameB ?? 'Document_B.pdf',
        outputTitle: outName,
      );

      if (!mounted) return;
      context.read<DocumentProvider>().loadDocuments();

      await PdfSuccessResultSheet.show(
        context,
        toolTitle: 'Comparison Report',
        document: report.document,
        pageCount: report.pageCount,
        customNote:
            'Formal PDF comparison report generated and saved to Local Vault.',
      );
    } catch (e) {
      if (mounted) {
        setState(
          () => _errorMessage = e.toString().replaceAll('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: const ToolAppBar(
        title: 'Compare PDF Documents',
        subtitle: 'Diff two documents side-by-side with similarity scoring',
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Document A Picker Card
            _buildDocPickerCard(
              title: 'Document A (Baseline)',
              fileName: _fileNameA,
              fileSize: _sizeA,
              pageCount: _pagesA,
              sourceLabel: _sourceLabelA,
              badgeColor: AppColors.primary,
              onTap: () => _pickFile(isA: true),
            ),
            const SizedBox(height: 12),

            // Document B Picker Card
            _buildDocPickerCard(
              title: 'Document B (Revision)',
              fileName: _fileNameB,
              fileSize: _sizeB,
              pageCount: _pagesB,
              sourceLabel: _sourceLabelB,
              badgeColor: const Color(0xFF7855FF),
              onTap: () => _pickFile(isA: false),
            ),
            const SizedBox(height: 16),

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

            // Compare Button
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                onPressed: _isComparing ? null : _runComparison,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: 0,
                ),
                child: _isComparing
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
                            'Diffing Page Tokens...',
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
                          Icon(Icons.compare_arrows_rounded, size: 20),
                          SizedBox(width: 8),
                          Text(
                            'Compare Documents',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
            const SizedBox(height: 24),

            // Comparison Results View
            if (_compareResult != null) _buildComparisonResults(),
          ],
        ),
      ),
    );
  }

  Widget _buildDocPickerCard({
    required String title,
    required String? fileName,
    required int fileSize,
    required int pageCount,
    required String sourceLabel,
    required Color badgeColor,
    required VoidCallback onTap,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: badgeColor,
                  ),
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: onTap,
                icon: const Icon(Icons.file_upload_outlined, size: 16),
                label: Text(
                  fileName == null ? 'Select PDF' : 'Change',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (fileName != null) ...[
            Text(
              fileName,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: AppColors.textColor(context),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Text(
                  '$pageCount ${pageCount == 1 ? "page" : "pages"} • ${(fileSize / 1024).toStringAsFixed(1)} KB • $sourceLabel',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
              ],
            ),
          ] else ...[
            Text(
              'No document selected yet',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildComparisonResults() {
    final res = _compareResult!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Summary Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surfaceCardColor(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.borderColor(context)),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Content Similarity',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondaryColor(context),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${res.similarityPercentage.toStringAsFixed(1)}%',
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                          color: res.isIdentical
                              ? AppColors.success
                              : AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: res.isIdentical
                          ? AppColors.success.withValues(alpha: 0.12)
                          : const Color(0xFFF59E0B).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          res.isIdentical
                              ? Icons.check_circle_rounded
                              : Icons.difference_rounded,
                          size: 16,
                          color: res.isIdentical
                              ? AppColors.success
                              : const Color(0xFFF59E0B),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          res.isIdentical ? 'IDENTICAL' : 'DIFF DETECTED',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: res.isIdentical
                                ? AppColors.success
                                : const Color(0xFFF59E0B),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.success.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Additions (+)',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.success,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '+${res.totalAdditions} words',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.error.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Deletions (-)',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.error,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '-${res.totalDeletions} words',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                res.summary,
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondaryColor(context),
                  height: 1.3,
                ),
              ),
              const SizedBox(height: 16),

              // Export Report Button
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _isExporting ? null : _exportReport,
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                  label: _isExporting
                      ? const Text('Generating Report PDF...')
                      : const Text('Export Official PDF Comparison Report'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    side: const BorderSide(color: AppColors.primary),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Page-by-page breakdown
        Text(
          'Page-by-Page Breakdown',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 14,
            color: AppColors.textColor(context),
          ),
        ),
        const SizedBox(height: 10),

        ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: res.pageComparisons.length,
          itemBuilder: (ctx, index) {
            final page = res.pageComparisons[index];
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surfaceCardColor(context),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.borderColor(context)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Page ${page.pageNumber}',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: page.hasDifferences
                              ? AppColors.error.withValues(alpha: 0.1)
                              : AppColors.success.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          page.hasDifferences ? 'DIFF DETECTED' : 'IDENTICAL',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: page.hasDifferences
                                ? AppColors.error
                                : AppColors.success,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Doc A: ${page.docAWordCount} words • Doc B: ${page.docBWordCount} words',
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondaryColor(context),
                    ),
                  ),
                  if (page.isScannedA || page.isScannedB) ...[
                    const SizedBox(height: 4),
                    const Row(
                      children: [
                        Icon(
                          Icons.document_scanner_rounded,
                          size: 14,
                          color: Color(0xFFF59E0B),
                        ),
                        SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            'Scanned document page detected. OCR recommended for deep optical diffing.',
                            style: TextStyle(
                              fontSize: 10,
                              color: Color(0xFFF59E0B),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (page.additions.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: page.additions.take(6).map((word) {
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.success.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '+$word',
                            style: const TextStyle(
                              fontSize: 10,
                              color: AppColors.success,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                  if (page.deletions.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: page.deletions.take(6).map((word) {
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.error.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '-$word',
                            style: const TextStyle(
                              fontSize: 10,
                              color: AppColors.error,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}
