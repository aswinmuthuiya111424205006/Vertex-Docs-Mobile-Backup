import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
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
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/pdf_success_result_sheet.dart';

class SignPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const SignPdfScreen({
    super.key,
    this.initialFile,
    this.initialFileName,
  });

  @override
  State<SignPdfScreen> createState() => _SignPdfScreenState();
}

class _SignPdfScreenState extends State<SignPdfScreen> with SingleTickerProviderStateMixin {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  late TabController _tabController;

  // Visual Signature State
  int _targetPage = 1;
  double _x = 100;
  double _y = 200;
  double _width = 180;
  final double _height = 60;
  double _rotation = 0;
  String _visualMode = 'draw'; // 'draw' | 'saved' | 'image' | 'initials'
  final List<Offset?> _drawnPoints = [];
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
          final defaultSig = sigs.firstWhere((s) => s.isDefault, orElse: () => sigs.first);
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
      final base64Str = commaIdx != -1 ? sig.imageData.substring(commaIdx + 1) : sig.imageData;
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
  final _reasonController = TextEditingController(text: 'I have reviewed and approve this document');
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
    if (_drawnPoints.isEmpty) return null;
    const width = 400.0;
    const height = 180.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, width, height));

    final paint = Paint()
      ..color = const Color(0xFF101638)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.5;

    for (int i = 0; i < _drawnPoints.length - 1; i++) {
      if (_drawnPoints[i] != null && _drawnPoints[i + 1] != null) {
        canvas.drawLine(_drawnPoints[i]!, _drawnPoints[i + 1]!, paint);
      }
    }

    final picture = recorder.endRecording();
    final img = await picture.toImage(width.toInt(), height.toInt());
    final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
    return byteData?.buffer.asUint8List();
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
          throw Exception('Please select a PKCS#12 (.pfx/.p12) digital certificate file.');
        }
        sigModel = PdfSignatureModel(
          type: 'digital',
          pageNumber: _targetPage,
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
            throw Exception('Please draw your signature on the signature pad before applying.');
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
          x: _x,
          y: _y,
          width: _width,
          height: _height,
          rotation: _rotation,
          signatureBytes: sigBytes,
          initials: _visualMode == 'initials' ? _initialsController.text : null,
        );
      }

      final outName = 'Signed_${_fileName?.replaceAll('.pdf', '') ?? 'document'}';
      final result = await LocalPdfService.signPdf(
        file: _selectedFile!,
        signature: sigModel,
        outputTitle: outName,
      );

      if (!mounted) return;
      context.read<DocumentProvider>().loadDocuments();

      await PdfSuccessResultSheet.show(
        context,
        toolTitle: isDigital ? 'Digital Signature (X.509)' : 'Visual E-Signature',
        document: result.document,
        pageCount: result.pageCount,
        customNote: isDigital
            ? 'Cryptographic X.509 signature embedded with SHA-256 digest & PKCS#12 credentials.'
            : 'Visual electronic signature placed on page $_targetPage.',
      );
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = e.toString().replaceAll('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Sign PDF', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18, color: Colors.white)),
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
          labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          tabs: const [
            Tab(icon: Icon(Icons.draw_rounded, size: 18), text: 'Visual E-Signature'),
            Tab(icon: Icon(Icons.verified_user_rounded, size: 18), text: 'Digital Certificate (X.509)'),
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
                return isDigital ? _buildDigitalSignaturePanel() : _buildVisualSignaturePanel();
              },
            ),
            const SizedBox(height: 20),

            // Placement and Page Controls
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.tune_rounded, color: AppColors.primary, size: 20),
                      SizedBox(width: 8),
                      Text(
                        'Signature Placement & Target Page',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.textPrimary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Expanded(
                        child: Text('Target Page', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppColors.background,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: DropdownButton<int>(
                          value: _targetPage.clamp(1, _pageCount > 0 ? _pageCount : 1),
                          underline: const SizedBox(),
                          isDense: true,
                          items: List.generate(
                            _pageCount > 0 ? _pageCount : 1,
                            (index) => DropdownMenuItem(
                              value: index + 1,
                              child: Text('Page ${index + 1} of ${_pageCount > 0 ? _pageCount : 1}', style: const TextStyle(fontSize: 12)),
                            ),
                          ),
                          onChanged: (val) {
                            if (val != null) setState(() => _targetPage = val);
                          },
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
                            Text('X Position: ${_x.toInt()} pt', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                            Slider(
                              value: _x,
                              min: 0,
                              max: 400,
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
                            Text('Y Position: ${_y.toInt()} pt', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                            Slider(
                              value: _y,
                              min: 0,
                              max: 700,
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
                            Text('Stamp Width: ${_width.toInt()} pt', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                            Slider(
                              value: _width,
                              min: 80,
                              max: 300,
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
                            Text('Rotation: ${_rotation.toInt()}°', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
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
                    const Icon(Icons.error_outline_rounded, color: AppColors.error, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(fontSize: 12, color: AppColors.error, fontWeight: FontWeight.w600),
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
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  elevation: 0,
                ),
                child: _isProcessing
                    ? const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          ),
                          SizedBox(width: 12),
                          Text('Applying Signature...', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        ],
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(_tabController.index == 1 ? Icons.verified_user_rounded : Icons.draw_rounded, size: 20),
                          const SizedBox(width: 8),
                          Text(
                            _tabController.index == 1 ? 'Sign with Digital Certificate' : 'Apply Visual E-Signature',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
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
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.border, width: 1.5),
          boxShadow: AppColors.subtleShadow,
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF7C3AED).withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.draw_rounded, size: 36, color: Color(0xFF7C3AED)),
            ),
            const SizedBox(height: 16),
            const Text(
              'Select PDF Document to Sign',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.text),
            ),
            const SizedBox(height: 6),
            const Text(
              'Choose from Phone Storage or Local Vault',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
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
            border: Border.all(color: AppColors.secondary.withValues(alpha: 0.2)),
          ),
          child: const Row(
            children: [
              Icon(Icons.info_outline_rounded, color: AppColors.secondary, size: 20),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Visual electronic signatures provide document representation stamps. For cryptographic non-repudiation, use Digital Certificate.',
                  style: TextStyle(fontSize: 11, color: AppColors.textSecondary, height: 1.3),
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
          Container(
            height: 180,
            width: double.infinity,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Stack(
                children: [
                  GestureDetector(
                    onPanUpdate: (details) {
                      final renderBox = context.findRenderObject() as RenderBox?;
                      if (renderBox != null) {
                        setState(() {
                          _drawnPoints.add(details.localPosition);
                        });
                      }
                    },
                    onPanEnd: (_) => setState(() => _drawnPoints.add(null)),
                    child: CustomPaint(
                      painter: _SignatureCanvasPainter(_drawnPoints),
                      size: const Size(double.infinity, 180),
                    ),
                  ),
                  if (_drawnPoints.isEmpty)
                    const Center(
                      child: Text(
                        'Draw signature here using finger or stylus',
                        style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                      ),
                    ),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: IconButton(
                      icon: const Icon(Icons.refresh_rounded, size: 20, color: AppColors.textSecondary),
                      tooltip: 'Clear canvas',
                      onPressed: () => setState(() => _drawnPoints.clear()),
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
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: _loadingSavedSignatures
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: CircularProgressIndicator(color: AppColors.primary),
                    ),
                  )
                : _savedSignatures.isEmpty
                    ? Column(
                        children: [
                          const Icon(Icons.draw_rounded, size: 36, color: AppColors.textMuted),
                          const SizedBox(height: 8),
                          const Text('No saved signatures found in your account.', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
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
                              const Text('Select Signature to Stamp', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                              TextButton(
                                onPressed: () async {
                                  await SignaturesManagementSheet.show(context);
                                  _loadSavedSignatures();
                                },
                                child: const Text('Manage', style: TextStyle(fontSize: 12)),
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
                                final isSelected = _selectedSavedSignatureId == sig.id;
                                return GestureDetector(
                                  onTap: () => _selectSavedSignature(sig),
                                  child: Container(
                                    width: 140,
                                    margin: const EdgeInsets.only(right: 12),
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: isSelected ? AppColors.primary.withValues(alpha: 0.08) : AppColors.background,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: isSelected ? AppColors.primary : AppColors.border,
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
                                            color: isSelected ? AppColors.primary : AppColors.text,
                                          ),
                                        ),
                                        if (sig.isDefault)
                                          const Text('(Default)', style: TextStyle(fontSize: 10, color: AppColors.primary)),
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
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                if (_uploadedImageBytes != null) ...[
                  Image.memory(_uploadedImageBytes!, height: 80, fit: BoxFit.contain),
                  const SizedBox(height: 8),
                  Text(_uploadedImageName ?? 'Signature.png', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 10),
                ],
                OutlinedButton.icon(
                  onPressed: _pickSignatureImage,
                  icon: const Icon(Icons.upload_file_rounded, size: 18),
                  label: Text(_uploadedImageBytes == null ? 'Upload Signature Image (PNG/JPG)' : 'Change Signature Image'),
                ),
              ],
            ),
          ),
        ] else if (_visualMode == 'initials') ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: TextField(
              controller: _initialsController,
              decoration: InputDecoration(
                labelText: 'Initials Text',
                hintText: 'e.g. A.K. or J.D.',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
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
          child: const Row(
            children: [
              Icon(Icons.verified_user_rounded, color: AppColors.success, size: 20),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Cryptographic X.509 digital signature with PKCS#12 (.pfx/.p12) credentials. Generates official tamper-evident signature.',
                  style: TextStyle(fontSize: 11, color: AppColors.textSecondary, height: 1.3),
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
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('PKCS#12 Digital Certificate (.pfx / .p12)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _certFileName ?? 'No certificate file selected',
                      style: TextStyle(fontSize: 12, color: _certFileName != null ? AppColors.textPrimary : AppColors.textSecondary),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _pickCertificateFile,
                    icon: const Icon(Icons.key_rounded, size: 16),
                    label: Text(_certFileName == null ? 'Select .pfx' : 'Change'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _certPasswordController,
                obscureText: _obscureCertPassword,
                decoration: InputDecoration(
                  labelText: 'Certificate Private Key Password',
                  hintText: 'Enter password to unlock .pfx certificate',
                  suffixIcon: IconButton(
                    icon: Icon(_obscureCertPassword ? Icons.visibility_off_rounded : Icons.visibility_rounded, size: 18),
                    onPressed: () => setState(() => _obscureCertPassword = !_obscureCertPassword),
                  ),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _reasonController,
                decoration: InputDecoration(
                  labelText: 'Signing Reason',
                  hintText: 'e.g. Legal Acceptance, Document Approval',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _locationController,
                      decoration: InputDecoration(
                        labelText: 'Location',
                        hintText: 'City, Country',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _contactController,
                      decoration: InputDecoration(
                        labelText: 'Contact / Email',
                        hintText: 'signer@example.com',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
}

class _SignatureCanvasPainter extends CustomPainter {
  final List<Offset?> points;

  _SignatureCanvasPainter(this.points);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF101638)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.0;

    for (int i = 0; i < points.length - 1; i++) {
      if (points[i] != null && points[i + 1] != null) {
        canvas.drawLine(points[i]!, points[i + 1]!, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SignatureCanvasPainter oldDelegate) => true;
}
