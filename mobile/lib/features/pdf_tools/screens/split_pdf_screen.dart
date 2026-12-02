import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/page_range_parser.dart';
import '../../documents/providers/document_provider.dart';
import '../services/split_pdf_engine.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/multi_document_result_sheet.dart';
import '../widgets/operation_insight_card.dart';
import '../widgets/output_filename_field.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_page_thumbnail_grid.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/recommendation_card.dart';
import '../widgets/tool_app_bar.dart';

class SplitPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const SplitPdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<SplitPdfScreen> createState() => _SplitPdfScreenState();
}

class _SplitPdfScreenState extends State<SplitPdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  SplitStrategy _strategy = SplitStrategy.everyPage;
  final TextEditingController _rangesController = TextEditingController();
  final TextEditingController _titlePrefixController = TextEditingController();
  int _fixedInterval = 2;

  List<PageCardItem> _pageCards = [];
  bool _isLoadingPages = false;
  bool _isProcessing = false;
  bool _isCancelled = false;
  double _processingProgress = 0.0;
  String _processingStep = '';
  String? _errorMessage;

  SplitDocumentAnalysis? _analysis;

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      final f = widget.initialFile!;
      final name = widget.initialFileName ?? 'Document.pdf';
      _selectedFile = f;
      _fileName = name;
      _sourceLabel = 'Local Vault';
      _titlePrefixController.text = name.replaceAll('.pdf', '');
      if (f.existsSync()) {
        _fileSize = f.lengthSync();
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _loadFile(f, name, 'Local Vault');
        }
      });
    }
  }

  @override
  void dispose() {
    _rangesController.dispose();
    _titlePrefixController.dispose();
    super.dispose();
  }

  Future<void> _loadFile(File file, String name, String source) async {
    int initialPageCount = 0;
    int initialSize = 0;
    if (file.existsSync()) {
      initialSize = file.lengthSync();
      try {
        final bytes = file.readAsBytesSync();
        final doc = sf.PdfDocument(inputBytes: bytes);
        initialPageCount = doc.pages.count;
        doc.dispose();
      } catch (_) {}
    }

    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _isLoadingPages = initialPageCount == 0;
      _errorMessage = null;
      _titlePrefixController.text = name.replaceAll('.pdf', '');
      _fileSize = initialSize;
      if (initialPageCount > 0) {
        _pageCount = initialPageCount;
        _pageCards = List.generate(
          initialPageCount,
          (i) => PageCardItem(
            pageNumber: i + 1,
            isSelected: _strategy == SplitStrategy.everyPage,
          ),
        );
      }
    });

    try {
      final analysis = await SplitPdfEngine.analyzePdf(file: file);
      if (!analysis.isValid) {
        if (mounted) {
          setState(() {
            _isLoadingPages = false;
            _errorMessage = analysis.validationError ?? 'Unable to parse PDF.';
          });
        }
        return;
      }

      final cards = List.generate(
        analysis.pageCount,
        (i) => PageCardItem(
          pageNumber: i + 1,
          isSelected: _strategy == SplitStrategy.everyPage,
        ),
      );

      if (mounted) {
        setState(() {
          _analysis = analysis;
          _fileSize = analysis.fileSizeBytes;
          _pageCount = analysis.pageCount;
          _pageCards = cards;
          _isLoadingPages = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingPages = false;
          _errorMessage = 'Could not load PDF: $e';
        });
      }
    }
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF to Split',
    );
    if (choice == null || !mounted) return;

    if (choice == PdfSourceChoice.localVault) {
      final docs = await LocalVaultPdfPickerModal.show(context);
      if (docs != null && docs.isNotEmpty && docs.first.storagePath != null) {
        final f = File(docs.first.storagePath!);
        if (await f.exists()) {
          await _loadFile(f, docs.first.fileName, 'Local Vault');
        }
      }
    } else {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (files.isNotEmpty && files.first.path != null) {
        final f = File(files.first.path!);
        await _loadFile(f, files.first.name, 'Phone Storage');
      }
    }
  }

  void _clearFile() {
    setState(() {
      _selectedFile = null;
      _fileName = null;
      _analysis = null;
      _pageCount = 0;
      _fileSize = 0;
      _pageCards.clear();
      _errorMessage = null;
      _rangesController.clear();
      _titlePrefixController.clear();
    });
  }

  void _onStrategyChanged(SplitStrategy strategy) {
    setState(() {
      _strategy = strategy;
      if (strategy == SplitStrategy.everyPage) {
        _pageCards = _pageCards
            .map((c) => c.copyWith(isSelected: true))
            .toList();
      } else if (strategy == SplitStrategy.customRanges) {
        _updateRangeSelection();
      } else if (strategy == SplitStrategy.selectedPages) {
        _pageCards = _pageCards
            .map((c) => c.copyWith(isSelected: false))
            .toList();
      }
    });
  }

  void _updateRangeSelection() {
    final text = _rangesController.text.trim();
    if (text.isEmpty) return;
    final pages = PageRangeParser.parse(text, _pageCount).toSet();
    setState(() {
      _pageCards = _pageCards.map((c) {
        return c.copyWith(isSelected: pages.contains(c.pageNumber));
      }).toList();
    });
  }

  void _togglePageCard(int index) {
    if (_strategy != SplitStrategy.selectedPages) return;
    setState(() {
      final current = _pageCards[index];
      _pageCards[index] = current.copyWith(isSelected: !current.isSelected);
    });
  }

  List<SplitChunkPlan> _getPlannedChunks() {
    if (_pageCount == 0) return const [];
    final prefix = _titlePrefixController.text.trim().isNotEmpty
        ? _titlePrefixController.text.trim()
        : _fileName?.replaceAll('.pdf', '') ?? 'Split';

    final selectedIndices = _pageCards
        .where((c) => c.isSelected)
        .map((c) => c.pageNumber)
        .toList();

    return SplitPdfEngine.planChunks(
      totalPages: _pageCount,
      baseTitle: prefix,
      strategy: _strategy,
      rangeString: _rangesController.text.trim(),
      fixedInterval: _fixedInterval,
      selectedPages: selectedIndices,
      bookmarks: _analysis?.bookmarks,
    );
  }

  Future<void> _executeSplit() async {
    if (_selectedFile == null) return;

    final plannedChunks = _getPlannedChunks();
    if (plannedChunks.isEmpty) {
      setState(() {
        if (_strategy == SplitStrategy.customRanges) {
          _errorMessage =
              'Please specify valid page ranges (e.g. "1-2, 3-$_pageCount").';
        } else if (_strategy == SplitStrategy.selectedPages) {
          _errorMessage = 'Please select at least 1 page to split.';
        } else {
          _errorMessage = 'No valid pages to split.';
        }
      });
      return;
    }

    setState(() {
      _isProcessing = true;
      _isCancelled = false;
      _errorMessage = null;
      _processingProgress = 0.05;
      _processingStep = 'Preparing on-device split engine...';
    });

    try {
      final result = await SplitPdfEngine.splitPdf(
        file: _selectedFile!,
        plans: plannedChunks,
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

      // Persist generated parts into the application DocumentProvider
      if (mounted) {
        final docProvider = context.read<DocumentProvider>();
        for (final doc in result.documents) {
          await docProvider.addDocument(doc);
        }
      }

      setState(() => _isProcessing = false);

      if (mounted) {
        _showSuccessModal(result);
      }
    } catch (e) {
      setState(() {
        _isProcessing = false;
        _errorMessage = e.toString().replaceAll('Exception: ', '');
      });
    }
  }

  void _showSuccessModal(SplitPdfResult result) {
    MultiDocumentResultSheet.show(
      context,
      title: 'Split Complete!',
      subtitle:
          '${result.documents.length} parts saved privately to your Local Vault.',
      documents: result.documents,
      executionTelemetry: 'Generated in ${result.telemetry.formattedDuration}',
      onDone: () => Navigator.of(context).pop(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final plannedChunks = _getPlannedChunks();

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: ToolAppBar(
        title: 'Split PDF',
        actions: [
          if (_selectedFile != null && !_isProcessing)
            TextButton(
              onPressed: _clearFile,
              child: const Text(
                'Reset',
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
              // Error banner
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

              // Main body
              Expanded(
                child: _selectedFile == null
                    ? DocumentPickerHeroCard(
                        icon: Icons.call_split_rounded,
                        title: 'Split PDF Document',
                        subtitle: 'Separate pages into individual documents, custom page intervals, or specific page ranges.',
                        primaryButtonLabel: 'Select PDF Document',
                        onSelectPressed: _pickFile,
                        onVaultPressed: () async {
                          final docs = await LocalVaultPdfPickerModal.show(
                            context,
                          );
                          if (docs != null &&
                              docs.isNotEmpty &&
                              docs.first.storagePath != null) {
                            final f = File(docs.first.storagePath!);
                            if (await f.exists()) {
                              await _loadFile(
                                f,
                                docs.first.fileName,
                                'Local Vault',
                              );
                            }
                          }
                        },
                      )
                    : _buildConfigView(plannedChunks),
              ),

              // Bottom Action Bar
              if (_selectedFile != null)
                FixedBottomActionBar(
                  label: plannedChunks.isEmpty
                      ? 'Split PDF'
                      : 'Split PDF (${plannedChunks.length} ${plannedChunks.length == 1 ? "part" : "parts"})',
                  icon: Icons.call_split_rounded,
                  onPressed: plannedChunks.isNotEmpty && !_isLoadingPages
                      ? _executeSplit
                      : null,
                  isLoading: _isProcessing,
                  summaryText: plannedChunks.isNotEmpty
                      ? 'Will create ${plannedChunks.length} separate documents in Local Vault'
                      : null,
                ),
            ],
          ),

          // Processing Overlay
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Splitting PDF on Device',
              currentStep: _processingStep,
              progress: _processingProgress,
              onCancel: () {
                setState(() {
                  _isCancelled = true;
                  _processingStep = 'Cancelling split operation...';
                });
              },
            ),
        ],
      ),
    );
  }

  Widget _buildConfigView(List<SplitChunkPlan> plannedChunks) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      children: [
        // File Header
        PdfFilePickerHeader(
          file: _selectedFile!,
          fileName: _fileName ?? '',
          fileSize: _fileSize,
          pageCount: _pageCount,
          sourceLabel: _sourceLabel,
          onChangeFile: _pickFile,
        ),
        const SizedBox(height: 16),

        // Operation Insights Card
        if (_analysis != null) ...[
          OperationInsightCard(
            title: 'Document Analysis',
            metrics: [
              InsightMetricItem(
                icon: Icons.pages_rounded,
                label: 'Total Pages',
                value: '$_pageCount',
              ),
              InsightMetricItem(
                icon: Icons.pie_chart_outline_rounded,
                label: 'Parts Planned',
                value: '${plannedChunks.length}',
                color: AppColors.primary,
              ),
              InsightMetricItem(
                icon: Icons.aspect_ratio_rounded,
                label: 'Format',
                value: _analysis!.pages.isNotEmpty
                    ? _analysis!.pages.first.formatDescription
                    : 'A4',
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],

        // Recommendation card if document has many pages
        if (_pageCount >= 6 && _strategy == SplitStrategy.everyPage) ...[
          RecommendationCard(
            title: 'Split into Chapters?',
            description:
                'This $_pageCount-page PDF can be split into chunks of 2 pages each for easier sharing.',
            actionLabel: 'Use 2-page chunks',
            onApply: () {
              setState(() {
                _strategy = SplitStrategy.fixedInterval;
                _fixedInterval = 2;
              });
            },
          ),
          const SizedBox(height: 16),
        ],

        // Output Filename Prefix
        OutputFilenameField(
          controller: _titlePrefixController,
          label: 'Output Filename Prefix',
          hintText: 'e.g. MyDocument_Part',
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),

        // Splitting Mode Strategy Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surfaceCardColor(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.borderColor(context)),
            boxShadow: AppColors.subtleShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.tune_rounded, size: 18, color: AppColors.primary),
                  SizedBox(width: 8),
                  Text(
                    'Split Strategy',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textColor(context),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Strategy Buttons Grid
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _buildStrategyChip(
                    label: 'Every Page',
                    icon: Icons.file_copy_outlined,
                    strategy: SplitStrategy.everyPage,
                  ),
                  _buildStrategyChip(
                    label: 'Page Ranges',
                    icon: Icons.linear_scale_rounded,
                    strategy: SplitStrategy.customRanges,
                  ),
                  _buildStrategyChip(
                    label: 'Fixed Interval',
                    icon: Icons.format_list_numbered_rounded,
                    strategy: SplitStrategy.fixedInterval,
                  ),
                  _buildStrategyChip(
                    label: 'Select Pages',
                    icon: Icons.check_box_outlined,
                    strategy: SplitStrategy.selectedPages,
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Strategy-Specific Settings
              if (_strategy == SplitStrategy.everyPage)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMutedColor(context),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Creates $_pageCount single-page PDF files, one for each page of the document.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondaryColor(context),
                    ),
                  ),
                )
              else if (_strategy == SplitStrategy.customRanges) ...[
                TextField(
                  style: TextStyle(color: AppColors.textColor(context)),
                  controller: _rangesController,
                  onChanged: (_) => _updateRangeSelection(),
                  decoration: InputDecoration(
                    labelText: 'Page Ranges (1-$_pageCount)',
                    hintText: 'e.g. 1-2, 3-$_pageCount',
                    prefixIcon: const Icon(
                      Icons.edit_calendar_rounded,
                      size: 20,
                    ),
                    filled: true,
                    fillColor: AppColors.inputFillColor(context),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(
                        color: AppColors.borderColor(context),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Separate ranges with commas. Example: "1-2, 3-5, 6".',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
              ] else if (_strategy == SplitStrategy.fixedInterval) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Split every N pages:',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textColor(context),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.remove_circle_outline),
                          color: AppColors.primary,
                          onPressed: _fixedInterval > 1
                              ? () => setState(() => _fixedInterval--)
                              : null,
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.lightPurple,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '$_fixedInterval pages',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.deepPurple,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.add_circle_outline),
                          color: AppColors.primary,
                          onPressed: _fixedInterval < _pageCount
                              ? () => setState(() => _fixedInterval++)
                              : null,
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Planned Chunks Preview
        if (plannedChunks.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surfaceCardColor(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.borderColor(context)),
              boxShadow: AppColors.subtleShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Planned Parts (${plannedChunks.length})',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textColor(context),
                      ),
                    ),
                    const Icon(
                      Icons.checklist_rounded,
                      size: 18,
                      color: AppColors.primary,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ...plannedChunks.take(6).map((plan) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Container(
                          width: 22,
                          height: 22,
                          decoration: const BoxDecoration(
                            color: AppColors.lightPurple,
                            shape: BoxShape.circle,
                          ),
                          child: Center(
                            child: Text(
                              '${plan.partNumber}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppColors.deepPurple,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            plan.suggestedFileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textColor(context),
                            ),
                          ),
                        ),
                        Text(
                          plan.pageRangeDescription,
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondaryColor(context),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
                if (plannedChunks.length > 6)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '+ ${plannedChunks.length - 6} more parts...',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],

        // Page Thumbnail Grid (if interactive selection mode or preview)
        if (_strategy == SplitStrategy.selectedPages &&
            _pageCards.isNotEmpty) ...[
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
                      'Tap Pages to Extract',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textColor(context),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        final anySelected = _pageCards.any((c) => c.isSelected);
                        setState(() {
                          _pageCards = _pageCards
                              .map((c) => c.copyWith(isSelected: !anySelected))
                              .toList();
                        });
                      },
                      child: Text(
                        _pageCards.any((c) => c.isSelected)
                            ? 'Clear All'
                            : 'Select All',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                PdfPageThumbnailGrid(
                  pages: _pageCards,
                  onPageTap: _togglePageCard,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
      ],
    );
  }

  Widget _buildStrategyChip({
    required String label,
    required IconData icon,
    required SplitStrategy strategy,
  }) {
    final isSelected = _strategy == strategy;

    return ChoiceChip(
      selected: isSelected,
      onSelected: (_) => _onStrategyChanged(strategy),
      avatar: Icon(
        icon,
        size: 16,
        color: isSelected ? Colors.white : AppColors.primary,
      ),
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
          color: isSelected ? Colors.white : AppColors.textColor(context),
        ),
      ),
      selectedColor: AppColors.primary,
      backgroundColor: AppColors.surfaceMutedColor(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: isSelected
              ? AppColors.primary
              : AppColors.borderColor(context),
        ),
      ),
    );
  }
}
