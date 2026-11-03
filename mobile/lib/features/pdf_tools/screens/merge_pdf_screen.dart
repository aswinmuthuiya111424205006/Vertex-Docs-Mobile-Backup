import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../../preview/screens/pdf_preview_screen.dart';
import '../services/local_pdf_service.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/pdf_source_selection_sheet.dart';

class _SelectedPdfItem {
  final File file;
  final String name;
  final int sizeBytes;
  final int pageCount;
  final String sourceLabel; // 'Local Vault' or 'Phone Storage'

  _SelectedPdfItem({
    required this.file,
    required this.name,
    required this.sizeBytes,
    required this.pageCount,
    this.sourceLabel = 'Phone Storage',
  });
}

class MergePdfScreen extends StatefulWidget {
  const MergePdfScreen({super.key});

  @override
  State<MergePdfScreen> createState() => _MergePdfScreenState();
}

class _MergePdfScreenState extends State<MergePdfScreen> {
  final List<_SelectedPdfItem> _selectedFiles = [];
  final TextEditingController _titleController = TextEditingController();

  bool _isProcessing = false;
  double _processingProgress = 0.0;
  String _processingStep = '';
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _titleController.text =
        'Merged_Document_${DateTime.now().millisecondsSinceEpoch % 10000}';
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  int get _totalSizeBytes =>
      _selectedFiles.fold(0, (sum, item) => sum + item.sizeBytes);

  int get _totalEstimatedPages =>
      _selectedFiles.fold(0, (sum, item) => sum + item.pageCount);

  /// Shows choice dialog: Local Vault vs. Browse Phone Files
  Future<void> _showFileSourceChooser() async {
    setState(() => _errorMessage = null);

    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Add PDF Documents',
      subtitle: 'Select from Vertex Docs Local Vault or browse phone files',
    );

    if (choice == null || !mounted) return;

