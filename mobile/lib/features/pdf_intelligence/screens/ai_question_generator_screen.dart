import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../../pdf_tools/services/local_pdf_service.dart';
import '../../pdf_tools/widgets/document_picker_hero_card.dart';
import '../../pdf_tools/widgets/local_vault_pdf_picker_modal.dart';
import '../../pdf_tools/widgets/pdf_source_selection_sheet.dart';
import '../../pdf_tools/widgets/pdf_success_result_sheet.dart';
import '../../pdf_tools/widgets/tool_app_bar.dart';
import '../models/ai_question_model.dart';
import '../services/ai_question_service.dart';

class AiQuestionGeneratorScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const AiQuestionGeneratorScreen({
    super.key,
    this.initialFile,
    this.initialFileName,
  });

  @override
  State<AiQuestionGeneratorScreen> createState() => _AiQuestionGeneratorScreenState();
}

class _AiQuestionGeneratorScreenState extends State<AiQuestionGeneratorScreen> {
  File? _selectedFile;
  Uint8List? _fileBytes;
  String? _fileName;
  int _pageCount = 1;

  // Settings
  int _questionCount = 5;
  QuestionDifficulty _difficulty = QuestionDifficulty.medium;
  final Set<QuestionType> _selectedTypes = {
    QuestionType.multipleChoice,
    QuestionType.trueFalse,
    QuestionType.shortAnswer,
  };
  final TextEditingController _pageRangeController = TextEditingController();

  // Results
  bool _isGenerating = false;
  String? _errorMessage;
  QuestionSetResult? _result;
  final Set<String> _revealedAnswers = {};

