import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../../documents/providers/document_provider.dart';
import '../services/advanced_split_mix_engine.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/multi_document_result_sheet.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

/// Screen for splitting a PDF document whenever a specific keyword, phrase,
/// or regular expression pattern appears (e.g. splitting batches of invoices).
class SplitByTextScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const SplitByTextScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<SplitByTextScreen> createState() => _SplitByTextScreenState();
}

class _SplitByTextScreenState extends State<SplitByTextScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  final TextEditingController _patternController = TextEditingController(
    text: 'Invoice',
  );
  bool _isRegex = false;
  bool _caseSensitive = false;

  bool _isScanning = false;
  List<TextMatchPage>? _matches;
  String? _scanError;

  bool _isProcessing = false;
  double _processingProgress = 0.0;
  String _processingStep = '';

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
    _patternController.dispose();
    super.dispose();
  }

  void _loadFile(File file, String name, String source) {
    int pCount = 0;
    try {
      final doc = sf.PdfDocument(inputBytes: file.readAsBytesSync());
      pCount = doc.pages.count;
      doc.dispose();
    } catch (_) {}

    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _fileSize = file.existsSync() ? file.lengthSync() : 0;
      _pageCount = pCount;
      _matches = null;
      _scanError = null;
    });
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF to Split by Text Pattern',
      subtitle: 'Batch invoices, bank statements, or employee forms.',
    );
    if (choice == null || !mounted) return;

    if (choice == PdfSourceChoice.deviceStorage) {
      final pickedFiles = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (pickedFiles.isNotEmpty && pickedFiles.first.path != null) {
        final f = File(pickedFiles.first.path!);
        _loadFile(f, pickedFiles.first.name, 'Phone Storage');
      }
    } else {
      final docs = await LocalVaultPdfPickerModal.show(context);
      if (docs != null && docs.isNotEmpty && docs.first.storagePath != null) {
        final f = File(docs.first.storagePath!);
        if (f.existsSync()) {
          _loadFile(f, docs.first.fileName, 'Local Vault');
        }
      }
    }
  }

  Future<void> _scanForMatches() async {
    if (_selectedFile == null) return;
    final pattern = _patternController.text.trim();
    if (pattern.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a search phrase or keyword.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    setState(() {
      _isScanning = true;
      _scanError = null;
    });

    try {
      final results = await SplitByTextEngine.findTextMatches(
        file: _selectedFile!,
        pattern: pattern,
        isRegex: _isRegex,
        caseSensitive: _caseSensitive,
      );

      if (mounted) {
        setState(() {
          _matches = results;
          _isScanning = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _scanError = e.toString();
          _isScanning = false;
        });
      }
    }
  }

  Future<void> _executeSplit() async {
    if (_selectedFile == null || _matches == null || _matches!.isEmpty) return;
    final pattern = _patternController.text.trim();

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.05;
      _processingStep = 'Preparing text segmentation...';
    });

    try {
      final result = await SplitByTextEngine.splitByText(
        file: _selectedFile!,
        pattern: pattern,
        isRegex: _isRegex,
        caseSensitive: _caseSensitive,
        onProgress: (prog, step) {
          if (mounted) {
            setState(() {
              _processingProgress = prog;
              _processingStep = step;
            });
          }
        },
      );

      if (!mounted) return;
      final docProvider = Provider.of<DocumentProvider>(context, listen: false);
      await docProvider.loadDocuments();

      setState(() => _isProcessing = false);

      if (!mounted) return;
      MultiDocumentResultSheet.show(
        context,
        title: 'Text Split Complete!',
        subtitle:
            '${result.documents.length} document sections saved to Local Vault.',
        documents: result.documents,
        executionTelemetry:
            'Generated in ${result.telemetry.formattedDuration}',
        onDone: () => Navigator.of(context).pop(),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Split by text failed: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: ToolAppBar(
        title: 'Split by Text',
        actions: [
          if (_selectedFile != null && !_isProcessing)
            TextButton(
              onPressed: () {
                setState(() {
                  _selectedFile = null;
                  _matches = null;
                });
              },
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
              icon: Icons.find_in_page_rounded,
              title: 'Split PDF by Keyword or Regex',
              subtitle: 'Divide multi-page batch files (like stacks of invoices, receipts, or contracts) each time a specific text phrase or header occurs.',
              highlightPills: const [
                'Keyword Triggered',
                'Regex Pattern Support',
                'Batch Invoices Split',
                '100% On-Device',
              ],
              onSelectPressed: _pickFile,
              onVaultPressed: () async {
                final docs = await LocalVaultPdfPickerModal.show(context);
                if (docs != null &&
                    docs.isNotEmpty &&
                    docs.first.storagePath != null) {
                  final f = File(docs.first.storagePath!);
                  if (f.existsSync()) {
                    _loadFile(f, docs.first.fileName, 'Local Vault');
                  }
                }
              },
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
                  _buildSearchPatternCard(),
                  if (_scanError != null) ...[
                    const SizedBox(height: 16),
                    _buildErrorCard(_scanError!),
                  ],
                  if (_isScanning) ...[
                    const SizedBox(height: 24),
                    Center(
                      child: Column(
                        children: [
                          CircularProgressIndicator(color: AppColors.primary),
                          SizedBox(height: 12),
                          Text(
                            'Scanning document text layer...',
                            style: TextStyle(
                              color: AppColors.textSecondaryColor(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else if (_matches != null) ...[
                    const SizedBox(height: 16),
                    _buildMatchesCard(),
                  ],
                ],
              ),
            ),
          if (_matches != null && _matches!.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: FixedBottomActionBar(
                label: 'Split into ${_matches!.length} Documents',
                icon: Icons.content_cut_rounded,
                isLoading: _isProcessing,
                onPressed: _executeSplit,
              ),
            ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Splitting Document by Text',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildSearchPatternCard() {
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
          Text(
            'Target Trigger Phrase',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'A new document will begin every time this phrase appears on a page.',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondaryColor(context),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            style: TextStyle(color: AppColors.textColor(context)),
            controller: _patternController,
            decoration: InputDecoration(
              hintText: 'e.g. Invoice #, Statement of Account, Chapter',
              prefixIcon: const Icon(
                Icons.search_rounded,
                color: AppColors.primary,
              ),
              filled: true,
              fillColor: AppColors.inputFillColor(context),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppColors.borderColor(context)),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilterChip(
                  label: const Text('Regex Mode'),
                  selected: _isRegex,
                  selectedColor: AppColors.primarySoft,
                  checkmarkColor: AppColors.primary,
                  onSelected: (val) => setState(() => _isRegex = val),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilterChip(
                  label: const Text('Case Sensitive'),
                  selected: _caseSensitive,
                  selectedColor: AppColors.primarySoft,
                  checkmarkColor: AppColors.primary,
                  onSelected: (val) => setState(() => _caseSensitive = val),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _scanForMatches,
              icon: const Icon(Icons.radar_rounded, size: 18),
              label: const Text('Scan Document for Matches'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorCard(String error) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: AppColors.error),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              error,
              style: const TextStyle(fontSize: 12, color: AppColors.error),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMatchesCard() {
    final list = _matches!;
    if (list.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.amber.shade50,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.amber.shade300),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.search_off_rounded,
                  color: Colors.amber.shade800,
                  size: 24,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'No Matches Found',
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
              'The phrase "${_patternController.text}" was not detected in this PDF\'s text layer.\n\n'
              '• Check spelling or try a shorter common word.\n'
              '• If this is a scanned document (image-only), run "OCR PDF" first to convert image scans into searchable text.',
              style: TextStyle(
                fontSize: 12,
                color: Colors.amber.shade900,
                height: 1.35,
              ),
            ),
          ],
        ),
      );
    }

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
              Text(
                'Detected Split Boundaries',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textColor(context),
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.success.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${list.length} Document Parts',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: AppColors.success,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: list.length,
            separatorBuilder: (_, _) => const Divider(height: 12),
            itemBuilder: (ctx, idx) {
              final m = list[idx];
              final startP = m.pageNumber;
              final endP = (idx + 1 < list.length)
                  ? list[idx + 1].pageNumber - 1
                  : _pageCount;
              final pCount = (endP >= startP) ? (endP - startP + 1) : 1;

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Center(
                      child: Text(
                        '#${idx + 1}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Part ${idx + 1} • Pages $startP–$endP ($pCount ${pCount == 1 ? "page" : "pages"})',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textColor(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Matched text: "${m.matchedText}"',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primary,
                          ),
                        ),
                        if (m.snippet.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            '...${m.snippet}...',
                            style: TextStyle(
                              fontSize: 11,
                              fontStyle: FontStyle.italic,
                              color: AppColors.textSecondaryColor(context),
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
