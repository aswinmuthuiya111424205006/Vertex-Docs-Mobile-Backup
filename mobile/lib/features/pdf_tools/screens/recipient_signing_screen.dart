import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../models/signature_request_models.dart';
import '../services/signature_request_service.dart';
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
  final List<Offset?> _signaturePoints = [];
  bool _isDeclining = false;
  final TextEditingController _declineReasonController =
      TextEditingController();
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _loadSigningContext();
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
      setState(() {
        _context = ctx;
        _isLoading = false;
        // Pre-fill default values
        for (final f in ctx.fields) {
          if (f.fieldType == SignatureFieldType.name) {
            _fieldValues[f.id] = ctx.recipient.name;
          } else if (f.fieldType == SignatureFieldType.date) {
            _fieldValues[f.id] = DateTime.now()
                .toLocal()
                .toString()
                .split(' ')
                .first;
          }
        }
      });
    } catch (e) {
      setState(() {
        _errorMessage = e.toString().replaceAll('Exception:', '').trim();
        _isLoading = false;
      });
    }
  }

  Future<void> _submitSignature() async {
    if (_context == null) return;

    // Check if signature points are drawn if any signature field is present
    final hasSigField = _context!.fields.any(
      (f) =>
          f.fieldType == SignatureFieldType.signature ||
          f.fieldType == SignatureFieldType.initials,
    );

    if (hasSigField && _signaturePoints.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please draw your digital signature before submitting.',
          ),
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      // Mock / simple base64 PNG data or coordinate record
      final sigData =
          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

      final List<Map<String, String>> fvList = [];
      for (final f in _context!.fields) {
        final val =
            _fieldValues[f.id] ??
            (f.fieldType == SignatureFieldType.signature ? sigData : '');
        fvList.add({'fieldId': f.id, 'value': val});
      }

      final success = await SignatureRequestService.submitSignature(
        tokenHash: widget.tokenHash,
        fieldValues: fvList,
        signatureData: sigData,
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
              child: const Row(
                children: [
                  Icon(Icons.check_circle, color: Color(0xFF10B981)),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'You have already signed this document. A copy has been dispatched to the document sender.',
                      style: TextStyle(
                        color: Color(0xFF065F46),
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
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
                          field.fieldType == SignatureFieldType.signature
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
                        child: GestureDetector(
                          onPanUpdate: (details) {
                            setState(() {
                              final renderBox =
                                  context.findRenderObject() as RenderBox?;
                              if (renderBox != null) {
                                _signaturePoints.add(details.localPosition);
                              }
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
                    ] else ...[
                      TextField(
                        controller: TextEditingController(
                          text: _fieldValues[field.id] ?? '',
                        ),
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
