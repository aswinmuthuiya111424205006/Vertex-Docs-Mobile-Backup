import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../services/extraction_format_engine.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/page_range_selector_widget.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

/// Screen for extracting embedded raster images from PDF documents.
class ExtractImagesPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const ExtractImagesPdfScreen({
    super.key,
    this.initialFile,
    this.initialFileName,
  });

  @override
  State<ExtractImagesPdfScreen> createState() => _ExtractImagesPdfScreenState();
}

class _ExtractImagesPdfScreenState extends State<ExtractImagesPdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  final TextEditingController _pageRangeController = TextEditingController();
  List<int> _selectedPageNumbers = [];
  bool _createZip = true;

  bool _isProcessing = false;
  double _processingProgress = 0.0;
  String _processingStep = '';

  ExtractedImagesResult? _result;
  final Set<int> _selectedImageIndices = {};

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      _loadFile(
        widget.initialFile!,
        widget.initialFileName ?? 'Document.pdf',
        'Local Vault',
      );
    }
  }

  @override
  void dispose() {
    _pageRangeController.dispose();
    super.dispose();
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _fileSize = file.existsSync() ? file.lengthSync() : 0;
      _result = null;
      _selectedImageIndices.clear();
      _selectedPageNumbers.clear();
      _pageRangeController.clear();
    });

    try {
      final doc = sf.PdfDocument(inputBytes: file.readAsBytesSync());
      final count = doc.pages.count;
      doc.dispose();
      if (mounted) {
        setState(() {
          _pageCount = count;
        });
      }
    } catch (_) {}
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF to Extract Images',
    );
    if (choice == null || !mounted) return;

    if (choice == PdfSourceChoice.localVault) {
      await _pickFromVault();
    } else {
      final res = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (res.isNotEmpty && res.first.path != null && mounted) {
        final file = File(res.first.path!);
        _loadFile(file, res.first.name, 'Phone Storage');
      }
    }
  }

  Future<void> _pickFromVault() async {
    final docs = await LocalVaultPdfPickerModal.show(context);
    if (docs != null &&
        docs.isNotEmpty &&
        docs.first.storagePath != null &&
        mounted) {
      final file = File(docs.first.storagePath!);
      if (file.existsSync()) {
        _loadFile(file, docs.first.fileName, 'Local Vault');
      }
    }
  }

  Future<void> _processExtraction() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.05;
      _processingStep = 'Preparing extraction engine...';
      _result = null;
      _selectedImageIndices.clear();
    });

    try {
      final res = await ExtractionFormatEngine.extractImages(
        file: _selectedFile!,
        pageNumbers: _selectedPageNumbers.isNotEmpty
            ? _selectedPageNumbers
            : null,
        createZip: _createZip,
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
          _result = res;
          _selectedImageIndices.addAll(res.images.map((img) => img.index));
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Extraction failed: $e'),
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
      }
    }
  }

  void _toggleImageSelection(int index) {
    setState(() {
      if (_selectedImageIndices.contains(index)) {
        _selectedImageIndices.remove(index);
      } else {
        _selectedImageIndices.add(index);
      }
    });
  }

  void _selectAllImages() {
    if (_result == null) return;
    setState(() {
      _selectedImageIndices.addAll(_result!.images.map((i) => i.index));
    });
  }

  void _deselectAllImages() {
    setState(() {
      _selectedImageIndices.clear();
    });
  }

  Future<void> _shareSelectedImages() async {
    if (_result == null || _selectedImageIndices.isEmpty) return;
    final selectedFiles = _result!.images
        .where(
          (i) => _selectedImageIndices.contains(i.index) && i.savedFile != null,
        )
        .map((i) => XFile(i.savedFile!.path))
        .toList();

    if (selectedFiles.isNotEmpty) {
      await SharePlus.instance.share(
        ShareParams(
          files: selectedFiles,
          text: 'Extracted Images from $_fileName',
        ),
      );
    }
  }

  Future<void> _openZipArchive() async {
    if (_result?.zipFile != null && _result!.zipFile!.existsSync()) {
      await OpenFilex.open(_result!.zipFile!.path);
    }
  }

  void _showImagePreviewDialog(ExtractedImageItem image) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surfaceCardColor(context),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Text(
                      'Image #${image.index} (Page ${image.pageNumber})',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: AppColors.textColor(context),
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Center(
                    child: Image.memory(image.bytes, fit: BoxFit.contain),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${image.dimensionsLabel} • ${image.sizeLabel} • ${image.format}',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                    if (image.savedFile != null)
                      FilledButton.icon(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await SharePlus.instance.share(
                            ShareParams(
                              files: [XFile(image.savedFile!.path)],
                              text: 'Extracted Image #${image.index}',
                            ),
                          );
                        },
                        icon: const Icon(Icons.share, size: 16),
                        label: const Text('Share'),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primary,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: ToolAppBar(
        title: 'Extract Images from PDF',
        actions: [
          if (_selectedFile != null && !_isProcessing)
            TextButton(
              onPressed: () => setState(() {
                _selectedFile = null;
                _result = null;
              }),
              child: const Text(
                'Reset',
                style: TextStyle(color: AppColors.error),
              ),
            ),
        ],
      ),
      body: Stack(
        children: [
          if (_selectedFile == null)
            DocumentPickerHeroCard(
              icon: Icons.image_search_rounded,
              title: 'Extract Images from PDF',
              subtitle: 'Extract embedded photos, raster figures, and lossless graphics from any PDF document with dimension and format detection.',
              highlightPills: const [
                'JPEG & PNG Extraction',
                'Lossless Original Bitstream',
                'Page-by-Page Selection',
                'Batch ZIP Archive Save',
              ],
              onSelectPressed: _pickFile,
              onVaultPressed: _pickFromVault,
            )
          else
            SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PdfFilePickerHeader(
                    file: _selectedFile!,
                    fileName: _fileName ?? 'Document.pdf',
                    fileSize: _fileSize,
                    pageCount: _pageCount,
                    sourceLabel: _sourceLabel,
                    onChangeFile: _pickFile,
                  ),
                  const SizedBox(height: 16),
                  if (_result == null) ...[
                    _buildSettingsCard(),
                  ] else ...[
                    _buildResultsSection(),
                  ],
                ],
              ),
            ),
          if (_selectedFile != null)
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: FixedBottomActionBar(
                label: _result == null
                    ? 'Extract Images'
                    : 'Extract Another Range / Re-run',
                icon: Icons.photo_library_outlined,
                isLoading: _isProcessing,
                onPressed: _processExtraction,
              ),
            ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Extracting Embedded Images',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildSettingsCard() {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: AppColors.borderColor(context)),
      ),
      color: AppColors.surfaceColor(context),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Extraction Options',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: AppColors.textColor(context),
              ),
            ),
            const SizedBox(height: 12),
            PageRangeSelectorWidget(
              totalPages: _pageCount,
              controller: _pageRangeController,
              onSelectionChanged: (pages) {
                setState(() {
                  _selectedPageNumbers = pages;
                });
              },
            ),
            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 12),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              activeTrackColor: AppColors.primary,
              title: Text(
                'Bundle All as ZIP Archive',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                  color: AppColors.textColor(context),
                ),
              ),
              subtitle: Text(
                'Compresses all extracted images into a single downloadable .zip archive in your Local Vault.',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondaryColor(context),
                ),
              ),
              value: _createZip,
              onChanged: (val) {
                setState(() {
                  _createZip = val;
                });
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResultsSection() {
    final res = _result!;
    if (!res.hasImages) {
      return Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: AppColors.borderColor(context)),
        ),
        color: AppColors.surfaceColor(context),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 20, vertical: 32),
          child: Column(
            children: [
              Icon(Icons.broken_image_outlined, size: 56, color: Colors.amber),
              SizedBox(height: 14),
              Text(
                'No Embedded Images Found',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                  color: AppColors.textColor(context),
                ),
              ),
              SizedBox(height: 8),
              Text(
                'This PDF appears to consist solely of digital text, vector glyphs, and geometrical shapes. If you need raster versions of these pages, use the PDF to PNG or PDF to JPG tool.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondaryColor(context),
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final allSelected = _selectedImageIndices.length == res.images.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Summary Card
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: AppColors.borderColor(context)),
          ),
          color: AppColors.surfaceColor(context),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${res.totalFound} Images Extracted',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 18,
                            color: AppColors.textColor(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Total size: ${(res.totalSizeBytes / 1024).toStringAsFixed(1)} KB',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondaryColor(context),
                          ),
                        ),
                      ],
                    ),
                    if (res.zipFile != null)
                      OutlinedButton.icon(
                        onPressed: _openZipArchive,
                        icon: const Icon(Icons.folder_zip, size: 16),
                        label: const Text('Open ZIP'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.primary,
                          side: const BorderSide(color: AppColors.primary),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    TextButton.icon(
                      onPressed: allSelected
                          ? _deselectAllImages
                          : _selectAllImages,
                      icon: Icon(
                        allSelected ? Icons.deselect : Icons.select_all,
                        size: 16,
                      ),
                      label: Text(allSelected ? 'Deselect All' : 'Select All'),
                    ),
                    const Spacer(),
                    FilledButton.icon(
                      onPressed: _selectedImageIndices.isEmpty
                          ? null
                          : _shareSelectedImages,
                      icon: const Icon(Icons.share, size: 16),
                      label: Text(
                        'Share Selected (${_selectedImageIndices.length})',
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Image Grid
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: 0.85,
          ),
          itemCount: res.images.length,
          itemBuilder: (context, idx) {
            final imgItem = res.images[idx];
            final isSelected = _selectedImageIndices.contains(imgItem.index);

            return InkWell(
              onTap: () => _showImagePreviewDialog(imgItem),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.surfaceCardColor(context),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isSelected
                        ? AppColors.primary
                        : AppColors.borderColor(context),
                    width: isSelected ? 2.0 : 1.0,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ClipRRect(
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(11),
                            ),
                            child: Container(
                              color: AppColors.surfaceMutedColor(context),
                              child: Image.memory(
                                imgItem.bytes,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                          Positioned(
                            top: 6,
                            left: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'P.${imgItem.pageNumber}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 4,
                            right: 4,
                            child: Checkbox(
                              value: isSelected,
                              activeColor: AppColors.primary,
                              onChanged: (_) =>
                                  _toggleImageSelection(imgItem.index),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '#${imgItem.index} • ${imgItem.dimensionsLabel}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textColor(context),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                imgItem.sizeLabel,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: AppColors.textSecondaryColor(context),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.primary.withValues(
                                    alpha: 0.1,
                                  ),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  imgItem.format,
                                  style: const TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
