import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/providers/document_provider.dart';
import '../services/metadata_structure_engine.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/multi_document_result_sheet.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

/// Screen for applying sequential legal & clinical Bates numbering to PDF documents.
class BatesNumberingScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const BatesNumberingScreen({
    super.key,
    this.initialFile,
    this.initialFileName,
  });

  @override
  State<BatesNumberingScreen> createState() => _BatesNumberingScreenState();
}

class _BatesNumberingScreenState extends State<BatesNumberingScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  final TextEditingController _prefixController = TextEditingController(
    text: 'CONFIDENTIAL-',
  );
  final TextEditingController _suffixController = TextEditingController(
    text: '',
  );
  int _startNumber = 1;
  int _digitCount = 6;
  BatesPosition _position = BatesPosition.bottomRight;
  double _fontSize = 10.0;
  final double _margin = 36.0;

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
    _prefixController.dispose();
    _suffixController.dispose();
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
    });
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF for Bates Numbering',
      subtitle: 'Apply sequential identification numbers for court evidence or discovery.',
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

  String _formatBates(int index) {
    final num = _startNumber + index;
    final padded = num.toString().padLeft(_digitCount, '0');
    return '${_prefixController.text}$padded${_suffixController.text}';
  }

  Future<void> _executeBates() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.05;
      _processingStep = 'Preparing Bates stamp layout...';
    });

    try {
      final result = await BatesNumberingEngine.applyBatesNumbering(
        file: _selectedFile!,
        prefix: _prefixController.text,
        suffix: _suffixController.text,
        startNumber: _startNumber,
        digitCount: _digitCount,
        position: _position,
        fontSize: _fontSize,
        margin: _margin,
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
        title: 'Bates Numbering Applied!',
        subtitle:
            'Sequence stamped: ${_formatBates(0)} to ${_formatBates(_pageCount - 1)}',
        documents: [result.document],
        executionTelemetry:
            'Generated in Local Vault (${FileUtils.formatBytes(result.sizeBytes)})',
        onDone: () => Navigator.of(context).pop(),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Bates numbering failed: $e'),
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
        title: 'Bates Numbering',
        actions: [
          if (_selectedFile != null && !_isProcessing)
            TextButton(
              onPressed: () => setState(() => _selectedFile = null),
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
              icon: Icons.tag_rounded,
              title: 'Sequential Bates Numbering',
              subtitle: 'Stamp standardized prefix codes and sequential indices across pages for litigation, legal discovery, medical records, and compliance auditing.',
              highlightPills: const [
                'Legal Standard',
                'Custom Prefix / Suffix',
                'Precision Layout',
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
                  _buildSequenceSettingsCard(),
                  const SizedBox(height: 16),
                  _buildPositionCard(),
                  const SizedBox(height: 16),
                  _buildLivePreviewCard(),
                ],
              ),
            ),
          if (_selectedFile != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: FixedBottomActionBar(
                label: 'Stamp Bates Sequence ($_pageCount Pages)',
                icon: Icons.format_list_numbered_rounded,
                isLoading: _isProcessing,
                onPressed: _executeBates,
              ),
            ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Applying Bates Numbers',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildSequenceSettingsCard() {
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
            'Numbering Format',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  style: TextStyle(color: AppColors.textColor(context)),
                  controller: _prefixController,
                  decoration: InputDecoration(
                    labelText: 'Prefix Code',
                    hintText: 'e.g. EXHIBIT-A-',
                    filled: true,
                    fillColor: AppColors.inputFillColor(context),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: TextField(
                  style: TextStyle(color: AppColors.textColor(context)),
                  controller: _suffixController,
                  decoration: InputDecoration(
                    labelText: 'Suffix (Optional)',
                    hintText: 'e.g. -PLTF',
                    filled: true,
                    fillColor: AppColors.inputFillColor(context),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  initialValue: _digitCount,
                  decoration: InputDecoration(
                    labelText: 'Padding Digits',
                    filled: true,
                    fillColor: AppColors.inputFillColor(context),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                  items: [3, 4, 5, 6, 7, 8].map((d) {
                    return DropdownMenuItem(value: d, child: Text('$d Digits'));
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) setState(() => _digitCount = val);
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<int>(
                  initialValue: _startNumber,
                  decoration: InputDecoration(
                    labelText: 'Start Index',
                    filled: true,
                    fillColor: AppColors.inputFillColor(context),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                  items: [1, 10, 50, 100, 500, 1000].map((n) {
                    return DropdownMenuItem(value: n, child: Text('Start: $n'));
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) setState(() => _startNumber = val);
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPositionCard() {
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
            'Position & Margins',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 12),
          // 6-Position Grid
          Row(
            children: [
              _buildPositionButton('Top Left', BatesPosition.topLeft),
              const SizedBox(width: 6),
              _buildPositionButton('Top Center', BatesPosition.topCenter),
              const SizedBox(width: 6),
              _buildPositionButton('Top Right', BatesPosition.topRight),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              _buildPositionButton('Bottom Left', BatesPosition.bottomLeft),
              const SizedBox(width: 6),
              _buildPositionButton('Bottom Center', BatesPosition.bottomCenter),
              const SizedBox(width: 6),
              _buildPositionButton('Bottom Right', BatesPosition.bottomRight),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Text(
                'Font Size:',
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondaryColor(context),
                ),
              ),
              Expanded(
                child: Slider(
                  value: _fontSize,
                  min: 8,
                  max: 16,
                  divisions: 8,
                  label: '${_fontSize.toInt()} pt',
                  activeColor: AppColors.primary,
                  onChanged: (val) => setState(() => _fontSize = val),
                ),
              ),
              Text(
                '${_fontSize.toInt()} pt',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPositionButton(String label, BatesPosition pos) {
    final isSel = _position == pos;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _position = pos),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: isSel
                ? AppColors.primarySoft
                : AppColors.surfaceColor(context),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isSel ? AppColors.primary : AppColors.borderColor(context),
              width: isSel ? 1.5 : 1.0,
            ),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: isSel
                    ? AppColors.primary
                    : AppColors.textSecondaryColor(context),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLivePreviewCard() {
    final sampleFirst = _formatBates(0);
    final sampleLast = _formatBates(_pageCount > 0 ? _pageCount - 1 : 0);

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
                'Sequence Preview',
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
                  '$_pageCount Pages Total',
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
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surfaceCardColor(context),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.borderColor(context)),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Page 1 Stamp:',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                    Text(
                      sampleFirst,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
                const Divider(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Page $_pageCount Stamp:',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                    Text(
                      sampleLast,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: AppColors.deepPurple,
                      ),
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
}
