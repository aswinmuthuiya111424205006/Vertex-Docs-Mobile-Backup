import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../../../core/widgets/universal_operation_success_screen.dart';
import '../services/extraction_format_engine.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/page_range_selector_widget.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';
import 'ocr_pdf_screen.dart';

/// Screen for extracting selectable text from PDF documents.
class PdfToTextScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const PdfToTextScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<PdfToTextScreen> createState() => _PdfToTextScreenState();
}

class _PdfToTextScreenState extends State<PdfToTextScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  final TextEditingController _pageRangeController = TextEditingController();
  List<int> _selectedPageNumbers = [];

  final TextEditingController _outputTitleController = TextEditingController(
    text: 'Extracted_Text',
  );

  bool _isProcessing = false;
  double _processingProgress = 0.0;
  String _processingStep = '';

  PdfToTextResult? _result;
  int _activePageTab = 0; // 0 for Combined Full Text, 1..N for specific page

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
    _pageRangeController.dispose();
    _outputTitleController.dispose();
    super.dispose();
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _fileSize = file.existsSync() ? file.lengthSync() : 0;
      _result = null;
      _selectedPageNumbers.clear();
      _pageRangeController.clear();
      _activePageTab = 0;
      _outputTitleController.text = '${name.replaceAll('.pdf', '')}_text';
    });

    try {
      final doc = sf.PdfDocument(inputBytes: file.readAsBytesSync());
      final count = doc.pages.count;
      doc.dispose();
      if (mounted) {
        setState(() {
          _pageCount = count;
        });
      }
    } catch (_) {}
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF to Extract Text',
    );
    if (choice == null || !mounted) return;

    if (choice == PdfSourceChoice.localVault) {
      await _pickFromVault();
    } else {
      final res = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (res.isNotEmpty && res.first.path != null && mounted) {
        final file = File(res.first.path!);
        _loadFile(file, res.first.name, 'Phone Storage');
      }
    }
  }

  Future<void> _pickFromVault() async {
    final docs = await LocalVaultPdfPickerModal.show(context);
    if (docs != null &&
        docs.isNotEmpty &&
        docs.first.storagePath != null &&
        mounted) {
      final file = File(docs.first.storagePath!);
      if (file.existsSync()) {
        _loadFile(file, docs.first.fileName, 'Local Vault');
      }
    }
  }

  Future<void> _executeExtractText() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.05;
      _processingStep = 'Opening document for text extraction...';
    });

    try {
      final res = await ExtractionFormatEngine.pdfToText(
        file: _selectedFile!,
        pageNumbers: _selectedPageNumbers.isNotEmpty
            ? _selectedPageNumbers
            : null,
        outputTitle: _outputTitleController.text.trim(),
        onProgress: (prog, step) {
          if (mounted) {
            setState(() {
              _processingProgress = prog;
              _processingStep = step;
            });
          }
        },
      );

      if (mounted) {
        setState(() {
          _result = res;
          _activePageTab = 0;
        });

        if (res.document != null) {
          UniversalOperationSuccessScreen.show(
            context,
            document: res.document!,
            operationName: 'PDF to Text',
            successTitle: 'Text Extraction Complete!',
            successDescription:
                'Extracted ${res.totalWords} words into text document.',
            originalFileName: _fileName,
            customMetrics: {
              'Total Words': '${res.totalWords}',
              'Total Characters': '${res.totalCharacters}',
              'Pages Processed': '${res.pages.length}',
            },
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Text extraction failed: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
      }
    }
  }

  void _copyToClipboard(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Text copied to clipboard!'),
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _shareText(String text) async {
    await SharePlus.instance.share(ShareParams(text: text));
  }

  Future<void> _openTxtFile() async {
    if (_result?.txtFile != null && _result!.txtFile!.existsSync()) {
      await OpenFilex.open(_result!.txtFile!.path);
    }
  }

  void _navigateToOcr() {
    if (_selectedFile != null) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => OcrPdfScreen(
            initialFile: _selectedFile,
            initialFileName: _fileName,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: ToolAppBar(
        title: 'PDF to Text',
        actions: [
          if (_selectedFile != null && !_isProcessing)
            TextButton(
              onPressed: () => setState(() {
                _selectedFile = null;
                _result = null;
              }),
              child: const Text(
                'Reset',
                style: TextStyle(color: AppColors.error),
              ),
            ),
        ],
      ),
      body: Stack(
        children: [
          if (_selectedFile == null)
            DocumentPickerHeroCard(
              icon: Icons.text_snippet_rounded,
              title: 'Extract Text from PDF',
              subtitle: 'Extract selectable paragraphs, lines, and structured content from PDF files into plain text (.txt). Automatically detects scanned files and routes to Intelligent OCR.',
              highlightPills: const [
                'Line & Paragraph Structure',
                'Page-by-Page Text Inspector',
                'One-Tap Clipboard Copy',
                'Scanned File OCR Elevation',
              ],
              onSelectPressed: _pickFile,
              onVaultPressed: _pickFromVault,
            )
          else
            SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PdfFilePickerHeader(
                    file: _selectedFile!,
                    fileName: _fileName ?? 'Document.pdf',
                    fileSize: _fileSize,
                    pageCount: _pageCount,
                    sourceLabel: _sourceLabel,
                    onChangeFile: _pickFile,
                  ),
                  const SizedBox(height: 16),
                  if (_result == null) ...[
                    _buildSettingsCard(),
                    const SizedBox(height: 16),
                    _buildOutputTitleCard(),
                  ] else ...[
                    _buildResultsSection(),
                  ],
                ],
              ),
            ),
          if (_selectedFile != null)
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: FixedBottomActionBar(
                label: _result == null
                    ? 'Extract Text (${_selectedPageNumbers.isNotEmpty ? "${_selectedPageNumbers.length} pages" : "All pages"})'
                    : 'Extract Another Range / Re-run',
                icon: Icons.text_format_rounded,
                isLoading: _isProcessing,
                onPressed: _executeExtractText,
              ),
            ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Extracting Document Text',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildSettingsCard() {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: AppColors.borderColor(context)),
      ),
      color: AppColors.surfaceColor(context),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Page Range Options',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: AppColors.textColor(context),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Extract all pages or specify page numbers (e.g. 1, 3-5).',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
            const SizedBox(height: 12),
            PageRangeSelectorWidget(
              totalPages: _pageCount,
              controller: _pageRangeController,
              onSelectionChanged: (pages) {
                setState(() {
                  _selectedPageNumbers = pages;
                });
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOutputTitleCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Output TXT File Name',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _outputTitleController,
            style: TextStyle(
              color: AppColors.textColor(context),
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
            decoration: InputDecoration(
              suffixText: '.txt',
              suffixStyle: const TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.neonGreen,
              ),
              filled: true,
              fillColor: AppColors.surfaceMutedColor(context),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppColors.borderColor(context)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppColors.borderColor(context)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(
                  color: AppColors.neonGreen,
                  width: 1.6,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResultsSection() {
    final res = _result!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Scanned Warning Alert if zero text
        if (res.isScannedOnly)
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.amber.shade50,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.amber.shade400, width: 1.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: Colors.amber.shade900,
                      size: 24,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Scanned Document Detected',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: Colors.amber.shade900,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'This document contains scanned images or photos with no selectable digital text layer. To extract text from scanned documents, run our Intelligent OCR Engine.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.brown.shade800,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _navigateToOcr,
                  icon: const Icon(Icons.document_scanner_rounded, size: 16),
                  label: const Text('Open in Intelligent OCR'),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.amber.shade900,
                  ),
                ),
              ],
            ),
          ),

        // Telemetry Summary Card
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: AppColors.borderColor(context)),
          ),
          color: AppColors.surfaceColor(context),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${res.totalWords} Words Extracted',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 18,
                            color: AppColors.textColor(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${res.totalCharacters} characters across ${res.pages.length} pages',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondaryColor(context),
                          ),
                        ),
                      ],
                    ),
                    if (res.txtFile != null)
                      OutlinedButton.icon(
                        onPressed: _openTxtFile,
                        icon: const Icon(Icons.file_open_outlined, size: 16),
                        label: const Text('Open .TXT'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.primary,
                          side: const BorderSide(color: AppColors.primary),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                const Divider(height: 1),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          final text = _getCurrentDisplayText();
                          _copyToClipboard(text);
                        },
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        label: const Text('Copy View'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () {
                          final text = _getCurrentDisplayText();
                          _shareText(text);
                        },
                        icon: const Icon(Icons.share, size: 16),
                        label: const Text('Share'),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Page Tabs
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _buildTabPill(
                label: 'Combined Document',
                index: 0,
                countBadge: '${res.pages.length}p',
              ),
              ...res.pages.map(
                (p) => _buildTabPill(
                  label: 'Page ${p.pageNumber}',
                  index: p.pageNumber,
                  countBadge: '${p.wordCount}w',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Text Content Container
        Container(
          padding: const EdgeInsets.all(16),
          constraints: const BoxConstraints(minHeight: 180),
          decoration: BoxDecoration(
            color: AppColors.surfaceCardColor(context),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.borderColor(context)),
          ),
          child: SelectableText(
            _getCurrentDisplayText().isEmpty
                ? '(No text extracted on this page)'
                : _getCurrentDisplayText(),
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: AppColors.textColor(context),
              fontFamily: 'monospace',
            ),
          ),
        ),
      ],
    );
  }

  String _getCurrentDisplayText() {
    if (_result == null) return '';
    if (_activePageTab == 0) {
      return _result!.fullText;
    }
    final page = _result!.pages.firstWhere(
      (p) => p.pageNumber == _activePageTab,
      orElse: () => _result!.pages.first,
    );
    return page.text;
  }

  Widget _buildTabPill({
    required String label,
    required int index,
    required String countBadge,
  }) {
    final isSelected = _activePageTab == index;

    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () {
            setState(() {
              _activePageTab = index;
            });
          },
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppColors.primary
                  : AppColors.surfaceColor(context),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: isSelected
                    ? AppColors.primary
                    : AppColors.borderColor(context),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                    color: isSelected
                        ? Colors.white
                        : AppColors.textColor(context),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? Colors.white.withValues(alpha: 0.25)
                        : AppColors.surfaceMutedColor(context),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    countBadge,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: isSelected
                          ? Colors.white
                          : AppColors.textSecondaryColor(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
