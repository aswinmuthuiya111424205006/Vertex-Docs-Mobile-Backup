import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
import '../../../core/widgets/universal_operation_success_screen.dart';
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
  final String sourceIdentifier;
  String? password;

  _SelectedPdfItem({
    required this.file,
    required this.name,
    required this.sizeBytes,
    required this.pageCount,
    this.sourceLabel = 'Phone Storage',
    this.isEncrypted = false,
    String? sourceIdentifier,
    this.password,
  }) : sourceIdentifier = sourceIdentifier ?? file.path;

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
      sourceIdentifier: sourceIdentifier,
      password: password ?? this.password,
    );
  }
}

class MergePdfScreen extends StatefulWidget {
  final List<File>? initialFiles;
  const MergePdfScreen({super.key, this.initialFiles});

  @visibleForTesting
  static Future<List<PlatformFile>> Function()? pickPhoneFilesOverride;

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
  final Set<String> _excludedDuplicateKeys =
      {}; // Keys of "$targetFileIndex-$targetPageIndex"
  bool _showAnalysisDetails = false;
  int _rebuildCount = 0;

  void _logDebug(String message) {
    if (kDebugMode) {
      debugPrint('[MergePdfDebug] $message');
    }
  }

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
                _selectedFiles[i] = _selectedFiles[i].copyWith(
                  isEncrypted: true,
                );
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

    _logDebug('LocalVault picker returned ${selectedDocs?.length ?? 0} doc(s)');
    if (selectedDocs == null || selectedDocs.isEmpty || !mounted) return;

