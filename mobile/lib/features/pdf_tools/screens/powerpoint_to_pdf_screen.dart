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

class PowerpointToPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const PowerpointToPdfScreen({
    super.key,
    this.initialFile,
    this.initialFileName,
  });

  @override
  State<PowerpointToPdfScreen> createState() => _PowerpointToPdfScreenState();
}

class _PowerpointToPdfScreenState extends State<PowerpointToPdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  bool _isProcessing = false;
  String _processingStep = 'Parsing PowerPoint presentation...';
  double _processingProgress = 0.0;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      _loadFile(
        widget.initialFile!,
        widget.initialFileName ?? 'Presentation.pptx',
      );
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

  Future<void> _pickPresentation() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pptx', 'ppt'],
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
      _processingStep = 'Extracting slide graphics and XML tree...';
      _processingProgress = 0.3;
      _errorMessage = null;
    });

    try {
      final title =
          _fileName?.replaceAll(
            RegExp(r'\.(pptx|ppt)$', caseSensitive: false),
            '',
          ) ??
          'Presentation';

      setState(() {
        _processingStep = 'Rendering 16:9 widescreen slides to PDF...';
        _processingProgress = 0.7;
      });

      final result = await PdfConversionApiService.convertPowerpointToPdf(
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
          toolTitle: 'PowerPoint to PDF Converted',
          customNote: '16:9 widescreen presentation slides rendered to PDF',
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
        title: 'PowerPoint to PDF',
        subtitle: 'Convert PPTX & PPT presentation slides to PDF',
      ),
      bottomNavigationBar: _selectedFile != null
          ? FixedBottomActionBar(
              label: 'Convert to PDF',
              icon: Icons.picture_as_pdf_rounded,
              onPressed: !_isProcessing ? _executeConversion : null,
              isLoading: _isProcessing,
              summaryText:
                  'PowerPoint Slides • ${FileUtils.formatBytes(_fileSize)}',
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
                    title: 'PowerPoint to PDF Converter',
                    subtitle: 'Convert Microsoft PowerPoint presentations (.pptx, .ppt) into crisp, high-resolution PDF slide decks.',
                    primaryButtonLabel: 'Select PowerPoint Presentation',
                    onSelectPressed: _pickPresentation,
                    highlightPills: const [
                      'PPTX & PPT Support',
                      '16:9 Landscape Aspect Ratio',
                      '100% On-Device',
                    ],
                  ),
                if (_selectedFile != null) ...[
                  PdfFilePickerHeader(
                    file: _selectedFile!,
                    fileName: _fileName ?? 'Presentation.pptx',
                    fileSize: _fileSize,
                    pageCount: 1,
                    sourceLabel: 'PowerPoint Presentation',
                    onChangeFile: _pickPresentation,
                  ),
                  const SizedBox(height: 16),
                  OperationInsightCard(
                    title: 'Slide Conversion Profile',
                    metrics: [
                      const InsightMetricItem(
                        icon: Icons.slideshow_rounded,
                        label: 'Input Format',
                        value: 'PPTX',
                      ),
                      InsightMetricItem(
                        icon: Icons.data_usage_rounded,
                        label: 'File Size',
                        value: FileUtils.formatBytes(_fileSize),
                      ),
                      const InsightMetricItem(
                        icon: Icons.aspect_ratio_rounded,
                        label: 'Layout',
                        value: '16:9 Widescreen',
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
                            color: AppColors.pptOrangeLight,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.slideshow_rounded,
                            color: AppColors.pptOrange,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'OpenXML Slide Deck Engine',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14.5,
                                  color: AppColors.textColor(context),
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Landscape layout alignment and vector slide presentation fidelity',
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
