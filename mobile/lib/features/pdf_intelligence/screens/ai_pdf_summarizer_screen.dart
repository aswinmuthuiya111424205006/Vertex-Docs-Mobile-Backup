import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_colors.dart';
import '../../documents/models/document_model.dart';
import '../models/ai_summary_model.dart';
import '../services/ai_intelligence_api_service.dart';
import '../services/pdf_smart_extraction_service.dart';
import 'ai_document_history_screen.dart';
import 'ai_pdf_processing_screen.dart';
import 'ai_summary_results_screen.dart';

class AiPdfSummarizerScreen extends StatefulWidget {
  final DocumentModel? initialDocument;

  const AiPdfSummarizerScreen({super.key, this.initialDocument});

  @override
  State<AiPdfSummarizerScreen> createState() => _AiPdfSummarizerScreenState();
}

class _AiPdfSummarizerScreenState extends State<AiPdfSummarizerScreen> {
  DocumentModel? _selectedDocument;
  Uint8List? _fileBytes;
  String? _fileName;
  int _fileSizeBytes = 0;
  int? _pageCount;
  String? _pdfPassword;

  ExtractionStatus _extractionStatus = ExtractionStatus.idle;
  SmartExtractionResult? _cachedExtraction;
  PdfFailureDiagnosis? _failureDiagnosis;

  SummaryLength _selectedLength = SummaryLength.detailed;
  SummaryType _selectedType = SummaryType.executive;
  String _selectedLanguage = 'English';
  bool _includeKeyDefinitions = true;
  bool _includeImportantQuestions = true;
  final TextEditingController _customInstructionController =
      TextEditingController();

  bool _isCancelled = false;

  static const List<String> _languages = [
    'English',
    'Tamil',
    'Hindi',
    'Telugu',
    'Malayalam',
    'Kannada',
    'Bengali',
    'Marathi',
    'Spanish',
    'French',
    'German',
    'Arabic',
    'Chinese',
    'Japanese',
  ];

  static const List<String> _customPromptPresets = [
    'Explain this document in simple English.',
    'Extract all important definitions.',
    'Prepare exam notes.',
    'Explain each chapter.',
    'Extract important formulas.',
  ];

  @override
  void initState() {
    super.initState();
    if (widget.initialDocument != null) {
      _loadInitialDocument(widget.initialDocument!);
    }
  }

  @override
  void dispose() {
    _customInstructionController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialDocument(DocumentModel doc) async {
    setState(() {
      _selectedDocument = doc;
      _fileName = doc.fileName.isNotEmpty ? doc.fileName : doc.title;
      _fileSizeBytes = doc.fileSizeBytes;
      _extractionStatus = ExtractionStatus.ready;
      _cachedExtraction = null;
      _failureDiagnosis = null;
      _pdfPassword = null;
    });

    if (doc.storagePath != null) {
      final f = File(doc.storagePath!);
      if (await f.exists()) {
        final bytes = await f.readAsBytes();
        final pages = await PdfSmartExtractionService.inspectPageCount(bytes);
        if (!mounted) return;
        setState(() {
          _fileBytes = bytes;
          _pageCount = pages;
        });
      }
    }
  }

  Future<void> _pickFile() async {
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (picked.isEmpty) return;

      final pf = picked.first;
      if (pf.path == null) return;
      final file = File(pf.path!);
      final bytes = await file.readAsBytes();
      final size = await file.length();

      final pageCount = await PdfSmartExtractionService.inspectPageCount(bytes);
      if (!mounted) return;

      setState(() {
        _selectedDocument = null;
        _fileBytes = bytes;
        _fileName = pf.name;
        _fileSizeBytes = size;
        _pageCount = pageCount;
        _pdfPassword = null;
        _cachedExtraction = null;
        _failureDiagnosis = null;
        _extractionStatus = ExtractionStatus.ready;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _extractionStatus = ExtractionStatus.failed;
        _failureDiagnosis = PdfFailureDiagnosis(
          category: PdfFailureCategory.corruptedPdf,
          whatHappened: 'Failed to select PDF file.',
          whyItHappened: e.toString(),
          recommendedAction: 'Please try selecting a readable PDF file.',
        );
      });
    }
  }

