import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/providers/document_provider.dart';
import '../services/pdf_conversion_api_service.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/operation_insight_card.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_success_result_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

class WordToPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const WordToPdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<WordToPdfScreen> createState() => _WordToPdfScreenState();
}

class _WordToPdfScreenState extends State<WordToPdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  bool _isProcessing = false;
  String _processingStep = 'Parsing Word structure...';
  double _processingProgress = 0.0;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      _loadFile(widget.initialFile!, widget.initialFileName ?? 'Document.docx');
    }
  }

  Future<void> _loadFile(File file, String name) async {
    final size = await file.length();
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _fileSize = size;
      _errorMessage = null;
    });
  }

  Future<void> _pickWordDocument() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['docx', 'doc'],
    );
    if (files.isNotEmpty && files.first.path != null) {
      final f = File(files.first.path!);
      await _loadFile(f, files.first.name);
    }
  }

  Future<void> _executeConversion() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingStep = 'Parsing Microsoft Word document OpenXML streams...';
      _processingProgress = 0.3;
      _errorMessage = null;
    });

    try {
      final title =
          _fileName?.replaceAll(
            RegExp(r'\.(docx|doc)$', caseSensitive: false),
            '',
          ) ??
          'Word_Document';

      setState(() {
        _processingStep = 'Synthesizing PDF layout, typography & styles...';
        _processingProgress = 0.7;
      });

      final result = await PdfConversionApiService.convertWordToPdf(
        file: _selectedFile!,
        outputTitle: title,
      );

      setState(() {
        _processingStep = 'Saving to Local Vault...';
        _processingProgress = 0.95;
      });

      if (mounted) {
        context.read<DocumentProvider>().addDocument(result.document);
        setState(() => _isProcessing = false);

        PdfSuccessResultSheet.show(
          context,
          document: result.document,
          pageCount: result.pageCount,
          toolTitle: 'Word to PDF Converted',
          customNote:
              'Document successfully converted with formatting preserved',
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
        title: 'Word to PDF',
        subtitle: 'Convert DOCX & DOC documents to clean PDF',
      ),
      bottomNavigationBar: _selectedFile != null
          ? FixedBottomActionBar(
              label: 'Convert to PDF',
              icon: Icons.picture_as_pdf_rounded,
              onPressed: !_isProcessing ? _executeConversion : null,
              isLoading: _isProcessing,
              summaryText:
                  'Word Document • ${FileUtils.formatBytes(_fileSize)}',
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
                    icon: Icons.description_rounded,
                    title: 'Word to PDF Converter',
                    subtitle: 'Convert Microsoft Word (.docx, .doc) files into clean, searchable PDF documents while maintaining typography and layout.',
                    primaryButtonLabel: 'Select Word Document',
                    onSelectPressed: _pickWordDocument,
                    highlightPills: const [
                      'DOCX & DOC Support',
                      'Preserve Fonts & Layout',
                      '100% On-Device',
                    ],
                  ),
                if (_selectedFile != null) ...[
                  PdfFilePickerHeader(
                    file: _selectedFile!,
                    fileName: _fileName ?? 'Document.docx',
                    fileSize: _fileSize,
                    pageCount: 1,
                    sourceLabel: 'Word Document',
                    onChangeFile: _pickWordDocument,
                  ),
                  const SizedBox(height: 16),
                  OperationInsightCard(
                    title: 'Conversion Profile',
                    metrics: [
                      const InsightMetricItem(
                        icon: Icons.article_rounded,
                        label: 'Input Format',
                        value: 'DOCX',
                      ),
                      InsightMetricItem(
                        icon: Icons.data_usage_rounded,
                        label: 'File Size',
                        value: FileUtils.formatBytes(_fileSize),
                      ),
                      const InsightMetricItem(
                        icon: Icons.picture_as_pdf_rounded,
                        label: 'Target',
                        value: 'PDF',
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceCardColor(context),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.borderColor(context)),
                      boxShadow: AppColors.subtleShadow,
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.wordBlueLight,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.description_rounded,
                            color: AppColors.wordBlue,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'OpenXML Document Engine',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14.5,
                                  color: AppColors.textColor(context),
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Full formatting preservation with on-device rendering',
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
              title: 'Converting to PDF',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }
}
