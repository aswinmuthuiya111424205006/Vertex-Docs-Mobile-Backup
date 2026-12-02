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

/// Screen for converting Rich Text Format (.rtf) documents to PDF.
class RtfToPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const RtfToPdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<RtfToPdfScreen> createState() => _RtfToPdfScreenState();
}

class _RtfToPdfScreenState extends State<RtfToPdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;

  DocumentPageSizePreset _pageSize = DocumentPageSizePreset.a4;
  double _margin = 40.0;

  bool _isProcessing = false;
  double _processingProgress = 0.0;
  String _processingStep = '';

  LocalPdfResult? _result;

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      _loadFile(widget.initialFile!, widget.initialFileName ?? 'document.rtf');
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
        allowedExtensions: ['rtf'],
      );
      if (res.isNotEmpty && res.first.path != null) {
        final f = File(res.first.path!);
        _loadFile(f, res.first.name);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to pick RTF file: $e')));
      }
    }
  }

  Future<void> _processConversion() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.0;
      _processingStep = 'Parsing RTF markup...';
    });

    try {
      final result = await DocumentConversionEngine.convertRtfToPdf(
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
          operationName: 'RTF to PDF',
          successTitle: 'RTF Converted to PDF!',
          successDescription:
              'Rich Text document formatted and saved to your Local Vault.',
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
        title: 'RTF to PDF',
        subtitle: 'Convert Rich Text Format into PDF',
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
                    icon: Icons.article_rounded,
                    title: 'Select RTF Document',
                    subtitle: 'Supports Microsoft Word & standard .rtf files',
                    primaryButtonLabel: 'Select RTF File',
                    onSelectPressed: _pickFile,
                  )
                else ...[
                  PdfFilePickerHeader(
                    file: _selectedFile!,
                    fileName: _fileName ?? 'document.rtf',
                    fileSize: _fileSize,
                    pageCount: 1,
                    sourceLabel: 'Rich Text Format',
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
              title: 'Converting RTF to PDF',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
      bottomNavigationBar: _selectedFile != null && _result == null
          ? FixedBottomActionBar(
              label: 'Convert RTF to PDF',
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
                'Layout Settings',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textColor(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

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
            ],
          ),
          const SizedBox(height: 16),

          Text(
            'Margins',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              _buildChoiceChip('Normal (40 pt)', _margin == 40.0, () {
                setState(() => _margin = 40.0);
              }),
              const SizedBox(width: 8),
              _buildChoiceChip('Narrow (20 pt)', _margin == 20.0, () {
                setState(() => _margin = 20.0);
              }),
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
            'RTF Converted Successfully!',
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
