import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';

import '../../../core/constants/app_colors.dart';
import '../models/signature_request_models.dart';
import '../services/signature_request_service.dart';
import '../utils/signature_trimmer.dart';
import '../widgets/tool_app_bar.dart';

class RecipientSigningScreen extends StatefulWidget {
  final String tokenHash;
  final String? initialDocumentTitle;

  const RecipientSigningScreen({
    super.key,
    required this.tokenHash,
    this.initialDocumentTitle,
  });

  @override
  State<RecipientSigningScreen> createState() => _RecipientSigningScreenState();
}

class _RecipientSigningScreenState extends State<RecipientSigningScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  RecipientSigningContext? _context;

  final Map<String, String> _fieldValues = {};
  final Map<String, TextEditingController> _fieldControllers = {};
  final List<Offset?> _signaturePoints = [];
  bool _useTypedSignature = false;
  final TextEditingController _typedSigController = TextEditingController();
  bool _consentAccepted = false;

  // OTP state
  final TextEditingController _otpController = TextEditingController();
  bool _isSendingOtp = false;
  bool _isVerifyingOtp = false;
  String? _otpStatusMessage;

  // PDF preview state
  bool _isLoadingPreview = false;
  List<Uint8List> _previewPages = [];

  bool _isDeclining = false;
  final TextEditingController _declineReasonController =
      TextEditingController();
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _loadSigningContext();
  }

  @override
  void dispose() {
    for (final c in _fieldControllers.values) {
      c.dispose();
    }
    _typedSigController.dispose();
    _otpController.dispose();
    _declineReasonController.dispose();
    super.dispose();
  }

  TextEditingController _controllerForField(SignatureFieldItem field) {
    return _fieldControllers.putIfAbsent(
      field.id,
      () => TextEditingController(text: _fieldValues[field.id] ?? ''),
    );
  }

  Future<void> _loadSigningContext() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final ctx = await SignatureRequestService.getSigningContext(
        widget.tokenHash,
      );
      if (!mounted) return;
      setState(() {
        _context = ctx;
        _isLoading = false;
        _typedSigController.text = ctx.recipient.name;
        for (final f in ctx.fields) {
          if (f.fieldType == SignatureFieldType.name &&
              (_fieldValues[f.id]?.isEmpty ?? true)) {
            _fieldValues[f.id] = ctx.recipient.name;
            _controllerForField(f).text = ctx.recipient.name;
          } else if (f.fieldType == SignatureFieldType.date &&
              (_fieldValues[f.id]?.isEmpty ?? true)) {
            final d = DateTime.now().toLocal().toString().split(' ').first;
            _fieldValues[f.id] = d;
            _controllerForField(f).text = d;
          }
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceAll('Exception:', '').trim();
        _isLoading = false;
      });
    }
  }

  Future<void> _requestOtp() async {
    setState(() {
      _isSendingOtp = true;
      _otpStatusMessage = null;
    });
    try {
      final res = await SignatureRequestService.requestOtp(widget.tokenHash);
      if (!mounted) return;
      setState(() {
        _isSendingOtp = false;
        _otpStatusMessage =
            'Verification code dispatched to ${res['maskedEmail'] ?? _context?.recipient.email}.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSendingOtp = false;
        _otpStatusMessage = 'Could not send OTP: $e';
      });
    }
  }

  Future<void> _verifyOtp() async {
    final code = _otpController.text.trim();
    if (code.length != 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter the 6-digit passcode.')),
      );
      return;
    }
    setState(() => _isVerifyingOtp = true);
    try {
      final ok = await SignatureRequestService.verifyOtp(
        widget.tokenHash,
        code,
      );
      if (!mounted) return;
      setState(() => _isVerifyingOtp = false);
      if (ok) {
        await _loadSigningContext();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isVerifyingOtp = false;
        _otpStatusMessage = 'OTP verification failed: $e';
      });
    }
  }

  Future<void> _loadDocumentPreview() async {
    if (_context == null || _isLoadingPreview) return;
    setState(() => _isLoadingPreview = true);
    try {
      final bytes = await SignatureRequestService.downloadPdfBytes(
        _context!.requestId,
        type: _context!.status == RequestStatus.completed
            ? 'completed'
            : 'original',
        token: widget.tokenHash,
      );
      final pages = <Uint8List>[];
      await for (final raster in Printing.raster(bytes, dpi: 100)) {
        pages.add(await raster.toPng());
        if (pages.length >= 6) break;
      }
      if (mounted) {
        setState(() {
          _previewPages = pages;
          _isLoadingPreview = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoadingPreview = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Preview unavailable: $e')));
      }
    }
  }

  Future<void> _downloadCopy({String type = 'completed'}) async {
    if (_context == null) return;
    try {
      final bytes = await SignatureRequestService.downloadPdfBytes(
        _context!.requestId,
        type: type,
        token: widget.tokenHash,
      );
      final dir = await getTemporaryDirectory();
      final clean = _context!.originalFileName.replaceAll(
        RegExp(r'[^a-zA-Z0-9._-]'),
        '_',
      );
      final prefix = type == 'completed' ? 'Signed_' : '';
      final file = File('${dir.path}${Platform.pathSeparator}$prefix$clean');
      await file.writeAsBytes(bytes, flush: true);
      await OpenFilex.open(file.path);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not download document: $e')),
        );
      }
    }
  }

  Future<void> _submitSignature() async {
    if (_context == null) return;

    if (!_consentAccepted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please accept electronic signing consent before submitting.',
          ),
        ),
      );
      return;
    }

    final hasSigField = _context!.fields.any(
      (f) =>
          f.fieldType == SignatureFieldType.signature ||
          f.fieldType == SignatureFieldType.initials,
    );

    if (hasSigField && !_useTypedSignature && _signaturePoints.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please draw your signature or switch to Type Signature.',
          ),
        ),
      );
      return;
    }

    if (hasSigField &&
        _useTypedSignature &&
        _typedSigController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter your full name to generate signature.'),
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      Uint8List? pngBytes;
      if (_useTypedSignature) {
        pngBytes = await SignatureTrimmer.renderTypedSignaturePng(
          typedText: _typedSigController.text.trim(),
          inkColor: const Color(0xFF0F172A),
        );
      } else if (_signaturePoints.isNotEmpty) {
        pngBytes = await SignatureTrimmer.renderTrimmedSignaturePng(
          points: _signaturePoints,
          strokeColor: const Color(0xFF0F172A),
        );
      }

      final sigData = pngBytes != null
          ? 'data:image/png;base64,${base64Encode(pngBytes)}'
          : null;

      final List<Map<String, String>> fvList = [];
      for (final f in _context!.fields) {
        final ctrlVal = _fieldControllers[f.id]?.text ?? _fieldValues[f.id];
        final isSig =
            f.fieldType == SignatureFieldType.signature ||
            f.fieldType == SignatureFieldType.initials;
        final val = isSig ? (sigData ?? '') : (ctrlVal ?? '');
        fvList.add({'fieldId': f.id, 'value': val});
      }

      const consentText =
          'I agree to execute this document electronically with Vertex Docs Electronic Signatures and acknowledge the tamper-evident SHA-256 audit log.';

      final success = await SignatureRequestService.submitSignature(
        tokenHash: widget.tokenHash,
        fieldValues: fvList,
        signatureData: sigData,
        consentAccepted: _consentAccepted,
        consentText: consentText,
      );

      if (mounted) {
        setState(() => _isSubmitting = false);
        if (success) {
          showDialog(
            context: context,
            barrierDismissible: false,
            builder: (ctx) => AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: const Row(
                children: [
                  Icon(Icons.check_circle, color: Color(0xFF10B981), size: 28),
                  SizedBox(width: 10),
                  Text('Document Signed'),
                ],
              ),
              content: const Text(
                'Your signature has been securely submitted and recorded on the certified audit trail.',
              ),
              actions: [
                ElevatedButton(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    Navigator.of(context).pop(true);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: const Text(
                    'Done',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ],
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Submission failed: $e')));
      }
    }
  }

  Future<void> _declineSignature() async {
    final reason = _declineReasonController.text.trim();
    if (reason.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please specify a reason for declining.')),
      );
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      await SignatureRequestService.declineSignature(
        tokenHash: widget.tokenHash,
        reason: reason,
      );

      if (mounted) {
        setState(() => _isSubmitting = false);
        Navigator.of(context).pop(false);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: ToolAppBar(
        title: 'Review & Sign Document',
        subtitle: widget.initialDocumentTitle ?? 'Verified Recipient Signing',
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage != null
          ? _buildErrorView()
          : _buildSigningForm(),
    );
  }

  Widget _buildErrorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, color: Color(0xFFEF4444), size: 56),
            const SizedBox(height: 16),
            Text(
              'Signing Link Unavailable',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppColors.textColor(context),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _errorMessage ?? 'The document link has expired or was revoked.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
            const SizedBox(height: 24),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Back'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSigningForm() {
    final ctx = _context!;
    final alreadySigned = ctx.recipient.status == RecipientStatus.signed;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Document Header Card
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.surfaceCardColor(context),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.borderColor(context)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.03),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.primaryColor(context)
                            .withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.description,
                        color: AppColors.primaryColor(context),
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            ctx.title,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: AppColors.textColor(context),
                            ),
                          ),
                          Text(
                            'Recipient: ${ctx.recipient.name} (${ctx.recipient.email})',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.textSecondaryColor(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (ctx.message != null && ctx.message!.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.secondaryCardColor(context),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.borderColor(context)),
                    ),
                    child: Text(
                      '"${ctx.message}"',
                      style: TextStyle(
                        fontSize: 13,
                        fontStyle: FontStyle.italic,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),

          if (alreadySigned) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFA7F3D0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.check_circle, color: Color(0xFF10B981)),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'You have already signed this document. Your audit event is recorded.',
                          style: TextStyle(
                            color: Color(0xFF065F46),
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (ctx.status == RequestStatus.completed) ...[
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: () => _downloadCopy(type: 'completed'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                      ),
                      icon: const Icon(
                        Icons.download_rounded,
                        color: Colors.white,
                        size: 18,
                      ),
                      label: const Text(
                        'Download Completed Signed PDF',
                        style: TextStyle(color: Colors.white),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ] else if (ctx.requireOtpVerification && !ctx.otpVerified) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.verified_user_outlined,
                        color: Color(0xFFB45309),
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Identity Verification Required (OTP)',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Enter the 6-digit verification code sent to ${ctx.recipient.email} before reviewing or signing.',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Color(0xFF78350F),
                    ),
                  ),
                  if (_otpStatusMessage != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _otpStatusMessage!,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF1D4ED8),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: _isSendingOtp ? null : _requestOtp,
                    icon: const Icon(Icons.mail_outline, size: 18),
                    label: Text(
                      _isSendingOtp ? 'Sending...' : 'Send Verification Code',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _otpController,
                    maxLength: 6,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: '6-Digit Verification Code',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      fillColor: Colors.white,
                      filled: true,
                    ),
                  ),
                  ElevatedButton(
                    onPressed: _isVerifyingOtp ? null : _verifyOtp,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                    ),
                    child: Text(
                      _isVerifyingOtp
                          ? 'Verifying...'
                          : 'Verify & Unlock Document',
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            // Instructions & Read-Only PDF Preview Panel
            if (ctx.instructions != null && ctx.instructions!.isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFEEF2FF),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFC7D2FE)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.info_outline,
                      size: 18,
                      color: Color(0xFF4338CA),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        ctx.instructions!,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF312E81),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surfaceCardColor(context),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.borderColor(context)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Document Preview (Read-Only)',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _isLoadingPreview
                            ? null
                            : _loadDocumentPreview,
                        icon: const Icon(Icons.visibility_outlined, size: 16),
                        label: Text(
                          _previewPages.isEmpty ? 'Load Pages' : 'Refresh',
                        ),
                      ),
                    ],
                  ),
                  if (_isLoadingPreview)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_previewPages.isNotEmpty) ...[
                    SizedBox(
                      height: 260,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _previewPages.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 10),
                        itemBuilder: (_, idx) => Container(
                          decoration: BoxDecoration(
                            border: Border.all(color: const Color(0xFFCBD5E1)),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Image.memory(
                              _previewPages[idx],
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () => _downloadCopy(type: 'original'),
                      icon: const Icon(Icons.open_in_new, size: 15),
                      label: const Text(
                        'Open Full PDF',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // Assigned Fields Form
            Text(
              'Assigned Fields',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: AppColors.textColor(context),
              ),
            ),
            const SizedBox(height: 10),

            ...ctx.fields.map((field) {
              return Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.surfaceCardColor(context),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.borderColor(context)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          field.fieldType == SignatureFieldType.signature ||
                                  field.fieldType == SignatureFieldType.initials
                              ? Icons.draw
                              : field.fieldType == SignatureFieldType.date
                              ? Icons.calendar_today
                              : Icons.text_fields,
                          size: 18,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${field.fieldType.displayName} (Page ${field.pageIndex + 1})',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        if (field.isRequired)
                          const Text(
                            ' *',
                            style: TextStyle(
                              color: Colors.red,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (field.fieldType == SignatureFieldType.signature ||
                        field.fieldType == SignatureFieldType.initials) ...[
                      Row(
                        children: [
                          ChoiceChip(
                            label: const Text('Draw'),
                            selected: !_useTypedSignature,
                            onSelected: (_) =>
                                setState(() => _useTypedSignature = false),
                          ),
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: const Text('Type'),
                            selected: _useTypedSignature,
                            onSelected: (_) =>
                                setState(() => _useTypedSignature = true),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (_useTypedSignature) ...[
                        TextField(
                          controller: _typedSigController,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            labelText: 'Typed Signature Name',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 16,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFCBD5E1)),
                          ),
                          child: Text(
                            _typedSigController.text.trim().isEmpty
                                ? 'Signature Preview'
                                : _typedSigController.text.trim(),
                            style: const TextStyle(
                              fontFamily: 'serif',
                              fontStyle: FontStyle.italic,
                              fontSize: 24,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                      ] else ...[
                        // Signature Drawing Canvas
                        Container(
                          height: 140,
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            border: Border.all(
                              color: const Color(0xFFCBD5E1),
                              style: BorderStyle.solid,
                            ),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Builder(
                            builder: (padContext) => GestureDetector(
                              onPanUpdate: (details) {
                                setState(() {
                                  _signaturePoints.add(details.localPosition);
                                });
                              },
                              onPanEnd: (_) => _signaturePoints.add(null),
                              child: CustomPaint(
                                painter: _SignaturePainter(
                                  points: _signaturePoints,
                                ),
                                size: Size.infinite,
                                child: _signaturePoints.isEmpty
                                    ? const Center(
                                        child: Text(
                                          'Draw your signature here',
                                          style: TextStyle(
                                            color: Color(0xFF94A3B8),
                                            fontSize: 13,
                                          ),
                                        ),
                                      )
                                    : null,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: () =>
                                setState(() => _signaturePoints.clear()),
                            icon: const Icon(Icons.clear, size: 16),
                            label: const Text(
                              'Clear Signature',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                      ],
                    ] else ...[
                      TextField(
                        controller: _controllerForField(field),
                        onChanged: (v) => _fieldValues[field.id] = v,
                        decoration: InputDecoration(
                          hintText: 'Enter ${field.fieldType.displayName}',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }),

            // Explicit Electronic Signing Consent
            Material(
              color: AppColors.secondaryCardColor(context),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: AppColors.borderColor(context)),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                child: CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _consentAccepted,
                  onChanged: (v) =>
                      setState(() => _consentAccepted = v == true),
                  title: const Text(
                    'Electronic Signing Consent',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  subtitle: const Text(
                    'I agree to execute this document electronically without altering the original content, and authorize Vertex Docs to record my IP address, timestamp, and SHA-256 audit event (non-PKI electronic signature).',
                    style: TextStyle(fontSize: 11.5),
                  ),
                ),
              ),
            ),

            const SizedBox(height: 16),

            // Submit Button
            ElevatedButton(
              onPressed: _isSubmitting ? null : _submitSignature,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: _isSubmitting
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Text(
                      'Sign & Complete Document',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
            ),
            const SizedBox(height: 12),

            // Decline Button
            TextButton(
              onPressed: () => setState(() => _isDeclining = !_isDeclining),
              child: Text(
                _isDeclining ? 'Cancel Decline' : 'Decline to Sign',
                style: const TextStyle(
                  color: Color(0xFFEF4444),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),

            if (_isDeclining) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Reason for declining:',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: Color(0xFF991B1B),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _declineReasonController,
                      maxLines: 2,
                      decoration: InputDecoration(
                        hintText: 'Provide details why you cannot sign this document...',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        fillColor: Colors.white,
                        filled: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ElevatedButton(
                      onPressed: _isSubmitting ? null : _declineSignature,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFEF4444),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: const Text(
                        'Confirm Decline',
                        style: TextStyle(color: Colors.white),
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
  }
}

class _SignaturePainter extends CustomPainter {
  final List<Offset?> points;

  _SignaturePainter({required this.points});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF1E293B)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.0;

    for (int i = 0; i < points.length - 1; i++) {
      if (points[i] != null && points[i + 1] != null) {
        canvas.drawLine(points[i]!, points[i + 1]!, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SignaturePainter oldDelegate) => true;
}
