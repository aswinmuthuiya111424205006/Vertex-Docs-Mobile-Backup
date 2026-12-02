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

/// Screen for converting Hangul Word Processor (.hwp, .hwpx) documents to PDF.
class HwpToPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const HwpToPdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<HwpToPdfScreen> createState() => _HwpToPdfScreenState();
}

class _HwpToPdfScreenState extends State<HwpToPdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;

  DocumentPageSizePreset _pageSize = DocumentPageSizePreset.a4;
  final double _margin = 40.0;

  bool _isProcessing = false;
  double _processingProgress = 0.0;
  String _processingStep = '';

  LocalPdfResult? _result;

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      _loadFile(widget.initialFile!, widget.initialFileName ?? 'document.hwp');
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
        allowedExtensions: ['hwp', 'hwpx'],
      );
      if (res.isNotEmpty && res.first.path != null) {
        final f = File(res.first.path!);
        _loadFile(f, res.first.name);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to pick Hangul file: $e')),
        );
      }
    }
  }

  Future<void> _processConversion() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.0;
      _processingStep = 'Analyzing Hangul structure...';
    });

    try {
      final result = await DocumentConversionEngine.convertHwpToPdf(
        file: _selectedFile!,
        pageSize: _pageSize,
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
          operationName: 'HWP to PDF',
          successTitle: 'HWP Converted to PDF!',
          successDescription:
              'Hangul Word document formatted and saved to your Local Vault.',
          originalFileName: _fileName,
          pageCount: result.pageCount,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: AppColors.error),
                const SizedBox(width: 8),
                const Text('Conversion Notice'),
              ],
            ),
            content: Text(
              '$e\n\nPlease ensure your document was saved in HWP 5.0 or modern HWPX Open XML format without password encryption.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('OK'),
              ),
            ],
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
        title: 'HWP to PDF',
        subtitle: 'Hangul Word Processor conversion',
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
                    icon: Icons.translate_rounded,
                    title: 'Select Hangul Document',
                    subtitle: 'Supports HWP 5.0 and modern HWPX files',
                    primaryButtonLabel: 'Select Hangul File',
                    onSelectPressed: _pickFile,
                  )
                else ...[
                  PdfFilePickerHeader(
                    file: _selectedFile!,
                    fileName: _fileName ?? 'document.hwp',
                    fileSize: _fileSize,
                    pageCount: 1,
                    sourceLabel: 'Hangul Word Processor',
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
              title: 'Converting Hangul to PDF',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
      bottomNavigationBar: _selectedFile != null && _result == null
          ? FixedBottomActionBar(
              label: 'Convert Hangul to PDF',
              icon: Icons.picture_as_pdf_rounded,
              isLoading: _isProcessing,
              onPressed: _isProcessing ? null : _processConversion,
            )
          : null,
    );
  }

  Widget _buildSettingsCard() {
    final primaryColor = AppColors.primaryColor(context);
    final textPrimary = AppColors.textColor(context);
    final textSecondary = AppColors.textSecondaryColor(context);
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
              Icon(Icons.info_outline_rounded, color: primaryColor, size: 20),
              const SizedBox(width: 8),
              Text(
                'Supported Versions',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '• HWP 5.0 (Standard OLE binary format)\n'
            '• HWPX (KS X 6101 Open XML format)\n'
            '• Preserves Korean Hangul typography and paragraphs\n'
            '• Password-encrypted documents are not supported',
            style: TextStyle(fontSize: 13, height: 1.5, color: textSecondary),
          ),
          const SizedBox(height: 16),
          const Divider(),
          const SizedBox(height: 8),
          Text(
            'Page Sizing',
            style: TextStyle(fontWeight: FontWeight.w600, color: textPrimary),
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
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildChoiceChip(String label, bool isSelected, VoidCallback onTap) {
    final primaryColor = AppColors.primaryColor(context);
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      selectedColor: primaryColor.withAlpha(40),
      backgroundColor: AppColors.surfaceColor(context),
      labelStyle: TextStyle(
        color: isSelected
            ? primaryColor
            : AppColors.textSecondaryColor(context),
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
      ),
      side: BorderSide(
        color: isSelected ? primaryColor : AppColors.borderColor(context),
      ),
      onSelected: (_) => onTap(),
    );
  }

  Widget _buildResultCard() {
    final primaryColor = AppColors.primaryColor(context);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: primaryColor.withAlpha(80)),
      ),
      child: Column(
        children: [
          Icon(Icons.check_circle_rounded, color: primaryColor, size: 48),
          const SizedBox(height: 12),
          Text(
            'Hangul Converted Successfully!',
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
                    backgroundColor: primaryColor,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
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
                    foregroundColor: primaryColor,
                    side: BorderSide(color: primaryColor),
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
