import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_exceptions.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/providers/document_provider.dart';
import '../services/pdf_conversion_api_service.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/office_conversion_mode_card.dart';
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
  bool _useServerHighFidelity = true;
  bool _isProcessing = false;
  String _processingStep = 'Preparing PowerPoint presentation...';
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

  Future<void> _pickFromVault() async {
    final docs = await LocalVaultPdfPickerModal.show(
      context,
      allowedExtensions: const ['pptx', 'ppt'],
      itemTypeLabel: 'PowerPoint Deck',
      allowMultiSelect: false,
    );
    if (docs != null && docs.isNotEmpty && docs.first.storagePath != null) {
      await _loadFile(File(docs.first.storagePath!), docs.first.fileName);
    }
  }

  void _chooseDocumentSource() {
    showOfficeSourcePickerSheet(
      context,
      title: 'Select PowerPoint Presentation',
      onPickFromDevice: _pickPresentation,
      onPickFromVault: _pickFromVault,
    );
  }

  Future<void> _executeConversion() async {
    if (_selectedFile == null) return;

    final fileName = _fileName ?? 'Presentation.pptx';
    if (_useServerHighFidelity) {
      final consented = await showOfficeUploadConsentDialog(
        context,
        fileName: fileName,
        fileSizeBytes: _fileSize,
        formatLabel: 'PowerPoint to PDF',
      );
      if (!consented || !mounted) return;
    }

    final docProvider = context.read<DocumentProvider>();

    setState(() {
      _isProcessing = true;
      _processingStep = _useServerHighFidelity
          ? 'Uploading presentation with consent...'
          : 'Extracting offline slide text outline...';
      _processingProgress = 0.2;
      _errorMessage = null;
    });

    try {
      final title =
          _fileName?.replaceAll(
            RegExp(r'\.(pptx|ppt)$', caseSensitive: false),
            '',
          ) ??
          'Presentation';

      final result = await PdfConversionApiService.convertPowerpointToPdf(
        file: _selectedFile!,
        outputTitle: title,
        allowCloudUpload: _useServerHighFidelity,
        cloudUploadConsent: _useServerHighFidelity,
        fallbackToLocalOnError: false,
        currentUsedBytes: docProvider.actualVaultUsageBytes,
        onProgress: (stage, prog) {
          if (mounted) {
            setState(() {
              _processingStep = stage;
              _processingProgress = prog;
            });
          }
        },
      );

      if (mounted) {
        await docProvider.addDocument(result.document);
        if (!mounted) return;
        setState(() => _isProcessing = false);

        PdfSuccessResultSheet.show(
          context,
          document: result.document,
          pageCount: result.pageCount,
          toolTitle: 'PowerPoint to PDF Converted',
          customNote: _useServerHighFidelity
              ? 'Slides rendered by LibreOffice and saved locally to Vault'
              : 'Offline text-outline slides saved to Local Vault',
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.message;
          _isProcessing = false;
        });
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
                    subtitle: 'Convert Microsoft PowerPoint presentations (.pptx, .ppt) into high-resolution PDF slide decks using server LibreOffice Impress or quick offline outline export.',
                    primaryButtonLabel: 'Select PowerPoint Presentation',
                    onSelectPressed: _pickPresentation,
                    onVaultPressed: _pickFromVault,
                    highlightPills: const [
                      'PPTX & PPT Support',
                      'Slides, Images & Shapes',
                      'Server Fidelity or Offline',
                    ],
                  ),
                if (_selectedFile != null) ...[
                  PdfFilePickerHeader(
                    file: _selectedFile!,
                    fileName: _fileName ?? 'Presentation.pptx',
                    fileSize: _fileSize,
                    pageCount: 1,
                    sourceLabel: 'PowerPoint Presentation',
                    onChangeFile: _chooseDocumentSource,
                  ),
                  const SizedBox(height: 16),
                  OperationInsightCard(
                    title: 'Slide Conversion Profile',
                    metrics: [
                      InsightMetricItem(
                        icon: Icons.slideshow_rounded,
                        label: 'Input Format',
                        value: (_fileName?.split('.').last ?? 'PPTX')
                            .toUpperCase(),
                      ),
                      InsightMetricItem(
                        icon: Icons.data_usage_rounded,
                        label: 'File Size',
                        value: FileUtils.formatBytes(_fileSize),
                      ),
                      const InsightMetricItem(
                        icon: Icons.aspect_ratio_rounded,
                        label: 'Slide Aspect',
                        value: 'Preserved',
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  OfficeConversionModeCard(
                    useServerHighFidelity: _useServerHighFidelity,
                    onChanged: (v) => setState(() {
                      _useServerHighFidelity = v;
                      _errorMessage = null;
                    }),
                    serverDescription: 'Uploads temporarily over HTTPS with your consent to headless LibreOffice Impress. Preserves slide order, dimensions, shapes, charts, images & .ppt.',
                    offlineDescription: 'Runs privately on-device with zero upload. Extracts basic .pptx text bullets into summary cards (images, charts & .ppt require Server mode).',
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
