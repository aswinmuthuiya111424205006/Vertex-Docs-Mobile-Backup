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
import '../services/local_pdf_intelligence_service.dart';
import '../services/translation/pdf_translation_service.dart';
import '../services/translation/translated_pdf_generator.dart';
import '../services/translation/translation_model_manager.dart';
import '../services/translation/translation_provider.dart';
import '../widgets/pdf_translation_preview_panel.dart';
import 'ai_document_history_screen.dart';

class PdfTranslatorScreen extends StatefulWidget {
  final DocumentModel? initialDocument;

  const PdfTranslatorScreen({super.key, this.initialDocument});

  @override
  State<PdfTranslatorScreen> createState() => _PdfTranslatorScreenState();
}

class _PdfTranslatorScreenState extends State<PdfTranslatorScreen>
    with SingleTickerProviderStateMixin {
  DocumentModel? _selectedDocument;
  Uint8List? _fileBytes;
  String? _fileName;
  int _fileSizeBytes = 0;

  SupportedLanguage _targetLanguage =
      kSupportedLanguages[1]; // Default to Tamil
  TranslationMode _selectedMode = TranslationMode.full;
  HybridTranslationMode _hybridMode = HybridTranslationMode.automatic;

  final PdfTranslationService _translationService = PdfTranslationService();
  final TranslationModelManager _modelManager = TranslationModelManager();
  Map<String, bool> _modelStatuses = {};
  bool _isDownloadingModel = false;
  SupportedLanguage? _missingModelLanguage;

  final TextEditingController _selectedPagesController =
      TextEditingController();
  final TextEditingController _selectedTextController = TextEditingController();

  bool _isProcessing = false;
  double _processingProgress = 0.0;
  String _processingStage = 'Reading PDF...';
  String? _errorMessage;
  PdfTranslationResult? _translationResult;
  DocumentModel? _translatedDocModel;

  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _refreshModelStatuses();
    if (widget.initialDocument != null) {
      _loadInitialDocument(widget.initialDocument!);
    }
  }

  Future<void> _refreshModelStatuses() async {
    final statuses = await _modelManager.getAllModelStatuses();
    if (mounted) {
      setState(() {
        _modelStatuses = statuses;
      });
    }
  }

  Future<void> _downloadLanguageModel(SupportedLanguage lang) async {
    if (_isDownloadingModel) return;
    setState(() {
      _isDownloadingModel = true;
      _errorMessage = null;
      _missingModelLanguage = null;
    });
    try {
      final ok = await _modelManager.downloadModel(lang, isWifiRequired: false);
      await _refreshModelStatuses();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Offline model for ${lang.name} installed.'
                : 'Failed to download offline model for ${lang.name}.',
          ),
          backgroundColor: ok ? AppColors.emeraldGreen : AppColors.error,
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Model download failed: $e';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isDownloadingModel = false);
      }
    }
  }

  Future<void> _deleteLanguageModel(SupportedLanguage lang) async {
    final ok = await _modelManager.deleteModel(lang);
    await _refreshModelStatuses();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Removed offline model for ${lang.name}.'
                : 'Could not remove offline model for ${lang.name}.',
          ),
        ),
      );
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
      _processingProgress = 0.05;
      _processingStage = TranslationProgressStage.readingPdf.message;
      _errorMessage = null;
      _missingModelLanguage = null;
      _translationResult = null;
      _translatedDocModel = null;
    });

    try {
      final output = await _translationService.translateDocument(
        fileBytes: _fileBytes,
        fileName: _fileName ?? 'document.pdf',
        documentId: _selectedDocument?.id,
        targetLanguage: _targetLanguage,
        hybridMode: _hybridMode,
        translationMode: _selectedMode,
        selectedPages: pages,
        selectedText: _selectedMode == TranslationMode.selectedText
            ? _selectedTextController.text.trim()
            : null,
        onProgress: (stage, detail, progress) {
          if (mounted) {
            setState(() {
              _processingStage = detail;
              _processingProgress = progress;
            });
          }
        },
      );

      if (mounted) {
        context.read<DocumentProvider>().loadDocuments();
      }

      setState(() {
        _translationResult = output.result;
        _translatedDocModel = output.outputDocument;
        _processingProgress = 1.0;
        _isProcessing = false;
      });
    } on MissingOfflineModelException catch (e) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _missingModelLanguage = e.language;
          _errorMessage = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _errorMessage = e.toString().replaceFirst('Exception: ', '');
        });
      }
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
      final docModel = await TranslatedPdfGenerator.generateAndSave(
        result: _translationResult!,
        targetLanguage: _targetLanguage,
        mode: _selectedMode,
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
        securityNote:
            'Translated document encrypted and stored in JM Doxs Vault.',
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
            content: Text(
              'Saved translated Markdown to Local Vault (${file.path.split('/').last})!',
            ),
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
    final pdfPath = _translatedDocModel?.storagePath;
    if (pdfPath != null && File(pdfPath).existsSync()) {
      SharePlus.instance.share(
        ShareParams(
          files: [XFile(pdfPath)],
          subject:
              '${_translationResult!.documentTitle} - ${_translationResult!.targetLanguage}',
          text:
              '${_translationResult!.documentTitle} (${_translationResult!.targetLanguage} Translation)',
        ),
      );
      return;
    }
    SharePlus.instance.share(
      ShareParams(
        text:
            '${_translationResult!.documentTitle} (${_translationResult!.targetLanguage} Translation):\n\n${_translationResult!.translatedText}',
        subject: '${_translationResult!.documentTitle} - Translation',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bgColor = AppColors.backgroundColor(context);
    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: const Text(
          'PDF Translator',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 18,
            color: Colors.white,
          ),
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
                  builder: (ctx) => const AiDocumentHistoryScreen(
                    initialFilter: 'TRANSLATION',
                  ),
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
            _buildHybridModeSelector(),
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
    final cardColor = AppColors.surfaceCardColor(context);
    final textColor = AppColors.textColor(context);
    final secondaryColor = AppColors.textSecondaryColor(context);
    final primaryColor = AppColors.primaryColor(context);

    return Material(
      color: cardColor,
      borderRadius: BorderRadius.circular(16),
      elevation: 1.5,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: primaryColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.translate_rounded,
                color: primaryColor,
                size: 26,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hasFile ? _fileName! : 'Select PDF to Translate',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: textColor,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    hasFile
                        ? '$sizeKb KB • Local JM Doxs Vault'
                        : '15 Languages • Cloud AI Translation',
                    style: TextStyle(color: secondaryColor, fontSize: 12),
                  ),
                ],
              ),
            ),
            TextButton.icon(
              onPressed: _pickFile,
              icon: Icon(
                hasFile ? Icons.refresh_rounded : Icons.upload_file_rounded,
                size: 18,
              ),
              label: Text(hasFile ? 'Change' : 'Browse'),
              style: TextButton.styleFrom(
                foregroundColor: primaryColor,
                textStyle: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showLanguagePickerSheet() async {
    final selected = await showModalBottomSheet<SupportedLanguage>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        String query = '';
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            final filtered = kSupportedLanguages.where((lang) {
              if (query.isEmpty) return true;
              final q = query.toLowerCase();
              return lang.name.toLowerCase().contains(q) ||
                  lang.nativeName.toLowerCase().contains(q) ||
                  lang.code.toLowerCase().contains(q);
            }).toList();

            final cardColor = AppColors.surfaceCardColor(modalCtx);
            final textColor = AppColors.textColor(modalCtx);
            final secondaryColor = AppColors.textSecondaryColor(modalCtx);
            final borderColor = AppColors.borderColor(modalCtx);
            final primaryColor = AppColors.primaryColor(modalCtx);

            return Material(
              color: cardColor,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(modalCtx).size.height * 0.72,
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Center(
                        child: Container(
                          margin: const EdgeInsets.only(top: 12, bottom: 8),
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: borderColor,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Select Target Language',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: textColor,
                                ),
                              ),
                            ),
                            IconButton(
                              icon: Icon(
                                Icons.close_rounded,
                                color: secondaryColor,
                              ),
                              onPressed: () => Navigator.of(modalCtx).pop(),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 4,
                        ),
                        child: TextField(
                          onChanged: (val) =>
                              setModalState(() => query = val.trim()),
                          style: TextStyle(color: textColor),
                          decoration: InputDecoration(
                            hintText: 'Search language (e.g. Tamil, Spanish, Arabic)...',
                            hintStyle: TextStyle(
                              color: secondaryColor,
                              fontSize: 13,
                            ),
                            prefixIcon: Icon(
                              Icons.search_rounded,
                              color: secondaryColor,
                              size: 20,
                            ),
                            filled: true,
                            fillColor: AppColors.surfaceMutedColor(modalCtx),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Flexible(
                        child: filtered.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  'No languages match "$query"',
                                  style: TextStyle(color: secondaryColor),
                                ),
                              )
                            : ListView.separated(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 8,
                                ),
                                itemCount: filtered.length,
                                separatorBuilder: (_, _) =>
                                    Divider(height: 1, color: borderColor),
                                itemBuilder: (itemCtx, index) {
                                  final lang = filtered[index];
                                  final isSelected = lang == _targetLanguage;
                                  return ListTile(
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    selected: isSelected,
                                    selectedTileColor: primaryColor.withValues(
                                      alpha: 0.1,
                                    ),
                                    onTap: () =>
                                        Navigator.of(modalCtx).pop(lang),
                                    title: Text(
                                      '${lang.name} (${lang.nativeName})',
                                      style: TextStyle(
                                        fontWeight: isSelected
                                            ? FontWeight.w800
                                            : FontWeight.w600,
                                        fontSize: 14,
                                        color: isSelected
                                            ? primaryColor
                                            : textColor,
                                      ),
                                    ),
                                    subtitle: Text(
                                      'Code: ${lang.code.toUpperCase()}',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: secondaryColor,
                                      ),
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (lang.isRtl)
                                          Container(
                                            margin: const EdgeInsets.only(
                                              right: 8,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: primaryColor.withValues(
                                                alpha: 0.12,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              'RTL',
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.bold,
                                                color: primaryColor,
                                              ),
                                            ),
                                          ),
                                        if (isSelected)
                                          Icon(
                                            Icons.check_circle_rounded,
                                            color: primaryColor,
                                            size: 20,
                                          ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    if (selected != null && mounted) {
      setState(() {
        _targetLanguage = selected;
      });
    }
  }

  Widget _buildLanguageSelectorCard() {
    final cardColor = AppColors.surfaceCardColor(context);
    final textColor = AppColors.textColor(context);
    final secondaryColor = AppColors.textSecondaryColor(context);
    final borderColor = AppColors.borderColor(context);
    final primaryColor = AppColors.primaryColor(context);

    return Material(
      color: cardColor,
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
                  Text(
                    'Source Language',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: secondaryColor,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceMutedColor(context),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: borderColor),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Auto Detect',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12.5,
                              color: textColor,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(Icons.auto_awesome, size: 16, color: primaryColor),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Icon(
                Icons.arrow_forward_rounded,
                color: primaryColor,
                size: 22,
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Target Language',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: secondaryColor,
                    ),
                  ),
                  const SizedBox(height: 6),
                  InkWell(
                    key: const Key('target_language_picker_button'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: _showLanguagePickerSheet,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: primaryColor, width: 1.5),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${_targetLanguage.name} (${_targetLanguage.nativeName})',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12.5,
                                color: textColor,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (_targetLanguage.isRtl) ...[
                            const SizedBox(width: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: primaryColor.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                'RTL',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.bold,
                                  color: primaryColor,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(width: 4),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            color: primaryColor,
                            size: 20,
                          ),
                        ],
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
    final textColor = AppColors.textColor(context);
    final secondaryColor = AppColors.textSecondaryColor(context);
    final cardColor = AppColors.surfaceCardColor(context);
    final borderColor = AppColors.borderColor(context);
    final primaryColor = AppColors.primaryColor(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Translation Scope & Mode',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 14,
            color: textColor,
          ),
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
              selectedColor: primaryColor,
              backgroundColor: cardColor,
              labelStyle: TextStyle(
                color: isSelected ? Colors.white : textColor,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                fontSize: 12,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: isSelected ? primaryColor : borderColor,
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 6),
        Text(
          _selectedMode.description,
          style: TextStyle(
            fontSize: 12,
            color: secondaryColor,
            fontStyle: FontStyle.italic,
          ),
        ),
      ],
    );
  }

  Widget _buildSelectedPagesField() {
    return TextField(
      controller: _selectedPagesController,
      style: TextStyle(color: AppColors.textColor(context)),
      decoration: InputDecoration(
        labelText: 'Page Numbers to Translate',
        hintText: 'e.g. 1, 2, 4',
        filled: true,
        fillColor: AppColors.surfaceCardColor(context),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  Widget _buildSelectedTextField() {
    return TextField(
      controller: _selectedTextController,
      maxLines: 3,
      style: TextStyle(color: AppColors.textColor(context)),
      decoration: InputDecoration(
        labelText: 'Text Excerpt to Translate',
        hintText: 'Paste or enter specific paragraphs...',
        filled: true,
        fillColor: AppColors.surfaceCardColor(context),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  Widget _buildSubmitButton() {
    return ElevatedButton.icon(
      onPressed: _isProcessing ? null : _executeTranslation,
      icon: _isProcessing
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : const Icon(Icons.translate_rounded, size: 20),
      label: Text(
        _isProcessing
            ? 'Translating Document...'
            : 'Translate to ${_targetLanguage.name} (${_targetLanguage.nativeName})',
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

  Widget _buildHybridModeSelector() {
    final cardColor = AppColors.surfaceCardColor(context);
    final textColor = AppColors.textColor(context);
    final secondaryColor = AppColors.textSecondaryColor(context);
    final borderColor = AppColors.borderColor(context);
    final primaryColor = AppColors.primaryColor(context);

    final isTargetOfflineSupported = _targetLanguage.offlineSupported;
    final isTargetModelInstalled = _modelStatuses[_targetLanguage.code] == true;

    return Material(
      color: cardColor,
      borderRadius: BorderRadius.circular(16),
      elevation: 1.5,
      child: Padding(
        padding: const EdgeInsets.all(14.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Translation Engine Mode',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: textColor,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: HybridTranslationMode.values.map((m) {
                final selected = _hybridMode == m;
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: ChoiceChip(
                      label: Center(child: Text(m.label)),
                      selected: selected,
                      onSelected: (val) {
                        if (val) {
                          setState(() => _hybridMode = m);
                        }
                      },
                      selectedColor: primaryColor,
                      backgroundColor: AppColors.surfaceMutedColor(context),
                      labelStyle: TextStyle(
                        color: selected ? Colors.white : textColor,
                        fontWeight: selected
                            ? FontWeight.bold
                            : FontWeight.w600,
                        fontSize: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(
                          color: selected ? primaryColor : borderColor,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 8),
            Text(
              _hybridMode.description,
              style: TextStyle(fontSize: 11.5, color: secondaryColor),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  !isTargetOfflineSupported
                      ? Icons.cloud_outlined
                      : (isTargetModelInstalled
                            ? Icons.offline_pin_rounded
                            : Icons.cloud_download_outlined),
                  size: 16,
                  color: !isTargetOfflineSupported
                      ? AppColors.warning
                      : (isTargetModelInstalled
                            ? primaryColor
                            : secondaryColor),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    !isTargetOfflineSupported
                        ? '${_targetLanguage.name}: Cloud only (not supported offline)'
                        : (isTargetModelInstalled
                              ? '${_targetLanguage.name}: Offline model installed'
                              : '${_targetLanguage.name}: Offline model not downloaded'),
                    style: TextStyle(
                      fontSize: 11.5,
                      color: secondaryColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (isTargetOfflineSupported && !isTargetModelInstalled)
                  TextButton(
                    onPressed: _isDownloadingModel
                        ? null
                        : () => _downloadLanguageModel(_targetLanguage),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: primaryColor,
                    ),
                    child: Text(
                      _isDownloadingModel ? 'Downloading...' : 'Download',
                    ),
                  )
                else if (isTargetOfflineSupported && isTargetModelInstalled)
                  TextButton(
                    onPressed: _isDownloadingModel
                        ? null
                        : () => _deleteLanguageModel(_targetLanguage),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: AppColors.error,
                    ),
                    child: const Text('Remove'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProcessingIndicator() {
    final primaryColor = AppColors.primaryColor(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: primaryColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: primaryColor.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: primaryColor,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _processingStage,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: primaryColor,
                  ),
                ),
              ),
              Text(
                '${(_processingProgress * 100).round()}%',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: primaryColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: _processingProgress,
              minHeight: 5,
              backgroundColor: primaryColor.withValues(alpha: 0.15),
              valueColor: AlwaysStoppedAnimation<Color>(primaryColor),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorCard() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.error_outline_rounded,
                color: AppColors.error,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _errorMessage!,
                  style: const TextStyle(
                    color: AppColors.error,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ],
          ),
          if (_missingModelLanguage != null) ...[
            const SizedBox(height: 8),
            ElevatedButton.icon(
              onPressed: _isDownloadingModel
                  ? null
                  : () => _downloadLanguageModel(_missingModelLanguage!),
              icon: const Icon(Icons.download_rounded, size: 16),
              label: Text('Download ${_missingModelLanguage!.name} Model'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryColor(context),
                foregroundColor: Colors.white,
                visualDensity: VisualDensity.compact,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildResultsContainer() {
    final res = _translationResult!;
    final durationSec = (res.durationMs / 1000).toStringAsFixed(1);
    final isRtl = _targetLanguage.isRtl;

    return Material(
      color: AppColors.surfaceCardColor(context),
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
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: AppColors.textColor(context),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${res.sourceLanguage} → ${res.targetLanguage} • ${res.providerUsed} • ${durationSec}s',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondaryColor(context),
                        ),
                      ),
                      Text(
                        '${res.pageReferences.length} page(s) • ${_translatedDocModel?.fileName ?? "Saved"} • Local Vault',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.primaryColor(context),
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.forestGreen.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    res.targetLanguage.toUpperCase(),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                      color: AppColors.forestGreen,
                    ),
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
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                elevation: 1,
              ),
            ),
            const SizedBox(height: 14),

            PdfTranslationPreviewPanel(
              originalPdfBytes: _fileBytes,
              translatedPdfBytes: res.translatedPdfBytes,
              translatedPdfPath: _translatedDocModel?.storagePath,
              totalPages: res.pageReferences.isNotEmpty
                  ? res.pageReferences.length
                  : 1,
              textSideBySideFallback: _buildSideBySideTab(res, isRtl),
              translatedTextFallback: _buildTextScrollable(
                res.translatedText,
                isRtl: isRtl,
              ),
              originalTextFallback: _buildTextScrollable(
                res.originalText,
                isRtl: false,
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
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _exportMarkdown,
                  icon: const Icon(Icons.code_rounded, size: 16),
                  label: const Text('Export .md'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.forestGreen,
                    side: const BorderSide(color: AppColors.forestGreen),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _copyTranslatedText,
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Copy'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.deepBlack,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: _shareTranslation,
                  icon: const Icon(
                    Icons.share_rounded,
                    size: 20,
                    color: AppColors.forestGreen,
                  ),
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
                decoration: BoxDecoration(
                  color: AppColors.elevatedSurfaceColor(context),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  entry.original,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.primaryColor(context)
                      .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Directionality(
                  textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
                  child: Text(
                    entry.translated,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.isDarkMode(context)
                          ? AppColors.darkAccent
                          : AppColors.forestGreen,
                      fontWeight: FontWeight.w600,
                    ),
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
        color: AppColors.elevatedSurfaceColor(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: SingleChildScrollView(
        child: Directionality(
          textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
          child: SelectableText(
            text,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: AppColors.textColor(context),
            ),
          ),
        ),
      ),
    );
  }
}
