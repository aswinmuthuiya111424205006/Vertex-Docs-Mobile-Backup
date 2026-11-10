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
import '../services/merge_pdf_engine.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/pdf_source_selection_sheet.dart';

enum MergeScreenState {
  empty,
  selecting,
  filesSelected,
  validating,
  ready,
  processing,
  success,
  failed,
}

class _SelectedPdfItem {
  final File file;
  final String name;
  final int sizeBytes;
  final int pageCount;
  final String sourceLabel; // 'Local Vault' or 'Phone Storage'
  final bool isEncrypted;
  String? password;

  _SelectedPdfItem({
    required this.file,
    required this.name,
    required this.sizeBytes,
    required this.pageCount,
    this.sourceLabel = 'Phone Storage',
    this.isEncrypted = false,
    this.password,
  });

  _SelectedPdfItem copyWith({
    String? password,
    bool? isEncrypted,
    int? pageCount,
  }) {
    return _SelectedPdfItem(
      file: file,
      name: name,
      sizeBytes: sizeBytes,
      pageCount: pageCount ?? this.pageCount,
      sourceLabel: sourceLabel,
      isEncrypted: isEncrypted ?? this.isEncrypted,
      password: password ?? this.password,
    );
  }
}

class MergePdfScreen extends StatefulWidget {
  final List<File>? initialFiles;
  const MergePdfScreen({super.key, this.initialFiles});

  @override
  State<MergePdfScreen> createState() => _MergePdfScreenState();
}

class _MergePdfScreenState extends State<MergePdfScreen> {
  final List<_SelectedPdfItem> _selectedFiles = [];
  final TextEditingController _titleController = TextEditingController();

  MergeScreenState _screenState = MergeScreenState.empty;
  MergeScreenState get screenState => _screenState;
  bool _isProcessing = false;
  bool get isProcessing => _isProcessing;
  bool _isCancelled = false;
  double _processingProgress = 0.0;
  String _processingStep = '';
  String? _errorMessage;

  // Intelligent analysis state
  ComprehensiveMergeAnalysis? _analysis;
  bool _isAnalyzing = false;
  final Set<String> _excludedDuplicateKeys = {}; // Keys of "$targetFileIndex-$targetPageIndex"
  bool _showAnalysisDetails = true;

  @override
  void initState() {
    super.initState();
    _titleController.text =
        'Merged_Document_${DateTime.now().millisecondsSinceEpoch % 10000}';
    if (widget.initialFiles != null && widget.initialFiles!.isNotEmpty) {
      _loadInitialFiles(widget.initialFiles!);
    }
  }

