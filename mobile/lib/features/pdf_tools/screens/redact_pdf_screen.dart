import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../documents/providers/document_provider.dart';
import '../services/local_pdf_service.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/pdf_success_result_sheet.dart';
import '../widgets/tool_app_bar.dart';

class RedactPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const RedactPdfScreen({
    super.key,
    this.initialFile,
    this.initialFileName,
  });

  @override
  State<RedactPdfScreen> createState() => _RedactPdfScreenState();
}

class _RedactPdfScreenState extends State<RedactPdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  String _redactionMode = 'text'; // 'text' | 'box'
  final _searchQueryController = TextEditingController();

  // Coordinate Box State
  int _targetPage = 1;
  double _x = 40;
  double _y = 100;
  double _width = 300;
  double _height = 30;

  bool _sanitizeMetadata = true;
  bool _isProcessing = false;
  String? _errorMessage;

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
    _searchQueryController.dispose();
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
        _targetPage = 1;
      });
    }
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF to Redact',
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

  Future<void> _confirmAndExecuteRedaction() async {
    if (_selectedFile == null) {
      setState(() => _errorMessage = 'Please select a PDF document first.');
      return;
    }

    if (_redactionMode == 'text' && _searchQueryController.text.trim().isEmpty) {
      setState(() => _errorMessage = 'Please enter search text to redact.');
      return;
    }

    // Display mandatory permanent redaction confirmation warning
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: AppColors.error, size: 24),
            SizedBox(width: 8),
            Text('Confirm Permanent Redaction', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Redaction is irreversible and permanent. Both visible raster pixels and underlying content stream characters are purged.',
              style: TextStyle(fontSize: 13, height: 1.4),
            ),
            SizedBox(height: 12),
            Text(
              'The original document is preserved. A sanitized copy will be saved to your Local Vault.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel', style: TextStyle(color: AppColors.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Proceed with Redaction'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _isProcessing = true;
      _errorMessage = null;
    });

    try {
      final outName = 'Redacted_${_fileName?.replaceAll('.pdf', '') ?? 'document'}';
      List<RedactionBox>? boxes;
      String? query;

      if (_redactionMode == 'text') {
        query = _searchQueryController.text.trim();
      } else {
        boxes = [
          RedactionBox(
            pageNumber: _targetPage,
            x: _x,
            y: _y,
            width: _width,
            height: _height,
          ),
        ];
      }

      final result = await LocalPdfService.redactPdf(
        file: _selectedFile!,
        searchQuery: query,
        regions: boxes,
        sanitizeMetadata: _sanitizeMetadata,
        outputTitle: outName,
      );

      if (!mounted) return;
      context.read<DocumentProvider>().loadDocuments();

      await PdfSuccessResultSheet.show(
        context,
        toolTitle: 'Redact PDF',
        document: result.document,
        pageCount: result.pageCount,
        customNote: 'Sanitized ${result.redactedOccurrences} confidential occurrences. Content stream purged & metadata wiped.',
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
      appBar: const ToolAppBar(
        title: 'Redact PDF',
        subtitle: 'Permanently blackout confidential text and areas',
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

            // Warning Notice Card
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFE5484D).withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.error.withValues(alpha: 0.2)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.security_rounded, color: AppColors.error, size: 22),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Irreversible Confidential Redaction',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.textPrimary),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Permanently blacks out target areas and purges text bytes from PDF streams. Text cannot be copied or extracted.',
                          style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Mode Selector
            Row(
              children: [
                ChoiceChip(
                  label: const Text('Search & Redact Query'),
                  selected: _redactionMode == 'text',
                  onSelected: (v) => setState(() => _redactionMode = 'text'),
                ),
                const SizedBox(width: 10),
                ChoiceChip(
                  label: const Text('Coordinate Box Area'),
                  selected: _redactionMode == 'box',
                  onSelected: (v) => setState(() => _redactionMode = 'box'),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Mode Configuration Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: _redactionMode == 'text'
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.search_rounded, color: AppColors.primary, size: 20),
                            SizedBox(width: 8),
                            Text(
                              'Target Text Search Query',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.textPrimary),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _searchQueryController,
                          decoration: InputDecoration(
                            labelText: 'Text to Redact',
                            hintText: 'e.g. Confidential, SSN, Account Number',
                            prefixIcon: const Icon(Icons.format_strikethrough_rounded, size: 20),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'All occurrences of this text across all pages will be permanently redacted.',
                          style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.crop_square_rounded, color: AppColors.primary, size: 20),
                            SizedBox(width: 8),
                            Text(
                              'Coordinate Redaction Bounds',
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
                                  Text('X Offset: ${_x.toInt()} pt', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                                  Slider(
                                    value: _x,
                                    min: 0,
                                    max: 400,
                                    activeColor: AppColors.error,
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
                                  Text('Y Offset: ${_y.toInt()} pt', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                                  Slider(
                                    value: _y,
                                    min: 0,
                                    max: 700,
                                    activeColor: AppColors.error,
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
                                  Text('Box Width: ${_width.toInt()} pt', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                                  Slider(
                                    value: _width,
                                    min: 40,
                                    max: 500,
                                    activeColor: AppColors.error,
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
                                  Text('Box Height: ${_height.toInt()} pt', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                                  Slider(
                                    value: _height,
                                    min: 15,
                                    max: 200,
                                    activeColor: AppColors.error,
                                    onChanged: (v) => setState(() => _height = v),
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

            // Metadata Sanitization Card
            Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                ),
                child: SwitchListTile.adaptive(
                  value: _sanitizeMetadata,
                  contentPadding: EdgeInsets.zero,
                  activeTrackColor: AppColors.error,
                  title: const Text('Sanitize Document Metadata', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                  subtitle: const Text('Wipes author, title, keywords, and creation tools to prevent metadata leakage.', style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                  onChanged: (v) => setState(() => _sanitizeMetadata = v),
                ),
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

            // Redact Button
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                onPressed: _isProcessing ? null : _confirmAndExecuteRedaction,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.error,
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
                          Text('Purging & Sanitizing...', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        ],
                      )
                    : const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.format_strikethrough_rounded, size: 20),
                          SizedBox(width: 8),
                          Text('Apply Permanent Redaction', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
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
                color: AppColors.error.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.format_strikethrough_rounded, size: 36, color: AppColors.error),
            ),
            const SizedBox(height: 16),
            const Text(
              'Select PDF to Redact',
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
}
