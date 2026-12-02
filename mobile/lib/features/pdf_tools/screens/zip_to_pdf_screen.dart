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

/// Screen for safely extracting and converting ZIP archives into a unified PDF.
class ZipToPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const ZipToPdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<ZipToPdfScreen> createState() => _ZipToPdfScreenState();
}

class _ZipToPdfScreenState extends State<ZipToPdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;

  List<ZipEntryItem> _archiveEntries = [];
  final Set<String> _selectedPaths = {};

  bool _isInspecting = false;
  bool _isProcessing = false;
  double _processingProgress = 0.0;
  String _processingStep = '';

  LocalPdfResult? _result;

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      _loadFile(widget.initialFile!, widget.initialFileName ?? 'archive.zip');
    }
  }

  Future<void> _loadFile(File file, String name) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _fileSize = file.existsSync() ? file.lengthSync() : 0;
      _result = null;
      _archiveEntries.clear();
      _selectedPaths.clear();
      _isInspecting = true;
    });

    try {
      final entries = await DocumentConversionEngine.inspectZipArchive(file);
      if (mounted) {
        setState(() {
          _archiveEntries = entries;
          // By default, select all supported files
          for (final e in entries) {
            if (e.isSupported) {
              _selectedPaths.add(e.cleanPath);
            }
          }
          _isInspecting = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isInspecting = false;
          _selectedFile = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Security Notice: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  Future<void> _pickFile() async {
    try {
      final res = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['zip'],
      );
      if (res.isNotEmpty && res.first.path != null) {
        final f = File(res.first.path!);
        await _loadFile(f, res.first.name);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to pick ZIP file: $e')));
      }
    }
  }

  Future<void> _processConversion() async {
    if (_selectedFile == null || _selectedPaths.isEmpty) return;

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.0;
      _processingStep = 'Combining selected archive files...';
    });

    try {
      final result = await DocumentConversionEngine.convertZipToPdf(
        file: _selectedFile!,
        selectedPaths: _selectedPaths.toList(),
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
          operationName: 'ZIP to PDF',
          successTitle: 'ZIP Converted to PDF!',
          successDescription:
              'Extracted documents unified and saved to your Local Vault.',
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
        title: 'ZIP to PDF',
        subtitle: 'Secure archive file extraction and combination',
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
                    icon: Icons.folder_zip_rounded,
                    title: 'Select ZIP Archive',
                    subtitle:
                        'Safely extracts images & documents with bomb defense',
                    primaryButtonLabel: 'Select ZIP File',
                    onSelectPressed: _pickFile,
                  )
                else ...[
                  PdfFilePickerHeader(
                    file: _selectedFile!,
                    fileName: _fileName ?? 'archive.zip',
                    fileSize: _fileSize,
                    pageCount: _archiveEntries.length,
                    sourceLabel: 'ZIP Archive',
                    onChangeFile: _pickFile,
                  ),
                  const SizedBox(height: 16),
                  if (_isInspecting)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: CircularProgressIndicator(),
                      ),
                    )
                  else if (_result != null)
                    _buildResultCard()
                  else
                    _buildEntriesCard(),
                ],
              ],
            ),
          ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Combining Archive to PDF',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
      bottomNavigationBar:
          _selectedFile != null && _result == null && _selectedPaths.isNotEmpty
          ? FixedBottomActionBar(
              label: 'Combine ${_selectedPaths.length} Files to PDF',
              icon: Icons.picture_as_pdf_rounded,
              isLoading: _isProcessing,
              onPressed: _isProcessing ? null : _processConversion,
            )
          : null,
    );
  }

  Widget _buildEntriesCard() {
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Archive Contents (${_archiveEntries.length} items)',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textColor(context),
                ),
              ),
              TextButton(
                onPressed: () {
                  setState(() {
                    if (_selectedPaths.length ==
                        _archiveEntries.where((e) => e.isSupported).length) {
                      _selectedPaths.clear();
                    } else {
                      for (final e in _archiveEntries) {
                        if (e.isSupported) _selectedPaths.add(e.cleanPath);
                      }
                    }
                  });
                },
                child: Text(
                  _selectedPaths.length ==
                          _archiveEntries.where((e) => e.isSupported).length
                      ? 'Deselect All'
                      : 'Select All',
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _archiveEntries.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final entry = _archiveEntries[index];
              final isChecked = _selectedPaths.contains(entry.cleanPath);

              return CheckboxListTile(
                value: isChecked,
                enabled: entry.isSupported,
                activeColor: AppColors.primary,
                contentPadding: EdgeInsets.zero,
                onChanged: entry.isSupported
                    ? (val) {
                        setState(() {
                          if (val == true) {
                            _selectedPaths.add(entry.cleanPath);
                          } else {
                            _selectedPaths.remove(entry.cleanPath);
                          }
                        });
                      }
                    : null,
                title: Text(
                  entry.name,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: entry.isSupported
                        ? AppColors.textColor(context)
                        : AppColors.textSecondaryColor(context),
                  ),
                ),
                subtitle: Text(
                  '${entry.extension.toUpperCase()} • ${(entry.uncompressedSize / 1024).toStringAsFixed(1)} KB'
                  '${entry.isSupported ? '' : ' (Unsupported format)'}',
                  style: TextStyle(
                    fontSize: 12,
                    color: entry.isSupported
                        ? AppColors.textSecondaryColor(context)
                        : AppColors.error,
                  ),
                ),
                secondary: Icon(
                  entry.isSupported
                      ? Icons.insert_drive_file_rounded
                      : Icons.block_rounded,
                  color: entry.isSupported
                      ? AppColors.primary
                      : AppColors.textSecondaryColor(context),
                ),
              );
            },
          ),
        ],
      ),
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
            'ZIP Combined Successfully!',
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