  void _loadInitialFiles(List<File> files) {
    final newItems = <_SelectedPdfItem>[];
    for (final file in files) {
      if (!file.existsSync()) continue;
      if (_selectedFiles.any((item) => item.file.path == file.path)) continue;
      final size = file.lengthSync();
      final name = file.path.split(RegExp(r'[\\/]')).last;
      newItems.add(
        _SelectedPdfItem(
          file: file,
          name: name,
          sizeBytes: size,
          pageCount: 1,
          sourceLabel: 'Phone Storage',
        ),
      );
    }
    if (newItems.isNotEmpty) {
      _selectedFiles.addAll(newItems);
      _screenState = MergeScreenState.filesSelected;
      _refreshDocumentAnalysis();
    }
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

  /// Triggers background multi-document analysis when files are added, reordered or removed.
  Future<void> _refreshDocumentAnalysis() async {
    if (_selectedFiles.length < 2) {
      if (mounted) {
        setState(() {
          _analysis = null;
          _isAnalyzing = false;
          _excludedDuplicateKeys.clear();
        });
      }
      return;
    }

    setState(() => _isAnalyzing = true);

    try {
      final fileList = _selectedFiles.map((item) => item.file).toList();
      final passwords = <String, String>{};
      for (final item in _selectedFiles) {
        if (item.password != null && item.password!.isNotEmpty) {
          passwords[item.file.path] = item.password!;
        }
      }

      final analysis = await MergePdfEngine.analyzeDocumentSet(
        fileList,
        passwords: passwords,
      );

      if (mounted) {
        setState(() {
          _analysis = analysis;
          _isAnalyzing = false;
          // Refresh encrypted status in list items
          for (int i = 0; i < analysis.documentAnalyses.length; i++) {
            final docAnalysis = analysis.documentAnalyses[i];
            if (i < _selectedFiles.length) {
              if (docAnalysis.isEncrypted && !_selectedFiles[i].isEncrypted) {
                _selectedFiles[i] = _selectedFiles[i].copyWith(isEncrypted: true);
              }
              if (docAnalysis.isValid && docAnalysis.pageCount > 0) {
                _selectedFiles[i] = _selectedFiles[i].copyWith(
                  pageCount: docAnalysis.pageCount,
                );
              }
            }
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isAnalyzing = false);
    }
  }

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

      final singleAnalysis = await MergePdfEngine.analyzeSingleDocument(file);
      final size = await file.length();

      newItems.add(
        _SelectedPdfItem(
          file: file,
          name: doc.fileName,
          sizeBytes: size,
          pageCount: singleAnalysis.isValid ? singleAnalysis.pageCount : 1,
          sourceLabel: 'Local Vault',
          isEncrypted: singleAnalysis.isEncrypted,
        ),
      );
    }

    if (newItems.isNotEmpty && mounted) {
      setState(() {
        _selectedFiles.addAll(newItems);
        _screenState = MergeScreenState.filesSelected;
      });
      _refreshDocumentAnalysis();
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

        // Avoid duplicates in file list
        if (_selectedFiles.any((item) => item.file.path == file.path)) continue;

        int fileSize = await file.length();
        final singleAnalysis = await MergePdfEngine.analyzeSingleDocument(file);

        if (!singleAnalysis.isValid && !singleAnalysis.isEncrypted) {
          invalidFiles.add('${platformFile.name} (${singleAnalysis.validationError ?? "invalid"})');
          continue;
        }

        newItems.add(
          _SelectedPdfItem(
            file: file,
            name: platformFile.name,
            sizeBytes: fileSize,
            pageCount: singleAnalysis.isValid ? singleAnalysis.pageCount : 1,
            sourceLabel: 'Phone Storage',
            isEncrypted: singleAnalysis.isEncrypted,
          ),
        );
      }

      setState(() {
        if (invalidFiles.isNotEmpty) {
          _errorMessage =
              'Could not load ${invalidFiles.length} file(s): ${invalidFiles.join(", ")}';
        }
        _selectedFiles.addAll(newItems);
        if (_selectedFiles.isNotEmpty) {
          _screenState = MergeScreenState.filesSelected;
        }
      });

      _refreshDocumentAnalysis();
    } catch (e) {
      setState(() {
        _errorMessage = 'Could not access device storage: $e';
      });
    }
  }

  void _removeFile(int index) {
    setState(() {
      _selectedFiles.removeAt(index);
      if (_selectedFiles.isEmpty) {
        _screenState = MergeScreenState.empty;
      }
    });
    _refreshDocumentAnalysis();
  }

  void _clearAllFiles() {
    setState(() {
      _selectedFiles.clear();
      _errorMessage = null;
      _analysis = null;
      _excludedDuplicateKeys.clear();
      _screenState = MergeScreenState.empty;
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

  /// Displays dialog to prompt password for encrypted PDF
  Future<void> _promptPasswordForFile(int index) async {
    final item = _selectedFiles[index];
    final controller = TextEditingController(text: item.password ?? '');

    final pwd = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Password for ${item.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'This PDF document is encrypted. Enter the password to authorize merging.',
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Document Password',
                prefixIcon: Icon(Icons.lock_rounded),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('Save Password'),
          ),
        ],
      ),
    );

    if (pwd != null && mounted) {
      setState(() {
        _selectedFiles[index] = item.copyWith(password: pwd);
      });
      _refreshDocumentAnalysis();
    }
  }

  /// Applies natural sort order recommendation
  void _applyRecommendation(MergeRecommendation recommendation) {
    setState(() {
      final newOrderedList = <_SelectedPdfItem>[];
      for (final idx in recommendation.recommendedFileIndices) {
        if (idx < _selectedFiles.length) {
          newOrderedList.add(_selectedFiles[idx]);
        }
      }
      _selectedFiles.clear();
      _selectedFiles.addAll(newOrderedList);
    });

    _refreshDocumentAnalysis();

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Applied natural numerical sort order!'),
        backgroundColor: AppColors.success,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Opens a review modal for duplicate page candidates
  void _showDuplicateReviewModal() {
    if (_analysis == null || _analysis!.duplicateCandidates.isEmpty) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            final candidates = _analysis!.duplicateCandidates;
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(20.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Duplicate Page Candidates',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primary,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'The following pages share identical dimensions and text fingerprints. Check the box to omit duplicates from the merged output.',
                      style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 16),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: candidates.length,
                        separatorBuilder: (_, _) => const Divider(),
                        itemBuilder: (c, idx) {
                          final cand = candidates[idx];
                          final isExcluded =
                              _excludedDuplicateKeys.contains(cand.uniqueKey);
                          return CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              'Omit ${cand.targetFileName} (Page ${cand.targetPageIndex})',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary,
                              ),
                            ),
                            subtitle: Text(
                              'Duplicate of ${cand.sourceFileName} (Page ${cand.sourcePageIndex})\nPreview: "${cand.textPreview}"',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            value: isExcluded,
                            activeColor: AppColors.primary,
                            onChanged: (val) {
                              setModalState(() {
                                if (val == true) {
                                  _excludedDuplicateKeys.add(cand.uniqueKey);
                                } else {
                                  _excludedDuplicateKeys.remove(cand.uniqueKey);
                                }
                              });
                              setState(() {});
                            },
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('Confirm Preferences'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  /// Executes on-device local PDF merge via dedicated [MergePdfEngine]
  Future<void> _executeMerge() async {
    if (_selectedFiles.length < 2) {
      setState(() {
        _errorMessage = 'Please select at least 2 PDF files to merge.';
      });
      return;
    }

    // Check for any unresolved password-protected files
    final locked = _selectedFiles.where((f) => f.isEncrypted && (f.password == null || f.password!.isEmpty));
    if (locked.isNotEmpty) {
      setState(() {
        _errorMessage = 'File "${locked.first.name}" is password protected. Please tap the lock icon to supply the password.';
      });
      return;
    }

    setState(() {
      _isProcessing = true;
      _isCancelled = false;
      _screenState = MergeScreenState.processing;
      _errorMessage = null;
      _processingProgress = 0.05;
      _processingStep = 'Preparing on-device PDF engine...';
    });

    try {
      final filesToMerge = _selectedFiles.map((item) => item.file).toList();
      final passwords = <String, String>{};
      for (final item in _selectedFiles) {
        if (item.password != null && item.password!.isNotEmpty) {
          passwords[item.file.path] = item.password!;
        }
      }

      final title = _titleController.text.trim();

      // Execute 100% on-device merge via MergePdfEngine
      final result = await MergePdfEngine.mergePdfs(
        files: filesToMerge,
        passwords: passwords,
        excludedPageKeys: _excludedDuplicateKeys,
        outputTitle: title.isNotEmpty ? title : null,
        precomputedAnalysis: _analysis,
        onProgress: (progress, step) {
          if (mounted && !_isCancelled) {
            setState(() {
              _processingProgress = progress;
              _processingStep = step;
            });
          }
        },
        isCancelled: () => _isCancelled,
      );

      // Add merged document to DocumentProvider (persists and updates Local Vault capacity)
      if (mounted) {
        final docProvider = context.read<DocumentProvider>();
        await docProvider.addDocument(result.document);
      }

      setState(() {
        _isProcessing = false;
        _processingStep = '';
        _screenState = MergeScreenState.success;
      });

      if (mounted) {
        _showSuccessSheet(result);
      }
    } catch (e) {
      setState(() {
        _isProcessing = false;
        _processingStep = '';
        _screenState = MergeScreenState.failed;
        _errorMessage = e.toString().replaceAll('Exception: ', '');
      });
    }
  }

  void _showSuccessSheet(MergePdfEngineResult result) {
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
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Saved privately to your Local Vault. No cloud quota was used.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 20),

              // File Details Card with verified telemetry
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: [
                    Row(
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
                                result.document.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${result.telemetry.formattedOutputSize}  •  ${result.telemetry.outputPageCount} pages',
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
                    const SizedBox(height: 12),
                    const Divider(height: 1),
                    const SizedBox(height: 10),
                    // Telemetry row
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${result.telemetry.inputFilesCount} files merged (${result.telemetry.inputPagesCount} pages)',
                          style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                        ),
                        Text(
                          'Rendered in ${result.telemetry.formattedDuration}',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.success),
                        ),
                      ],
                    ),
                    if (result.telemetry.duplicatesOmitted > 0) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Icon(Icons.content_cut_rounded, size: 12, color: AppColors.accentViolet),
                          const SizedBox(width: 4),
                          Text(
                            '${result.telemetry.duplicatesOmitted} duplicate page(s) omitted per selection',
                            style: const TextStyle(fontSize: 11, color: AppColors.accentViolet),
                          ),
                        ],
                      ),
                    ],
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
                        if (result.outputFile.existsSync()) {
                          SharePlus.instance.share(
                            ShareParams(
                              files: [XFile(result.outputFile.path)],
                              text: result.document.title,
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.share_outlined, size: 18),
                      label: const Text('Share'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.primary,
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
                        if (result.outputFile.existsSync()) {
                          OpenFilex.open(result.outputFile.path);
                        } else {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (c) =>
                                  PdfPreviewScreen(document: result.document),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.visibility_outlined, size: 18),
                      label: const Text('Open PDF'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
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

          // Processing Overlay with animated progress and cancel action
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
                        color: AppColors.primary,
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        'Merging PDFs on Device',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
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
                            AppColors.primary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextButton.icon(
                        onPressed: () {
                          setState(() {
                            _isCancelled = true;
                            _processingStep = 'Cancelling merge operation...';
                          });
                        },
                        icon: const Icon(Icons.cancel_outlined, size: 16, color: AppColors.error),
                        label: const Text(
                          'Cancel Merge',
                          style: TextStyle(color: AppColors.error, fontWeight: FontWeight.w600),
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
                color: AppColors.primary.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.call_merge_rounded,
                size: 46,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 24),
            const Text(
              'Select PDF Files to Combine',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: AppColors.primary,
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
            const SizedBox(height: 24),

            // Feature Highlights Pills
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                _buildPill(Icons.drag_indicator_rounded, 'Drag & Drop Ordering'),
                _buildPill(Icons.find_replace_rounded, 'Duplicate Detection'),
                _buildPill(Icons.crop_rotate_rounded, 'Mixed Page Formats'),
                _buildPill(Icons.lock_outline_rounded, 'Zero Cloud Upload'),
              ],
            ),

            const SizedBox(height: 32),
            ElevatedButton.icon(
              onPressed: _showFileSourceChooser,
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: const Text('Choose PDF Documents'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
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

  Widget _buildPill(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.lightPurple,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.primary),
          const SizedBox(width: 6),
          Text(
            text,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.primary,
            ),
          ),
        ],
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
                  color: AppColors.primary,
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

        // Intelligent Analysis Card (When available)
        if (_analysis != null) _buildIntelligentAnalysisCard(),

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
                    color: AppColors.primary,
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
                foregroundColor: AppColors.primary,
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
            Icon(Icons.touch_app_outlined, size: 14, color: AppColors.accentViolet),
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
            _refreshDocumentAnalysis();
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
                        color: AppColors.primary.withValues(alpha: 0.08),
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '${index + 1}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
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
                    color: AppColors.primary,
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
                              ? AppColors.accentViolet
                              : AppColors.textSecondary,
                        ),
                      ),
                    ),
                    if (item.isEncrypted) ...[
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: () => _promptPasswordForFile(index),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                            color: item.password != null && item.password!.isNotEmpty
                                ? const Color(0xFFDEF7EC)
                                : const Color(0xFFFDF6B2),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                item.password != null && item.password!.isNotEmpty
                                    ? Icons.lock_open_rounded
                                    : Icons.lock_rounded,
                                size: 10,
                                color: item.password != null && item.password!.isNotEmpty
                                    ? AppColors.success
                                    : const Color(0xFF9F580A),
                              ),
                              const SizedBox(width: 3),
                              Text(
                                item.password != null && item.password!.isNotEmpty
                                    ? 'Unlocked'
                                    : 'Password Required',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  color: item.password != null && item.password!.isNotEmpty
                                      ? AppColors.success
                                      : const Color(0xFF9F580A),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.visibility_outlined,
                        size: 19,
                        color: AppColors.accentViolet,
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

  /// Builds the collapsible intelligent analysis and recommendations card
  Widget _buildIntelligentAnalysisCard() {
    final a = _analysis!;
    final hasDupes = a.duplicateCandidates.isNotEmpty;
    final hasRec = a.recommendation != null;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _showAnalysisDetails = !_showAnalysisDetails),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.auto_awesome_rounded, size: 16, color: AppColors.primary),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Intelligent Document Insights',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                  if (_isAnalyzing)
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
                    )
                  else
                    Icon(
                      _showAnalysisDetails ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                      color: AppColors.textSecondary,
                    ),
                ],
              ),
            ),
          ),
          if (_showAnalysisDetails) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Badges Row
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _buildAnalysisBadge(
                        a.hasMixedOrientations ? Icons.crop_rotate_rounded : Icons.portrait_rounded,
                        a.hasMixedOrientations ? 'Mixed Orientations' : 'Uniform Orientation',
                        a.hasMixedOrientations ? const Color(0xFFFDF6B2) : AppColors.surfaceMuted,
                        a.hasMixedOrientations ? const Color(0xFF9F580A) : AppColors.primary,
                      ),
                      _buildAnalysisBadge(
                        a.hasMixedSizes ? Icons.aspect_ratio_rounded : Icons.straighten_rounded,
                        a.hasMixedSizes ? 'Mixed Formats' : 'Uniform Page Size',
                        a.hasMixedSizes ? const Color(0xFFFDF6B2) : AppColors.surfaceMuted,
                        a.hasMixedSizes ? const Color(0xFF9F580A) : AppColors.primary,
                      ),
                      if (a.potentialBlankPagesCount > 0)
                        _buildAnalysisBadge(
                          Icons.find_in_page_outlined,
                          '${a.potentialBlankPagesCount} potentially blank pages',
                          const Color(0xFFEFF6FF),
                          AppColors.accentViolet,
                        ),
                    ],
                  ),

                  // Duplicate Detection Alert
                  if (hasDupes) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.warning_amber_rounded, size: 18, color: Color(0xFFD97706)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${a.duplicateCandidates.length} duplicate page candidate(s) found across files.',
                              style: const TextStyle(fontSize: 12, color: Color(0xFF92400E)),
                            ),
                          ),
                          TextButton(
                            onPressed: _showDuplicateReviewModal,
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              foregroundColor: AppColors.primary,
                            ),
                            child: const Text('Review', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                          ),
                        ],
                      ),
                    ),
                  ],

                  // Merge Recommendation Banner
                  if (hasRec) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3E8FF),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE9D5FF)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.sort_by_alpha_rounded, size: 18, color: AppColors.primary),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  a.recommendation!.title,
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primary),
                                ),
                                Text(
                                  a.recommendation!.reason,
                                  style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                                ),
                              ],
                            ),
                          ),
                          ElevatedButton(
                            onPressed: () => _applyRecommendation(a.recommendation!),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                            child: const Text('Apply', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAnalysisBadge(IconData icon, String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 5),
          Text(
            text,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: fg,
            ),
          ),
        ],
      ),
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
            backgroundColor: AppColors.primary,
            disabledBackgroundColor: AppColors.disabledBackground,
            foregroundColor: Colors.white,
            disabledForegroundColor: AppColors.disabledForeground,
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.call_merge_rounded,
                color: canMerge ? Colors.white : AppColors.disabledForeground,
              ),
              const SizedBox(width: 8),
              Text(
                canMerge
                    ? 'Merge ${_selectedFiles.length} PDF Files'
                    : 'Select at least 2 files',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: canMerge ? Colors.white : AppColors.disabledForeground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