  Future<String?> _promptPasswordDialog() async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Password-Protected PDF'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Enter the PDF password to extract text for summarization:',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'PDF Password',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            child: const Text('Unlock & Extract'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _generateSummary({bool forceReextract = false}) async {
    if (_fileBytes == null && _selectedDocument == null) {
      setState(() {
        _failureDiagnosis = const PdfFailureDiagnosis(
          category: PdfFailureCategory.emptyPdf,
          whatHappened: 'No PDF document selected.',
          whyItHappened: 'You must pick a PDF before generating a summary.',
          recommendedAction: 'Tap "Choose PDF" to select a document.',
        );
      });
      return;
    }

    _isCancelled = false;
    final stageNotifier = ValueNotifier<SummarizerStage>(
      SummarizerStage.validatingPdf,
    );
    final progressNotifier = ValueNotifier<double>(0.05);
    final processedNotifier = ValueNotifier<int>(0);
    final totalNotifier = ValueNotifier<int>(_pageCount ?? 0);

    var processingDialogOpen = true;
    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => ValueListenableBuilder<SummarizerStage>(
              valueListenable: stageNotifier,
              builder: (_, stage, _) => ValueListenableBuilder<double>(
                valueListenable: progressNotifier,
                builder: (_, prog, _) => ValueListenableBuilder<int>(
                  valueListenable: processedNotifier,
                  builder: (_, donePages, _) => ValueListenableBuilder<int>(
                    valueListenable: totalNotifier,
                    builder: (_, totalPages, _) => AiPdfProcessingScreen(
                      fileName: _fileName ?? 'document.pdf',
                      currentStage: stage,
                      progress: prog,
                      processedPages: donePages,
                      totalPages: totalPages,
                      onCancel: () {
                        _isCancelled = true;
                        if (processingDialogOpen && mounted) {
                          processingDialogOpen = false;
                          Navigator.of(context).pop();
                        }
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        )
        .then((_) {
          processingDialogOpen = false;
        });

    void closeProcessingScreen() {
      if (processingDialogOpen && mounted) {
        processingDialogOpen = false;
        Navigator.of(context).pop();
      }
    }

    try {
      SmartExtractionResult? extraction =
          forceReextract ? null : _cachedExtraction;

      if (extraction == null && _fileBytes != null) {
        if (mounted) {
          setState(() {
            _extractionStatus = ExtractionStatus.extracting;
            _failureDiagnosis = null;
          });
        }

        extraction = await PdfSmartExtractionService.extract(
          pdfBytes: _fileBytes!,
          fileName: _fileName ?? 'document.pdf',
          password: _pdfPassword,
          isCancelled: () => _isCancelled,
          onProgress: (stage, progress, done, total) {
            stageNotifier.value = stage;
            progressNotifier.value = progress;
            processedNotifier.value = done;
            totalNotifier.value = total;
            if (mounted) {
              if (stage == SummarizerStage.runningOcr &&
                  _extractionStatus != ExtractionStatus.ocrProcessing) {
                setState(() {
                  _extractionStatus = ExtractionStatus.ocrProcessing;
                });
              }
            }
          },
        );

        _cachedExtraction = extraction;
        if (mounted) {
          setState(() {
            _pageCount = extraction!.quality.totalPages;
            _extractionStatus = extraction.quality.isPartial
                ? ExtractionStatus.partial
                : ExtractionStatus.completed;
          });
        }
      }

      if (_isCancelled) return;

      stageNotifier.value = SummarizerStage.preparingChunks;
      progressNotifier.value = 0.74;

      if (_isCancelled) return;
      stageNotifier.value = SummarizerStage.generatingAiSummary;
      progressNotifier.value = 0.82;

      final result = await AiIntelligenceApiService.summarizeSmart(
        pages: extraction?.pages,
        fileBytes: extraction == null ? _fileBytes : null,
        fileName: _fileName,
        documentId: _selectedDocument?.id,
        password: _pdfPassword,
        length: _selectedLength,
        summaryType: _selectedType,
        customInstruction: _selectedType == SummaryType.custom
            ? _customInstructionController.text.trim()
            : null,
        language: _selectedLanguage,
        includeKeyDefinitions: _includeKeyDefinitions,
        includeImportantQuestions: _includeImportantQuestions,
      );

      if (_isCancelled) return;
      stageNotifier.value = SummarizerStage.preparingFinalResults;
      progressNotifier.value = 1.0;

      closeProcessingScreen();
      if (!mounted) return;

      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => AiSummaryResultsScreen(
            result: result,
            extractedPages: extraction?.pages ?? const [],
            onRegenerate: () => _generateSummary(forceReextract: false),
          ),
        ),
      );
    } on SmartExtractionCancelled {
      closeProcessingScreen();
      if (mounted) {
        setState(() {
          _extractionStatus = _cachedExtraction != null
              ? ExtractionStatus.completed
              : ExtractionStatus.ready;
        });
      }
    } on SmartExtractionException catch (e) {
      closeProcessingScreen();
      if (!mounted) return;

      if (e.diagnosis.category == PdfFailureCategory.passwordProtected) {
        final entered = await _promptPasswordDialog();
        if (entered != null && entered.isNotEmpty && mounted) {
          _pdfPassword = entered;
          await _generateSummary(forceReextract: true);
          return;
        }
      }

      setState(() {
        _extractionStatus = ExtractionStatus.failed;
        _failureDiagnosis = e.diagnosis;
      });
    } on AiSummarizerApiException catch (e) {
      closeProcessingScreen();
      if (!mounted) return;
      setState(() {
        _failureDiagnosis = e.diagnosis;
      });
    } catch (e) {
      closeProcessingScreen();
      if (!mounted) return;
      setState(() {
        _failureDiagnosis = PdfFailureDiagnosis(
          category: PdfFailureCategory.aiProviderError,
          whatHappened: 'Summarization failed unexpectedly.',
          whyItHappened: e.toString().replaceFirst('Exception: ', ''),
          ocrAttempted: (_cachedExtraction?.quality.ocrProcessedPages ?? 0) > 0,
          recommendedAction: 'Tap Retry to try again safely.',
        );
      });
    } finally {
      stageNotifier.dispose();
      progressNotifier.dispose();
      processedNotifier.dispose();
      totalNotifier.dispose();
    }
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 KB';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  String _extractionStatusLabel() {
    switch (_extractionStatus) {
      case ExtractionStatus.idle:
        return 'No file selected';
      case ExtractionStatus.ready:
        return 'Ready for extraction';
      case ExtractionStatus.extracting:
        return 'Extracting text';
      case ExtractionStatus.ocrProcessing:
        return 'OCR processing';
      case ExtractionStatus.completed:
        return 'Extraction completed';
      case ExtractionStatus.partial:
        return 'Partial extraction';
      case ExtractionStatus.failed:
        return 'Extraction failed';
    }
  }

  Color _extractionStatusColor() {
    switch (_extractionStatus) {
      case ExtractionStatus.completed:
        return AppColors.success;
      case ExtractionStatus.partial:
        return Colors.orange;
      case ExtractionStatus.failed:
        return AppColors.error;
      case ExtractionStatus.extracting:
      case ExtractionStatus.ocrProcessing:
      case ExtractionStatus.ready:
        return AppColors.primary;
      case ExtractionStatus.idle:
        return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(
        title: const Text(
          'AI PDF Summarizer',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        backgroundColor: AppColors.surfaceColor(context),
        foregroundColor: AppColors.textColor(context),
        elevation: 0.5,
        actions: [
          IconButton(
            icon: const Icon(Icons.history_rounded, color: AppColors.primary),
            tooltip: 'Summary History',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const AiDocumentHistoryScreen(
                    initialFilter: 'SUMMARIZATION',
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildFileCard(),
            const SizedBox(height: 16),
            _buildOptionsCard(),
            if (_failureDiagnosis != null) ...[
              const SizedBox(height: 16),
              _buildFailureDiagnosisCard(_failureDiagnosis!),
            ],
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: () => _generateSummary(),
              icon: const Icon(Icons.auto_awesome_rounded),
              label: const Text(
                'Generate AI Summary',
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                elevation: 1,
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildFileCard() {
    final hasFile = _fileName != null;
    final statusColor = _extractionStatusColor();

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
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.picture_as_pdf_rounded,
                  color: AppColors.primary,
                  size: 28,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasFile ? _fileName! : 'Select a PDF document',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textColor(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    if (hasFile)
                      Text(
                        '${_formatBytes(_fileSizeBytes)}${_pageCount != null ? ' • $_pageCount page(s)' : ''}',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textSecondaryColor(context),
                        ),
                      )
                    else
                      Text(
                        'Supports text, scanned, mixed, and multi-page PDFs',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textSecondaryColor(context),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _extractionStatusLabel(),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: statusColor,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _pickFile,
                icon: const Icon(Icons.folder_open_rounded, size: 18),
                label: Text(hasFile ? 'Change File' : 'Choose PDF'),
                style: TextButton.styleFrom(foregroundColor: AppColors.primary),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildOptionsCard() {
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
          Text(
            'Summary Length',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: SummaryLength.values.map((len) {
              final selected = _selectedLength == len;
              return ChoiceChip(
                label: Text(len.label),
                selected: selected,
                selectedColor: AppColors.primary.withValues(alpha: 0.18),
                labelStyle: TextStyle(
                  color: selected
                      ? AppColors.primary
                      : AppColors.textColor(context),
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
                onSelected: (_) => setState(() => _selectedLength = len),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          Text(
            'Summary Type',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: SummaryType.values.map((type) {
              final selected = _selectedType == type;
              return ChoiceChip(
                label: Text(type.label),
                selected: selected,
                selectedColor: AppColors.primary.withValues(alpha: 0.18),
                labelStyle: TextStyle(
                  color: selected
                      ? AppColors.primary
                      : AppColors.textColor(context),
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
                onSelected: (_) => setState(() => _selectedType = type),
              );
            }).toList(),
          ),
          if (_selectedType == SummaryType.custom) ...[
            const SizedBox(height: 14),
            TextField(
              controller: _customInstructionController,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: 'Custom Instruction',
                hintText: 'e.g., Explain this document in simple English.',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _customPromptPresets
                  .map(
                    (preset) => ActionChip(
                      label: Text(
                        preset,
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      onPressed: () {
                        _customInstructionController.text = preset;
                      },
                    ),
                  )
                  .toList(),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Output Language',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textColor(context),
                  ),
                ),
              ),
              DropdownButton<String>(
                value: _selectedLanguage,
                underline: const SizedBox.shrink(),
                items: _languages
                    .map((l) => DropdownMenuItem(value: l, child: Text(l)))
                    .toList(),
                onChanged: (val) {
                  if (val != null) setState(() => _selectedLanguage = val);
                },
              ),
            ],
          ),
          const Divider(height: 20),
          Material(
            color: Colors.transparent,
            child: Column(
              children: [
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'Include key definitions',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textColor(context),
                    ),
                  ),
                  activeTrackColor: AppColors.primary,
                  value: _includeKeyDefinitions,
                  onChanged: (v) => setState(() => _includeKeyDefinitions = v),
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'Include important questions',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textColor(context),
                    ),
                  ),
                  activeTrackColor: AppColors.primary,
                  value: _includeImportantQuestions,
                  onChanged: (v) =>
                      setState(() => _includeImportantQuestions = v),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFailureDiagnosisCard(PdfFailureDiagnosis d) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.error_outline_rounded, color: AppColors.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  d.whatHappened,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.error,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Why: ${d.whyItHappened}',
            style: TextStyle(
              fontSize: 13,
              color: AppColors.textColor(context),
            ),
          ),
          if (d.affectedPages.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Affected pages: ${d.affectedPages.join(', ')}',
              style: TextStyle(
                fontSize: 12.5,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            'Recovery attempted: ${d.ocrAttempted ? 'OCR fallback was attempted' : 'Standard text extraction'}',
            style: TextStyle(
              fontSize: 12.5,
              color: AppColors.textSecondaryColor(context),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Next step: ${d.recommendedAction}',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              onPressed: () => _generateSummary(forceReextract: false),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Retry'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primary,
                side: const BorderSide(color: AppColors.primary),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
