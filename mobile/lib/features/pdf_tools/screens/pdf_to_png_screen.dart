import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../../preview/screens/png_gallery_viewer_screen.dart';
import '../services/extraction_format_engine.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/page_range_selector_widget.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

/// Screen for converting PDF document pages into PNG images.
class PdfToPngScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const PdfToPngScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<PdfToPngScreen> createState() => _PdfToPngScreenState();
}

class _PdfToPngScreenState extends State<PdfToPngScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  int _selectedDpi = 150;
  bool _asZip = true;

  final TextEditingController _pageRangeController = TextEditingController();
  List<int> _selectedPageNumbers = [];

  final TextEditingController _outputTitleController = TextEditingController(
    text: 'Rendered_Pages',
  );

  bool _isProcessing = false;
  double _processingProgress = 0.0;
  String _processingStep = '';

  PdfToPngResult? _result;
  final Set<String> _registeredFilePaths = {};

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      final file = widget.initialFile!;
      final name = widget.initialFileName ?? 'Document.pdf';
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = 'Local Vault';
      _fileSize = file.existsSync() ? file.lengthSync() : 0;
      _outputTitleController.text =
          '${name.replaceAll('.pdf', '')}_png_${_selectedDpi}dpi';
      try {
        final doc = sf.PdfDocument(inputBytes: file.readAsBytesSync());
        _pageCount = doc.pages.count;
        doc.dispose();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _pageRangeController.dispose();
    _outputTitleController.dispose();
    super.dispose();
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _fileSize = file.existsSync() ? file.lengthSync() : 0;
      _result = null;
      _registeredFilePaths.clear();
      _selectedPageNumbers.clear();
      _pageRangeController.clear();
      _outputTitleController.text =
          '${name.replaceAll('.pdf', '')}_png_${_selectedDpi}dpi';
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
      title: 'Select PDF to Convert to PNG',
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

  Future<void> _executePdfToPng() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.05;
      _processingStep = 'Initializing raster rendering pipeline...';
    });

    try {
      final docProvider = context.read<DocumentProvider>();
      final res = await ExtractionFormatEngine.pdfToPng(
        file: _selectedFile!,
        dpi: _selectedDpi,
        pageNumbers: _selectedPageNumbers.isNotEmpty
            ? _selectedPageNumbers
            : null,
        asZip: _asZip,
        outputTitle: _outputTitleController.text.trim(),
        currentUsedBytes: docProvider.actualVaultUsageBytes,
        onProgress: (prog, step) {
          if (mounted) {
            setState(() {
              _processingProgress = prog;
              _processingStep = step;
            });
          }
        },
      );

      if (mounted) {
        await _registerFiles(res);
        if (mounted) {
          setState(() {
            _result = res;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('PNG conversion failed: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
      }
    }
  }

  /// Registers converted PNG page files and ZIP archive in persistent local DocumentProvider
  /// ensuring they persist across logout, app restart, and login without duplicating records.
  Future<void> _registerFiles(PdfToPngResult result) async {
    if (!mounted) return;
    try {
      final docProvider = context.read<DocumentProvider>();
      final baseTitle = _outputTitleController.text.trim().isNotEmpty
          ? _outputTitleController.text.trim()
          : (_fileName?.replaceAll('.pdf', '') ?? 'Rendered_Pages');

      final now = DateTime.now();
      final userId = docProvider.currentUserId;

      for (final info in result.imageInfos) {
        if (!_registeredFilePaths.contains(info.file.path)) {
          final fileName = info.file.path.split(RegExp(r'[\\/]')).last;
          final checksum =
              info.checksumSha256 ??
              await LocalStorageService.calculateSha256(info.file);
          final doc = DocumentModel(
            id: 'vault-png-${info.file.path.hashCode.abs()}',
            title: '$baseTitle - Page ${info.pageNumber}',
            fileName: fileName,
            originalFileName: fileName,
            storedFileName: fileName,
            fileExtension: 'png',
            mimeType: 'image/png',
            fileSizeBytes: info.sizeBytes,
            checksumSha256: checksum,
            storagePath: info.file.path,
            createdAt: now,
            updatedAt: now,
            importedAt: now,
            syncStatus: SyncStatus.localOnly,
            userId: userId,
          );
          await docProvider.addDocument(doc);
          _registeredFilePaths.add(info.file.path);
        }
      }

      if (result.zipFile != null &&
          result.zipFile!.existsSync() &&
          !_registeredFilePaths.contains(result.zipFile!.path)) {
        final zipFile = result.zipFile!;
        final zipName = zipFile.path.split(RegExp(r'[\\/]')).last;
        final zipChecksum =
            result.zipChecksumSha256 ??
            await LocalStorageService.calculateSha256(zipFile);
        final zipDoc = DocumentModel(
          id: 'vault-zip-${zipFile.path.hashCode.abs()}',
          title: '$baseTitle (ZIP Archive)',
          fileName: zipName,
          originalFileName: zipName,
          storedFileName: zipName,
          fileExtension: 'zip',
          mimeType: 'application/zip',
          fileSizeBytes: zipFile.lengthSync(),
          checksumSha256: zipChecksum,
          storagePath: zipFile.path,
          createdAt: now,
          updatedAt: now,
          importedAt: now,
          syncStatus: SyncStatus.localOnly,
          userId: userId,
        );
        await docProvider.addDocument(zipDoc);
        _registeredFilePaths.add(zipFile.path);
      }
    } catch (e) {
      debugPrint(
        '[PdfToPngScreen] Failed to register files in DocumentProvider: $e',
      );
    }
  }

  Future<void> _ensureFilesRegistered() async {
    if (_result != null) {
      await _registerFiles(_result!);
    }
  }

  /// Opens the converted PNG pages in the JM Doxs in-app PngGalleryViewerScreen
  Future<void> _openInJmDoxs([int initialIndex = 0]) async {
    if (_result == null || _result!.imageInfos.isEmpty) return;

    await _ensureFilesRegistered();
    if (!mounted) return;

    final baseTitle = _outputTitleController.text.trim().isNotEmpty
        ? _outputTitleController.text.trim()
        : (_fileName?.replaceAll('.pdf', '') ?? 'Rendered Pages');

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (ctx) => PngGalleryViewerScreen(
          imageInfos: _result!.imageInfos,
          initialIndex: initialIndex,
          documentTitle: baseTitle,
          dpi: _result!.dpi,
        ),
      ),
    );
  }

  Future<void> _shareAllImages() async {
    if (_result == null || _result!.imageFiles.isEmpty) return;
    final xfiles = _result!.imageFiles.map((f) => XFile(f.path)).toList();
    await SharePlus.instance.share(
      ShareParams(
        files: xfiles,
        text: 'Rendered PNG Pages from $_fileName (${_result!.dpi} DPI)',
      ),
    );
  }

  Future<void> _openZipArchive() async {
    if (_result?.zipFile != null && _result!.zipFile!.existsSync()) {
      await OpenFilex.open(_result!.zipFile!.path);
    }
  }

  void _showImageDialog(PdfPagePngInfo info) {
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
                      'Page ${info.pageNumber} (${info.dpi} DPI)',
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
                    child: Image.file(info.file, fit: BoxFit.contain),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${info.width} × ${info.height} px • ${(info.sizeBytes / 1024).toStringAsFixed(1)} KB',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await SharePlus.instance.share(
                          ShareParams(
                            files: [XFile(info.file.path)],
                            text:
                                'Page ${info.pageNumber} PNG (${info.dpi} DPI)',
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
        title: 'PDF to PNG',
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
              icon: Icons.photo_size_select_actual_rounded,
              title: 'Convert PDF to PNG Images',
              subtitle: 'Rasterize full PDF pages into pixel-crisp PNG images. Supports 72, 150, and 300 DPI resolution, custom page subsets, and instant ZIP download.',
              highlightPills: const [
                '72 / 150 / 300 DPI Settings',
                'Transparent & Crisp Rendering',
                'All or Selected Pages',
                'One-Tap Batch ZIP Archive',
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
                    _buildDpiSelectorCard(),
                    const SizedBox(height: 16),
                    _buildPageRangeCard(),
                    const SizedBox(height: 16),
                    _buildOutputTitleCard(),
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
                    ? 'Convert to PNG ($_selectedDpi DPI)'
                    : 'Convert Another Range / Re-run',
                icon: Icons.image_rounded,
                isLoading: _isProcessing,
                onPressed: _executePdfToPng,
              ),
            ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Converting Pages to PNG',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildDpiSelectorCard() {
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
              'Image Resolution (DPI)',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: AppColors.textColor(context),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Higher DPI produces sharper text and greater detail with larger file sizes.',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _buildDpiCard(
                    dpi: 72,
                    label: '72 DPI',
                    desc: 'Draft / Web',
                    isRecommended: false,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildDpiCard(
                    dpi: 150,
                    label: '150 DPI',
                    desc: 'Crisp Standard',
                    isRecommended: true,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildDpiCard(
                    dpi: 300,
                    label: '300 DPI',
                    desc: 'Ultra HD Print',
                    isRecommended: false,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const Divider(height: 1),
            const SizedBox(height: 8),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              activeTrackColor: AppColors.primary,
              title: Text(
                'Create ZIP Bundle Archive',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                  color: AppColors.textColor(context),
                ),
              ),
              subtitle: Text(
                'Packages all converted PNG page images into a single .zip file in your vault.',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondaryColor(context),
                ),
              ),
              value: _asZip,
              onChanged: (val) => setState(() => _asZip = val),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDpiCard({
    required int dpi,
    required String label,
    required String desc,
    required bool isRecommended,
  }) {
    final isSelected = _selectedDpi == dpi;

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () {
          setState(() {
            _selectedDpi = dpi;
            if (_fileName != null) {
              _outputTitleController.text =
                  '${_fileName!.replaceAll('.pdf', '')}_png_${dpi}dpi';
            }
          });
        },
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? AppColors.primary.withValues(alpha: 0.08)
                : AppColors.surfaceMutedColor(context),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected
                  ? AppColors.primary
                  : AppColors.borderColor(context),
              width: isSelected ? 2.0 : 1.0,
            ),
          ),
          child: Column(
            children: [
              if (isRecommended)
                Container(
                  margin: const EdgeInsets.only(bottom: 4),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    'Best',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: isSelected
                      ? AppColors.primary
                      : AppColors.textColor(context),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                desc,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10,
                  color: isSelected
                      ? AppColors.primary
                      : AppColors.textSecondaryColor(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPageRangeCard() {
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
              'Page Selection',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: AppColors.textColor(context),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Convert all document pages or specify target page numbers (e.g. 1, 3-5).',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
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
          ],
        ),
      ),
    );
  }

  Widget _buildOutputTitleCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Output Base Name',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _outputTitleController,
            style: TextStyle(
              color: AppColors.textColor(context),
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
            decoration: InputDecoration(
              filled: true,
              fillColor: AppColors.surfaceMutedColor(context),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppColors.borderColor(context)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppColors.borderColor(context)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(
                  color: AppColors.neonGreen,
                  width: 1.6,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResultsSection() {
    final res = _result!;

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
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${res.totalPages} Pages Converted',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 18,
                              color: AppColors.textColor(context),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'PNG format • ${res.dpi} DPI resolution',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.textSecondaryColor(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (res.zipFile != null) ...[
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: _openZipArchive,
                        icon: const Icon(Icons.folder_zip, size: 16),
                        label: const Text('Open ZIP'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.primary,
                          side: const BorderSide(color: AppColors.primary),
                          minimumSize: const Size(0, 36),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 14),

                // Prominent Open in JM Doxs Button
                FilledButton.icon(
                  onPressed: () => _openInJmDoxs(0),
                  icon: const Icon(
                    Icons.collections_rounded,
                    size: 20,
                    color: Colors.white,
                  ),
                  label: const Text(
                    'Open in JM Doxs',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                      letterSpacing: 0.2,
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.forestGreen,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 0,
                  ),
                ),
                const SizedBox(height: 10),

                // Share All PNG Images
                OutlinedButton.icon(
                  onPressed: _shareAllImages,
                  icon: const Icon(
                    Icons.share_rounded,
                    size: 18,
                    color: AppColors.primary,
                  ),
                  label: const Text(
                    'Share All PNG Images',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primary,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    side: const BorderSide(
                      color: AppColors.primary,
                      width: 1.5,
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Gallery of Rendered Pages
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: 0.82,
          ),
          itemCount: res.imageInfos.length,
          itemBuilder: (context, idx) {
            final info = res.imageInfos[idx];

            return InkWell(
              onTap: () => _openInJmDoxs(idx),
              onLongPress: () => _showImageDialog(info),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.surfaceCardColor(context),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.borderColor(context)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ],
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
                              child: Image.file(info.file, fit: BoxFit.cover),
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
                                color: AppColors.primary,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'Page ${info.pageNumber}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            bottom: 6,
                            right: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                '${info.dpi} DPI',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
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
                            '${info.width} × ${info.height} px',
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
                                '${(info.sizeBytes / 1024).toStringAsFixed(1)} KB',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: AppColors.textSecondaryColor(context),
                                ),
                              ),
                              const Icon(
                                Icons.fullscreen,
                                size: 16,
                                color: AppColors.primary,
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
