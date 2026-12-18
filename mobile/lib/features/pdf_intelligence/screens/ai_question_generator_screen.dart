import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../../pdf_tools/widgets/local_vault_pdf_picker_modal.dart';
import '../../pdf_tools/widgets/pdf_source_selection_sheet.dart';
import '../../pdf_tools/widgets/pdf_success_result_sheet.dart';
import '../models/ai_question_model.dart';
import '../models/ai_summary_model.dart';
import '../services/ai_question_service.dart';
import '../services/pdf_smart_extraction_service.dart';

class AiQuestionGeneratorScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const AiQuestionGeneratorScreen({
    super.key,
    this.initialFile,
    this.initialFileName,
  });

  @override
  State<AiQuestionGeneratorScreen> createState() =>
      _AiQuestionGeneratorScreenState();
}

class _AiQuestionGeneratorScreenState extends State<AiQuestionGeneratorScreen> {
  Uint8List? _fileBytes;
  String? _fileName;
  int _fileSizeBytes = 0;
  int _pageCount = 0;
  String _extractionStatus = 'No document selected';
  List<ExtractedPdfPage>? _cachedPages;

  // Generation Settings
  int _questionCount = 5;
  QuestionDifficulty _difficulty = QuestionDifficulty.medium;
  String _language = 'English';
  final Set<QuestionType> _selectedTypes = {
    QuestionType.multipleChoice,
    QuestionType.trueFalse,
    QuestionType.shortAnswer,
  };
  final TextEditingController _topicController = TextEditingController();
  final TextEditingController _pageRangeController = TextEditingController();

  static const List<QuestionType> _primaryTypes = [
    QuestionType.multipleChoice,
    QuestionType.trueFalse,
    QuestionType.fillInTheBlanks,
    QuestionType.shortAnswer,
    QuestionType.longAnswer,
    QuestionType.matchTheFollowing,
    QuestionType.assertionReason,
    QuestionType.numerical,
    QuestionType.conceptual,
  ];

  static const List<String> _languages = [
    'English',
    'Tamil',
    'Hindi',
    'Telugu',
    'Malayalam',
    'Kannada',
    'Spanish',
    'French',
    'German',
  ];

  // Results & Interaction State
  bool _isGenerating = false;
  String _statusLabel = '';
  String? _errorMessage;
  QuestionSetResult? _result;
  List<GeneratedQuestion> _questions = [];
  final Set<String> _revealedIds = {};

