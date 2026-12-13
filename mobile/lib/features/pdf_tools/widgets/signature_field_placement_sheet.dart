import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../models/signature_request_models.dart';

/// Interactive multi-recipient PDF field placement sheet.
/// Renders real PDF pages via `printing` and lets the requester tap or drag
/// Signature, Initials, Date, Full Name, or Custom Text fields per recipient.
class SignatureFieldPlacementSheet extends StatefulWidget {
  final Uint8List pdfBytes;
  final List<SignatureRecipientItem> recipients;
  final List<SignatureFieldItem> initialFields;

  const SignatureFieldPlacementSheet({
    super.key,
    required this.pdfBytes,
    required this.recipients,
    required this.initialFields,
  });

  static Future<List<SignatureFieldItem>?> show(
    BuildContext context, {
    required Uint8List pdfBytes,
    required List<SignatureRecipientItem> recipients,
    required List<SignatureFieldItem> initialFields,
  }) {
    return showModalBottomSheet<List<SignatureFieldItem>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.92,
        child: SignatureFieldPlacementSheet(
          pdfBytes: pdfBytes,
          recipients: recipients,
          initialFields: initialFields,
        ),
      ),
    );
  }

  @override
  State<SignatureFieldPlacementSheet> createState() =>
      _SignatureFieldPlacementSheetState();
}

