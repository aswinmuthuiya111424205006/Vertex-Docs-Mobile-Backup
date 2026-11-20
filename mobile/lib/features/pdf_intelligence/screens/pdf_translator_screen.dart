import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_colors.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../../pdf_tools/widgets/pdf_success_result_sheet.dart';
import '../models/pdf_translation_model.dart';
import '../services/ai_intelligence_api_service.dart';
import '../services/local_pdf_intelligence_service.dart';
import 'ai_document_history_screen.dart';

class PdfTranslatorScreen extends StatefulWidget {
  final DocumentModel? initialDocument;

  const PdfTranslatorScreen({
    super.key,
    this.initialDocument,
  });

  @override
  State<PdfTranslatorScreen> createState() => _PdfTranslatorScreenState();
}

class _PdfTranslatorScreenState extends State<PdfTranslatorScreen> with SingleTickerProviderStateMixin {
  DocumentModel? _selectedDocument;
  Uint8List? _fileBytes;
  String? _fileName;
  int _fileSizeBytes = 0;

  final String _sourceLanguage = 'auto';
  SupportedLanguage _targetLanguage = kSupportedLanguages[1]; // Default to Tamil
  TranslationMode _selectedMode = TranslationMode.full;

  final TextEditingController _selectedPagesController = TextEditingController();
  final TextEditingController _selectedTextController = TextEditingController();

