import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/providers/document_provider.dart';
import '../services/page_layout_engine.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/multi_document_result_sheet.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

/// Screen for detecting and correcting rotation skew in scanned PDF documents.
class DeskewPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const DeskewPdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<DeskewPdfScreen> createState() => _DeskewPdfScreenState();
}

class _DeskewPdfScreenState extends State<DeskewPdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  double _angleDegrees = 0.0;
  bool _isDetectingSkew = false;
  double _detectedAngle = 0.0;

  bool _isProcessing = false;
  double _processingProgress = 0.0;
  String _processingStep = '';

  final TextEditingController _outputTitleController = TextEditingController(
    text: 'Deskewed_Document',
  );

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
    _outputTitleController.dispose();
    super.dispose();
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _fileSize = file.existsSync() ? file.lengthSync() : 0;
      _isDetectingSkew = true;
    });

    try {
      final doc = sf.PdfDocument(inputBytes: file.readAsBytesSync());
      final count = doc.pages.count;
      doc.dispose();
      if (mounted) {
        setState(() {
          _pageCount = count;
          _outputTitleController.text =
              '${name.replaceAll('.pdf', '')}_deskewed';
        });
      }
    } catch (_) {}

    // Auto-detect skew angle
    try {
      final angle = await DeskewPdfEngine.detectSkewAngle(file);
      if (mounted) {
        setState(() {
          _detectedAngle = angle;
          _angleDegrees = angle;
          _isDetectingSkew = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isDetectingSkew = false);
    }
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF to Deskew',
      subtitle: 'Detect and correct tilted or crooked scanned pages.',
    );
    if (choice == null || !mounted) return;

    if (choice == PdfSourceChoice.deviceStorage) {
      final pickedFiles = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (pickedFiles.isNotEmpty && pickedFiles.first.path != null) {
        _loadFile(
          File(pickedFiles.first.path!),
          pickedFiles.first.name,
          'Phone Storage',
        );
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

  Future<void> _executeDeskew() async {
    if (_selectedFile == null || _isProcessing) return;

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.05;
      _processingStep = 'Applying skew counter-rotation...';
    });

    try {
      final result = await DeskewPdfEngine.deskewPdf(
        file: _selectedFile!,
        angleDegrees: _angleDegrees,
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

      if (!mounted) return;
      final docProvider = Provider.of<DocumentProvider>(context, listen: false);
      await docProvider.loadDocuments();

      setState(() => _isProcessing = false);

      if (!mounted) return;
      MultiDocumentResultSheet.show(
        context,
        title: 'Document Deskewed Successfully!',
        subtitle:
            'Corrected ${result.pageCount} pages by ${_angleDegrees.toStringAsFixed(1)}° counter-rotation without edge clipping.',
        documents: [result.document],
        executionTelemetry:
            'Processed ${result.pageCount} pages (${FileUtils.formatBytes(result.sizeBytes)})',
        onDone: () => Navigator.of(context).pop(),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Deskew failed: $e'),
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
        title: 'Deskew PDF',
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
              icon: Icons.straighten_rounded,
              title: 'Correct Scanned Document Skew',
              subtitle: 'Straighten crooked, slanted, and misaligned scanned PDF pages with automatic baseline detection or precision manual counter-rotation.',
              highlightPills: const [
                'Automatic Detection',
                'Precision Angle Slider',
                'Zero-Clipping Scale',
                'Lossless Vector Quality',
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
                  _buildDetectionCard(),
                  const SizedBox(height: 16),
                  _buildAngleAdjustmentCard(),
                  const SizedBox(height: 16),
                  _buildPreviewComparisonCard(),
                  const SizedBox(height: 16),
                  _buildOutputTitleCard(),
                ],
              ),
            ),
          if (_selectedFile != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: FixedBottomActionBar(
                label: 'Deskew PDF (${_angleDegrees.toStringAsFixed(1)}°)',
                icon: Icons.done_all_rounded,
                isLoading: _isProcessing,
                onPressed: _executeDeskew,
              ),
            ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Deskewing Pages',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildDetectionCard() {
    return Container(
      padding: const EdgeInsets.all(16),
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
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.auto_fix_high_rounded,
              color: AppColors.primary,
              size: 24,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Automated Skew Detection',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textColor(context),
                  ),
                ),
                const SizedBox(height: 2),
                if (_isDetectingSkew)
                  Text(
                    'Analyzing document baseline...',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondaryColor(context),
                    ),
                  )
                else
                  Text(
                    _detectedAngle.abs() < 0.1
                        ? 'No noticeable skew detected'
                        : 'Detected ${_detectedAngle.toStringAsFixed(1)}° slant',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _detectedAngle.abs() >= 0.1
                          ? AppColors.primary
                          : AppColors.success,
                    ),
                  ),
              ],
            ),
          ),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: AppColors.primary),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            onPressed: () {
              if (_selectedFile != null) {
                _loadFile(_selectedFile!, _fileName ?? 'Doc.pdf', _sourceLabel);
              }
            },
            child: const Text(
              'Re-Detect',
              style: TextStyle(color: AppColors.primary, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAngleAdjustmentCard() {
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Rotation Angle Correction',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textColor(context),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${_angleDegrees >= 0 ? '+' : ''}${_angleDegrees.toStringAsFixed(1)}°',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Slider(
            value: _angleDegrees,
            min: -15.0,
            max: 15.0,
            divisions: 60,
            activeColor: AppColors.primary,
            onChanged: (val) => setState(() => _angleDegrees = val),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '-15.0° (Counter-CW)',
                style: TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondaryColor(context),
                ),
              ),
              TextButton(
                onPressed: () => setState(() => _angleDegrees = 0.0),
                child: const Text(
                  'Reset to 0°',
                  style: TextStyle(fontSize: 12, color: AppColors.primary),
                ),
              ),
              Text(
                '+15.0° (Clockwise)',
                style: TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondaryColor(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Smart Bounding Box Protection: Vertex Docs automatically scales the content so counter-rotation will never clip corners or text off the edge of the page.',
            style: TextStyle(
              fontSize: 11,
              color: AppColors.textSecondaryColor(context),
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewComparisonCard() {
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
            'Live Alignment Simulation',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              // Before
              Expanded(
                child: Column(
                  children: [
                    Text(
                      'Original Skewed',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      height: 100,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceMutedColor(context),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: AppColors.borderColor(context),
                        ),
                      ),
                      child: Center(
                        child: Transform.rotate(
                          angle: (_angleDegrees * 3.1415926 / 180),
                          child: Container(
                            width: 55,
                            height: 75,
                            decoration: BoxDecoration(
                              color: AppColors.surfaceCardColor(context),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: Colors.grey.shade400),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.08),
                                  blurRadius: 4,
                                ),
                              ],
                            ),
                            child: const Center(
                              child: Icon(
                                Icons.description_outlined,
                                color: Colors.grey,
                                size: 28,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              const Icon(Icons.arrow_forward_rounded, color: AppColors.primary),
              const SizedBox(width: 16),
              // After (straightened)
              Expanded(
                child: Column(
                  children: [
                    const Text(
                      'Deskewed Result',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      height: 100,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceMutedColor(context),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: AppColors.borderColor(context),
                        ),
                      ),
                      child: Center(
                        child: Container(
                          width: 55,
                          height: 75,
                          decoration: BoxDecoration(
                            color: AppColors.surfaceCardColor(context),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: AppColors.primary,
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.primary.withValues(
                                  alpha: 0.12,
                                ),
                                blurRadius: 6,
                              ),
                            ],
                          ),
                          child: const Center(
                            child: Icon(
                              Icons.article_rounded,
                              color: AppColors.primary,
                              size: 28,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildOutputTitleCard() {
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
            'Output File Name',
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
              suffixText: '.pdf',
              suffixStyle: const TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.neonGreen,
              ),
              filled: true,
              fillColor: AppColors.surfaceMutedColor(context),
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
}