  // Practice Mode State
  bool _practiceMode = false;
  int _practiceIndex = 0;
  final Map<String, String> _practiceAnswers = {};
  final Set<String> _practiceSubmitted = {};
  final TextEditingController _practiceTextController = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      _loadFile(widget.initialFile!, widget.initialFileName ?? 'document.pdf');
    }
  }

  @override
  void dispose() {
    _topicController.dispose();
    _pageRangeController.dispose();
    _practiceTextController.dispose();
    super.dispose();
  }

  Future<void> _loadFile(File file, String name) async {
    try {
      final bytes = await file.readAsBytes();
      final count = await PdfSmartExtractionService.inspectPageCount(bytes);
      if (!mounted) return;
      setState(() {
        _fileBytes = bytes;
        _fileName = name;
        _fileSizeBytes = bytes.length;
        _pageCount = count ?? 0;
        _cachedPages = null;
        _extractionStatus = count != null
            ? 'Ready for extraction'
            : 'Inspection required';
        _result = null;
        _questions = [];
        _errorMessage = null;
        _practiceMode = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _extractionStatus = 'Failed to read PDF';
        _errorMessage = 'Failed to read PDF: $e';
      });
    }
  }

  Future<void> _pickPdfSource() async {
    final choice = await PdfSourceSelectionSheet.show(context);
    if (choice == null || !mounted) return;

    if (choice == PdfSourceChoice.localVault) {
      final docs = await LocalVaultPdfPickerModal.show(context);
      if (docs != null && docs.isNotEmpty && docs.first.storagePath != null) {
        final file = File(docs.first.storagePath!);
        if (await file.exists()) {
          await _loadFile(file, docs.first.fileName);
        }
      }
    } else if (choice == PdfSourceChoice.deviceStorage) {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (picked.isNotEmpty && picked.first.path != null) {
        await _loadFile(File(picked.first.path!), picked.first.name);
      }
    }
  }

  Future<void> _generateAll({bool preserveEdited = false}) async {
    if (_fileBytes == null || _fileName == null) {
      setState(() => _errorMessage = 'Please select a PDF document first.');
      return;
    }
    if (_selectedTypes.isEmpty) {
      setState(() => _errorMessage = 'Select at least one question type.');
      return;
    }

    final editedQuestions = preserveEdited
        ? _questions.where((q) => q.userEdited).toList()
        : <GeneratedQuestion>[];

    setState(() {
      _isGenerating = true;
      _errorMessage = null;
      _statusLabel = 'Extracting & cleaning PDF content...';
      _practiceMode = false;
    });

    try {
      if (_cachedPages == null) {
        final extracted = await PdfSmartExtractionService.extract(
          pdfBytes: _fileBytes!,
          fileName: _fileName!,
        );
        _cachedPages = extracted.pages;
        if (mounted) {
          setState(() {
            _pageCount = extracted.quality.totalPages;
            _extractionStatus = extracted.quality.ocrProcessedPages > 0
                ? 'Extracted (${extracted.quality.ocrProcessedPages} OCR)'
                : 'Extraction completed';
          });
        }
      }

      final needed = max(1, _questionCount - editedQuestions.length);
      final res = await AiQuestionService.generateQuestions(
        fileName: _fileName,
        preExtractedPages: _cachedPages,
        questionTypes: _selectedTypes.toList(),
        difficulty: _difficulty,
        count: needed,
        language: _language,
        topic: _topicController.text.trim(),
        pageRange: _pageRangeController.text.trim(),
        onStatus: (s) {
          if (mounted) setState(() => _statusLabel = s);
        },
      );

      if (!mounted) return;
      setState(() {
        _result = res;
        _questions = [...editedQuestions, ...res.questions];
        _revealedIds.clear();
        _isGenerating = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isGenerating = false;
        _extractionStatus = 'Extraction/Generation issue';
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _regenerateSingle(int index) async {
    if (_cachedPages == null || _fileName == null) return;
    final current = _questions[index];
    setState(() => _isGenerating = true);
    try {
      final res = await AiQuestionService.generateQuestions(
        fileName: _fileName,
        preExtractedPages: _cachedPages,
        questionTypes: [current.type],
        difficulty: current.difficulty,
        count: 1,
        language: _language,
        topic: _topicController.text.trim(),
        pageRange: _pageRangeController.text.trim(),
      );
      if (!mounted) return;
      if (res.questions.isNotEmpty) {
        setState(() {
          _questions[index] = res.questions.first;
        });
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Regenerate failed: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _isGenerating = false);
    }
  }

  Future<void> _editQuestion(int index) async {
    final q = _questions[index];
    final qCtrl = TextEditingController(text: q.question);
    final ansCtrl = TextEditingController(text: q.correctAnswer);
    final expCtrl = TextEditingController(text: q.explanation);

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit Question ${index + 1}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: qCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Question',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ansCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Correct Answer',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: expCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Explanation',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (saved == true && mounted) {
      setState(() {
        _questions[index] = q.copyWith(
          question: qCtrl.text.trim(),
          correctAnswer: ansCtrl.text.trim(),
          explanation: expCtrl.text.trim(),
          userEdited: true,
        );
      });
    }
    qCtrl.dispose();
    ansCtrl.dispose();
    expCtrl.dispose();
  }

  void _showSourceSheet(GeneratedQuestion q) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.menu_book_rounded, color: AppColors.primary),
                const SizedBox(width: 8),
                Text(
                  'Source Evidence — Page ${q.pageReference}',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.25),
                ),
              ),
              child: SelectableText(
                q.groundedSnippet.isNotEmpty
                    ? q.groundedSnippet
                    : 'No snippet recorded.',
                style: const TextStyle(fontSize: 13.5, height: 1.45),
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Future<void> _exportDialog({required String format}) async {
    final selected = _questions.where((q) => q.selectedForExport).toList();
    if (selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select at least one question to export.')),
      );
      return;
    }

    final variant = await showModalBottomSheet<QuestionExportVariant>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Export $format (${selected.length} questions)',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
            ),
            ...QuestionExportVariant.values.map(
              (v) => ListTile(
                leading: const Icon(
                  Icons.description_outlined,
                  color: AppColors.primary,
                ),
                title: Text(v.label),
                onTap: () => Navigator.of(ctx).pop(v),
              ),
            ),
          ],
        ),
      ),
    );

    if (variant == null || !mounted) return;

    try {
      final bytes = await AiQuestionService.exportQuestionsBytes(
        documentTitle: _fileName ?? 'Questions',
        questions: selected,
        format: format,
        variant: variant,
      );
      final ext = format == 'DOCX' ? 'docx' : 'pdf';
      final safeBase = (_fileName ?? 'questions')
          .replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '')
          .replaceAll(RegExp(r'[^a-zA-Z0-9._-]+'), '_');
      final outName =
          '${safeBase}_${variant.apiValue.toLowerCase()}_${DateTime.now().millisecondsSinceEpoch}.$ext';

      final writeRes = await LocalStorageService.writeBytesToManagedVault(
        targetFileName: outName,
        bytes: bytes,
      );
      if (!mounted) return;

      final docModel = DocumentModel(
        id: 'qgen_${DateTime.now().millisecondsSinceEpoch}',
        title: outName,
        fileName: writeRes.fileName,
        mimeType: format == 'DOCX'
            ? 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
            : 'application/pdf',
        fileSizeBytes: writeRes.fileSizeBytes,
        storagePath: writeRes.file.path,
        checksumSha256: writeRes.checksumSha256,
        syncStatus: SyncStatus.localOnly,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      await context.read<DocumentProvider>().addDocument(docModel);
      if (!mounted) return;

      if (format == 'PDF') {
        PdfSuccessResultSheet.show(
          context,
          document: docModel,
          pageCount: 1,
          toolTitle: 'AI Question Generator',
          originalFileName: _fileName,
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Saved DOCX: ${docModel.fileName}'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Export failed: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  void _shareQuestions() {
    if (_questions.isEmpty) return;
    final selected = _questions.where((q) => q.selectedForExport).toList();
    final items = selected.isEmpty ? _questions : selected;
    final text = AiQuestionService.exportToTxt(
      QuestionSetResult(
        documentTitle: _fileName ?? 'Questions',
        totalPages: _pageCount,
        questions: items,
        durationMs: _result?.durationMs ?? 0,
        jobId: _result?.jobId ?? '',
        generatedAt: DateTime.now(),
      ),
    );
    SharePlus.instance.share(
      ShareParams(
        text: text,
        subject: '${_fileName ?? 'Document'} — AI Questions',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'AI Question Generator',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
            ),
            if (_fileName != null)
              Text(
                '$_fileName • $_pageCount p.',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondaryColor(context),
                ),
              ),
          ],
        ),
        backgroundColor: AppColors.surfaceColor(context),
        foregroundColor: AppColors.textColor(context),
        elevation: 0.5,
        actions: [
          if (_questions.isNotEmpty) ...[
            PopupMenuButton<String>(
              icon: const Icon(Icons.download_rounded, color: AppColors.primary),
              tooltip: 'Export Questions',
              onSelected: (fmt) => _exportDialog(format: fmt),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'PDF', child: Text('Export as PDF')),
                PopupMenuItem(value: 'DOCX', child: Text('Export as DOCX')),
              ],
            ),
            IconButton(
              icon: const Icon(Icons.share_rounded, color: AppColors.primary),
              tooltip: 'Share Questions',
              onPressed: _shareQuestions,
            ),
          ],
        ],
      ),
      body: _practiceMode && _questions.isNotEmpty
          ? _buildPracticeModeView()
          : _buildMainView(),
    );
  }

  Widget _buildMainView() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildDocumentInfoCard(),
          const SizedBox(height: 14),
          _buildSettingsCard(),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _isGenerating ? null : () => _generateAll(),
            icon: const Icon(Icons.auto_awesome_rounded),
            label: Text(
              _isGenerating ? _statusLabel : 'Generate Verified Questions',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          if (_isGenerating) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(color: AppColors.primary),
          ],
          if (_errorMessage != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.error.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.error.withValues(alpha: 0.4),
                ),
              ),
              child: Text(
                _errorMessage!,
                style: const TextStyle(color: AppColors.error, fontSize: 13),
              ),
            ),
          ],
          if (_questions.isNotEmpty) ...[
            const SizedBox(height: 18),
            _buildResultsToolbar(),
            const SizedBox(height: 10),
            ...List.generate(
              _questions.length,
              (i) => _buildQuestionCard(i, _questions[i]),
            ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildDocumentInfoCard() {
    final sizeLabel = _fileSizeBytes > 0
        ? '${(_fileSizeBytes / 1024).toStringAsFixed(1)} KB'
        : '—';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.picture_as_pdf_rounded,
              color: AppColors.primary,
              size: 26,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _fileName ?? 'Select a PDF document',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                    color: AppColors.textColor(context),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '$sizeLabel • $_pageCount page(s) • $_extractionStatus',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: _pickPdfSource,
            child: Text(_fileName == null ? 'Choose' : 'Change'),
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsCard() {
    return Container(
      padding: const EdgeInsets.all(14),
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
              Expanded(
                child: DropdownButtonFormField<int>(
                  initialValue: _questionCount,
                  decoration: const InputDecoration(
                    labelText: 'Questions',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: [3, 5, 8, 10, 15, 20]
                      .map((c) => DropdownMenuItem(value: c, child: Text('$c')))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _questionCount = v);
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<QuestionDifficulty>(
                  initialValue: _difficulty,
                  decoration: const InputDecoration(
                    labelText: 'Difficulty',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: QuestionDifficulty.values
                      .map(
                        (d) => DropdownMenuItem(
                          value: d,
                          child: Text(d.displayName),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _difficulty = v);
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _language,
                  decoration: const InputDecoration(
                    labelText: 'Language',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: _languages
                      .map((l) => DropdownMenuItem(value: l, child: Text(l)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _language = v);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _topicController,
                  decoration: const InputDecoration(
                    labelText: 'Topic / Chapter (optional)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 120,
                child: TextField(
                  controller: _pageRangeController,
                  decoration: const InputDecoration(
                    labelText: 'Pages (e.g. 1-4)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Question Types',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _primaryTypes.map((type) {
              final selected = _selectedTypes.contains(type);
              return FilterChip(
                label: Text(
                  type.displayName,
                  style: const TextStyle(fontSize: 11.5),
                ),
                selected: selected,
                selectedColor: AppColors.primary.withValues(alpha: 0.18),
                onSelected: (v) {
                  setState(() {
                    if (v) {
                      _selectedTypes.add(type);
                    } else if (_selectedTypes.length > 1) {
                      _selectedTypes.remove(type);
                    }
                  });
                },
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildResultsToolbar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ElevatedButton.icon(
            onPressed: () {
              setState(() {
                _practiceMode = true;
                _practiceIndex = 0;
                _practiceAnswers.clear();
                _practiceSubmitted.clear();
                _practiceTextController.clear();
              });
            },
            icon: const Icon(Icons.quiz_rounded, size: 18),
            label: const Text('Practice Mode'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
          ),
          Wrap(
            spacing: 4,
            children: [
              IconButton(
                tooltip: 'Shuffle Questions',
                icon: const Icon(Icons.shuffle_rounded, color: AppColors.primary),
                onPressed: () => setState(() => _questions.shuffle()),
              ),
              IconButton(
                tooltip: 'Shuffle MCQ Options',
                icon: const Icon(
                  Icons.swap_vert_rounded,
                  color: AppColors.primary,
                ),
                onPressed: () {
                  setState(() {
                    for (int i = 0; i < _questions.length; i++) {
                      if (_questions[i].type == QuestionType.multipleChoice &&
                          _questions[i].options.length > 1) {
                        final shuffled = List<String>.from(
                          _questions[i].options,
                        )..shuffle();
                        _questions[i] = _questions[i].copyWith(
                          options: shuffled,
                        );
                      }
                    }
                  });
                },
              ),
              IconButton(
                tooltip: 'Regenerate All (Keep Edited)',
                icon: const Icon(Icons.refresh_rounded, color: AppColors.primary),
                onPressed: () => _generateAll(preserveEdited: true),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildQuestionCard(int index, GeneratedQuestion q) {
    final revealed = _revealedIds.contains(q.id);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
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
              Checkbox(
                value: q.selectedForExport,
                activeColor: AppColors.primary,
                onChanged: (v) {
                  setState(() {
                    _questions[index] = q.copyWith(
                      selectedForExport: v ?? true,
                    );
                  });
                },
              ),
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _Badge(text: 'Q${index + 1}', color: AppColors.primary),
                    _Badge(text: q.type.displayName, color: Colors.teal),
                    _Badge(
                      text: q.difficulty.displayName,
                      color: Colors.deepOrange,
                    ),
                    _Badge(
                      text: 'Page ${q.pageReference}',
                      color: Colors.blueGrey,
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.edit_outlined, size: 19),
                tooltip: 'Edit',
                onPressed: () => _editQuestion(index),
              ),
              IconButton(
                icon: const Icon(Icons.refresh_rounded, size: 19),
                tooltip: 'Regenerate',
                onPressed: () => _regenerateSingle(index),
              ),
              IconButton(
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  size: 19,
                  color: AppColors.error,
                ),
                tooltip: 'Delete',
                onPressed: () => setState(() => _questions.removeAt(index)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SelectableText(
            q.question,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              height: 1.4,
              color: AppColors.textColor(context),
            ),
          ),
          if (q.options.isNotEmpty) ...[
            const SizedBox(height: 10),
            ...List.generate(q.options.length, (oi) {
              final opt = q.options[oi];
              final isCorrect =
                  revealed &&
                  opt.trim().toLowerCase() ==
                      q.correctAnswer.trim().toLowerCase();
              return Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: isCorrect
                      ? AppColors.success.withValues(alpha: 0.14)
                      : AppColors.backgroundColor(context),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isCorrect
                        ? AppColors.success
                        : AppColors.borderColor(context),
                  ),
                ),
                child: Text(
                  '${String.fromCharCode(65 + oi)}. $opt',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: isCorrect ? FontWeight.w700 : FontWeight.w400,
                    color: AppColors.textColor(context),
                  ),
                ),
              );
            }),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              TextButton.icon(
                onPressed: () {
                  setState(() {
                    if (revealed) {
                      _revealedIds.remove(q.id);
                    } else {
                      _revealedIds.add(q.id);
                    }
                  });
                },
                icon: Icon(
                  revealed
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 18,
                ),
                label: Text(revealed ? 'Hide Answer' : 'Reveal Answer'),
              ),
              const SizedBox(width: 8),
              TextButton.icon(
                onPressed: () => _showSourceSheet(q),
                icon: const Icon(Icons.menu_book_outlined, size: 18),
                label: const Text('View Source'),
              ),
            ],
          ),
          if (revealed) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Answer: ${q.correctAnswer}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                      fontSize: 13.5,
                    ),
                  ),
                  if (q.explanation.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      q.explanation,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        color: AppColors.textColor(context),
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

  Widget _buildPracticeModeView() {
    final total = _questions.length;
    final allSubmitted = _practiceSubmitted.length == total;

    if (allSubmitted && _practiceIndex >= total) {
      int score = 0;
      for (final q in _questions) {
        final ans = (_practiceAnswers[q.id] ?? '').trim().toLowerCase();
        if (ans == q.correctAnswer.trim().toLowerCase()) score++;
      }
      return SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  const Icon(
                    Icons.emoji_events_rounded,
                    color: AppColors.primary,
                    size: 42,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Score: $score / $total',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            ...List.generate(_questions.length, (i) {
              final q = _questions[i];
              final userAns = _practiceAnswers[q.id] ?? '';
              final correct =
                  userAns.trim().toLowerCase() ==
                  q.correctAnswer.trim().toLowerCase();
              return ListTile(
                leading: Icon(
                  correct ? Icons.check_circle : Icons.cancel,
                  color: correct ? AppColors.success : AppColors.error,
                ),
                title: Text('Q${i + 1}: ${q.question}'),
                subtitle: Text(
                  'Your answer: $userAns\nCorrect: ${q.correctAnswer}',
                ),
              );
            }),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => setState(() => _practiceMode = false),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
              child: const Text('Exit Practice Mode'),
            ),
          ],
        ),
      );
    }

    final q = _questions[_practiceIndex];
    final submitted = _practiceSubmitted.contains(q.id);
    final selected = _practiceAnswers[q.id];
    final isCorrect =
        submitted &&
        (selected ?? '').trim().toLowerCase() ==
            q.correctAnswer.trim().toLowerCase();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Practice ${_practiceIndex + 1} / $total',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
              TextButton(
                onPressed: () => setState(() => _practiceMode = false),
                child: const Text('Exit Practice'),
              ),
            ],
          ),
          LinearProgressIndicator(
            value: (_practiceIndex + 1) / total,
            color: AppColors.primary,
          ),
          const SizedBox(height: 16),
          Text(
            q.question,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 14),
          if (q.options.isNotEmpty)
            ...q.options.map((opt) {
              final isPicked = selected == opt;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                child: OutlinedButton(
                  onPressed: submitted
                      ? null
                      : () => setState(() => _practiceAnswers[q.id] = opt),
                  style: OutlinedButton.styleFrom(
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.all(14),
                    backgroundColor: isPicked
                        ? AppColors.primary.withValues(alpha: 0.14)
                        : null,
                    side: BorderSide(
                      color: isPicked
                          ? AppColors.primary
                          : AppColors.borderColor(context),
                    ),
                  ),
                  child: Text(opt),
                ),
              );
            })
          else
            TextField(
              controller: _practiceTextController,
              enabled: !submitted,
              onChanged: (v) => _practiceAnswers[q.id] = v,
              maxLines: 3,
              decoration: const InputDecoration(
                hintText: 'Type your answer...',
                border: OutlineInputBorder(),
              ),
            ),
          const SizedBox(height: 14),
          if (!submitted)
            ElevatedButton(
              onPressed: (selected ?? '').trim().isEmpty
                  ? null
                  : () => setState(() => _practiceSubmitted.add(q.id)),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
              child: const Text('Submit Answer'),
            )
          else ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: (isCorrect ? AppColors.success : AppColors.error)
                    .withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isCorrect
                        ? 'Correct!'
                        : 'Incorrect — Correct Answer: ${q.correctAnswer}',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: isCorrect ? AppColors.success : AppColors.error,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(q.explanation),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              OutlinedButton(
                onPressed: _practiceIndex > 0
                    ? () => setState(() {
                        _practiceIndex--;
                        _practiceTextController.text =
                            _practiceAnswers[_questions[_practiceIndex].id] ??
                            '';
                      })
                    : null,
                child: const Text('Previous'),
              ),
              ElevatedButton(
                onPressed: () {
                  setState(() {
                    if (_practiceIndex + 1 < total) {
                      _practiceIndex++;
                      _practiceTextController.text =
                          _practiceAnswers[_questions[_practiceIndex].id] ?? '';
                    } else if (_practiceSubmitted.length == total) {
                      _practiceIndex = total; // Trigger score summary
                    }
                  });
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                ),
                child: Text(
                  _practiceIndex + 1 < total ? 'Next' : 'Finish Review',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String text;
  final Color color;
  const _Badge({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
