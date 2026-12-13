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

class ExcelToPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const ExcelToPdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<ExcelToPdfScreen> createState() => _ExcelToPdfScreenState();
}

class _ExcelToPdfScreenState extends State<ExcelToPdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  String _orientation = 'landscape';
  bool _fitToPage = true;
  bool _useServerHighFidelity = true;
  bool _isProcessing = false;
  String _processingStep = 'Parsing spreadsheet workbook...';
  double _processingProgress = 0.0;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      _loadFile(
        widget.initialFile!,
        widget.initialFileName ?? 'Spreadsheet.xlsx',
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

  Future<void> _pickSpreadsheet() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'xls'],
    );
    if (files.isNotEmpty && files.first.path != null) {
      final f = File(files.first.path!);
      await _loadFile(f, files.first.name);
    }
  }

  Future<void> _pickFromVault() async {
    final docs = await LocalVaultPdfPickerModal.show(
      context,
      allowedExtensions: const ['xlsx', 'xls'],
      itemTypeLabel: 'Excel Workbook',
      allowMultiSelect: false,
    );
    if (docs != null && docs.isNotEmpty && docs.first.storagePath != null) {
      await _loadFile(File(docs.first.storagePath!), docs.first.fileName);
    }
  }

  void _chooseDocumentSource() {
    showOfficeSourcePickerSheet(
      context,
      title: 'Select Excel Workbook',
      onPickFromDevice: _pickSpreadsheet,
      onPickFromVault: _pickFromVault,
    );
  }

  Future<void> _executeConversion() async {
    if (_selectedFile == null) return;

    final fileName = _fileName ?? 'Spreadsheet.xlsx';
    if (_useServerHighFidelity) {
      final consented = await showOfficeUploadConsentDialog(
        context,
        fileName: fileName,
        fileSizeBytes: _fileSize,
        formatLabel: 'Excel to PDF',
      );
      if (!consented || !mounted) return;
    }

    final docProvider = context.read<DocumentProvider>();

    setState(() {
      _isProcessing = true;
      _processingStep = _useServerHighFidelity
          ? 'Uploading workbook with consent...'
          : 'Extracting Sheet 1 grid on-device...';
      _processingProgress = 0.2;
      _errorMessage = null;
    });

    try {
      final title =
          _fileName?.replaceAll(
            RegExp(r'\.(xlsx|xls)$', caseSensitive: false),
            '',
          ) ??
          'Spreadsheet';

      final result = await PdfConversionApiService.convertExcelToPdf(
        file: _selectedFile!,
        orientation: _orientation,
        fitToPage: _fitToPage,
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
          toolTitle: 'Excel to PDF Converted',
          customNote: _useServerHighFidelity
              ? 'Rendered by LibreOffice and saved locally to Vault'
              : 'Offline Sheet 1 table export saved to Local Vault',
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
        title: 'Excel to PDF',
        subtitle: 'Convert XLSX & XLS workbooks into styled PDF',
      ),
      bottomNavigationBar: _selectedFile != null
          ? FixedBottomActionBar(
              label: 'Convert to PDF',
              icon: Icons.picture_as_pdf_rounded,
              onPressed: !_isProcessing ? _executeConversion : null,
              isLoading: _isProcessing,
              summaryText:
                  'Excel Workbook • ${_orientation.toUpperCase()} • ${FileUtils.formatBytes(_fileSize)}',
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
                    icon: Icons.table_chart_rounded,
                    title: 'Excel to PDF Converter',
                    subtitle: 'Transform Microsoft Excel workbooks (.xlsx, .xls) into clean PDF reports using server LibreOffice Calc or quick offline cell export.',
                    primaryButtonLabel: 'Select Excel Spreadsheet',
                    onSelectPressed: _pickSpreadsheet,
                    onVaultPressed: _pickFromVault,
                    highlightPills: const [
                      'XLSX & XLS Support',
                      'Multi-Sheet & Charts (Server)',
                      'Server Fidelity or Offline',
                    ],
                  ),
                if (_selectedFile != null) ...[
                  PdfFilePickerHeader(
                    file: _selectedFile!,
                    fileName: _fileName ?? 'Spreadsheet.xlsx',
                    fileSize: _fileSize,
                    pageCount: 1,
                    sourceLabel: 'Excel Spreadsheet',
                    onChangeFile: _chooseDocumentSource,
                  ),
                  const SizedBox(height: 16),
                  OperationInsightCard(
                    title: 'Workbook Profile',
                    metrics: [
                      InsightMetricItem(
                        icon: Icons.table_chart_rounded,
                        label: 'Input Format',
                        value: (_fileName?.split('.').last ?? 'XLSX')
                            .toUpperCase(),
                      ),
                      InsightMetricItem(
                        icon: Icons.data_usage_rounded,
                        label: 'File Size',
                        value: FileUtils.formatBytes(_fileSize),
                      ),
                      InsightMetricItem(
                        icon: Icons.screen_rotation_rounded,
                        label: 'Orientation',
                        value: _orientation.toUpperCase(),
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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.tune_rounded,
                              size: 18,
                              color: AppColors.primary,
                            ),
                            SizedBox(width: 8),
                            Text(
                              'Sheet Layout Settings',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14.5,
                                color: AppColors.textColor(context),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                onTap: () =>
                                    setState(() => _orientation = 'landscape'),
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: _orientation == 'landscape'
                                        ? AppColors.lightPurple
                                        : AppColors.background,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: _orientation == 'landscape'
                                          ? AppColors.primary
                                          : AppColors.borderColor(context),
                                      width: _orientation == 'landscape'
                                          ? 1.5
                                          : 1.0,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(
                                            Icons.crop_landscape_rounded,
                                            size: 18,
                                            color: _orientation == 'landscape'
                                                ? AppColors.primary
                                                : AppColors.textSecondaryColor(
                                                    context,
                                                  ),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            'Landscape',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: _orientation == 'landscape'
                                                  ? AppColors.primary
                                                  : AppColors.textColor(
                                                      context,
                                                    ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Recommended for wide tables',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          color: AppColors.textSecondaryColor(
                                            context,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: InkWell(
                                onTap: () =>
                                    setState(() => _orientation = 'portrait'),
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: _orientation == 'portrait'
                                        ? AppColors.lightPurple
                                        : AppColors.background,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: _orientation == 'portrait'
                                          ? AppColors.primary
                                          : AppColors.borderColor(context),
                                      width: _orientation == 'portrait'
                                          ? 1.5
                                          : 1.0,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(
                                            Icons.crop_portrait_rounded,
                                            size: 18,
                                            color: _orientation == 'portrait'
                                                ? AppColors.primary
                                                : AppColors.textSecondaryColor(
                                                    context,
                                                  ),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            'Portrait',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: _orientation == 'portrait'
                                                  ? AppColors.primary
                                                  : AppColors.textColor(
                                                      context,
                                                    ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Best for vertical lists',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          color: AppColors.textSecondaryColor(
                                            context,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 20),
                        Material(
                          type: MaterialType.transparency,
                          child: SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Fit Table to Page Width',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              'Scales columns to avoid horizontal clipping',
                              style: TextStyle(
                                fontSize: 11,
                                color: AppColors.textSecondaryColor(context),
                              ),
                            ),
                            value: _fitToPage,
                            activeTrackColor: AppColors.primary,
                            onChanged: (v) => setState(() => _fitToPage = v),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  OfficeConversionModeCard(
                    useServerHighFidelity: _useServerHighFidelity,
                    onChanged: (v) => setState(() {
                      _useServerHighFidelity = v;
                      _errorMessage = null;
                    }),
                    serverDescription: 'Uploads temporarily over HTTPS with your consent to headless LibreOffice Calc. Preserves multiple worksheets, formulas, charts, merged cells & .xls.',
                    offlineDescription: 'Runs privately on-device with zero upload. Exports raw text values from Sheet 1 of .xlsx only (charts, formulas & .xls require Server mode).',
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
