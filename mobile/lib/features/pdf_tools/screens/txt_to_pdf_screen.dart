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

/// Screen for converting plain text files (.txt, .log) into paginated PDF.
class TxtToPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const TxtToPdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<TxtToPdfScreen> createState() => _TxtToPdfScreenState();
}

class _TxtToPdfScreenState extends State<TxtToPdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;

  double _fontSize = 11.0;
  TxtFontFamilyPreset _fontPreset = TxtFontFamilyPreset.helvetica;
  DocumentPageSizePreset _pageSize = DocumentPageSizePreset.a4;
  DocumentOrientationPreset _orientation = DocumentOrientationPreset.portrait;
  final double _margin = 40.0;

  bool _isProcessing = false;
  double _processingProgress = 0.0;
  String _processingStep = '';

  LocalPdfResult? _result;

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      _loadFile(widget.initialFile!, widget.initialFileName ?? 'document.txt');
    }
  }

  void _loadFile(File file, String name) {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _fileSize = file.existsSync() ? file.lengthSync() : 0;
      _result = null;
    });
  }

  Future<void> _pickFile() async {
    try {
      final res = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['txt', 'log', 'text', 'conf', 'ini'],
      );
      if (res.isNotEmpty && res.first.path != null) {
        final f = File(res.first.path!);
        _loadFile(f, res.first.name);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to pick text file: $e')));
      }
    }
  }

  Future<void> _processConversion() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.0;
      _processingStep = 'Preparing text conversion...';
    });

    try {
      final result = await DocumentConversionEngine.convertTxtToPdf(
        file: _selectedFile!,
        fontSize: _fontSize,
        fontPreset: _fontPreset,
        pageSize: _pageSize,
        orientation: _orientation,
        margin: _margin,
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
          operationName: 'TXT to PDF',
          successTitle: 'TXT Converted to PDF!',
          successDescription:
              'Text document formatted and saved to your Local Vault.',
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
        title: 'TXT to PDF',
        subtitle: 'Format plain text into paginated PDF',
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
                    icon: Icons.description_rounded,
                    title: 'Select Plain Text Document',
                    subtitle: 'Supports .txt, .log, .text files',
                    primaryButtonLabel: 'Select Text File',
                    onSelectPressed: _pickFile,
                  )
                else ...[
                  PdfFilePickerHeader(
                    file: _selectedFile!,
                    fileName: _fileName ?? 'document.txt',
                    fileSize: _fileSize,
                    pageCount: 1,
                    sourceLabel: 'Text Document',
                    onChangeFile: _pickFile,
                  ),
                  const SizedBox(height: 16),
                  if (_result != null)
                    _buildResultCard()
                  else
                    _buildSettingsCard(),
                ],
              ],
            ),
          ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Converting TXT to PDF',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
      bottomNavigationBar: _selectedFile != null && _result == null
          ? FixedBottomActionBar(
              label: 'Convert to PDF',
              icon: Icons.picture_as_pdf_rounded,
              isLoading: _isProcessing,
              onPressed: _isProcessing ? null : _processConversion,
            )
          : null,
    );
  }

  Widget _buildSettingsCard() {
    return Container(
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
                'Typography & Layout Options',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textColor(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Font Family
          Text(
            'Font Family',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              _buildChoiceChip(
                'Helvetica',
                _fontPreset == TxtFontFamilyPreset.helvetica,
                () {
                  setState(() => _fontPreset = TxtFontFamilyPreset.helvetica);
                },
              ),
              const SizedBox(width: 8),
              _buildChoiceChip(
                'Times',
                _fontPreset == TxtFontFamilyPreset.timesRoman,
                () {
                  setState(() => _fontPreset = TxtFontFamilyPreset.timesRoman);
                },
              ),
              const SizedBox(width: 8),
              _buildChoiceChip(
                'Courier',
                _fontPreset == TxtFontFamilyPreset.courier,
                () {
                  setState(() => _fontPreset = TxtFontFamilyPreset.courier);
                },
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Font Size Slider
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Font Size',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppColors.textColor(context),
                ),
              ),
              Text(
                '${_fontSize.toStringAsFixed(0)} pt',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
          Slider(
            value: _fontSize,
            min: 8.0,
            max: 20.0,
            divisions: 12,
            activeColor: AppColors.primary,
            onChanged: (v) => setState(() => _fontSize = v),
          ),
          const SizedBox(height: 12),

          // Page Size
          Text(
            'Page Size',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              _buildChoiceChip(
                'A4',
                _pageSize == DocumentPageSizePreset.a4,
                () {
                  setState(() => _pageSize = DocumentPageSizePreset.a4);
                },
              ),
              const SizedBox(width: 8),
              _buildChoiceChip(
                'Letter',
                _pageSize == DocumentPageSizePreset.letter,
                () {
                  setState(() => _pageSize = DocumentPageSizePreset.letter);
                },
              ),
              const SizedBox(width: 8),
              _buildChoiceChip(
                'Legal',
                _pageSize == DocumentPageSizePreset.legal,
                () {
                  setState(() => _pageSize = DocumentPageSizePreset.legal);
                },
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Orientation
          Text(
            'Orientation',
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
                    () => _orientation = DocumentOrientationPreset.landscape,
                  );
                },
              ),
            ],
          ),
        ],
      ),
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
            'Conversion Succeeded!',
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