    final newItems = <_SelectedPdfItem>[];
    for (final doc in selectedDocs) {
      if (doc.storagePath == null) continue;
      final file = File(doc.storagePath!);
      final exists = await file.exists();
      if (!exists) {
        _logDebug('LocalVault file missing on disk: name=${doc.fileName}');
        continue;
      }

      if (_selectedFiles.any((item) => item.file.path == file.path)) continue;

      final singleAnalysis = await MergePdfEngine.analyzeSingleDocument(file);
      final size = await file.length();

      _logDebug(
        'LocalVault accepted: name=${doc.fileName}, valid=${singleAnalysis.isValid}, '
        'encrypted=${singleAnalysis.isEncrypted}, pages=${singleAnalysis.pageCount}, size=$size',
      );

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
      _logDebug(
        'LocalVault state updated: added=${newItems.length}, totalSelected=${_selectedFiles.length}',
      );
      _refreshDocumentAnalysis();
    }
  }

  /// Copies a picked [PlatformFile] (including Android content:// URIs with null path)
  /// into an app-accessible temporary directory, preserving the filename.
  Future<File> _materializePickedPdf(
    PlatformFile platformFile,
    int batchIndex,
  ) async {
    final directPath = platformFile.path;
    if (directPath != null && directPath.isNotEmpty) {
      final directFile = File(directPath);
      if (await directFile.exists() && await directFile.length() > 0) {
        _logDebug(
          'URI/path handling: using accessible direct path for ${platformFile.name}',
        );
        return directFile;
      }
    }

    // Copy via PlatformFile stream/bytes (handles Android content:// URIs where path is null)
    final tempRoot = await getTemporaryDirectory();
    final cacheDir = Directory('${tempRoot.path}/merge_pdf_cache');
    if (!await cacheDir.exists()) {
      await cacheDir.create(recursive: true);
    }

    final safeName = platformFile.name.replaceAll(
      RegExp(r'[^a-zA-Z0-9._-]'),
      '_',
    );
    final ensuredPdfName = safeName.toLowerCase().endsWith('.pdf')
        ? safeName
        : '$safeName.pdf';
    final destFile = File(
      '${cacheDir.path}/${DateTime.now().millisecondsSinceEpoch}_${batchIndex}_$ensuredPdfName',
    );

    final sink = destFile.openWrite();
    int copiedBytes = 0;
    try {
      await for (final chunk in platformFile.readAsByteStream()) {
        sink.add(chunk);
        copiedBytes += chunk.length;
      }
      await sink.flush();
    } catch (streamErr) {
      await sink.close();
      _logDebug(
        'ByteStream copy failed for ${platformFile.name}, trying readAsBytes: $streamErr',
      );
      final bytes = await platformFile.readAsBytes();
      await destFile.writeAsBytes(bytes, flush: true);
      copiedBytes = bytes.length;
    } finally {
      try {
        await sink.close();
      } catch (_) {}
    }

    if (!await destFile.exists() || await destFile.length() == 0) {
      throw FileSystemException(
        'Copied PDF file is empty or missing',
        destFile.path,
      );
    }

    _logDebug('Copied ${platformFile.name} to temp cache ($copiedBytes bytes)');
    return destFile;
  }

  /// Selects PDFs from device storage using native file picker
  Future<void> _pickFromPhoneStorage() async {
    try {
      _logDebug(
        'Launching phone file picker (current selected=${_selectedFiles.length})',
      );
      final pickedFiles = MergePdfScreen.pickPhoneFilesOverride != null
          ? await MergePdfScreen.pickPhoneFilesOverride!()
          : await FilePicker.pickFiles(
              type: FileType.custom,
              allowedExtensions: ['pdf'],
            );

      _logDebug('Phone picker returned ${pickedFiles.length} file(s)');
      if (pickedFiles.isEmpty || !mounted) {
        _logDebug(
          'Phone picker cancelled or widget unmounted; keeping ${_selectedFiles.length} file(s)',
        );
        return;
      }

      final newItems = <_SelectedPdfItem>[];
      final invalidFiles = <String>[];
      final beforeCount = _selectedFiles.length;

      for (int i = 0; i < pickedFiles.length; i++) {
        final platformFile = pickedFiles[i];
        try {
          final ext = platformFile.extension?.toLowerCase();
          final hasPath =
              platformFile.path != null && platformFile.path!.isNotEmpty;
          final reportedSize = platformFile.lengthSync();
          _logDebug(
            'Picked[$i]: name=${platformFile.name}, ext=$ext, scheme=${platformFile.uri.scheme}, '
            'hasPath=$hasPath, reportedSize=$reportedSize',
          );

          // Validate extension (allow .pdf name or pdf extension metadata; engine verifies %PDF- header)
          if (!platformFile.name.toLowerCase().endsWith('.pdf') &&
              ext != 'pdf') {
            invalidFiles.add('${platformFile.name} (not a PDF)');
            continue;
          }

          final sourceId = platformFile.uri.toString().isNotEmpty
              ? platformFile.uri.toString()
              : (platformFile.path ?? platformFile.name);

          // Avoid duplicates in file list
          if (_selectedFiles.any((item) => item.sourceIdentifier == sourceId) ||
              newItems.any((item) => item.sourceIdentifier == sourceId)) {
            _logDebug('Skipped duplicate file: ${platformFile.name}');
            continue;
          }

          final file = await _materializePickedPdf(platformFile, i);
          final int fileSize = await file.length();
          final singleAnalysis = await MergePdfEngine.analyzeSingleDocument(
            file,
          );

          if (!singleAnalysis.isValid && !singleAnalysis.isEncrypted) {
            _logDebug(
              'Phone picker rejected invalid PDF: name=${platformFile.name}, error=${singleAnalysis.validationError}',
            );
            invalidFiles.add(
              '${platformFile.name} (${singleAnalysis.validationError ?? "invalid"})',
            );
            continue;
          }

          _logDebug(
            'Phone picker accepted: name=${platformFile.name}, pages=${singleAnalysis.pageCount}, size=$fileSize',
          );

          newItems.add(
            _SelectedPdfItem(
              file: file,
              name: platformFile.name,
              sizeBytes: fileSize,
              pageCount: singleAnalysis.isValid ? singleAnalysis.pageCount : 1,
              sourceLabel: 'Phone Storage',
              isEncrypted: singleAnalysis.isEncrypted,
              sourceIdentifier: sourceId,
            ),
          );
        } catch (fileErr, st) {
          _logDebug(
            'Error processing picked file ${platformFile.name}: $fileErr\n$st',
          );
          invalidFiles.add('${platformFile.name} (unreadable)');
        }
      }

      if (!mounted) return;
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

      _logDebug(
        'Phone picker state updated: before=$beforeCount, added=${newItems.length}, '
        'invalid=${invalidFiles.length}, after=${_selectedFiles.length}',
      );

      if (newItems.isNotEmpty) {
        _refreshDocumentAnalysis();
      }
    } catch (e, st) {
      _logDebug('Phone picker exception: $e\n$st');
      if (mounted) {
        setState(() {
          _errorMessage = 'Could not access device storage: $e';
        });
      }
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

  void _moveFileUp(int index) {
    if (index <= 0) return;
    setState(() {
      final item = _selectedFiles.removeAt(index);
      _selectedFiles.insert(index - 1, item);
    });
    _refreshDocumentAnalysis();
  }

  void _moveFileDown(int index) {
    if (index >= _selectedFiles.length - 1) return;
    setState(() {
      final item = _selectedFiles.removeAt(index);
      _selectedFiles.insert(index + 1, item);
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
        MaterialPageRoute(builder: (_) => PdfPreviewScreen(document: doc)),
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
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: candidates.length,
                        separatorBuilder: (_, _) => const Divider(),
                        itemBuilder: (c, idx) {
                          final cand = candidates[idx];
                          final isExcluded = _excludedDuplicateKeys.contains(
                            cand.uniqueKey,
                          );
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
    if (_isProcessing) return;

    if (_selectedFiles.length < 2) {
      setState(() {
        _errorMessage = 'Please select at least 2 PDF files to merge.';
      });
      return;
    }

    // Check for any unresolved password-protected files
    final locked = _selectedFiles.where(
      (f) => f.isEncrypted && (f.password == null || f.password!.isEmpty),
    );
    if (locked.isNotEmpty) {
      setState(() {
        _errorMessage =
            'File "${locked.first.name}" is password protected. Please tap the lock icon to supply the password.';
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
    UniversalOperationSuccessScreen.show(
      context,
      document: result.document,
      operationName: 'Merge PDF',
      successTitle: 'PDFs Merged Successfully!',
      successDescription:
          'Saved privately to your Local Vault. No cloud quota was used.',
      pageCount: result.telemetry.outputPageCount,
      customMetrics: {
        'Merged Files': '${result.telemetry.inputFilesCount} PDFs',
        'Processing Time': result.telemetry.formattedDuration,
        if (result.telemetry.duplicatesOmitted > 0)
          'Duplicates Omitted': '${result.telemetry.duplicatesOmitted}',
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    _rebuildCount++;
    _logDebug(
      'build #$_rebuildCount: screenState=$_screenState, selectedCount=${_selectedFiles.length}, '
      'isProcessing=$_isProcessing, showEmpty=${_selectedFiles.isEmpty}, viewportHeight=${MediaQuery.of(context).size.height}',
    );

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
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
                        icon: const Icon(
                          Icons.cancel_outlined,
                          size: 16,
                          color: AppColors.error,
                        ),
                        label: const Text(
                          'Cancel Merge',
                          style: TextStyle(
                            color: AppColors.error,
                            fontWeight: FontWeight.w600,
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
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.picture_as_pdf_rounded,
                size: 48,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 24),
            const Text(
              'No PDF files selected',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Select at least 2 PDF documents to merge them into a single consolidated file.\nFast, 100% private, and processed locally on your phone.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: AppColors.textSecondaryColor(context),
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
                _buildPill(
                  Icons.drag_indicator_rounded,
                  'Drag & Drop Ordering',
                ),
                _buildPill(Icons.find_replace_rounded, 'Duplicate Detection'),
                _buildPill(Icons.crop_rotate_rounded, 'Mixed Page Formats'),
                _buildPill(Icons.lock_outline_rounded, 'Zero Cloud Upload'),
              ],
            ),

            const SizedBox(height: 32),
            ElevatedButton.icon(
              onPressed: _showFileSourceChooser,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add PDF Files'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryColor(context),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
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
                color: AppColors.surfaceCardColor(context),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.borderColor(context)),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.offline_pin_rounded,
                    color: AppColors.primaryColor(context),
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Local document processing: Works offline without subscription or cloud quota.',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondaryColor(context),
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
        color: AppColors.primaryColor(context).withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.primaryColor(context)),
          const SizedBox(width: 6),
          Text(
            text,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.primaryColor(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFileListAndConfig() {
    return LayoutBuilder(
      builder: (context, constraints) {
        _logDebug(
          'listConstraints: maxW=${constraints.maxWidth.toStringAsFixed(1)}, '
          'maxH=${constraints.maxHeight.toStringAsFixed(1)}, '
          'selectedCount=${_selectedFiles.length}',
        );

        final primaryColor = AppColors.primaryColor(context);
        final cardColor = AppColors.surfaceCardColor(context);
        final borderColor = AppColors.borderColor(context);
        final textSecondary = AppColors.textSecondaryColor(context);
        final mutedSurface = AppColors.surfaceMutedColor(context);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Files Header & Add More (always visible at the top)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Files to Merge (${_selectedFiles.length})',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: primaryColor,
                              ),
                            ),
                            Text(
                              '${FileUtils.formatBytes(_totalSizeBytes)}  •  ~$_totalEstimatedPages total pages',
                              style: TextStyle(
                                fontSize: 12,
                                color: textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        onPressed: _showFileSourceChooser,
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Add More'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: mutedSurface,
                          foregroundColor: primaryColor,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(color: borderColor),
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
                  Row(
                    children: [
                      Icon(
                        Icons.touch_app_outlined,
                        size: 14,
                        color: primaryColor,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Drag items or use arrows to reorder merge sequence',
                          style: TextStyle(fontSize: 12, color: textSecondary),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Reorderable List of Selected PDF File Cards
            Expanded(
              child: ReorderableListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                buildDefaultDragHandles: false,
                itemCount: _selectedFiles.length,
                proxyDecorator: (child, index, animation) {
                  return Material(
                    elevation: 6,
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(16),
                    child: child,
                  );
                },
                onReorderItem: (oldIndex, newIndex) {
                  setState(() {
                    final item = _selectedFiles.removeAt(oldIndex);
                    _selectedFiles.insert(newIndex, item);
                  });
                  _refreshDocumentAnalysis();
                },
                itemBuilder: (context, index) {
                  final item = _selectedFiles[index];
                  return _buildFileCard(item, index);
                },
                footer: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_selectedFiles.length < 2)
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 12),
                        child: Container(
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
                      ),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: borderColor),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Output Document Title',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: primaryColor,
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _titleController,
                            style: TextStyle(
                              color: AppColors.textColor(context),
                            ),
                            decoration: InputDecoration(
                              hintText: 'Enter merged document title',
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              filled: true,
                              fillColor: mutedSurface,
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
                    if (_analysis != null) ...[
                      const SizedBox(height: 16),
                      _buildIntelligentAnalysisCard(),
                    ],
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildFileCard(_SelectedPdfItem item, int index) {
    _logDebug(
      'constructing file card index=$index name=${item.name} size=${item.sizeBytes} pages=${item.pageCount}',
    );
    final isFirst = index == 0;
    final isLast = index == _selectedFiles.length - 1;
    final isDark = AppColors.isDarkMode(context);
    final primaryColor = AppColors.primaryColor(context);
    final cardColor = AppColors.surfaceCardColor(context);
    final borderColor = AppColors.borderColor(context);
    final textSecondary = AppColors.textSecondaryColor(context);
    final mutedSurface = AppColors.surfaceMutedColor(context);

    return Container(
      key: ValueKey(item.file.path),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
        boxShadow: isDark
            ? null
            : const [
                BoxShadow(
                  color: Color(0x06000000),
                  blurRadius: 6,
                  offset: Offset(0, 2),
                ),
              ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Sequence Number Badge & PDF Icon
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: primaryColor.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${index + 1}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: primaryColor,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(7),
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
            const SizedBox(width: 12),

            // Middle: File name, file size, page count, source pill, encrypted badge
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textColor(context),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      Text(
                        FileUtils.formatBytes(item.sizeBytes),
                        style: TextStyle(
                          fontSize: 12,
                          color: textSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        '•',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textMutedColor(context),
                        ),
                      ),
                      Text(
                        '${item.pageCount} ${item.pageCount == 1 ? "page" : "pages"}',
                        style: TextStyle(
                          fontSize: 12,
                          color: textSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: item.sourceLabel == 'Local Vault'
                              ? primaryColor.withValues(alpha: 0.12)
                              : mutedSurface,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: item.sourceLabel == 'Local Vault'
                                ? primaryColor.withValues(alpha: 0.3)
                                : borderColor,
                            width: 0.5,
                          ),
                        ),
                        child: Text(
                          item.sourceLabel,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: item.sourceLabel == 'Local Vault'
                                ? primaryColor
                                : textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (item.isEncrypted) ...[
                    const SizedBox(height: 6),
                    GestureDetector(
                      onTap: () => _promptPasswordForFile(index),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color:
                              item.password != null && item.password!.isNotEmpty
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
                              size: 11,
                              color:
                                  item.password != null &&
                                      item.password!.isNotEmpty
                                  ? AppColors.success
                                  : const Color(0xFF9F580A),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              item.password != null && item.password!.isNotEmpty
                                  ? 'Unlocked'
                                  : 'Password Required (Tap to unlock)',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color:
                                    item.password != null &&
                                        item.password!.isNotEmpty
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
            ),
            const SizedBox(width: 8),

            // Right: Actions (Preview, Up/Down, Remove, Drag handle)
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.visibility_outlined,
                        size: 20,
                        color: AppColors.accentViolet,
                      ),
                      tooltip: 'Preview PDF',
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: () => _previewItem(item),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: AppColors.error,
                      ),
                      tooltip: 'Remove',
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: () => _removeFile(index),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_selectedFiles.length > 1) ...[
                      IconButton(
                        icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                        tooltip: 'Move Up',
                        constraints: const BoxConstraints(
                          minWidth: 26,
                          minHeight: 26,
                        ),
                        padding: EdgeInsets.zero,
                        color: !isFirst
                            ? AppColors.primary
                            : AppColors.disabledForeground,
                        onPressed: !isFirst ? () => _moveFileUp(index) : null,
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.arrow_downward_rounded,
                          size: 18,
                        ),
                        tooltip: 'Move Down',
                        constraints: const BoxConstraints(
                          minWidth: 26,
                          minHeight: 26,
                        ),
                        padding: EdgeInsets.zero,
                        color: !isLast
                            ? AppColors.primary
                            : AppColors.disabledForeground,
                        onPressed: !isLast ? () => _moveFileDown(index) : null,
                      ),
                    ],
                    ReorderableDragStartListener(
                      index: index,
                      child: const Padding(
                        padding: EdgeInsets.all(4.0),
                        child: Icon(
                          Icons.drag_indicator_rounded,
                          color: AppColors.textMuted,
                          size: 22,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Builds the collapsible intelligent analysis and recommendations card
  Widget _buildIntelligentAnalysisCard() {
    final a = _analysis!;
    final hasDupes = a.duplicateCandidates.isNotEmpty;
    final hasRec = a.recommendation != null;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () =>
                setState(() => _showAnalysisDetails = !_showAnalysisDetails),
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
                    child: const Icon(
                      Icons.auto_awesome_rounded,
                      size: 16,
                      color: AppColors.primary,
                    ),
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
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.primary,
                      ),
                    )
                  else
                    Icon(
                      _showAnalysisDetails
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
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
                        a.hasMixedOrientations
                            ? Icons.crop_rotate_rounded
                            : Icons.portrait_rounded,
                        a.hasMixedOrientations
                            ? 'Mixed Orientations'
                            : 'Uniform Orientation',
                        a.hasMixedOrientations
                            ? const Color(0xFFFDF6B2)
                            : AppColors.surfaceMuted,
                        a.hasMixedOrientations
                            ? const Color(0xFF9F580A)
                            : AppColors.primary,
                      ),
                      _buildAnalysisBadge(
                        a.hasMixedSizes
                            ? Icons.aspect_ratio_rounded
                            : Icons.straighten_rounded,
                        a.hasMixedSizes ? 'Mixed Formats' : 'Uniform Page Size',
                        a.hasMixedSizes
                            ? const Color(0xFFFDF6B2)
                            : AppColors.surfaceMuted,
                        a.hasMixedSizes
                            ? const Color(0xFF9F580A)
                            : AppColors.primary,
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
                          const Icon(
                            Icons.warning_amber_rounded,
                            size: 18,
                            color: Color(0xFFD97706),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${a.duplicateCandidates.length} duplicate page candidate(s) found across files.',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF92400E),
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _showDuplicateReviewModal,
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              foregroundColor: AppColors.primary,
                            ),
                            child: const Text(
                              'Review',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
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
                          const Icon(
                            Icons.sort_by_alpha_rounded,
                            size: 18,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  a.recommendation!.title,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primary,
                                  ),
                                ),
                                Text(
                                  a.recommendation!.reason,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          ElevatedButton(
                            onPressed: () =>
                                _applyRecommendation(a.recommendation!),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            child: const Text(
                              'Apply',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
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
    final hasEnoughFiles = _selectedFiles.length >= 2;
    final canMerge = hasEnoughFiles && !_isProcessing;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        border: Border(top: BorderSide(color: AppColors.borderColor(context))),
      ),
      child: SafeArea(
        top: false,
        child: ElevatedButton(
          onPressed: canMerge ? _executeMerge : null,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primaryColor(context),
            disabledBackgroundColor: AppColors.disabledBackgroundColor(context),
            foregroundColor: Colors.white,
            disabledForegroundColor: AppColors.disabledForegroundColor(context),
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_isProcessing) ...[
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                ),
                const SizedBox(width: 10),
                const Text(
                  'Merging PDFs...',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ] else ...[
                Icon(
                  Icons.call_merge_rounded,
                  color: canMerge ? Colors.white : AppColors.disabledForeground,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    hasEnoughFiles
                        ? 'Merge ${_selectedFiles.length} PDF Files'
                        : 'Select at least 2 files',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: canMerge
                          ? Colors.white
                          : AppColors.disabledForeground,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
