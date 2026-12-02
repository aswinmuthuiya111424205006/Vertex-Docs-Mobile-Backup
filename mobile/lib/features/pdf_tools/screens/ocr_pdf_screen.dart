import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
import '../../../core/widgets/universal_operation_success_screen.dart';
import '../../documents/providers/document_provider.dart';
import '../../pdf_intelligence/models/ocr_models.dart';
import '../../pdf_intelligence/screens/ai_pdf_summarizer_screen.dart';
import '../../pdf_intelligence/screens/pdf_translator_screen.dart';
import '../../pdf_intelligence/services/intelligent_ocr_engine.dart';
import '../../preview/screens/pdf_preview_screen.dart';
import '../../subscription/providers/subscription_provider.dart';
import '../../subscription/screens/upgrade_to_pro_screen.dart';
import '../services/local_pdf_service.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/tool_app_bar.dart';

class OcrPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const OcrPdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<OcrPdfScreen> createState() => _OcrPdfScreenState();
}

class _OcrPdfScreenState extends State<OcrPdfScreen>
    with SingleTickerProviderStateMixin {
  // Mode: Single File or Batch
  int _tabIndex = 0; // 0 = Single Document, 1 = Batch OCR

  // Single File State
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  // Batch Files State
  final List<File> _batchFiles = [];
  final List<String> _batchFileNames = [];
  final Map<int, String> _batchStatuses = {};

  // Analysis & Language State
  bool _isAnalyzing = false;
  DocumentAnalysisResult? _analysisResult;
  bool _autoDetectLanguage = true;
  LanguageDetectionResult? _languageDetectionResult;
  List<OcrLanguage> _selectedLanguages = [OcrLanguage.english];

  // OCR Mode & Settings
  OcrMode _selectedMode = OcrMode.standard;
  bool _autoRotate = true;
  bool _deskew = true;
  bool _noiseFilter = true;
  bool _contrastEnhance = true;
  bool _tableDetection = true;
  int _rasterDpi = 200;

  // Output Formats
  bool _outputPdf = true;
  bool _outputDocx = true;
  bool _outputTxt = true;

  // Processing State
  bool _isProcessing = false;
  OcrStage _currentStage = OcrStage.validatingPdf;
  String _processingStageText = 'Initializing OCR...';
  double _processingProgress = 0.0;
  int _processingCurrentPage = 0;
  int _processingTotalPages = 0;
  bool _isCancelled = false;
  String? _errorMessage;

  // Result State
  OcrProcessingResult? _ocrResult;
  int _selectedResultPage = 0;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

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
    _searchController.dispose();
    super.dispose();
  }

  // ==========================================
  // FILE LOADING & INTELLIGENT ANALYSIS
  // ==========================================

  Future<void> _loadFile(File file, String name, String source) async {
    final hasPro = mounted
        ? context.read<SubscriptionProvider>().hasActivePro
        : false;

    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _errorMessage = null;
      _ocrResult = null;
      _analysisResult = null;
      _languageDetectionResult = null;
      _isAnalyzing = true;
    });

    try {
      final size = await file.length();
      final pages = await LocalPdfService.getPageCount(file);

      // Pre-flight validation
      final maxSizeBytes = hasPro ? 100 * 1024 * 1024 : 25 * 1024 * 1024;
      final maxPages = hasPro ? 100 : 10;

      if (size > maxSizeBytes) {
        throw Exception(
          'File exceeds size limit (${FileUtils.formatBytes(maxSizeBytes)} for your current plan). Please upgrade to PRO for up to 100MB files.',
        );
      }

      if (pages > maxPages) {
        throw Exception(
          'Document has $pages pages, which exceeds the limit of $maxPages pages on your current plan. Upgrade to PRO to process up to 100 pages.',
        );
      }

      if (mounted) {
        setState(() {
          _fileSize = size;
          _pageCount = pages;
        });
      }

      // Run Intelligent Document Analysis
      final analysis = await IntelligentOcrEngine.analyzeDocument(file);

      // Run Automatic Language Detection
      LanguageDetectionResult? langResult;
      if (_autoDetectLanguage) {
        langResult = await IntelligentOcrEngine.autoDetectLanguage(file);
      }

      if (mounted) {
        setState(() {
          _analysisResult = analysis;
          _languageDetectionResult = langResult;
          if (langResult != null && langResult.detectedLanguages.isNotEmpty) {
            _selectedLanguages = List.from(langResult.detectedLanguages);
          }
          _isAnalyzing = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceFirst('Exception: ', '');
          _isAnalyzing = false;
        });
      }
    }
  }

  Future<void> _pickSingleFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF for OCR',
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
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (picked != null && picked.path != null) {
        final f = File(picked.path!);
        await _loadFile(f, picked.name, 'Phone Storage');
      }
    }
  }

  Future<void> _pickBatchFiles() async {
    final hasPro = mounted
        ? context.read<SubscriptionProvider>().hasActivePro
        : false;
    if (!hasPro) {
      _showProGateDialog(
        featureTitle: 'Batch OCR Engine',
        description: 'Batch processing allows recognizing multiple PDF documents simultaneously with priority queue processing.',
      );
      return;
    }

    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );

    if (files.isNotEmpty) {
      if (files.length > 10 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Batch limit is 10 documents at once. Taking first 10.',
            ),
          ),
        );
      }

      final validFiles = files
          .take(10)
          .where((f) => f.path != null)
          .map((f) => File(f.path!))
          .toList();
      final validNames = files
          .take(10)
          .where((f) => f.path != null)
          .map((f) => f.name)
          .toList();

      setState(() {
        _batchFiles.clear();
        _batchFiles.addAll(validFiles);
        _batchFileNames.clear();
        _batchFileNames.addAll(validNames);
        _batchStatuses.clear();
        for (int i = 0; i < validFiles.length; i++) {
          _batchStatuses[i] = 'Ready';
        }
      });
    }
  }

  // ==========================================
  // OCR EXECUTION PIPELINE
  // ==========================================

  Future<void> _executeSingleOcr() async {
    if (_selectedFile == null) return;

    final hasPro = context.read<SubscriptionProvider>().hasActivePro;
    if (_selectedMode == OcrMode.advanced && !hasPro) {
      _showProGateDialog(
        featureTitle: 'Advanced OCR Engine',
        description: 'Advanced OCR provides high-resolution 300 DPI deskewing, noise filtering, contrast enhancement, and table detection.',
      );
      return;
    }

    setState(() {
      _isProcessing = true;
      _isCancelled = false;
      _processingProgress = 0.05;
      _currentStage = OcrStage.validatingPdf;
      _processingStageText = 'Validating document & permissions...';
      _processingCurrentPage = 0;
      _processingTotalPages = _pageCount;
      _errorMessage = null;
    });

    try {
      final options = OcrAdvancedOptions(
        autoRotate: _autoRotate,
        deskew: _deskew,
        noiseRemoval: _noiseFilter,
        contrastImprovement: _contrastEnhance,
        tableDetection: _tableDetection,
        dpi: _selectedMode == OcrMode.advanced ? _rasterDpi : 150,
      );

      final result = await IntelligentOcrEngine.processOcr(
        pdfFile: _selectedFile!,
        mode: _selectedMode,
        options: options,
        languages: _selectedLanguages,
        onProgress: (stage, progress, currentPage, totalPages) {
          if (_isCancelled) {
            throw Exception('OCR Operation cancelled by user.');
          }
          if (mounted) {
            setState(() {
              _currentStage = stage;
              _processingProgress = progress;
              _processingStageText = stage.displayTitle;
              _processingCurrentPage = currentPage;
              _processingTotalPages = totalPages;
            });
          }
        },
      );

      if (mounted) {
        // Register in DocumentProvider
        context.read<DocumentProvider>().addDocument(result.document);

        setState(() {
          _ocrResult = result;
          _isProcessing = false;
          _selectedResultPage = 0;
        });

        UniversalOperationSuccessScreen.show(
          context,
          document: result.document,
          operationName: 'OCR PDF',
          successTitle: 'OCR Complete!',
          successDescription:
              '${result.totalWords} words recognized across ${result.pages.length} pages.',
          originalFileName: _selectedFile?.path.split(RegExp(r'[\\/]')).last,
          pageCount: result.pages.length,
          customMetrics: {
            'Recognized Words': '${result.totalWords}',
            'OCR Mode': _selectedMode == OcrMode.advanced
                ? 'Advanced (Pro)'
                : 'Standard',
            'Recognized Pages': '${result.pages.length}',
          },
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceFirst('Exception: ', '');
          _isProcessing = false;
        });
      }
    }
  }

  Future<void> _executeBatchOcr() async {
    if (_batchFiles.isEmpty) return;

    setState(() {
      _isProcessing = true;
      _isCancelled = false;
      _processingProgress = 0.0;
      _errorMessage = null;
    });

    int completedCount = 0;
    final total = _batchFiles.length;

    for (int i = 0; i < total; i++) {
      if (_isCancelled) break;

      final file = _batchFiles[i];
      final name = _batchFileNames[i];

      setState(() {
        _batchStatuses[i] = 'Processing...';
        _processingStageText = 'Processing file ${i + 1} of $total: $name';
        _processingProgress = i / total;
      });

      try {
        final options = OcrAdvancedOptions(
          autoRotate: _autoRotate,
          deskew: _deskew,
          noiseRemoval: _noiseFilter,
          contrastImprovement: _contrastEnhance,
          tableDetection: _tableDetection,
          dpi: 200,
        );

        final result = await IntelligentOcrEngine.processOcr(
          pdfFile: file,
          mode: _selectedMode,
          options: options,
          languages: _selectedLanguages,
        );

        if (mounted) {
          context.read<DocumentProvider>().addDocument(result.document);
          setState(() {
            _batchStatuses[i] = 'Done (${result.totalWords} words)';
          });
          completedCount++;
        }
      } catch (e) {
        if (mounted) {
          setState(() {
            _batchStatuses[i] = 'Failed: ${e.toString().split("\n").first}';
          });
        }
      }
    }

    if (mounted) {
      setState(() {
        _isProcessing = false;
        _processingProgress = 1.0;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Batch complete: $completedCount of $total documents processed successfully.',
          ),
        ),
      );
    }
  }

  // ==========================================
  // PRO GATE MODAL
  // ==========================================

  void _showProGateDialog({
    required String featureTitle,
    required String description,
  }) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.workspace_premium_rounded,
                color: AppColors.primary,
                size: 24,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                featureTitle,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              description,
              style: TextStyle(
                fontSize: 14,
                color: AppColors.textSecondaryColor(context),
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.lightPurple,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.2),
                ),
              ),
              child: const Column(
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.check_circle_rounded,
                        color: AppColors.primary,
                        size: 16,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Up to 100 pages & 100MB per document',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(
                        Icons.check_circle_rounded,
                        color: AppColors.primary,
                        size: 16,
                      ),
                      SizedBox(width: 8),
                      Text(
                        '300 DPI Deskew & Table Extraction',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(
                        Icons.check_circle_rounded,
                        color: AppColors.primary,
                        size: 16,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Multi-file Batch OCR',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'Cancel',
              style: TextStyle(color: AppColors.textSecondaryColor(context)),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const UpgradeToProScreen()),
              );
            },
            child: const Text('Upgrade to PRO'),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // LANGUAGE OVERRIDE MODAL
  // ==========================================

  void _showLanguageSelectionSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceColor(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Container(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Select OCR Languages',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                          color: AppColors.textColor(context),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Multi-language documents (e.g. English + Tamil or English + Hindi) are recognized seamlessly by selecting both languages.',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondaryColor(context),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: OcrLanguage.allSupported.map((lang) {
                      final isSelected = _selectedLanguages.contains(lang);
                      return FilterChip(
                        label: Text('${lang.name} (${lang.nativeName})'),
                        selected: isSelected,
                        selectedColor: AppColors.primary,
                        checkmarkColor: Colors.white,
                        labelStyle: TextStyle(
                          color: isSelected
                              ? Colors.white
                              : AppColors.textColor(context),
                          fontWeight: isSelected
                              ? FontWeight.bold
                              : FontWeight.w500,
                        ),
                        backgroundColor: AppColors.background,
                        onSelected: (selected) {
                          setSheetState(() {
                            if (selected) {
                              _selectedLanguages.add(lang);
                            } else {
                              if (_selectedLanguages.length > 1) {
                                _selectedLanguages.remove(lang);
                              }
                            }
                          });
                          setState(() {});
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text(
                        'Confirm Selection',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  // ==========================================
  // BUILD METHOD & MAIN LAYOUT
  // ==========================================

  @override
  Widget build(BuildContext context) {
    final hasActivePro = context.watch<SubscriptionProvider>().hasActivePro;

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: const ToolAppBar(
        title: 'Intelligent OCR PDF',
        subtitle: 'Auto-detect languages, deskew, and generate Searchable PDFs',
      ),
      bottomNavigationBar: _buildBottomBar(),
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top Tab Selector (Single vs Batch)
                _buildModeTabs(hasActivePro),
                const SizedBox(height: 16),

                if (_tabIndex == 0) ...[
                  // SINGLE FILE FLOW
                  if (_selectedFile == null)
                    DocumentPickerHeroCard(
                      icon: Icons.document_scanner_rounded,
                      title: 'Intelligent OCR Engine',
                      subtitle: 'Extract text, detect multiple languages, correct skew, and generate 100% searchable PDFs with invisible selectable text layers.',
                      primaryButtonLabel: 'Select PDF Document',
                      onSelectPressed: _pickSingleFile,
                      highlightPills: const [
                        'Auto Language Detection',
                        'Deskew & Noise Filter',
                        'Word DOCX & Searchable PDF',
                      ],
                    ),
                  if (_selectedFile != null) ...[
                    PdfFilePickerHeader(
                      file: _selectedFile!,
                      fileName: _fileName ?? 'Document.pdf',
                      fileSize: _fileSize,
                      pageCount: _pageCount,
                      sourceLabel: _sourceLabel,
                      onChangeFile: _pickSingleFile,
                    ),
                    const SizedBox(height: 16),

                    // Intelligent Document Analysis Card
                    _buildDocumentAnalysisCard(),
                    const SizedBox(height: 16),

                    // Automatic Language Detection Card
                    _buildLanguageDetectionCard(),
                    const SizedBox(height: 16),

                    // OCR Engine Mode Selection (Standard vs Advanced)
                    _buildOcrModeSelector(hasActivePro),
                    const SizedBox(height: 16),

                    // Advanced Collapsible Settings
                    _buildAdvancedOptionsAccordion(hasActivePro),
                    const SizedBox(height: 16),

                    // Output Formats Selection
                    _buildOutputSelectionCard(),
                    const SizedBox(height: 16),

                    // Result View (if processed)
                    if (_ocrResult != null) _buildResultBreakdown(),

                    // Error Message (if any)
                    if (_errorMessage != null) _buildErrorCard(),
                  ],
                ] else ...[
                  // BATCH OCR FLOW
                  _buildBatchView(hasActivePro),
                ],
              ],
            ),
          ),

          // Processing Multi-Stage Progress Modal
          if (_isProcessing) _buildProcessingOverlay(),
        ],
      ),
    );
  }

  // ==========================================
  // WIDGET: MODE TABS (Single vs Batch)
  // ==========================================

  Widget _buildModeTabs(bool hasPro) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      padding: const EdgeInsets.all(4),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(() => _tabIndex = 0),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: _tabIndex == 0
                      ? AppColors.primaryColor(context)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: Text(
                  'Single Document',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: _tabIndex == 0
                        ? Colors.white
                        : AppColors.textColor(context),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () {
                if (!hasPro) {
                  _showProGateDialog(
                    featureTitle: 'Batch OCR Engine',
                    description: 'Process up to 10 scanned documents concurrently with priority queue execution.',
                  );
                  return;
                }
                setState(() => _tabIndex = 1);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: _tabIndex == 1
                      ? AppColors.primaryColor(context)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'Batch OCR',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: _tabIndex == 1
                            ? Colors.white
                            : AppColors.textColor(context),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: _tabIndex == 1
                            ? Colors.white.withValues(alpha: 0.25)
                            : AppColors.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'PRO',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: _tabIndex == 1
                              ? Colors.white
                              : AppColors.primary,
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

  // ==========================================
  // WIDGET: INTELLIGENT DOCUMENT ANALYSIS CARD
  // ==========================================

  Widget _buildDocumentAnalysisCard() {
    if (_isAnalyzing) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surfaceCardColor(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.borderColor(context)),
        ),
        child: const Row(
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.primary,
              ),
            ),
            SizedBox(width: 14),
            Text(
              'Analyzing document structure & scan quality...',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ],
        ),
      );
    }

    if (_analysisResult == null) return const SizedBox.shrink();

    final a = _analysisResult!;
    final total = a.totalPages;
    final scanned = a.scannedPages.length;
    final digital = a.digitalPages.length;

    return Container(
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
              Row(
                children: [
                  Icon(
                    Icons.analytics_rounded,
                    size: 18,
                    color: AppColors.primary,
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Document Analysis',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: AppColors.textColor(context),
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: a.isMixedPdf
                      ? Colors.orange.withValues(alpha: 0.15)
                      : (scanned > 0
                            ? AppColors.warningSoft
                            : AppColors.lightPurple),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  a.isMixedPdf
                      ? 'Mixed PDF'
                      : (scanned > 0 ? 'Scanned PDF' : 'Digital PDF'),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: a.isMixedPdf
                        ? Colors.orange.shade800
                        : (scanned > 0 ? AppColors.warning : AppColors.primary),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildMetricTile(
                  icon: Icons.image_rounded,
                  label: 'Scanned Pages',
                  value: '$scanned / $total',
                  color: scanned > 0
                      ? AppColors.warning
                      : AppColors.textSecondaryColor(context),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildMetricTile(
                  icon: Icons.text_snippet_rounded,
                  label: 'Digital Pages',
                  value: '$digital / $total',
                  color: digital > 0
                      ? AppColors.primary
                      : AppColors.textSecondaryColor(context),
                ),
              ),
            ],
          ),

          // Skew / Rotation Warning
          if (a.hasRotatedPages) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.amber.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.amber.shade400),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.screen_rotation_rounded,
                    size: 16,
                    color: Colors.amber.shade800,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Pages ${a.rotatedPages.keys.join(", ")} appear rotated. Auto-rotation will correct orientation.',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.amber.shade900,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Table / Recommendation
          if (a.recommendations.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: a.recommendations
                    .map(
                      (r) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.lightbulb_outline_rounded,
                              size: 14,
                              color: AppColors.primary,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                r,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: AppColors.textSecondaryColor(context),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMetricTile({
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondaryColor(context),
                ),
              ),
              Text(
                value,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ==========================================
  // WIDGET: AUTOMATIC LANGUAGE DETECTION CARD
  // ==========================================

  Widget _buildLanguageDetectionCard() {
    return Container(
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
              Row(
                children: [
                  Icon(
                    Icons.translate_rounded,
                    size: 18,
                    color: AppColors.primary,
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Language Detection',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: AppColors.textColor(context),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Text(
                    'Auto',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondaryColor(context),
                    ),
                  ),
                  Switch(
                    value: _autoDetectLanguage,
                    activeTrackColor: AppColors.primary,
                    onChanged: (val) {
                      setState(() {
                        _autoDetectLanguage = val;
                      });
                    },
                  ),
                ],
              ),
            ],
          ),
          if (_autoDetectLanguage && _languageDetectionResult != null) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.lightPurple,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.auto_awesome_rounded,
                    size: 14,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Detected: ${_languageDetectionResult!.summaryLabel} (${(_languageDetectionResult!.confidence * 100).toInt()}% confidence)',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            'Active OCR Languages:',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondaryColor(context),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ..._selectedLanguages.map(
                (lang) => Chip(
                  backgroundColor: AppColors.background,
                  label: Text(
                    '${lang.name} (${lang.nativeName})',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  deleteIcon: _selectedLanguages.length > 1
                      ? const Icon(Icons.close, size: 14)
                      : null,
                  onDeleted: _selectedLanguages.length > 1
                      ? () {
                          setState(() {
                            _selectedLanguages.remove(lang);
                          });
                        }
                      : null,
                ),
              ),
              ActionChip(
                backgroundColor: AppColors.lightPurple,
                avatar: const Icon(
                  Icons.add,
                  size: 16,
                  color: AppColors.primary,
                ),
                label: const Text(
                  'Add / Change',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                onPressed: _showLanguageSelectionSheet,
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ==========================================
  // WIDGET: OCR MODE SELECTOR (Standard vs Advanced)
  // ==========================================

  Widget _buildOcrModeSelector(bool hasPro) {
    return Container(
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
                'OCR Processing Mode',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                  color: AppColors.textColor(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              // Standard OCR (Free)
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setState(() => _selectedMode = OcrMode.standard),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _selectedMode == OcrMode.standard
                          ? AppColors.lightPurple
                          : AppColors.background,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _selectedMode == OcrMode.standard
                            ? AppColors.primary
                            : AppColors.borderColor(context),
                        width: _selectedMode == OcrMode.standard ? 2 : 1,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Standard',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: AppColors.textColor(context),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.grey.shade300,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text(
                                'FREE',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.black87,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Fast text recognition, standard PDF layout',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondaryColor(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              // Advanced OCR (PRO)
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    if (!hasPro) {
                      _showProGateDialog(
                        featureTitle: 'Advanced OCR Engine',
                        description: 'Provides 300 DPI deskewing, automatic contrast tuning, noise reduction, and table structure detection.',
                      );
                      return;
                    }
                    setState(() => _selectedMode = OcrMode.advanced);
                  },
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _selectedMode == OcrMode.advanced
                          ? AppColors.lightPurple
                          : AppColors.background,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _selectedMode == OcrMode.advanced
                            ? AppColors.primary
                            : AppColors.borderColor(context),
                        width: _selectedMode == OcrMode.advanced ? 2 : 1,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Advanced',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: AppColors.textColor(context),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.primary,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text(
                                'PRO',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Deskew, 300 DPI, Noise Filter, Table detection',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondaryColor(context),
                          ),
                        ),
                      ],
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

  // ==========================================
  // WIDGET: COLLAPSIBLE ADVANCED SETTINGS
  // ==========================================

  Widget _buildAdvancedOptionsAccordion(bool hasPro) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: AppColors.subtleShadow,
      ),
      child: ExpansionTile(
        initiallyExpanded: false,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
        collapsedShape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
        leading: const Icon(
          Icons.settings_suggest_rounded,
          color: AppColors.primary,
        ),
        title: const Text(
          'Advanced Preprocessing Settings',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        subtitle: Text(
          'Auto-rotation, deskew, noise filter & DPI',
          style: TextStyle(
            fontSize: 12,
            color: AppColors.textSecondaryColor(context),
          ),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              children: [
                const Divider(height: 1),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text(
                    'Auto-Rotate Pages',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'Automatically corrects upside-down or sideways pages',
                    style: TextStyle(fontSize: 11),
                  ),
                  value: _autoRotate,
                  activeTrackColor: AppColors.primary,
                  onChanged: (val) => setState(() => _autoRotate = val),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text(
                    'Deskew & Alignment Correction',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'Straightens tilted or crooked scan angles',
                    style: TextStyle(fontSize: 11),
                  ),
                  value: _deskew,
                  activeTrackColor: AppColors.primary,
                  onChanged: (val) => setState(() => _deskew = val),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text(
                    'Background Noise Filter',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'Removes scan artifacts, shadows, and paper grain',
                    style: TextStyle(fontSize: 11),
                  ),
                  value: _noiseFilter,
                  activeTrackColor: AppColors.primary,
                  onChanged: (val) => setState(() => _noiseFilter = val),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text(
                    'Contrast & Sharpness Enhancement',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'Improves character boundary detection for faded text',
                    style: TextStyle(fontSize: 11),
                  ),
                  value: _contrastEnhance,
                  activeTrackColor: AppColors.primary,
                  onChanged: (val) => setState(() => _contrastEnhance = val),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text(
                    'Table & Grid Structure Detection',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'Identifies tabular rows and columns in the output',
                    style: TextStyle(fontSize: 11),
                  ),
                  value: _tableDetection,
                  activeTrackColor: AppColors.primary,
                  onChanged: (val) => setState(() => _tableDetection = val),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Raster Resolution (DPI):',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    DropdownButton<int>(
                      value: _rasterDpi,
                      underline: const SizedBox(),
                      items: [
                        const DropdownMenuItem(
                          value: 150,
                          child: Text('150 DPI (Fast)'),
                        ),
                        const DropdownMenuItem(
                          value: 200,
                          child: Text('200 DPI (High)'),
                        ),
                        DropdownMenuItem(
                          value: 300,
                          child: Row(
                            children: [
                              const Text('300 DPI (Ultra) '),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.primary,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text(
                                  'PRO',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 8,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      onChanged: (val) {
                        if (val == 300 && !hasPro) {
                          _showProGateDialog(
                            featureTitle: '300 DPI Ultra OCR',
                            description: '300 DPI provides maximum character fidelity for fine print, low-contrast scans, and legal documents.',
                          );
                          return;
                        }
                        if (val != null) setState(() => _rasterDpi = val);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // WIDGET: OUTPUT FORMAT SELECTION
  // ==========================================

  Widget _buildOutputSelectionCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.output_rounded, size: 18, color: AppColors.primary),
                SizedBox(width: 8),
                Text(
                  'Export Formats',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: AppColors.textColor(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text(
                'Searchable PDF (.pdf)',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              ),
              subtitle: const Text(
                'Preserves original visual appearance with invisible selectable text overlay',
                style: TextStyle(fontSize: 11),
              ),
              value: _outputPdf,
              activeColor: AppColors.primary,
              onChanged: (val) => setState(() => _outputPdf = val ?? true),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text(
                'Word Document (.docx)',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              ),
              subtitle: const Text(
                'Formatted OpenXML Word file editable in Microsoft Word & Docs',
                style: TextStyle(fontSize: 11),
              ),
              value: _outputDocx,
              activeColor: AppColors.primary,
              onChanged: (val) => setState(() => _outputDocx = val ?? true),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text(
                'Plain Text (.txt)',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              ),
              subtitle: const Text(
                'Raw UTF-8 text file for notes, search, and lightweight sharing',
                style: TextStyle(fontSize: 11),
              ),
              value: _outputTxt,
              activeColor: AppColors.primary,
              onChanged: (val) => setState(() => _outputTxt = val ?? true),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // WIDGET: OCR BREAKDOWN & RESULTS VIEW
  // ==========================================

  Widget _buildResultBreakdown() {
    final res = _ocrResult!;
    final filteredPages = _searchQuery.isEmpty
        ? res.pages
        : res.pages
              .where(
                (p) =>
                    p.text.toLowerCase().contains(_searchQuery.toLowerCase()),
              )
              .toList();

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Stats
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.check_circle_rounded,
                    color: Colors.green,
                    size: 20,
                  ),
                  SizedBox(width: 8),
                  Text(
                    'OCR Completed',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: AppColors.textColor(context),
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.lightPurple,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${res.totalWords} Words • ${res.pages.length} Pages',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: AppColors.primary,
                    fontSize: 11.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Primary Export & Open Action Buttons
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                  label: const Text(
                    'Open PDF',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            PdfPreviewScreen(document: res.document),
                      ),
                    );
                  },
                ),
              ),
              if (res.docxFilePath != null) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      side: const BorderSide(color: AppColors.primary),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    icon: const Icon(Icons.description_rounded, size: 16),
                    label: const Text(
                      'Open Word',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    onPressed: () {
                      OpenFilex.open(res.docxFilePath!);
                    },
                  ),
                ),
              ],
              const SizedBox(width: 8),
              IconButton(
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.background,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(
                  Icons.share_rounded,
                  size: 18,
                  color: AppColors.primary,
                ),
                tooltip: 'Share Searchable PDF & Word',
                onPressed: () {
                  final files = <XFile>[XFile(res.searchablePdfPath)];
                  if (res.docxFilePath != null)
                    files.add(XFile(res.docxFilePath!));
                  if (res.txtFilePath != null)
                    files.add(XFile(res.txtFilePath!));
                  SharePlus.instance.share(
                    ShareParams(
                      files: files,
                      text: 'Extracted text & Searchable PDF generated with Vertex Docs',
                    ),
                  );
                },
              ),
            ],
          ),

          const SizedBox(height: 14),

          // AI OCR Integration Actions
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.borderColor(context)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.auto_awesome_rounded,
                      size: 15,
                      color: AppColors.primary,
                    ),
                    SizedBox(width: 6),
                    Text(
                      'AI Document Intelligence',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => AiPdfSummarizerScreen(
                                initialDocument: res.document,
                              ),
                            ),
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceCardColor(context),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: AppColors.borderColor(context),
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            'AI Summarize',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textColor(context),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: InkWell(
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => PdfTranslatorScreen(
                                initialDocument: res.document,
                              ),
                            ),
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceCardColor(context),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: AppColors.borderColor(context),
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            'AI Translate',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textColor(context),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: InkWell(
                        onTap: () {
                          Clipboard.setData(
                            ClipboardData(text: res.fullExtractedText),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'All recognized text copied to clipboard!',
                              ),
                            ),
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceCardColor(context),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: AppColors.borderColor(context),
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            'Copy All',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textColor(context),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // In-Document Search Bar
          TextField(
            style: TextStyle(color: AppColors.textColor(context)),
            controller: _searchController,
            decoration: InputDecoration(
              hintText: 'Search recognized text across pages...',
              prefixIcon: Icon(
                Icons.search_rounded,
                size: 20,
                color: AppColors.textSecondaryColor(context),
              ),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 16),
                      onPressed: () {
                        setState(() {
                          _searchController.clear();
                          _searchQuery = '';
                        });
                      },
                    )
                  : null,
              filled: true,
              fillColor: AppColors.background,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 10,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: AppColors.borderColor(context)),
              ),
            ),
            onChanged: (val) {
              setState(() {
                _searchQuery = val;
              });
            },
          ),

          const SizedBox(height: 12),

          // Page-by-Page Tabs
          if (filteredPages.isNotEmpty) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: List.generate(filteredPages.length, (idx) {
                  final p = filteredPages[idx];
                  final isSelected = _selectedResultPage == idx;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text('Page ${p.pageNumber}'),
                      selected: isSelected,
                      selectedColor: AppColors.primary,
                      labelStyle: TextStyle(
                        color: isSelected
                            ? Colors.white
                            : AppColors.textColor(context),
                        fontWeight: isSelected
                            ? FontWeight.bold
                            : FontWeight.w500,
                        fontSize: 12,
                      ),
                      onSelected: (selected) {
                        if (selected) setState(() => _selectedResultPage = idx);
                      },
                    ),
                  );
                }),
              ),
            ),
            const SizedBox(height: 12),

            // Active Page Content Preview
            if (_selectedResultPage < filteredPages.length)
              _buildPageTextCard(filteredPages[_selectedResultPage]),
          ] else ...[
            Center(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  'No matching text found in document.',
                  style: TextStyle(
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPageTextCard(OcrPageOutput page) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Text(
                    'Page ${page.pageNumber}',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: AppColors.textColor(context),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: page.isScanned
                          ? AppColors.warningSoft
                          : AppColors.lightPurple,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      page.isScanned ? 'Scanned' : 'Digital',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: page.isScanned
                            ? AppColors.warning
                            : AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
              IconButton(
                icon: const Icon(
                  Icons.copy_rounded,
                  size: 16,
                  color: AppColors.primary,
                ),
                tooltip: 'Copy Page Text',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: page.text));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Page ${page.pageNumber} text copied!'),
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          SelectableText(
            page.text.isNotEmpty
                ? page.text
                : '[No extractable text recognized on this page]',
            style: TextStyle(
              fontSize: 12.5,
              color: AppColors.textColor(context),
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // WIDGET: BATCH OCR VIEW (PRO)
  // ==========================================

  Widget _buildBatchView(bool hasPro) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
                  const Text(
                    'Batch OCR Queue',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text(
                      'Add PDFs',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    onPressed: _pickBatchFiles,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Select up to 10 scanned PDF files for batch OCR processing and searchable PDF generation.',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondaryColor(context),
                ),
              ),
              const SizedBox(height: 14),
              if (_batchFiles.isEmpty)
                Container(
                  padding: const EdgeInsets.all(32),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.borderColor(context),
                      style: BorderStyle.solid,
                    ),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        Icons.folder_open_rounded,
                        size: 36,
                        color: AppColors.textSecondaryColor(context),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'No files added yet.',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondaryColor(context),
                        ),
                      ),
                    ],
                  ),
                )
              else
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _batchFiles.length,
                  separatorBuilder: (ctx, idx) => const Divider(height: 1),
                  itemBuilder: (ctx, i) {
                    final status = _batchStatuses[i] ?? 'Ready';
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(
                        Icons.picture_as_pdf_rounded,
                        color: AppColors.primary,
                        size: 22,
                      ),
                      title: Text(
                        _batchFileNames[i],
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      subtitle: Text(
                        status,
                        style: TextStyle(
                          fontSize: 11,
                          color: status.startsWith('Done')
                              ? Colors.green
                              : AppColors.textSecondaryColor(context),
                        ),
                      ),
                      trailing: IconButton(
                        icon: const Icon(
                          Icons.remove_circle_outline,
                          size: 18,
                          color: Colors.red,
                        ),
                        onPressed: () {
                          setState(() {
                            _batchFiles.removeAt(i);
                            _batchFileNames.removeAt(i);
                            _batchStatuses.remove(i);
                          });
                        },
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }

  // ==========================================
  // WIDGET: REAL MULTI-STAGE PROGRESS OVERLAY
  // ==========================================

  Widget _buildProcessingOverlay() {
    return Container(
      color: Colors.black54,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppColors.surfaceCardColor(context),
          borderRadius: BorderRadius.circular(20),
          boxShadow: AppColors.cardShadow,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 48,
              height: 48,
              child: CircularProgressIndicator(
                strokeWidth: 3.5,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              _currentStage.displayTitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 15,
                color: AppColors.textColor(context),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _processingStageText,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: _processingProgress > 0 ? _processingProgress : null,
                minHeight: 8,
                backgroundColor: AppColors.background,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (_processingTotalPages > 0)
                  Text(
                    'Page $_processingCurrentPage of $_processingTotalPages',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondaryColor(context),
                      fontWeight: FontWeight.w500,
                    ),
                  )
                else
                  Text(
                    'Initializing...',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondaryColor(context),
                    ),
                  ),
                Text(
                  '${(_processingProgress * 100).toInt()}%',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.red,
                side: const BorderSide(color: Colors.red),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: () {
                setState(() {
                  _isCancelled = true;
                  _isProcessing = false;
                });
              },
              child: const Text('Cancel Operation'),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // WIDGET: ERROR CARD
  // ==========================================

  Widget _buildErrorCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.error),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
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
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // WIDGET: FIXED BOTTOM ACTION BAR
  // ==========================================

  Widget? _buildBottomBar() {
    if (_tabIndex == 0) {
      if (_selectedFile == null) return null;
      return FixedBottomActionBar(
        label: 'Run OCR & Generate Output',
        icon: Icons.document_scanner_rounded,
        onPressed: !_isProcessing ? _executeSingleOcr : null,
        isLoading: _isProcessing,
        summaryText:
            '$_pageCount pages • ${_selectedLanguages.map((l) => l.name).join(", ")}',
      );
    } else {
      if (_batchFiles.isEmpty) return null;
      return FixedBottomActionBar(
        label: 'Process ${_batchFiles.length} Documents in Batch',
        icon: Icons.layers_rounded,
        onPressed: !_isProcessing ? _executeBatchOcr : null,
        isLoading: _isProcessing,
        summaryText: '${_batchFiles.length} files queued',
      );
    }
  }
}
