import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/providers/document_provider.dart';
import '../services/local_pdf_service.dart';
import '../services/pdf_conversion_api_service.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/operation_insight_card.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/pdf_success_result_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

class PdfToPowerpointScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const PdfToPowerpointScreen({
    super.key,
    this.initialFile,
    this.initialFileName,
  });

  @override
  State<PdfToPowerpointScreen> createState() => _PdfToPowerpointScreenState();
}

class _PdfToPowerpointScreenState extends State<PdfToPowerpointScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  bool _isProcessing = false;
  String _processingStep = 'Segmenting pages into presentation slides...';
  double _processingProgress = 0.0;
  String? _errorMessage;
  PdfConversionResult? _conversionResult;

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      if (widget.initialFile!.existsSync()) {
        final size = widget.initialFile!.lengthSync();
        int count = 1;
        try {
          final doc = sf.PdfDocument(inputBytes: widget.initialFile!.readAsBytesSync());
          count = doc.pages.count;
          doc.dispose();
        } catch (_) {}
        _selectedFile = widget.initialFile;
        _fileName = widget.initialFileName ?? 'Document.pdf';
        _sourceLabel = 'Local Vault';
        _fileSize = size;
        _pageCount = count;
      } else {
        _loadFile(widget.initialFile!, widget.initialFileName ?? 'Document.pdf', 'Local Vault');
      }
    }
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _errorMessage = null;
      _conversionResult = null;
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
      title: 'Select PDF for PowerPoint Slides',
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

  Future<void> _executeConversion() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingStep = 'Synthesizing OpenXML PowerPoint presentation...';
      _processingProgress = 0.35;
      _errorMessage = null;
    });

    try {
      final title = _fileName?.replaceAll('.pdf', '') ?? 'Document';
      final result = await PdfConversionApiService.convertPdfToPowerpoint(
        file: _selectedFile!,
        outputTitle: title,
      );

      if (mounted) {
        await context.read<DocumentProvider>().addDocument(result.document);
        if (!mounted) return;

        setState(() {
          _conversionResult = result;
          _isProcessing = false;
        });

        PdfSuccessResultSheet.show(
          context,
          document: result.document,
          pageCount: _pageCount,
          toolTitle: 'Converted to PowerPoint PPTX',
          customNote: 'Rendered ${result.metricCount} presentation slides in OpenXML format',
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
      backgroundColor: AppColors.background,
      appBar: const ToolAppBar(
        title: 'PDF to PowerPoint',
      ),
      bottomNavigationBar: _selectedFile != null
          ? FixedBottomActionBar(
              label: 'Convert to Slides',
              icon: Icons.slideshow_rounded,
              onPressed: !_isProcessing ? _executeConversion : null,
              isLoading: _isProcessing,
              summaryText: '$_pageCount pages • Presentation Slides',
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
                    icon: Icons.slideshow_rounded,
                    title: 'PDF to PowerPoint Slides',
                    subtitle: 'Transform multi-page PDF documents into editable Microsoft PowerPoint PPTX presentation slides.',
                    primaryButtonLabel: 'Select PDF Document',
                    onSelectPressed: _pickFile,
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
                    title: 'Slide Deck Profile',
                    metrics: [
                      InsightMetricItem(
                        icon: Icons.pages_rounded,
                        label: 'Total Pages',
                        value: '$_pageCount',
                      ),
                      InsightMetricItem(
                        icon: Icons.data_usage_rounded,
                        label: 'Source Size',
                        value: FileUtils.formatBytes(_fileSize),
                      ),
                      const InsightMetricItem(
                        icon: Icons.present_to_all_rounded,
                        label: 'Target',
                        value: 'Slides',
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border),
                      boxShadow: AppColors.subtleShadow,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.pptOrangeLight,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.slideshow_rounded,
                            color: AppColors.pptOrange,
                            size: 26,
                          ),
                        ),
                        const SizedBox(width: 14),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Genuine OpenXML PowerPoint PPTX',
                                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: AppColors.text),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'Converts each page of your document into an individual presentation slide complete with text blocks and visual layouts compatible with PowerPoint and Google Slides.',
                                style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary, height: 1.35),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  if (_conversionResult != null) ...[
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.success.withValues(alpha: 0.4)),
                        boxShadow: AppColors.subtleShadow,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.check_circle_rounded, color: AppColors.success, size: 20),
                              const SizedBox(width: 8),
                              Text(
                                'PPTX Ready (${FileUtils.formatBytes(_conversionResult!.document.fileSizeBytes)})',
                                style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.success, fontSize: 14),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () => OpenFilex.open(_conversionResult!.outputFile.path),
                                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                                  label: const Text('Open PowerPoint File'),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppColors.primary,
                                    side: const BorderSide(color: AppColors.primary),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                onPressed: () {
                                  SharePlus.instance.share(
                                    ShareParams(
                                      files: [XFile(_conversionResult!.outputFile.path)],
                                      text: _conversionResult!.document.title,
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.share_outlined, color: AppColors.primary),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  if (_errorMessage != null) ...[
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
              ],
            ),
          ),

          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Converting to PowerPoint',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }
}