class _SignatureFieldPlacementSheetState
    extends State<SignatureFieldPlacementSheet> {
  late List<SignatureFieldItem> _fields;
  late String _selectedRecipientEmail;
  SignatureFieldType _selectedType = SignatureFieldType.signature;
  int _pageIndex = 0;
  int _pageCount = 1;
  double _pageAspect = 595.28 / 841.89;
  Uint8List? _rasterPage;
  bool _loadingPage = true;

  @override
  void initState() {
    super.initState();
    _fields = List<SignatureFieldItem>.from(widget.initialFields);
    _selectedRecipientEmail = widget.recipients.isNotEmpty
        ? widget.recipients.first.email
        : '';
    _inspectAndLoadPage(0);
  }

  Future<void> _inspectAndLoadPage(int targetPage) async {
    setState(() => _loadingPage = true);
    try {
      final doc = sf.PdfDocument(inputBytes: widget.pdfBytes);
      final total = doc.pages.count;
      final safePage = targetPage.clamp(0, (total - 1).clamp(0, 9999));
      if (total > 0) {
        final sz = doc.pages[safePage].size;
        _pageAspect = sz.width / (sz.height > 0 ? sz.height : 1);
      }
      doc.dispose();

      Uint8List? raster;
      await for (final page in Printing.raster(
        widget.pdfBytes,
        pages: [safePage],
        dpi: 110,
      )) {
        raster = await page.toPng();
        break;
      }

      if (mounted) {
        setState(() {
          _pageCount = total > 0 ? total : 1;
          _pageIndex = safePage;
          _rasterPage = raster;
          _loadingPage = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingPage = false);
    }
  }

  Size _defaultNormalizedSize(SignatureFieldType type) {
    switch (type) {
      case SignatureFieldType.signature:
        return const Size(0.32, 0.09);
      case SignatureFieldType.initials:
        return const Size(0.18, 0.08);
      case SignatureFieldType.date:
      case SignatureFieldType.name:
        return const Size(0.26, 0.055);
      case SignatureFieldType.text:
        return const Size(0.32, 0.06);
    }
  }

  Color _recipientColor(String? email) {
    final idx = widget.recipients.indexWhere(
      (r) => r.email.toLowerCase() == (email ?? '').toLowerCase(),
    );
    const palette = [
      Color(0xFF4F46E5),
      Color(0xFF059669),
      Color(0xFFD97706),
      Color(0xFFDB2777),
      Color(0xFF0284C7),
    ];
    return palette[(idx < 0 ? 0 : idx) % palette.length];
  }

  void _addFieldAtTap(Offset localPos, Size canvasSize) {
    if (_selectedRecipientEmail.isEmpty) return;
    final recipient = widget.recipients.firstWhere(
      (r) => r.email.toLowerCase() == _selectedRecipientEmail.toLowerCase(),
      orElse: () => widget.recipients.first,
    );
    final defSize = _defaultNormalizedSize(_selectedType);
    final normX = ((localPos.dx / canvasSize.width) - defSize.width / 2).clamp(
      0.0,
      1.0 - defSize.width,
    );
    final normY = ((localPos.dy / canvasSize.height) - defSize.height / 2)
        .clamp(0.0, 1.0 - defSize.height);

    setState(() {
      _fields.add(
        SignatureFieldItem(
          id: 'fld_${DateTime.now().microsecondsSinceEpoch}',
          recipientId: recipient.id,
          recipientEmail: recipient.email,
          fieldType: _selectedType,
          pageIndex: _pageIndex,
          normalizedX: normX,
          normalizedY: normY,
          normalizedWidth: defSize.width,
          normalizedHeight: defSize.height,
        ),
      );
    });
  }

  void _dragField(SignatureFieldItem field, Offset delta, Size canvasSize) {
    final idx = _fields.indexWhere((f) => f.id == field.id);
    if (idx < 0) return;
    final nextX = (field.normalizedX + delta.dx / canvasSize.width).clamp(
      0.0,
      1.0 - field.normalizedWidth,
    );
    final nextY = (field.normalizedY + delta.dy / canvasSize.height).clamp(
      0.0,
      1.0 - field.normalizedHeight,
    );
    setState(() {
      _fields[idx] = SignatureFieldItem(
        id: field.id,
        recipientId: field.recipientId,
        recipientEmail: field.recipientEmail,
        fieldType: field.fieldType,
        pageIndex: field.pageIndex,
        normalizedX: nextX,
        normalizedY: nextY,
        normalizedWidth: field.normalizedWidth,
        normalizedHeight: field.normalizedHeight,
        isRequired: field.isRequired,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final pageFields = _fields.where((f) => f.pageIndex == _pageIndex).toList();

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
            child: Row(
              children: [
                const Icon(Icons.edit_location_alt, color: AppColors.primary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Place Fields on PDF',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(_fields),
                  child: const Text(
                    'Save Fields',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
          // Recipient & field-type selectors
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _selectedRecipientEmail.isNotEmpty
                        ? _selectedRecipientEmail
                        : null,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Assign to Signer',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: widget.recipients
                        .map(
                          (r) => DropdownMenuItem(
                            value: r.email,
                            child: Text(
                              '${r.name} (${r.email})',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setState(() => _selectedRecipientEmail = v);
                      }
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<SignatureFieldType>(
                    initialValue: _selectedType,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Field Type',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: SignatureFieldType.values
                        .map(
                          (t) => DropdownMenuItem(
                            value: t,
                            child: Text(
                              t.displayName,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _selectedType = v);
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Tap PDF page to place a field • Drag placed boxes to reposition',
            style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 8),

          // PDF canvas with interactive field overlays
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: AspectRatio(
                  aspectRatio: _pageAspect,
                  child: LayoutBuilder(
                    builder: (ctx, constraints) {
                      final canvasSize = Size(
                        constraints.maxWidth,
                        constraints.maxHeight,
                      );
                      return Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          border: Border.all(color: const Color(0xFFCBD5E1)),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.08),
                              blurRadius: 10,
                            ),
                          ],
                        ),
                        child: GestureDetector(
                          onTapUp: (d) =>
                              _addFieldAtTap(d.localPosition, canvasSize),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (_loadingPage)
                                const Center(child: CircularProgressIndicator())
                              else if (_rasterPage != null)
                                Image.memory(_rasterPage!, fit: BoxFit.fill)
                              else
                                const Center(
                                  child: Text(
                                    'Tap to place field on this page',
                                  ),
                                ),
                              ...pageFields.map((field) {
                                final color = _recipientColor(
                                  field.recipientEmail,
                                );
                                return Positioned(
                                  left: field.normalizedX * canvasSize.width,
                                  top: field.normalizedY * canvasSize.height,
                                  width:
                                      field.normalizedWidth * canvasSize.width,
                                  height:
                                      field.normalizedHeight *
                                      canvasSize.height,
                                  child: GestureDetector(
                                    onPanUpdate: (d) =>
                                        _dragField(field, d.delta, canvasSize),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: color.withValues(alpha: 0.16),
                                        border: Border.all(
                                          color: color,
                                          width: 1.5,
                                        ),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              '${field.fieldType.displayName}\n${(field.recipientEmail ?? '').split('@').first}',
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 9,
                                                fontWeight: FontWeight.bold,
                                                color: color,
                                              ),
                                            ),
                                          ),
                                          InkWell(
                                            onTap: () => setState(
                                              () => _fields.removeWhere(
                                                (f) => f.id == field.id,
                                              ),
                                            ),
                                            child: Icon(
                                              Icons.close,
                                              size: 13,
                                              color: color,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              }),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),

          // Page footer controls
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Total fields: ${_fields.length}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.chevron_left),
                      onPressed: _pageIndex > 0
                          ? () => _inspectAndLoadPage(_pageIndex - 1)
                          : null,
                    ),
                    Text(
                      'Page ${_pageIndex + 1} / $_pageCount',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    IconButton(
                      icon: const Icon(Icons.chevron_right),
                      onPressed: _pageIndex + 1 < _pageCount
                          ? () => _inspectAndLoadPage(_pageIndex + 1)
                          : null,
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