  bool _isProcessing = false;
  String? _errorMessage;
  PdfTranslationResult? _translationResult;

  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    if (widget.initialDocument != null) {
      _loadInitialDocument(widget.initialDocument!);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _selectedPagesController.dispose();
    _selectedTextController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialDocument(DocumentModel doc) async {
    setState(() {
      _selectedDocument = doc;
      _fileName = doc.fileName.isNotEmpty ? doc.fileName : doc.title;
      _fileSizeBytes = doc.fileSizeBytes;
    });

    if (doc.storagePath != null && File(doc.storagePath!).existsSync()) {
      final bytes = await File(doc.storagePath!).readAsBytes();
      setState(() {
        _fileBytes = bytes;
      });
    }
  }

  Future<void> _pickFile() async {
    try {
      final pickedFiles = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );

      if (pickedFiles.isNotEmpty) {
        final platformFile = pickedFiles.first;
        if (platformFile.path == null) return;
        final file = File(platformFile.path!);
        final bytes = await file.readAsBytes();
        final size = await file.length();

        setState(() {
          _selectedDocument = null;
          _fileBytes = bytes;
          _fileName = platformFile.name;
          _fileSizeBytes = size;
          _translationResult = null;
          _errorMessage = null;
        });
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Failed to select PDF: $e';
      });
    }
  }

  Future<void> _executeTranslation() async {
    if (_fileBytes == null && _selectedDocument == null) {
      setState(() {
        _errorMessage = 'Please select a PDF document first.';
      });
      return;
    }

    List<int>? pages;
    if (_selectedMode == TranslationMode.selectedPages) {
      pages = _selectedPagesController.text
          .split(RegExp(r'[,;\s]+'))
          .map((s) => int.tryParse(s.trim()))
          .whereType<int>()
          .toList();

      if (pages.isEmpty) {
        setState(() {
          _errorMessage = 'Please enter valid page numbers (e.g. 1, 2, 3).';
        });
        return;
      }
    }

    if (_selectedMode == TranslationMode.selectedText &&
        _selectedTextController.text.trim().isEmpty) {
      setState(() {
        _errorMessage = 'Please enter text to translate.';
      });
      return;
    }

    setState(() {
      _isProcessing = true;
      _errorMessage = null;
      _translationResult = null;
    });

    try {
      final result = await AiIntelligenceApiService.translate(
        fileBytes: _fileBytes,
        fileName: _fileName,
        documentId: _selectedDocument?.id,
        targetLanguage: _targetLanguage.name,
        sourceLanguage: _sourceLanguage,
        mode: _selectedMode,
        selectedPages: pages,
        selectedText: _selectedMode == TranslationMode.selectedText
            ? _selectedTextController.text.trim()
            : null,
      );

      setState(() {
        _translationResult = result;
        _isProcessing = false;
      });
    } catch (e) {
      setState(() {
        _isProcessing = false;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _exportTranslatedPdf() async {
    if (_translationResult == null) return;
    try {
      final docModel = await LocalPdfIntelligenceService.exportTextToPdf(
        title: '${_translationResult!.documentTitle} - ${_translationResult!.targetLanguage}',
        subtitle: 'Vertex AI Document Translation (${_translationResult!.sourceLanguage} → ${_translationResult!.targetLanguage})',
        textContent: _translationResult!.translatedText,
        keyTopics: [_translationResult!.targetLanguage, _selectedMode.label],
      );

      if (mounted) {
        context.read<DocumentProvider>().loadDocuments();
        PdfSuccessResultSheet.show(
          context,
          document: docModel,
          pageCount: 1,
          toolTitle: 'PDF Translator',
          originalFileName: _selectedDocument?.fileName ?? _fileName,
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to export PDF: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  Future<void> _exportMarkdown() async {
    if (_translationResult == null) return;
    try {
      final file = await LocalPdfIntelligenceService.saveMarkdownFile(
        '# ${_translationResult!.documentTitle} - ${_translationResult!.targetLanguage}\n\n${_translationResult!.translatedText}',
        '${_translationResult!.documentTitle}_translated_${_translationResult!.targetLanguage.toLowerCase()}',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Saved translated Markdown to Local Vault (${file.path.split('/').last})!'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to save Markdown: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  void _copyTranslatedText() {
    if (_translationResult == null) return;
    Clipboard.setData(ClipboardData(text: _translationResult!.translatedText));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Translated text copied to clipboard!'),
        backgroundColor: AppColors.text,
      ),
    );
  }

  void _shareTranslation() {
    if (_translationResult == null) return;
    SharePlus.instance.share(
      ShareParams(
        text: '${_translationResult!.documentTitle} (${_translationResult!.targetLanguage} Translation):\n\n${_translationResult!.translatedText}',
        subject: '${_translationResult!.documentTitle} - Translation',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text(
          'PDF Translator',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        backgroundColor: Colors.white,
        foregroundColor: AppColors.text,
        elevation: 0.5,
        actions: [
          IconButton(
            icon: const Icon(Icons.history_rounded, color: AppColors.primary),
            tooltip: 'AI Document History',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (ctx) => const AiDocumentHistoryScreen(initialFilter: 'TRANSLATION'),
                ),
              );
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildFileSelectorCard(),
            const SizedBox(height: 16),
            _buildLanguageSelectorCard(),
            const SizedBox(height: 16),
            _buildModeSelector(),
            if (_selectedMode == TranslationMode.selectedPages) ...[
              const SizedBox(height: 12),
              _buildSelectedPagesField(),
            ],
            if (_selectedMode == TranslationMode.selectedText) ...[
              const SizedBox(height: 12),
              _buildSelectedTextField(),
            ],
            const SizedBox(height: 20),
            _buildSubmitButton(),
            if (_errorMessage != null) ...[
              const SizedBox(height: 16),
              _buildErrorCard(),
            ],
            if (_translationResult != null) ...[
              const SizedBox(height: 24),
              _buildResultsContainer(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildFileSelectorCard() {
    final hasFile = _fileName != null;
    final sizeKb = (_fileSizeBytes / 1024).toStringAsFixed(1);

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.translate_rounded, color: Color(0xFF059669), size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hasFile ? _fileName! : 'Select PDF to Translate',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.text),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    hasFile ? '$sizeKb KB • Local / Cloud Vault' : 'Multi-language document translation',
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                  ),
                ],
              ),
            ),
            TextButton.icon(
              onPressed: _pickFile,
              icon: Icon(hasFile ? Icons.refresh_rounded : Icons.upload_file_rounded, size: 18),
              label: Text(hasFile ? 'Change' : 'Browse'),
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF059669),
                textStyle: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLanguageSelectorCard() {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Source Language', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.grey)),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.grey.shade300),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: const [
                        Text('Auto Detect', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.text)),
                        Icon(Icons.auto_awesome, size: 16, color: AppColors.primary),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10),
              child: Icon(Icons.arrow_forward_rounded, color: AppColors.primary, size: 20),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Target Language', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.grey)),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.primary, width: 1.5),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<SupportedLanguage>(
                        value: _targetLanguage,
                        isExpanded: true,
                        icon: const Icon(Icons.keyboard_arrow_down_rounded, color: AppColors.primary),
                        items: kSupportedLanguages.map((lang) {
                          return DropdownMenuItem<SupportedLanguage>(
                            value: lang,
                            child: Text(
                              '${lang.name} (${lang.nativeName})',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.text),
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        }).toList(),
                        onChanged: (lang) {
                          if (lang != null) {
                            setState(() {
                              _targetLanguage = lang;
                            });
                          }
                        },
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

  Widget _buildModeSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Translation Scope & Mode',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.text),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: TranslationMode.values.map((mode) {
            final isSelected = _selectedMode == mode;
            return ChoiceChip(
              label: Text(mode.label),
              selected: isSelected,
              onSelected: (selected) {
                if (selected) {
                  setState(() {
                    _selectedMode = mode;
                  });
                }
              },
              selectedColor: const Color(0xFF059669),
              backgroundColor: Colors.white,
              labelStyle: TextStyle(
                color: isSelected ? Colors.white : AppColors.text,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                fontSize: 12,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: isSelected ? const Color(0xFF059669) : Colors.grey.shade300),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 4),
        Text(
          _selectedMode.description,
          style: TextStyle(fontSize: 12, color: Colors.grey.shade600, fontStyle: FontStyle.italic),
        ),
      ],
    );
  }

  Widget _buildSelectedPagesField() {
    return TextField(
      controller: _selectedPagesController,
      decoration: InputDecoration(
        labelText: 'Page Numbers to Translate',
        hintText: 'e.g. 1, 2, 4',
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  Widget _buildSelectedTextField() {
    return TextField(
      controller: _selectedTextController,
      maxLines: 3,
      decoration: InputDecoration(
        labelText: 'Text Excerpt to Translate',
        hintText: 'Paste or enter specific paragraphs...',
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  Widget _buildSubmitButton() {
    return ElevatedButton.icon(
      onPressed: _isProcessing ? null : _executeTranslation,
      icon: _isProcessing
          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
          : const Icon(Icons.translate_rounded, size: 20),
      label: Text(
        _isProcessing ? 'Translating Document...' : 'Translate to ${_targetLanguage.name}',
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xFF059669),
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  Widget _buildErrorCard() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded, color: AppColors.error, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(_errorMessage!, style: const TextStyle(color: AppColors.error, fontSize: 12.5))),
        ],
      ),
    );
  }

  Widget _buildResultsContainer() {
    final res = _translationResult!;
    final durationSec = (res.durationMs / 1000).toStringAsFixed(1);

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      elevation: 1.5,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${res.documentTitle} (${res.targetLanguage})',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.text),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text('Completed in ${durationSec}s • Unicode script preserved', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF059669).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    res.targetLanguage.toUpperCase(),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: Color(0xFF059669)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TabBar(
              controller: _tabController,
              labelColor: const Color(0xFF059669),
              unselectedLabelColor: Colors.grey.shade600,
              indicatorColor: const Color(0xFF059669),
              tabs: const [
                Tab(text: 'Side-by-side'),
                Tab(text: 'Translated'),
                Tab(text: 'Original'),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 280,
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildSideBySideTab(res),
                  _buildTextScrollable(res.translatedText),
                  _buildTextScrollable(res.originalText),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ElevatedButton.icon(
                  onPressed: _exportTranslatedPdf,
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                  label: const Text('Export PDF'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _exportMarkdown,
                  icon: const Icon(Icons.code_rounded, size: 16),
                  label: const Text('Export .md'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF059669),
                    side: const BorderSide(color: Color(0xFF059669)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _copyTranslatedText,
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Copy'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.text,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                IconButton(
                  onPressed: _shareTranslation,
                  icon: const Icon(Icons.share_rounded, size: 20),
                  tooltip: 'Share Translation',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSideBySideTab(PdfTranslationResult res) {
    if (res.sideBySideEntries.isEmpty) {
      return _buildTextScrollable(res.translatedText);
    }
    return ListView.separated(
      itemCount: res.sideBySideEntries.length,
      separatorBuilder: (context, index) => const Divider(height: 16),
      itemBuilder: (ctx, idx) {
        final entry = res.sideBySideEntries[idx];
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(8)),
                child: Text(entry.original, style: const TextStyle(fontSize: 12, color: Color(0xFF334155))),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: const Color(0xFFF0FDF4), borderRadius: BorderRadius.circular(8)),
                child: Text(entry.translated, style: const TextStyle(fontSize: 12, color: Color(0xFF166534), fontWeight: FontWeight.w500)),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildTextScrollable(String text) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: SingleChildScrollView(
        child: SelectableText(
          text,
          style: const TextStyle(fontSize: 13, height: 1.5, color: Color(0xFF1E293B)),
        ),
      ),
    );
  }
}
