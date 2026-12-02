import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../documents/providers/document_provider.dart';
import '../../profile/models/saved_signature_model.dart';
import '../../profile/services/signature_api_service.dart';
import '../../profile/screens/signatures_management_sheet.dart';
import '../services/local_pdf_service.dart';
import '../utils/signature_trimmer.dart';
import '../widgets/interactive_pdf_overlay_preview.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/pdf_success_result_sheet.dart';

class SignPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const SignPdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<SignPdfScreen> createState() => _SignPdfScreenState();
}

class _SignPdfScreenState extends State<SignPdfScreen>
    with SingleTickerProviderStateMixin {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  late TabController _tabController;

  // Visual Signature State
  int _targetPage = 1;
  bool _applyToAllPages = false;
  double _x = 100;
  double _y = 200;
  double _width = 180;
  double _height = 60;
  double _rotation = 0;
  String _visualMode = 'draw'; // 'draw' | 'saved' | 'image' | 'initials'
  final List<List<Offset>> _strokes = [];
  List<Offset> _currentStroke = [];
  Color _signatureColor = const Color(0xFF111827); // Default black ink
  Uint8List? _uploadedImageBytes;
  String? _uploadedImageName;
  final _initialsController = TextEditingController(text: 'A.K.');

  // Saved Signatures State
  List<SavedSignatureModel> _savedSignatures = [];
  bool _loadingSavedSignatures = false;
  String? _selectedSavedSignatureId;

  Future<void> _loadSavedSignatures() async {
    setState(() => _loadingSavedSignatures = true);
    try {
      final sigs = await SignatureApiService.getSignatures();
      if (mounted) {
        setState(() {
          _savedSignatures = sigs;
          _loadingSavedSignatures = false;
        });
        if (sigs.isNotEmpty && _selectedSavedSignatureId == null) {
          final defaultSig = sigs.firstWhere(
            (s) => s.isDefault,
            orElse: () => sigs.first,
          );
          _selectSavedSignature(defaultSig);
        }
      }
    } catch (_) {
      if (mounted) setState(() => _loadingSavedSignatures = false);
    }
  }

  void _selectSavedSignature(SavedSignatureModel sig) {
    try {
      final commaIdx = sig.imageData.indexOf(',');
      final base64Str = commaIdx != -1
          ? sig.imageData.substring(commaIdx + 1)
          : sig.imageData;
      final bytes = base64Decode(base64Str);
      setState(() {
        _selectedSavedSignatureId = sig.id;
        _uploadedImageBytes = bytes;
      });
    } catch (_) {}
  }

  // Digital Signature State
  String? _certFileName;
  Uint8List? _certBytes;
  final _certPasswordController = TextEditingController();
  final _reasonController = TextEditingController(
    text: 'I have reviewed and approve this document',
  );
  final _locationController = TextEditingController(text: 'Verified Device');
  final _contactController = TextEditingController();
  bool _obscureCertPassword = true;

  bool _isProcessing = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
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
    _tabController.dispose();
    _initialsController.dispose();
    _certPasswordController.dispose();
    _reasonController.dispose();
    _locationController.dispose();
    _contactController.dispose();
    super.dispose();
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _errorMessage = null;
    });

    final size = await file.length();
    final pages = await LocalPdfService.getPageCount(file);
    if (mounted) {
      setState(() {
        _fileSize = size;
        _pageCount = pages;
        _targetPage = pages > 0 ? pages : 1; // Default to last page
      });
    }
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF Document to Sign',
    );
    if (choice == null || !mounted) return;

    if (choice == PdfSourceChoice.localVault) {
      final docs = await LocalVaultPdfPickerModal.show(context);
      if (docs != null && docs.isNotEmpty && docs.first.storagePath != null) {
        final f = File(docs.first.storagePath!);
        if (await f.exists()) {
          await _loadFile(f, docs.first.fileName, 'Local Vault');
        }
      }
    } else {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (files.isNotEmpty && files.first.path != null) {
        final f = File(files.first.path!);
        await _loadFile(f, files.first.name, 'Phone Storage');
      }
    }
  }

  Future<void> _pickSignatureImage() async {
    final res = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['png', 'jpg', 'jpeg'],
    );
    if (res.isNotEmpty && res.first.path != null) {
      final f = File(res.first.path!);
      final bytes = await f.readAsBytes();
      setState(() {
        _uploadedImageBytes = bytes;
        _uploadedImageName = res.first.name;
      });
    }
  }

  Future<void> _pickCertificateFile() async {
    final res = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pfx', 'p12'],
    );
    if (res.isNotEmpty && res.first.path != null) {
      final f = File(res.first.path!);
      final bytes = await f.readAsBytes();
      setState(() {
        _certFileName = res.first.name;
        _certBytes = bytes;
      });
    }
  }

  Future<Uint8List?> _renderDrawnPointsToBytes() async {
    if (_strokes.isEmpty) return null;
    final points = <Offset?>[];
    for (final stroke in _strokes) {
      points.addAll(stroke);
      points.add(null);
    }
    return await SignatureTrimmer.renderTrimmedSignaturePng(
      points: points,
      strokeColor: _signatureColor,
      strokeWidth: 3.5,
      padding: 10.0,
    );
  }

  Future<void> _handleSign() async {
    if (_selectedFile == null) {
      setState(() => _errorMessage = 'Please select a PDF document first.');
      return;
    }

    final isDigital = _tabController.index == 1;

    setState(() {
      _isProcessing = true;
      _errorMessage = null;
    });

    try {
      PdfSignatureModel sigModel;

      if (isDigital) {
        if (_certBytes == null) {
          throw Exception(
            'Please select a PKCS#12 (.pfx/.p12) digital certificate file.',
          );
        }
        sigModel = PdfSignatureModel(
          type: 'digital',
          pageNumber: _targetPage,
          applyToAllPages: _applyToAllPages,
          x: _x,
          y: _y,
          width: _width,
          height: _height,
          rotation: _rotation,
          certificateBytes: _certBytes,
          certificatePassword: _certPasswordController.text,
          reason: _reasonController.text,
          location: _locationController.text,
          contactInfo: _contactController.text,
        );
      } else {
        Uint8List? sigBytes;
        if (_visualMode == 'draw') {
          sigBytes = await _renderDrawnPointsToBytes();
          if (sigBytes == null) {
            throw Exception(
              'Please draw your signature on the signature pad before applying.',
            );
          }
        } else if (_visualMode == 'image' || _visualMode == 'saved') {
          sigBytes = _uploadedImageBytes;
          if (sigBytes == null) {
            throw Exception('Please select or upload a signature image.');
          }
        }

        sigModel = PdfSignatureModel(
          type: 'visual',
          pageNumber: _targetPage,
          applyToAllPages: _applyToAllPages,
          x: _x,
          y: _y,
          width: _width,
          height: _height,
          rotation: _rotation,
          signatureBytes: sigBytes,
          initials: _visualMode == 'initials' ? _initialsController.text : null,
        );
      }

      final outName =
          'Signed_${_fileName?.replaceAll('.pdf', '') ?? 'document'}';
      final result = await LocalPdfService.signPdf(
        file: _selectedFile!,
        signature: sigModel,
        outputTitle: outName,
      );

      if (!mounted) return;
      context.read<DocumentProvider>().loadDocuments();

      await PdfSuccessResultSheet.show(
        context,
        toolTitle: isDigital
            ? 'Digital Signature (X.509)'
            : 'Visual E-Signature',
        document: result.document,
        pageCount: result.pageCount,
        customNote: isDigital
            ? 'Cryptographic X.509 signature embedded with SHA-256 digest & PKCS#12 credentials.'
            : 'Visual electronic signature placed on page $_targetPage.',
      );
    } catch (e) {
      if (mounted) {
        setState(
          () => _errorMessage = e.toString().replaceAll('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(
        title: const Text(
          'Sign PDF',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 18,
            color: Colors.white,
          ),
        ),
        backgroundColor: AppColors.darkNavy,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: AppColors.primary,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          labelStyle: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 13,
          ),
          tabs: const [
            Tab(
              icon: Icon(Icons.draw_rounded, size: 18),
              text: 'Visual E-Signature',
            ),
            Tab(
              icon: Icon(Icons.verified_user_rounded, size: 18),
              text: 'Digital Certificate (X.509)',
            ),
          ],
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_selectedFile == null)
              _buildPickFileCard()
            else
              PdfFilePickerHeader(
                file: _selectedFile!,
                fileName: _fileName ?? 'Document.pdf',
                fileSize: _fileSize,
                pageCount: _pageCount,
                sourceLabel: _sourceLabel,
                onChangeFile: _pickFile,
              ),
            const SizedBox(height: 20),

            // Tab-specific contents
            AnimatedBuilder(
              animation: _tabController,
              builder: (ctx, _) {
                final isDigital = _tabController.index == 1;
                return isDigital
                    ? _buildDigitalSignaturePanel()
                    : _buildVisualSignaturePanel();
              },
            ),
            const SizedBox(height: 20),

            // Placement and Page Controls
            if (_selectedFile != null) ...[
              InteractivePdfOverlayPreview(
                pdfFile: _selectedFile,
                currentPage: _targetPage,
                elementX: _x,
                elementY: _y,
                elementWidth: _width,
                elementHeight: _height,
                elementRotation: _rotation,
                totalPages: _pageCount,
                label: 'Signature',
                overlayChild: _buildSignatureOverlayThumbnail(),
                onElementChanged: (rect) {
                  setState(() {
                    _x = rect.left;
                    _y = rect.top;
                    _width = rect.width;
                    _height = rect.height;
                  });
                },
                onPageChanged: (page) {
                  setState(() => _targetPage = page);
                },
              ),
              const SizedBox(height: 16),
            ],

            Container(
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
                      const Icon(
                        Icons.tune_rounded,
                        color: AppColors.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Signature Position Fine-Tuning',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: AppColors.textColor(context),
                          ),
                        ),
                      ),
                      Switch(
                        value: _applyToAllPages,
                        activeThumbColor: AppColors.primary,
                        onChanged: (v) => setState(() => _applyToAllPages = v),
                      ),
                      const Text(
                        'All Pages',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'X Position: ${_x.toInt()} pt',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondaryColor(context),
                              ),
                            ),
                            Slider(
                              value: _x.clamp(0, 500),
                              min: 0,
                              max: 500,
                              activeColor: AppColors.primary,
                              onChanged: (v) => setState(() => _x = v),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Y Position: ${_y.toInt()} pt',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondaryColor(context),
                              ),
                            ),
                            Slider(
                              value: _y.clamp(0, 800),
                              min: 0,
                              max: 800,
                              activeColor: AppColors.primary,
                              onChanged: (v) => setState(() => _y = v),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Stamp Width: ${_width.toInt()} pt',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondaryColor(context),
                              ),
                            ),
                            Slider(
                              value: _width.clamp(60, 400),
                              min: 60,
                              max: 400,
                              activeColor: AppColors.primary,
                              onChanged: (v) => setState(() => _width = v),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Rotation: ${_rotation.toInt()}°',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondaryColor(context),
                              ),
                            ),
                            Slider(
                              value: _rotation,
                              min: 0,
                              max: 270,
                              divisions: 3,
                              activeColor: AppColors.primary,
                              onChanged: (v) => setState(() => _rotation = v),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            if (_errorMessage != null)
              Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.error.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.error),
                ),
                child: Row(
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
                          fontSize: 12,
                          color: AppColors.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Sign Button
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                onPressed: _isProcessing ? null : _handleSign,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: 0,
                ),
                child: _isProcessing
                    ? const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          ),
                          SizedBox(width: 12),
                          Text(
                            'Applying Signature...',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                        ],
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            _tabController.index == 1
                                ? Icons.verified_user_rounded
                                : Icons.draw_rounded,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _tabController.index == 1
                                ? 'Sign with Digital Certificate'
                                : 'Apply Visual E-Signature',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPickFileCard() {
    return GestureDetector(
      onTap: _pickFile,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
        decoration: BoxDecoration(
          color: AppColors.surfaceCardColor(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.borderColor(context), width: 1.5),
          boxShadow: AppColors.subtleShadow,
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.draw_rounded,
                size: 36,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Select PDF Document to Sign',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppColors.textColor(context),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Choose from Phone Storage or Local Vault',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVisualSignaturePanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Visual E-Sign Notice
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF7855FF).withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: AppColors.secondary.withValues(alpha: 0.2),
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.info_outline_rounded,
                color: AppColors.secondary,
                size: 20,
              ),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Visual electronic signatures provide document representation stamps. For cryptographic non-repudiation, use Digital Certificate.',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondaryColor(context),
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Visual Signature Mode Chips
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Draw Signature'),
              selected: _visualMode == 'draw',
              onSelected: (v) => setState(() => _visualMode = 'draw'),
            ),
            ChoiceChip(
              label: const Text('Saved Signatures'),
              selected: _visualMode == 'saved',
              onSelected: (v) {
                setState(() => _visualMode = 'saved');
                _loadSavedSignatures();
              },
            ),
            ChoiceChip(
              label: const Text('Upload Image'),
              selected: _visualMode == 'image',
              onSelected: (v) => setState(() => _visualMode = 'image'),
            ),
            ChoiceChip(
              label: const Text('Initials Stamp'),
              selected: _visualMode == 'initials',
              onSelected: (v) => setState(() => _visualMode = 'initials'),
            ),
          ],
        ),
        const SizedBox(height: 14),

        if (_visualMode == 'draw') ...[
          // Color Selector Row & Action Controls
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.surfaceCardColor(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.borderColor(context)),
            ),
            child: Row(
              children: [
                Text(
                  'Ink Color:',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
                const SizedBox(width: 8),
                for (final color in [
                  const Color(0xFF111827), // Black
                  const Color(0xFF1D4ED8), // Blue
                  const Color(0xFFDC2626), // Red
                  const Color(0xFFEC4899), // Pink
                ])
                  GestureDetector(
                    onTap: () => setState(() => _signatureColor = color),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _signatureColor == color
                              ? AppColors.primary
                              : Colors.transparent,
                          width: 2.5,
                        ),
                        boxShadow: [
                          if (_signatureColor == color)
                            BoxShadow(
                              color: color.withValues(alpha: 0.4),
                              blurRadius: 6,
                              spreadRadius: 1,
                            ),
                        ],
                      ),
                    ),
                  ),
                const Spacer(),
                IconButton(
                  icon: Icon(
                    Icons.undo_rounded,
                    size: 20,
                    color: AppColors.textSecondaryColor(context),
                  ),
                  tooltip: 'Undo last stroke',
                  onPressed: _strokes.isNotEmpty
                      ? () => setState(() => _strokes.removeLast())
                      : null,
                ),
                IconButton(
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 20,
                    color: AppColors.textSecondaryColor(context),
                  ),
                  tooltip: 'Clear signature',
                  onPressed: _strokes.isNotEmpty
                      ? () => setState(() => _strokes.clear())
                      : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Container(
            height: 180,
            width: double.infinity,
            decoration: BoxDecoration(
              color: AppColors.surfaceCardColor(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.borderColor(context)),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Stack(
                children: [
                  GestureDetector(
                    onPanStart: (details) {
                      setState(() {
                        _currentStroke = [details.localPosition];
                        _strokes.add(_currentStroke);
                      });
                    },
                    onPanUpdate: (details) {
                      setState(() {
                        _currentStroke.add(details.localPosition);
                      });
                    },
                    onPanEnd: (_) {
                      setState(() {
                        _currentStroke = [];
                      });
                    },
                    child: CustomPaint(
                      painter: _MultiStrokeCanvasPainter(
                        _strokes,
                        _signatureColor,
                      ),
                      size: const Size(double.infinity, 180),
                    ),
                  ),
                  if (_strokes.isEmpty)
                    Center(
                      child: Text(
                        'Draw signature here using finger or stylus',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondaryColor(context),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ] else if (_visualMode == 'saved') ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surfaceCardColor(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.borderColor(context)),
            ),
            child: _loadingSavedSignatures
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: CircularProgressIndicator(
                        color: AppColors.primary,
                      ),
                    ),
                  )
                : _savedSignatures.isEmpty
                ? Column(
                    children: [
                      Icon(
                        Icons.draw_rounded,
                        size: 36,
                        color: AppColors.textMutedColor(context),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'No saved signatures found in your account.',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondaryColor(context),
                        ),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: () async {
                          await SignaturesManagementSheet.show(context);
                          _loadSavedSignatures();
                        },
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Add Saved Signature'),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Select Signature to Stamp',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                          TextButton(
                            onPressed: () async {
                              await SignaturesManagementSheet.show(context);
                              _loadSavedSignatures();
                            },
                            child: const Text(
                              'Manage',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 80,
                        child: ListView.builder(
                          scrollDirection: Axis.horizontal,
                          itemCount: _savedSignatures.length,
                          itemBuilder: (ctx, idx) {
                            final sig = _savedSignatures[idx];
                            final isSelected =
                                _selectedSavedSignatureId == sig.id;
                            return GestureDetector(
                              onTap: () => _selectSavedSignature(sig),
                              child: Container(
                                width: 140,
                                margin: const EdgeInsets.only(right: 12),
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? AppColors.primary.withValues(
                                          alpha: 0.08,
                                        )
                                      : AppColors.background,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isSelected
                                        ? AppColors.primary
                                        : AppColors.borderColor(context),
                                    width: isSelected ? 2.0 : 1.0,
                                  ),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      sig.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                        color: isSelected
                                            ? AppColors.primary
                                            : AppColors.textColor(context),
                                      ),
                                    ),
                                    if (sig.isDefault)
                                      const Text(
                                        '(Default)',
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: AppColors.primary,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
          ),
        ] else if (_visualMode == 'image') ...[
          Container(
            padding: const EdgeInsets.all(16),
            width: double.infinity,
            decoration: BoxDecoration(
              color: AppColors.surfaceCardColor(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.borderColor(context)),
            ),
            child: Column(
              children: [
                if (_uploadedImageBytes != null) ...[
                  Image.memory(
                    _uploadedImageBytes!,
                    height: 80,
                    fit: BoxFit.contain,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _uploadedImageName ?? 'Signature.png',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                OutlinedButton.icon(
                  onPressed: _pickSignatureImage,
                  icon: const Icon(Icons.upload_file_rounded, size: 18),
                  label: Text(
                    _uploadedImageBytes == null
                        ? 'Upload Signature Image (PNG/JPG)'
                        : 'Change Signature Image',
                  ),
                ),
              ],
            ),
          ),
        ] else if (_visualMode == 'initials') ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surfaceCardColor(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.borderColor(context)),
            ),
            child: TextField(
              style: TextStyle(color: AppColors.textColor(context)),
              controller: _initialsController,
              decoration: InputDecoration(
                labelText: 'Initials Text',
                hintText: 'e.g. A.K. or J.D.',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildDigitalSignaturePanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Digital Certificate Notice
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF16A36A).withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.success.withValues(alpha: 0.2)),
          ),
          child: Row(
            children: [
              Icon(
                Icons.verified_user_rounded,
                color: AppColors.success,
                size: 20,
              ),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Cryptographic X.509 digital signature with PKCS#12 (.pfx/.p12) credentials. Generates official tamper-evident signature.',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondaryColor(context),
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Certificate File Picker Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surfaceCardColor(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.borderColor(context)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'PKCS#12 Digital Certificate (.pfx / .p12)',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _certFileName ?? 'No certificate file selected',
                      style: TextStyle(
                        fontSize: 12,
                        color: _certFileName != null
                            ? AppColors.textColor(context)
                            : AppColors.textSecondaryColor(context),
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _pickCertificateFile,
                    icon: const Icon(Icons.key_rounded, size: 16),
                    label: Text(
                      _certFileName == null ? 'Select .pfx' : 'Change',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                style: TextStyle(color: AppColors.textColor(context)),
                controller: _certPasswordController,
                obscureText: _obscureCertPassword,
                decoration: InputDecoration(
                  labelText: 'Certificate Private Key Password',
                  hintText: 'Enter password to unlock .pfx certificate',
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureCertPassword
                          ? Icons.visibility_off_rounded
                          : Icons.visibility_rounded,
                      size: 18,
                    ),
                    onPressed: () => setState(
                      () => _obscureCertPassword = !_obscureCertPassword,
                    ),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                style: TextStyle(color: AppColors.textColor(context)),
                controller: _reasonController,
                decoration: InputDecoration(
                  labelText: 'Signing Reason',
                  hintText: 'e.g. Legal Acceptance, Document Approval',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      style: TextStyle(color: AppColors.textColor(context)),
                      controller: _locationController,
                      decoration: InputDecoration(
                        labelText: 'Location',
                        hintText: 'City, Country',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      style: TextStyle(color: AppColors.textColor(context)),
                      controller: _contactController,
                      decoration: InputDecoration(
                        labelText: 'Contact / Email',
                        hintText: 'signer@example.com',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSignatureOverlayThumbnail() {
    if (_visualMode == 'draw') {
      if (_strokes.isEmpty) {
        return const Center(
          child: Text(
            'Signature',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13,
              color: AppColors.primary,
            ),
          ),
        );
      }
      return ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: CustomPaint(
          painter: _MultiStrokeCanvasPainter(_strokes, _signatureColor),
          size: Size.infinite,
        ),
      );
    } else if ((_visualMode == 'image' || _visualMode == 'saved') &&
        _uploadedImageBytes != null) {
      return Image.memory(_uploadedImageBytes!, fit: BoxFit.contain);
    } else if (_visualMode == 'initials' &&
        _initialsController.text.isNotEmpty) {
      return Center(
        child: Text(
          _initialsController.text,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 18,
            color: Color(0xFF5425E8),
            fontStyle: FontStyle.italic,
          ),
        ),
      );
    }
    return const Center(
      child: Icon(Icons.draw_rounded, color: AppColors.primary, size: 28),
    );
  }
}

class _MultiStrokeCanvasPainter extends CustomPainter {
  final List<List<Offset>> strokes;
  final Color color;

  _MultiStrokeCanvasPainter(this.strokes, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 3.0
      ..style = PaintingStyle.stroke;

    for (final stroke in strokes) {
      if (stroke.length == 1) {
        canvas.drawCircle(stroke.first, 1.5, paint..style = PaintingStyle.fill);
        paint.style = PaintingStyle.stroke;
      } else {
        for (int i = 0; i < stroke.length - 1; i++) {
          canvas.drawLine(stroke[i], stroke[i + 1], paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MultiStrokeCanvasPainter oldDelegate) => true;
}
