import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/widgets/universal_operation_success_screen.dart';
import '../services/document_conversion_engine.dart';
import '../services/local_pdf_service.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

/// Screen for converting CSV & TSV spreadsheets into paginated tabular PDF documents.
class CsvToPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const CsvToPdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<CsvToPdfScreen> createState() => _CsvToPdfScreenState();
}

class _CsvToPdfScreenState extends State<CsvToPdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;

  CsvInspectionResult? _inspection;
  bool _hasHeaderRow = true;
  String? _overrideDelimiter;
  DocumentOrientationPreset _orientation = DocumentOrientationPreset.portrait;

  bool _isProcessing = false;
  double _processingProgress = 0.0;
  String _processingStep = '';

  LocalPdfResult? _result;

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      _loadFile(widget.initialFile!, widget.initialFileName ?? 'data.csv');
    }
  }

  Future<void> _loadFile(File file, String name) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _fileSize = file.existsSync() ? file.lengthSync() : 0;
      _result = null;
      _inspection = null;
    });

    try {
      final ins = await DocumentConversionEngine.inspectCsvFile(file);
      if (mounted) {
        setState(() {
          _inspection = ins;
          // Auto-select landscape if column count is greater than 5
          _orientation = ins.totalColumns > 5
              ? DocumentOrientationPreset.landscape
              : DocumentOrientationPreset.portrait;
        });
      }
    } catch (_) {}
  }

  Future<void> _pickFile() async {
    try {
      final res = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv', 'tsv', 'txt'],
      );
      if (res.isNotEmpty && res.first.path != null) {
        final f = File(res.first.path!);
        await _loadFile(f, res.first.name);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to pick CSV file: $e')));
      }
    }
  }

  Future<void> _processConversion() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.0;
      _processingStep = 'Building tabular grid...';
    });

    try {
      final result = await DocumentConversionEngine.convertCsvToPdf(
        file: _selectedFile!,
        explicitDelimiter: _overrideDelimiter,
        hasHeaderRow: _hasHeaderRow,
        orientation: _orientation,
        onProgress: (p, s) {
          if (mounted) {
            setState(() {
              _processingProgress = p;
              _processingStep = s;
            });
          }
        },
      );

      if (mounted) {
        setState(() {
          _result = result;
          _isProcessing = false;
        });

        UniversalOperationSuccessScreen.show(
          context,
          document: result.document,
          operationName: 'CSV to PDF',
          successTitle: 'CSV Converted to PDF!',
          successDescription:
              'Paginated tabular PDF generated and saved to your Local Vault.',
          originalFileName: _fileName,
          pageCount: result.pageCount,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Conversion failed: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: const ToolAppBar(
        title: 'CSV to PDF',
        subtitle: 'Spreadsheet to formatted PDF table',
      ),
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.only(
              left: 16,
              right: 16,
              top: 16,
              bottom: 120,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_selectedFile == null)
                  DocumentPickerHeroCard(
                    icon: Icons.table_chart_rounded,
                    title: 'Select CSV or TSV File',
                    subtitle: 'Auto-detects delimiters and formats clean multi-page tables',
                    primaryButtonLabel: 'Select Spreadsheet File',
                    onSelectPressed: _pickFile,
                  )
                else ...[
                  PdfFilePickerHeader(
                    file: _selectedFile!,
                    fileName: _fileName ?? 'data.csv',
                    fileSize: _fileSize,
                    pageCount: _inspection?.totalRows ?? 1,
                    sourceLabel: 'CSV Spreadsheet',
                    onChangeFile: _pickFile,
                  ),
                  const SizedBox(height: 16),
                  if (_result != null)
                    _buildResultCard()
                  else
                    _buildSettingsAndPreviewCard(),
                ],
              ],
            ),
          ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Converting CSV to PDF',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
      bottomNavigationBar: _selectedFile != null && _result == null
          ? FixedBottomActionBar(
              label: 'Convert Table to PDF',
              icon: Icons.picture_as_pdf_rounded,
              isLoading: _isProcessing,
              onPressed: _isProcessing ? null : _processConversion,
            )
          : null,
    );
  }

  Widget _buildSettingsAndPreviewCard() {
    return Column(
      children: [
        // Settings Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surfaceCardColor(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.borderColor(context)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.tune_rounded, color: AppColors.primary, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    'Table Formatting Options',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textColor(context),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Orientation
              Text(
                'Page Orientation',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppColors.textColor(context),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  _buildChoiceChip(
                    'Portrait',
                    _orientation == DocumentOrientationPreset.portrait,
                    () {
                      setState(
                        () => _orientation = DocumentOrientationPreset.portrait,
                      );
                    },
                  ),
                  const SizedBox(width: 8),
                  _buildChoiceChip(
                    'Landscape',
                    _orientation == DocumentOrientationPreset.landscape,
                    () {
                      setState(
                        () =>
                            _orientation = DocumentOrientationPreset.landscape,
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Header Row Checkbox
              SwitchListTile(
                value: _hasHeaderRow,
                activeThumbColor: AppColors.primary,
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'First Row is Header',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Styles header with primary purple banner & white text',
                ),
                onChanged: (v) => setState(() => _hasHeaderRow = v),
              ),
            ],
          ),
        ),

        // Preview Card
        if (_inspection != null) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surfaceCardColor(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.borderColor(context)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Table Preview',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textColor(context),
                      ),
                    ),
                    Text(
                      '${_inspection!.totalRows} rows • ${_inspection!.totalColumns} cols',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    headingRowColor: WidgetStateProperty.all(
                      AppColors.primary.withAlpha(30),
                    ),
                    columns: _inspection!.headers
                        .map(
                          (h) => DataColumn(
                            label: Text(
                              h,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                    rows: _inspection!.previewRows
                        .map(
                          (row) => DataRow(
                            cells: List.generate(
                              _inspection!.headers.length,
                              (idx) => DataCell(
                                Text(idx < row.length ? row[idx] : ''),
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildChoiceChip(String label, bool isSelected, VoidCallback onTap) {
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      selectedColor: AppColors.primary.withAlpha(40),
      backgroundColor: AppColors.surfaceColor(context),
      labelStyle: TextStyle(
        color: isSelected
            ? AppColors.primary
            : AppColors.textSecondaryColor(context),
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
      ),
      side: BorderSide(
        color: isSelected ? AppColors.primary : AppColors.borderColor(context),
      ),
      onSelected: (_) => onTap(),
    );
  }

  Widget _buildResultCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primary.withAlpha(80)),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.check_circle_rounded,
            color: Color(0xFF10B981),
            size: 48,
          ),
          const SizedBox(height: 12),
          Text(
            'Table Converted Successfully!',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${_result!.pageCount} pages generated • ${(_result!.sizeBytes / 1024).toStringAsFixed(1)} KB',
            style: TextStyle(
              fontSize: 14,
              color: AppColors.textSecondaryColor(context),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () {
                    if (_result?.document.storagePath != null) {
                      OpenFilex.open(_result!.document.storagePath!);
                    }
                  },
                  icon: const Icon(Icons.visibility_rounded),
                  label: const Text('Open PDF'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    if (_result?.document.storagePath != null) {
                      SharePlus.instance.share(
                        ShareParams(
                          files: [XFile(_result!.document.storagePath!)],
                          text: 'Converted PDF from Vertex Docs',
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.share_rounded),
                  label: const Text('Share'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    side: BorderSide(color: AppColors.primary),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
