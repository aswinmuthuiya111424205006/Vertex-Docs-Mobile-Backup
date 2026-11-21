import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/widgets/universal_operation_success_screen.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../../preview/screens/pdf_preview_screen.dart';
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

class _PdfTranslatorScreenState extends State<PdfTranslatorScreen>
    with SingleTickerProviderStateMixin {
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
  String _processingStage = 'Translating document...';
  String? _errorMessage;
  PdfTranslationResult? _translationResult;
  DocumentModel? _translatedDocModel;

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
          _translatedDocModel = null;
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
      _processingStage = 'Extracting document text & detecting script...';
      _errorMessage = null;
      _translationResult = null;
      _translatedDocModel = null;
    });

    try {
      setState(() {
        _processingStage = 'Translating into ${_targetLanguage.name} (${_targetLanguage.nativeName})...';
      });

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
        _processingStage = 'Saving translated PDF into JM Doxs Local Vault...';
      });

      // Automatically compile and register translated PDF in Local Vault
      final docModel = await LocalPdfIntelligenceService.exportTextToPdf(
        title: '${result.documentTitle} - ${result.targetLanguage}',
        subtitle: 'JM Doxs Multilingual Translation (${result.sourceLanguage} → ${result.targetLanguage})',
        textContent: result.translatedText,
        keyTopics: [result.targetLanguage, _selectedMode.label],
      );

      if (mounted) {
        context.read<DocumentProvider>().loadDocuments();
      }

      setState(() {
        _translationResult = result.copyWith(outputPdfPath: docModel.storagePath);
        _translatedDocModel = docModel;
        _isProcessing = false;
      });
    } catch (e) {
      setState(() {
        _isProcessing = false;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _openInJmDoxs() async {
    if (_translatedDocModel == null) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (ctx) => PdfPreviewScreen(document: _translatedDocModel!),
      ),
    );
  }

  Future<void> _exportTranslatedPdf() async {
    if (_translatedDocModel == null && _translationResult != null) {
      final docModel = await LocalPdfIntelligenceService.exportTextToPdf(
        title: '${_translationResult!.documentTitle} - ${_translationResult!.targetLanguage}',
        subtitle: 'JM Doxs Multilingual Translation (${_translationResult!.sourceLanguage} → ${_translationResult!.targetLanguage})',
        textContent: _translationResult!.translatedText,
        keyTopics: [_translationResult!.targetLanguage, _selectedMode.label],
      );
      setState(() {
        _translatedDocModel = docModel;
      });
    }

    if (_translatedDocModel != null && mounted) {
      UniversalOperationSuccessScreen.show(
        context,
        document: _translatedDocModel!,
        pageCount: _translationResult?.pageReferences.length ?? 1,
        operationName: 'PDF Translator',
        originalFileName: _selectedDocument?.fileName ?? _fileName,
        securityNote: 'Translated document encrypted and stored in JM Doxs Vault.',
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
            backgroundColor: AppColors.emeraldGreen,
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
        backgroundColor: AppColors.forestGreen,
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
      backgroundColor: AppColors.softWhite,
      appBar: AppBar(
        title: const Text(
          'PDF Translator',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.white),
        ),
        backgroundColor: AppColors.forestGreen,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.history_rounded, color: AppColors.neonGreen),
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
            if (_isProcessing) ...[
              const SizedBox(height: 16),
              _buildProcessingIndicator(),
            ],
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
      elevation: 1.5,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.forestGreen.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.translate_rounded, color: AppColors.forestGreen, size: 26),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hasFile ? _fileName! : 'Select PDF to Translate',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.deepBlack),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    hasFile ? '$sizeKb KB • Local JM Doxs Vault' : '10+ Languages • Offline & Cloud Support',
                    style: TextStyle(color: Colors.grey.shade700, fontSize: 12),
                  ),
                ],
              ),
            ),
            TextButton.icon(
              onPressed: _pickFile,
              icon: Icon(hasFile ? Icons.refresh_rounded : Icons.upload_file_rounded, size: 18),
              label: Text(hasFile ? 'Change' : 'Browse'),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.forestGreen,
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
      elevation: 1.5,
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
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppColors.softWhite,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.grey.shade300),
                    ),
                    child: const Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Auto Detect',
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: AppColors.deepBlack),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        SizedBox(width: 4),
                        Icon(Icons.auto_awesome, size: 16, color: AppColors.emeraldGreen),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10),
              child: Icon(Icons.arrow_forward_rounded, color: AppColors.emeraldGreen, size: 22),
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
                      border: Border.all(color: AppColors.emeraldGreen, width: 1.5),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<SupportedLanguage>(
                        value: _targetLanguage,
                        isExpanded: true,
                        icon: const Icon(Icons.keyboard_arrow_down_rounded, color: AppColors.forestGreen),
                        items: kSupportedLanguages.map((lang) {
                          return DropdownMenuItem<SupportedLanguage>(
                            value: lang,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${lang.name} (${lang.nativeName})',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: AppColors.deepBlack),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (lang.isRtl) ...[
                                  const SizedBox(width: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: AppColors.forestGreen.withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: const Text('RTL', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: AppColors.forestGreen)),
                                  ),
                                ],
                              ],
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
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.deepBlack),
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
              selectedColor: AppColors.emeraldGreen,
              backgroundColor: Colors.white,
              labelStyle: TextStyle(
                color: isSelected ? Colors.white : AppColors.deepBlack,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                fontSize: 12,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: isSelected ? AppColors.emeraldGreen : Colors.grey.shade300),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 6),
        Text(
          _selectedMode.description,
          style: TextStyle(fontSize: 12, color: Colors.grey.shade700, fontStyle: FontStyle.italic),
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
        _isProcessing ? 'Translating Document...' : 'Translate to ${_targetLanguage.name} (${_targetLanguage.nativeName})',
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.forestGreen,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 15),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  Widget _buildProcessingIndicator() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.forestGreen.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.emeraldGreen.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.emeraldGreen),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              _processingStage,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.forestGreen),
            ),
          ),
        ],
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
    final isRtl = _targetLanguage.isRtl;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${res.documentTitle} (${res.targetLanguage})',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.deepBlack),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text('Completed in ${durationSec}s • Script preserved • Local Vault saved',
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.forestGreen.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    res.targetLanguage.toUpperCase(),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: AppColors.forestGreen),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Prominent OPEN IN JM DOXS Button
            ElevatedButton.icon(
              onPressed: _openInJmDoxs,
              icon: const Icon(Icons.open_in_new_rounded, size: 20),
              label: const Text(
                'Open in JM Doxs',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.emeraldGreen,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                elevation: 1,
              ),
            ),
            const SizedBox(height: 14),

            TabBar(
              controller: _tabController,
              labelColor: AppColors.forestGreen,
              unselectedLabelColor: Colors.grey.shade600,
              indicatorColor: AppColors.emeraldGreen,
              indicatorWeight: 3,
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
                  _buildSideBySideTab(res, isRtl),
                  _buildTextScrollable(res.translatedText, isRtl: isRtl),
                  _buildTextScrollable(res.originalText, isRtl: false),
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
                    backgroundColor: AppColors.forestGreen,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _exportMarkdown,
                  icon: const Icon(Icons.code_rounded, size: 16),
                  label: const Text('Export .md'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.forestGreen,
                    side: const BorderSide(color: AppColors.forestGreen),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _copyTranslatedText,
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Copy'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.deepBlack,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                IconButton(
                  onPressed: _shareTranslation,
                  icon: const Icon(Icons.share_rounded, size: 20, color: AppColors.forestGreen),
                  tooltip: 'Share Translation',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSideBySideTab(PdfTranslationResult res, bool isRtl) {
    if (res.sideBySideEntries.isEmpty) {
      return _buildTextScrollable(res.translatedText, isRtl: isRtl);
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
                child: Directionality(
                  textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
                  child: Text(
                    entry.translated,
                    style: const TextStyle(fontSize: 12, color: Color(0xFF003B20), fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildTextScrollable(String text, {bool isRtl = false}) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: SingleChildScrollView(
        child: Directionality(
          textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
          child: SelectableText(
            text,
            style: const TextStyle(fontSize: 13, height: 1.5, color: Color(0xFF020B07)),
          ),
        ),
      ),
    );
  }
}