  // Quiz Mode State
  bool _isQuizActive = false;
  int _quizCurrentIndex = 0;
  final Map<int, String> _quizUserAnswers = {};

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      _loadFile(widget.initialFile!, widget.initialFileName ?? 'document.pdf');
    }
  }

  @override
  void dispose() {
    _pageRangeController.dispose();
    super.dispose();
  }

  Future<void> _loadFile(File file, String name) async {
    try {
      final bytes = await file.readAsBytes();
      final doc = sf.PdfDocument(inputBytes: bytes);
      final count = doc.pages.count;
      doc.dispose();

      setState(() {
        _selectedFile = file;
        _fileBytes = bytes;
        _fileName = name;
        _pageCount = count;
        _result = null;
        _errorMessage = null;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to read PDF: $e')),
      );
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
      final pickedFiles = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (pickedFiles.isNotEmpty && pickedFiles.first.path != null) {
        final file = File(pickedFiles.first.path!);
        await _loadFile(file, pickedFiles.first.name);
      }
    }
  }

  Future<void> _generateQuestions() async {
    if (_fileBytes == null || _fileName == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a PDF document first.')),
      );
      return;
    }

    if (_selectedTypes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select at least one question type.')),
      );
      return;
    }

    setState(() {
      _isGenerating = true;
      _errorMessage = null;
      _result = null;
      _revealedAnswers.clear();
      _isQuizActive = false;
    });

    try {
      final res = await AiQuestionService.generateQuestions(
        fileBytes: _fileBytes,
        fileName: _fileName,
        questionTypes: _selectedTypes.toList(),
        difficulty: _difficulty,
        count: _questionCount,
        pageRange: _pageRangeController.text.trim().isNotEmpty ? _pageRangeController.text.trim() : null,
      );

      setState(() {
        _result = res;
        _isGenerating = false;
      });
    } catch (e) {
      setState(() {
        _errorMessage = e.toString().replaceAll('Exception:', '').trim();
        _isGenerating = false;
      });
    }
  }

  void _exportPdf() async {
    if (_result == null) return;
    try {
      final bytes = AiQuestionService.exportToPdf(_result!);
      final vaultDir = await LocalPdfService.getLocalVaultDirectory();
      final safeName = 'Questions_${_result!.documentTitle.replaceAll('.pdf', '')}_${DateTime.now().millisecondsSinceEpoch}.pdf';
      final file = File('${vaultDir.path}/$safeName');
      await file.writeAsBytes(bytes, flush: true);

      final doc = DocumentModel(
        id: 'doc_${DateTime.now().millisecondsSinceEpoch}',
        title: 'Questions - ${_result!.documentTitle}',
        fileName: safeName,
        fileExtension: 'pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: bytes.length,
        storagePath: file.path,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      if (mounted) {
        await context.read<DocumentProvider>().addDocument(doc);
        if (!mounted) return;
        PdfSuccessResultSheet.show(
          context,
          document: doc,
          pageCount: 1,
          toolTitle: 'AI Question Generator',
          originalFileName: _result!.documentTitle,
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Export failed: $e')),
      );
    }
  }

  void _exportTxt() async {
    if (_result == null) return;
    try {
      final txt = AiQuestionService.exportToTxt(_result!);
      // ignore: deprecated_member_use
      await Share.share(
        txt,
        subject: 'Questions from ${_result!.documentTitle}',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Export failed: $e')),
      );
    }
  }

  void _startQuizMode() {
    if (_result == null || _result!.questions.isEmpty) return;
    setState(() {
      _isQuizActive = true;
      _quizCurrentIndex = 0;
      _quizUserAnswers.clear();
    });
  }

  void _editQuestion(int index) {
    if (_result == null) return;
    final q = _result!.questions[index];
    final questionCtrl = TextEditingController(text: q.question);
    final answerCtrl = TextEditingController(text: q.correctAnswer);
    final explanationCtrl = TextEditingController(text: q.explanation);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Edit Question ${index + 1}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: questionCtrl,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Question Text', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: answerCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Correct Answer', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: explanationCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Explanation', border: OutlineInputBorder()),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              setState(() {
                q.question = questionCtrl.text.trim();
                q.correctAnswer = answerCtrl.text.trim();
                q.explanation = explanationCtrl.text.trim();
              });
              Navigator.of(ctx).pop();
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
            child: const Text('Save', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _deleteQuestion(int index) {
    if (_result == null) return;
    setState(() {
      _result!.questions.removeAt(index);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: ToolAppBar(
        title: 'AI Question Generator',
        subtitle: 'Content-Grounded Assessment & Quizzes',
        actions: [
          if (_result != null && !_isQuizActive) ...[
            IconButton(
              icon: const Icon(Icons.picture_as_pdf, color: AppColors.primary),
              tooltip: 'Export as PDF',
              onPressed: _exportPdf,
            ),
            IconButton(
              icon: const Icon(Icons.share, color: AppColors.primary),
              tooltip: 'Export as TXT',
              onPressed: _exportTxt,
            ),
          ],
        ],
      ),
      body: _isQuizActive ? _buildQuizView() : _buildGeneratorView(),
    );
  }

  Widget _buildGeneratorView() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Step 1: Document Picker
          DocumentPickerHeroCard(
            title: _fileName ?? 'Select PDF Document',
            subtitle: _selectedFile != null
                ? '$_pageCount page(s) ready for grounded AI analysis'
                : 'Upload syllabus, chapter, notes or legal file',
            icon: Icons.auto_stories,
            onSelectPressed: _pickPdfSource,
          ),
          const SizedBox(height: 18),

          // Configuration Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Generator Settings',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                ),
                const SizedBox(height: 14),

                // Difficulty Selector
                const Text('Difficulty Level:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    _buildDifficultyChip(QuestionDifficulty.easy, 'Easy'),
                    const SizedBox(width: 8),
                    _buildDifficultyChip(QuestionDifficulty.medium, 'Medium'),
                    const SizedBox(width: 8),
                    _buildDifficultyChip(QuestionDifficulty.hard, 'Hard'),
                  ],
                ),
                const SizedBox(height: 16),

                // Question Count Slider
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Question Count:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '$_questionCount Questions',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppColors.primary),
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: _questionCount.toDouble(),
                  min: 3,
                  max: 15,
                  divisions: 12,
                  activeColor: AppColors.primary,
                  onChanged: (v) => setState(() => _questionCount = v.toInt()),
                ),
                const SizedBox(height: 12),

                // Question Types
                const Text('Question Formats:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: QuestionType.values.map((t) {
                    final isSelected = _selectedTypes.contains(t);
                    return FilterChip(
                      label: Text(t.displayName),
                      selected: isSelected,
                      onSelected: (val) {
                        setState(() {
                          if (val) {
                            _selectedTypes.add(t);
                          } else {
                            if (_selectedTypes.length > 1) {
                              _selectedTypes.remove(t);
                            }
                          }
                        });
                      },
                      selectedColor: AppColors.primary.withValues(alpha: 0.15),
                      labelStyle: TextStyle(
                        color: isSelected ? AppColors.primary : const Color(0xFF475569),
                        fontSize: 12,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),

                // Page Range Filter
                TextField(
                  controller: _pageRangeController,
                  decoration: InputDecoration(
                    labelText: 'Page Range (Optional)',
                    hintText: 'e.g. 1-4 or 2,5,7 (leave empty for all)',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Generate Button
          ElevatedButton(
            onPressed: _isGenerating ? null : _generateQuestions,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: _isGenerating
                ? const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(height: 18, width: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2)),
                      SizedBox(width: 12),
                      Text('Extracting & Generating Questions...', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    ],
                  )
                : const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.psychology, color: Colors.white),
                      SizedBox(width: 8),
                      Text('Generate Grounded Questions', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white)),
                    ],
                  ),
          ),

          if (_errorMessage != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: Text(
                _errorMessage!,
                style: const TextStyle(color: Color(0xFF991B1B), fontSize: 13),
              ),
            ),
          ],

          if (_result != null) ...[
            const SizedBox(height: 24),
            _buildResultsSection(),
          ],
        ],
      ),
    );
  }

  Widget _buildDifficultyChip(QuestionDifficulty diff, String label) {
    final isSelected = _difficulty == diff;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _difficulty = diff),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.primary.withValues(alpha: 0.12) : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isSelected ? AppColors.primary : const Color(0xFFE2E8F0),
            ),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: isSelected ? AppColors.primary : const Color(0xFF475569),
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                fontSize: 13,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildResultsSection() {
    final res = _result!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Action Header
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${res.questions.length} Grounded Questions',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                ),
                Text(
                  'Generated in ${(res.durationMs / 1000).toStringAsFixed(1)}s • Citing ${res.totalPages} page(s)',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
              ],
            ),
            ElevatedButton.icon(
              onPressed: _startQuizMode,
              icon: const Icon(Icons.quiz, size: 16, color: Colors.white),
              label: const Text('Take Quiz', style: TextStyle(color: Colors.white, fontSize: 13)),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Questions List
        ...res.questions.asMap().entries.map((entry) {
          final idx = entry.key;
          final q = entry.value;
          final isRevealed = _revealedAnswers.contains(q.id);

          return Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE2E8F0)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.02),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Badges Row
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'Q${idx + 1} • ${q.type.displayName}',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.primary),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'Page ${q.pageReference}',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF475569)),
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.edit, size: 18, color: Color(0xFF64748B)),
                      onPressed: () => _editQuestion(idx),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                      onPressed: () => _deleteQuestion(idx),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Question Text
                Text(
                  q.question,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                ),
                const SizedBox(height: 10),

                // Options
                if (q.options.isNotEmpty) ...[
                  ...q.options.asMap().entries.map((optEntry) {
                    final optIdx = optEntry.key;
                    final optText = optEntry.value;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        '${String.fromCharCode(65 + optIdx)})  $optText',
                        style: const TextStyle(fontSize: 13, color: Color(0xFF334155)),
                      ),
                    );
                  }),
                  const SizedBox(height: 8),
                ],

                // Answer reveal toggle
                InkWell(
                  onTap: () {
                    setState(() {
                      if (isRevealed) {
                        _revealedAnswers.remove(q.id);
                      } else {
                        _revealedAnswers.add(q.id);
                      }
                    });
                  },
                  child: Row(
                    children: [
                      Icon(
                        isRevealed ? Icons.visibility_off : Icons.visibility,
                        size: 16,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        isRevealed ? 'Hide Answer' : 'Reveal Answer & Source',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.primary),
                      ),
                    ],
                  ),
                ),

                if (isRevealed) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFBBF7D0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Answer: ${q.correctAnswer}',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF166534)),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          q.explanation,
                          style: const TextStyle(fontSize: 12, color: Color(0xFF15803D)),
                        ),
                      ],
                    ),
                  ),
                  if (q.groundedSnippet.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.format_quote, size: 16, color: Color(0xFF64748B)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Verified Text (Page ${q.pageReference}): "${q.groundedSnippet}"',
                              style: const TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: Color(0xFF475569)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _buildQuizView() {
    final questions = _result!.questions;
    final currentQ = questions[_quizCurrentIndex];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top Progress Bar
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Question ${_quizCurrentIndex + 1} of ${questions.length}',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              TextButton(
                onPressed: () => setState(() => _isQuizActive = false),
                child: const Text('Exit Quiz'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: (_quizCurrentIndex + 1) / questions.length,
            backgroundColor: const Color(0xFFE2E8F0),
            valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primary),
            minHeight: 6,
            borderRadius: BorderRadius.circular(3),
          ),
          const SizedBox(height: 24),

          // Question Card
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        currentQ.type.displayName,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.primary),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Page ${currentQ.pageReference}',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  currentQ.question,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                ),
                const SizedBox(height: 18),

                // Interactive Choice / Input
                if (currentQ.options.isNotEmpty) ...[
                  ...currentQ.options.map((opt) {
                    final isSelected = _quizUserAnswers[_quizCurrentIndex] == opt;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: InkWell(
                        onTap: () {
                          setState(() {
                            _quizUserAnswers[_quizCurrentIndex] = opt;
                          });
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: isSelected ? AppColors.primary.withValues(alpha: 0.1) : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isSelected ? AppColors.primary : const Color(0xFFE2E8F0),
                              width: isSelected ? 1.5 : 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
                                color: isSelected ? AppColors.primary : const Color(0xFF94A3B8),
                                size: 20,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  opt,
                                  style: TextStyle(
                                    fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                    fontSize: 14,
                                    color: isSelected ? AppColors.primary : const Color(0xFF1E293B),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ] else ...[
                  TextField(
                    controller: TextEditingController(text: _quizUserAnswers[_quizCurrentIndex] ?? ''),
                    onChanged: (v) => _quizUserAnswers[_quizCurrentIndex] = v,
                    maxLines: 3,
                    decoration: InputDecoration(
                      hintText: 'Type your response...',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Nav Buttons
          Row(
            children: [
              if (_quizCurrentIndex > 0)
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => setState(() => _quizCurrentIndex--),
                    child: const Text('Previous'),
                  ),
                ),
              if (_quizCurrentIndex > 0) const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  onPressed: () {
                    if (_quizCurrentIndex < questions.length - 1) {
                      setState(() => _quizCurrentIndex++);
                    } else {
                      _finishQuiz();
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: Text(
                    _quizCurrentIndex < questions.length - 1 ? 'Next Question' : 'Finish Quiz',
                    style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _finishQuiz() {
    final questions = _result!.questions;
    int correctCount = 0;

    for (int i = 0; i < questions.length; i++) {
      final q = questions[i];
      final userAns = _quizUserAnswers[i]?.trim().toLowerCase();
      final correctAns = q.correctAnswer.trim().toLowerCase();

      if (userAns != null && userAns.isNotEmpty) {
        if (q.options.isNotEmpty) {
          if (userAns == correctAns) correctCount++;
        } else {
          // Substring match for short answers
          if (correctAns.contains(userAns) || userAns.contains(correctAns.split(' ').first)) {
            correctCount++;
          }
        }
      }
    }

    final scorePct = ((correctCount / questions.length) * 100).toInt();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Quiz Assessment Report'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: scorePct >= 70 ? const Color(0xFFF0FDF4) : const Color(0xFFFEF2F2),
                shape: BoxShape.circle,
              ),
              child: Text(
                '$scorePct%',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                  color: scorePct >= 70 ? const Color(0xFF166534) : const Color(0xFF991B1B),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              scorePct >= 70 ? 'Excellent Mastery!' : 'Keep Reviewing!',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 6),
            Text(
              'You scored $correctCount out of ${questions.length} questions correctly.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              setState(() => _isQuizActive = false);
            },
            child: const Text('Review Questions'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _startQuizMode();
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
            child: const Text('Retake Quiz', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }
}