    if (choice == PdfSourceChoice.localVault) {
      await _pickFromLocalVault();
    } else {
      await _pickFromPhoneStorage();
    }
  }

  /// Selects from Vertex Docs app-private Local Vault
  Future<void> _pickFromLocalVault() async {
    final alreadyPaths = _selectedFiles.map((f) => f.file.path).toList();
    final selectedDocs = await LocalVaultPdfPickerModal.show(
      context,
      alreadySelectedPaths: alreadyPaths,
    );

    if (selectedDocs == null || selectedDocs.isEmpty || !mounted) return;

    final newItems = <_SelectedPdfItem>[];
    for (final doc in selectedDocs) {
      if (doc.storagePath == null) continue;
      final file = File(doc.storagePath!);
      if (!await file.exists()) continue;

      if (_selectedFiles.any((item) => item.file.path == file.path)) continue;

      final pageCount = await LocalPdfService.getPageCount(file);
      final size = await file.length();

      newItems.add(
        _SelectedPdfItem(
          file: file,
          name: doc.fileName,
          sizeBytes: size,
          pageCount: pageCount,
          sourceLabel: 'Local Vault',
        ),
      );
    }

    if (newItems.isNotEmpty && mounted) {
      setState(() {
        _selectedFiles.addAll(newItems);
      });
    }
  }

  /// Selects PDFs from device storage using native file picker
  Future<void> _pickFromPhoneStorage() async {
    try {
      final pickedFiles = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );

      if (pickedFiles.isEmpty || !mounted) return;

      final newItems = <_SelectedPdfItem>[];
      final invalidFiles = <String>[];

      for (final platformFile in pickedFiles) {
        if (platformFile.path == null) continue;
        final file = File(platformFile.path!);

        if (!await file.exists()) {
          invalidFiles.add(platformFile.name);
          continue;
        }

        // Validate extension
        if (!platformFile.name.toLowerCase().endsWith('.pdf')) {
          invalidFiles.add('${platformFile.name} (not a PDF)');
          continue;
        }

        // Avoid duplicates
        if (_selectedFiles.any((item) => item.file.path == file.path)) continue;

        int pageCount = 1;
        int fileSize = 0;
        try {
          fileSize = await file.length();
          pageCount = await LocalPdfService.getPageCount(file);
        } catch (_) {}

        newItems.add(
          _SelectedPdfItem(
            file: file,
            name: platformFile.name,
            sizeBytes: fileSize,
            pageCount: pageCount,
            sourceLabel: 'Phone Storage',
          ),
        );
      }

      setState(() {
        if (invalidFiles.isNotEmpty) {
          _errorMessage =
              'Could not load ${invalidFiles.length} invalid file(s): ${invalidFiles.join(", ")}';
        }
        _selectedFiles.addAll(newItems);
      });
    } catch (e) {
      setState(() {
        _errorMessage = 'Could not access device storage: $e';
      });
    }
  }

  void _removeFile(int index) {
    setState(() {
      _selectedFiles.removeAt(index);
    });
  }

  void _clearAllFiles() {
    setState(() {
      _selectedFiles.clear();
      _errorMessage = null;
    });
  }

  void _previewItem(_SelectedPdfItem item) {
    if (item.file.existsSync()) {
      final doc = DocumentModel(
        id: 'preview-temp',
        title: item.name,
        fileName: item.name,
        mimeType: 'application/pdf',
        fileSizeBytes: item.sizeBytes,
        storagePath: item.file.path,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        syncStatus: SyncStatus.localOnly,
      );
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PdfPreviewScreen(document: doc),
        ),
      );
    }
  }

  /// Executes on-device local PDF merge
  Future<void> _executeMerge() async {
    if (_selectedFiles.length < 2) {
      setState(() {
        _errorMessage = 'Please select at least 2 PDF files to merge.';
      });
      return;
    }

    setState(() {
      _isProcessing = true;
      _errorMessage = null;
      _processingProgress = 0.05;
      _processingStep = 'Preparing on-device PDF engine...';
    });

    try {
      final filesToMerge = _selectedFiles.map((item) => item.file).toList();
      final title = _titleController.text.trim();

      // Execute 100% on-device merge via LocalPdfService
      final result = await LocalPdfService.mergePdfs(
        files: filesToMerge,
        outputTitle: title.isNotEmpty ? title : null,
        onProgress: (progress, step) {
          if (mounted) {
            setState(() {
              _processingProgress = progress;
              _processingStep = step;
            });
          }
        },
      );

      // Add merged document to DocumentProvider (persists and updates Local Vault capacity)
      if (mounted) {
        final docProvider = context.read<DocumentProvider>();
        await docProvider.addDocument(result.document);
      }

      setState(() {
        _isProcessing = false;
        _processingStep = '';
      });

      if (mounted) {
        _showSuccessSheet(result.document, result.pageCount);
      }
    } catch (e) {
      setState(() {
        _isProcessing = false;
        _processingStep = '';
        _errorMessage = e.toString().replaceAll('Exception: ', '');
      });
    }
  }

  void _showSuccessSheet(DocumentModel document, int totalPages) {
    showModalBottomSheet(
      context: context,
      isDismissible: false,
      enableDrag: false,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Success Header Icon
              Center(
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: AppColors.success.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check_circle_rounded,
                    color: AppColors.success,
                    size: 38,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'PDFs Merged Successfully!',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: AppColors.navyPrimary,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Saved privately to your Local Vault. No cloud quota was used.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 20),

              // File Details Card
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.pdfRedLight,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.picture_as_pdf_rounded,
                        color: AppColors.pdfRed,
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            document.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.navyPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${document.formattedSize}  •  $totalPages pages',
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // Action Buttons Row
              Row(
                children: [
                  // Share Button
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        if (document.storagePath != null) {
                          SharePlus.instance.share(
                            ShareParams(
                              files: [XFile(document.storagePath!)],
                              text: document.title,
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.share_outlined, size: 18),
                      label: const Text('Share'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.navyPrimary,
                        side: const BorderSide(color: AppColors.border),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),

                  // Open PDF Button
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        if (document.storagePath != null &&
                            File(document.storagePath!).existsSync()) {
                          OpenFilex.open(document.storagePath!);
                        } else {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (c) =>
                                  PdfPreviewScreen(document: document),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.visibility_outlined, size: 18),
                      label: const Text('Open PDF'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF9333EA),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              TextButton(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  Navigator.of(context).pop();
                },
                child: const Text(
                  'Back to PDF Tools',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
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
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Merge PDF'),
        actions: [
          if (_selectedFiles.isNotEmpty && !_isProcessing)
            TextButton(
              onPressed: _clearAllFiles,
              child: const Text(
                'Clear All',
                style: TextStyle(
                  color: AppColors.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              // Error banner if any
              if (_errorMessage != null)
                Container(
                  width: double.infinity,
                  color: AppColors.errorSoft,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        color: AppColors.error,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: const TextStyle(
                            color: AppColors.error,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.close,
                          size: 16,
                          color: AppColors.error,
                        ),
                        onPressed: () => setState(() => _errorMessage = null),
                      ),
                    ],
                  ),
                ),

              // Main Content
              Expanded(
                child: _selectedFiles.isEmpty
                    ? _buildEmptyState()
                    : _buildFileListAndConfig(),
              ),

              // Bottom Action Bar
              if (_selectedFiles.isNotEmpty) _buildBottomBar(),
            ],
          ),

          // Processing Overlay with animated progress
          if (_isProcessing)
            Container(
              color: Colors.black.withValues(alpha: 0.55),
              child: Center(
                child: Container(
                  margin: const EdgeInsets.all(32),
                  padding: const EdgeInsets.all(28),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x22000000),
                        blurRadius: 20,
                        offset: Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(
                        strokeWidth: 3.5,
                        color: Color(0xFF9333EA),
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        'Merging PDFs on Device',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: AppColors.navyPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _processingStep,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: _processingProgress,
                          minHeight: 6,
                          backgroundColor: AppColors.surfaceMuted,
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            Color(0xFF9333EA),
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
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 90,
              height: 90,
              decoration: BoxDecoration(
                color: const Color(0xFF9333EA).withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.call_merge_rounded,
                size: 46,
                color: Color(0xFF9333EA),
              ),
            ),
            const SizedBox(height: 24),
            const Text(
              'Select PDF Files to Combine',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: AppColors.navyPrimary,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Combine 2 or more PDFs from your Local Vault or device storage.\nFast, 100% private, and processed on your phone.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: AppColors.textSecondary,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 32),
            ElevatedButton.icon(
              onPressed: _showFileSourceChooser,
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: const Text('Choose PDF Documents'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF9333EA),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 26,
                  vertical: 16,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                elevation: 2,
              ),
            ),
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surfaceMuted,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.offline_pin_rounded,
                    color: AppColors.success,
                    size: 20,
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Local document processing: Works offline without subscription or cloud quota.',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFileListAndConfig() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Title Configuration Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Output Document Title',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.navyPrimary,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _titleController,
                decoration: InputDecoration(
                  hintText: 'Enter merged document title',
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  filled: true,
                  fillColor: AppColors.surfaceMuted,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                  suffixText: '.pdf',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Files Header
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Files to Merge (${_selectedFiles.length})',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navyPrimary,
                  ),
                ),
                Text(
                  '${FileUtils.formatBytes(_totalSizeBytes)}  •  ~$_totalEstimatedPages total pages',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
            ElevatedButton.icon(
              onPressed: _showFileSourceChooser,
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Add More'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.surfaceMuted,
                foregroundColor: AppColors.navyPrimary,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: const BorderSide(color: AppColors.border),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // Drag to reorder hint
        const Row(
          children: [
            Icon(Icons.touch_app_outlined, size: 14, color: AppColors.royalBlue),
            SizedBox(width: 6),
            Text(
              'Long press and drag items to reorder merge sequence',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Reorderable List of Files
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _selectedFiles.length,
          onReorderItem: (oldIndex, newIndex) {
            setState(() {
              final item = _selectedFiles.removeAt(oldIndex);
              _selectedFiles.insert(newIndex, item);
            });
          },
          itemBuilder: (context, index) {
            final item = _selectedFiles[index];
            return Container(
              key: ValueKey(item.file.path),
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x05000000),
                    blurRadius: 4,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                leading: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Order sequence badge
                    Container(
                      width: 24,
                      height: 24,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.navyPrimary.withValues(alpha: 0.08),
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '${index + 1}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navyPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.pdfRedLight,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        Icons.picture_as_pdf_rounded,
                        color: AppColors.pdfRed,
                        size: 20,
                      ),
                    ),
                  ],
                ),
                title: Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navyPrimary,
                  ),
                ),
                subtitle: Row(
                  children: [
                    Text(
                      '${FileUtils.formatBytes(item.sizeBytes)} • ${item.pageCount} ${item.pageCount == 1 ? "page" : "pages"}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: item.sourceLabel == 'Local Vault'
                            ? const Color(0xFFEFF6FF)
                            : AppColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        item.sourceLabel,
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          color: item.sourceLabel == 'Local Vault'
                              ? AppColors.royalBlue
                              : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.visibility_outlined,
                        size: 19,
                        color: AppColors.royalBlue,
                      ),
                      tooltip: 'Preview PDF',
                      onPressed: () => _previewItem(item),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: AppColors.textSecondary,
                      ),
                      tooltip: 'Remove',
                      onPressed: () => _removeFile(index),
                    ),
                    ReorderableDragStartListener(
                      index: index,
                      child: const Icon(
                        Icons.drag_indicator_rounded,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),

        if (_selectedFiles.length < 2) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF3C7),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: const Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  color: Color(0xFFD97706),
                  size: 20,
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Select at least 1 more PDF file to enable merging.',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF92400E),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildBottomBar() {
    final canMerge = _selectedFiles.length >= 2 && !_isProcessing;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: ElevatedButton(
          onPressed: canMerge ? _executeMerge : null,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF9333EA),
            disabledBackgroundColor: AppColors.border,
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.call_merge_rounded, color: Colors.white),
              const SizedBox(width: 8),
              Text(
                canMerge
                    ? 'Merge ${_selectedFiles.length} PDF Files'
                    : 'Select at least 2 files',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
