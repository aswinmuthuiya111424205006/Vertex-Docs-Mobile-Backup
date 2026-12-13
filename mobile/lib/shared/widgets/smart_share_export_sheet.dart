import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../core/services/document_share_service.dart';
import '../../core/services/format_detection_service.dart';
import '../../core/services/smart_share_export_service.dart';
import '../../core/theme/jm_editor_theme.dart';
import '../../core/utils/file_utils.dart';
import '../../core/utils/print_utils.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/documents/models/document_model.dart';
import '../../features/documents/providers/document_provider.dart';
import '../../features/editor/services/pdf_export_service.dart';
import '../../features/editor/services/docx_import_service.dart';

class SmartShareExportSheet extends StatefulWidget {
  final File? file;
  final DocumentModel? document;
  final String? title;
  final List<File>? extraImages;
  final ShareParamsInvoker? testShareInvoker;

  const SmartShareExportSheet({
    super.key,
    this.file,
    this.document,
    this.title,
    this.extraImages,
    this.testShareInvoker,
  });

  static Future<void> show(
    BuildContext context, {
    File? file,
    DocumentModel? document,
    String? title,
    List<File>? extraImages,
    ShareParamsInvoker? testShareInvoker,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SmartShareExportSheet(
        file: file,
        document: document,
        title: title,
        extraImages: extraImages,
        testShareInvoker: testShareInvoker,
      ),
    );
  }

  @override
  State<SmartShareExportSheet> createState() => _SmartShareExportSheetState();
}

class _SmartShareExportSheetState extends State<SmartShareExportSheet> {
  File? _resolvedFile;
  DetectedFileFormat? _detected;
  List<SmartExportOption> _options = const [];
  String _selectedFormat = '';

  bool _isInspecting = true;
  bool _isConverting = false;
  bool _cancelRequested = false;
  double _progress = 0.0;
  String _statusMessage = '';
  String? _errorMessage;
  List<String> _limitations = const [];

  // Export options
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _pageRangeController = TextEditingController();
  bool _allPages = true;
  int _totalPdfPages = 1;
  int _dpi = 150;
  int _jpegQuality = 85;
  bool _saveToVault = false;
  bool _uploadToCloud = false;
  final List<File> _extraImages = [];

  @override
  void initState() {
    super.initState();
    if (widget.extraImages != null) {
      _extraImages.addAll(widget.extraImages!);
    }
    _inspectInput();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _pageRangeController.dispose();
    super.dispose();
  }

  Future<void> _inspectInput() async {
    setState(() {
      _isInspecting = true;
      _errorMessage = null;
      _statusMessage = 'Inspecting file format...';
    });

    try {
      File? file = widget.file;
      if ((file == null || !await file.exists()) &&
          widget.document?.storagePath != null) {
        final f = File(widget.document!.storagePath!);
        if (await f.exists()) file = f;
      }

      if ((file == null || !await file.exists()) &&
          widget.document?.isCloudAvailable == true &&
          mounted) {
        setState(
          () => _statusMessage = 'Downloading Cloud document for sharing...',
        );
        final provider = context.read<DocumentProvider>();
        await provider.downloadDocumentToLocal(widget.document!);
        final updated = provider.documents
            .where((d) => d.id == widget.document!.id)
            .firstOrNull;
        if (updated?.storagePath != null &&
            File(updated!.storagePath!).existsSync()) {
          file = File(updated.storagePath!);
        }
      }

      if (file == null || !await file.exists()) {
        throw Exception('File is not available on this device.');
      }

      final detected = await FormatDetectionService.detectFile(
        file,
        declaredMimeType: widget.document?.mimeType,
      );

      int pdfPages = 1;
      if (detected.detectedExtension == 'pdf' && detected.isValid) {
        try {
          final bytes = await file.readAsBytes();
          final d = sf.PdfDocument(inputBytes: bytes);
          pdfPages = d.pages.count;
          d.dispose();
        } catch (_) {}
      }

      final rawTitle =
          widget.title ??
          widget.document?.title ??
          file.uri.pathSegments.last.replaceAll(RegExp(r'\.[a-zA-Z0-9]+$'), '');
      _nameController.text = rawTitle;

      final options = SmartShareExportService.getSupportedOptions(
        detected,
        hasMultipleImages: _extraImages.isNotEmpty,
      );

      if (mounted) {
        setState(() {
          _resolvedFile = file;
          _detected = detected;
          _totalPdfPages = pdfPages;
          _options = options;
          _selectedFormat = options.isNotEmpty ? options.first.formatExt : '';
          _isInspecting = false;
          _statusMessage = '';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isInspecting = false;
          _errorMessage = e.toString().replaceAll('Exception: ', '');
        });
      }
    }
  }

  SmartExportOption? get _currentOption =>
      _options.where((o) => o.formatExt == _selectedFormat).firstOrNull;

  Future<void> _executeAction({required bool shareAfter}) async {
    if (_resolvedFile == null || _detected == null || _isConverting) return;
    if (_selectedFormat.isEmpty) return;

    List<int>? parsedPages;
    if (!_allPages && _detected!.detectedExtension == 'pdf') {
      parsedPages = SmartShareExportService.parsePageRange(
        _pageRangeController.text,
        _totalPdfPages,
      );
      if (parsedPages == null || parsedPages.isEmpty) {
        setState(() {
          _errorMessage =
              'Enter valid page numbers (e.g. 1-3) within 1–$_totalPdfPages.';
        });
        return;
      }
    }

    setState(() {
      _isConverting = true;
      _cancelRequested = false;
      _progress = 0.05;
      _statusMessage = 'Starting...';
      _errorMessage = null;
      _limitations = const [];
    });

    final userId = context.read<AuthProvider>().currentUser?.id;
    final docProvider = context.read<DocumentProvider>();

    try {
      final result = await SmartShareExportService.prepareExport(
        sourceFile: _resolvedFile!,
        detectedFormat: _detected!,
        config: SmartExportConfig(
          targetExtension: _selectedFormat,
          outputFileName: _nameController.text.trim().isNotEmpty
              ? _nameController.text.trim()
              : 'Export',
          pageNumbers: parsedPages,
          dpi: _dpi,
          jpegQuality: _jpegQuality,
          saveToVault: _saveToVault || !shareAfter,
          uploadToCloud: _uploadToCloud,
          extraImagesForMultiPdf: _extraImages.isEmpty ? null : _extraImages,
        ),
        userId: userId,
        documentProvider: docProvider,
        isCancelled: () => _cancelRequested,
        onProgress: (p, msg) {
          if (mounted) {
            setState(() {
              _progress = p;
              _statusMessage = msg;
            });
          }
        },
      );

      if (mounted) {
        setState(() => _limitations = result.limitations);
      }

      if (shareAfter) {
        final shareRes = await SmartShareExportService.sharePreparedResult(
          result,
          subject: _nameController.text.trim(),
          testInvoker: widget.testShareInvoker,
        );
        if (mounted) {
          if (shareRes.outcome == DocumentShareOutcome.failed ||
              shareRes.outcome == DocumentShareOutcome.noValidFiles) {
            setState(() => _errorMessage = shareRes.message);
          } else {
            Navigator.of(context).pop();
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(shareRes.message)));
          }
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result.savedVaultDocument != null
                  ? 'Saved "${result.savedVaultDocument!.fileName}"'
                  : 'Saved ${result.outputExtension.toUpperCase()} export',
            ),
          ),
        );
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceAll('Exception: ', '');
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isConverting = false;
        });
      }
    }
  }

  Future<void> _printDocument() async {
    if (_resolvedFile == null || _detected == null) return;
    final ext = _detected!.detectedExtension;
    if (ext == 'pdf') {
      await PrintUtils.printFile(
        _resolvedFile!,
        documentName: _nameController.text,
      );
      return;
    }
    if (ext == 'docx' || ext == 'doc') {
      final doc = await DocxImportService.importRichDocxFile(_resolvedFile!);
      final pdf = await PdfExportService.generatePdfFromRichDocument(
        document: doc,
      );
      await Printing.layoutPdf(onLayout: (_) async => await pdf.readAsBytes());
      return;
    }
    final res = await SmartShareExportService.prepareExport(
      sourceFile: _resolvedFile!,
      detectedFormat: _detected!,
      config: SmartExportConfig(
        targetExtension: 'pdf',
        outputFileName: _nameController.text.trim(),
      ),
    );
    if (res.outputFiles.isNotEmpty) {
      final bytes = await res.outputFiles.first.readAsBytes();
      await Printing.layoutPdf(onLayout: (_) async => bytes);
    }
  }

  Future<void> _addExtraImageForPdf() async {
    final picked = await ImagePicker().pickMultiImage(imageQuality: 90);
    if (picked.isEmpty) return;
    setState(() {
      _extraImages.addAll(picked.map((x) => File(x.path)));
      if (_detected != null) {
        _options = SmartShareExportService.getSupportedOptions(
          _detected!,
          hasMultipleImages: _extraImages.isNotEmpty,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final docProvider = context.watch<DocumentProvider>();
    final hasCloudAccess = docProvider.hasCloudAccess;
    final fileName =
        _resolvedFile?.uri.pathSegments.last ??
        widget.document?.fileName ??
        widget.title ??
        'Document';

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Drag Handle & Header
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 10, 8),
              child: Column(
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFD1D5DB),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Row(
                    children: [
                      const Icon(
                        Icons.ios_share_rounded,
                        color: JmEditorTheme.forestGreen,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Share & Export',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF111827),
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  // File badge row
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3F8F5),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFDCE7DF)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: JmEditorTheme.forestGreen,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            (_detected?.detectedExtension ?? '...')
                                .toUpperCase(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                fileName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                              if (_detected != null)
                                Text(
                                  '${_detected!.displayName} • ${FileUtils.formatBytes(_detected!.fileSizeBytes)}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF475569),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            if (_isInspecting)
              const Padding(
                padding: EdgeInsets.all(28),
                child: Column(
                  children: [
                    CircularProgressIndicator(color: JmEditorTheme.forestGreen),
                    SizedBox(height: 12),
                    Text('Detecting format & preparing export options...'),
                  ],
                ),
              )
            else
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_detected?.warningMessage != null)
                        Container(
                          padding: const EdgeInsets.all(10),
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _detected!.warningMessage!,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF92400E),
                            ),
                          ),
                        ),

                      if (_errorMessage != null)
                        Container(
                          padding: const EdgeInsets.all(10),
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEE2E2),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _errorMessage!,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF991B1B),
                            ),
                          ),
                        ),

                      if (_limitations.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.all(10),
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _limitations.join('\n'),
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF1E3A8A),
                            ),
                          ),
                        ),

                      if (_options.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Text(
                            'No export or share actions are available for this corrupted or unsupported file.',
                            style: TextStyle(color: Colors.redAccent),
                          ),
                        )
                      else ...[
                        // A. Share Original
                        const Text(
                          'Share Original',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF475569),
                          ),
                        ),
                        const SizedBox(height: 6),
                        for (final orig in _options.where((o) => o.isOriginal))
                          _buildFormatTile(orig),

                        const SizedBox(height: 12),
                        // B. Export As
                        const Text(
                          'Export As',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF475569),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final opt in _options.where(
                              (o) => !o.isOriginal,
                            ))
                              _buildFormatChip(opt),
                            if (const {
                              'pdf',
                              'docx',
                              'doc',
                              'txt',
                              'jpg',
                              'jpeg',
                              'png',
                              'xlsx',
                            }.contains(_detected?.detectedExtension))
                              ActionChip(
                                key: const ValueKey('smart_share_print_chip'),
                                avatar: const Icon(
                                  Icons.print_rounded,
                                  size: 16,
                                  color: JmEditorTheme.forestGreen,
                                ),
                                label: const Text('Print'),
                                onPressed: _isConverting
                                    ? null
                                    : _printDocument,
                              ),
                          ],
                        ),

                        if (_currentOption != null &&
                            !_currentOption!.isOriginal) ...[
                          const SizedBox(height: 10),
                          Text(
                            '${_detected!.detectedExtension.toUpperCase()} → ${_currentOption!.formatExt.toUpperCase()}: ${_currentOption!.subtitle}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF334155),
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ],

                        const SizedBox(height: 14),
                        // Export Options (Filename, Page Range, DPI, Quality, Save Destinations)
                        TextField(
                          controller: _nameController,
                          decoration: InputDecoration(
                            labelText: 'Output Filename',
                            suffixText: '.$_selectedFormat',
                            isDense: true,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),

                        if (_currentOption?.supportsPageRange == true &&
                            _totalPdfPages > 1) ...[
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              ChoiceChip(
                                label: Text('All Pages (1–$_totalPdfPages)'),
                                selected: _allPages,
                                onSelected: (_) =>
                                    setState(() => _allPages = true),
                              ),
                              const SizedBox(width: 8),
                              ChoiceChip(
                                label: const Text('Page Range'),
                                selected: !_allPages,
                                onSelected: (_) =>
                                    setState(() => _allPages = false),
                              ),
                            ],
                          ),
                          if (!_allPages) ...[
                            const SizedBox(height: 6),
                            TextField(
                              controller: _pageRangeController,
                              decoration: const InputDecoration(
                                hintText: 'e.g. 1-3, 5',
                                labelText: 'Pages',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ],
                        ],

                        if (_currentOption?.supportsImageOptions == true) ...[
                          const SizedBox(height: 10),
                          if (_detected?.detectedExtension == 'pdf' ||
                              _detected?.detectedExtension == 'pptx')
                            Row(
                              children: [
                                const Text(
                                  'Resolution: ',
                                  style: TextStyle(fontSize: 12),
                                ),
                                for (final d in const [72, 150, 300]) ...[
                                  ChoiceChip(
                                    label: Text('${d}dpi'),
                                    selected: _dpi == d,
                                    onSelected: (_) => setState(() => _dpi = d),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                              ],
                            ),
                          if (_selectedFormat == 'jpg')
                            Row(
                              children: [
                                Text(
                                  'JPEG Quality: $_jpegQuality%',
                                  style: const TextStyle(fontSize: 12),
                                ),
                                Expanded(
                                  child: Slider(
                                    min: 50,
                                    max: 100,
                                    divisions: 5,
                                    value: _jpegQuality.toDouble(),
                                    onChanged: (v) => setState(
                                      () => _jpegQuality = v.round(),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          if (const {
                                'jpg',
                                'jpeg',
                                'png',
                                'webp',
                              }.contains(_detected?.detectedExtension) &&
                              _selectedFormat == 'pdf')
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: OutlinedButton.icon(
                                onPressed: _addExtraImageForPdf,
                                icon: const Icon(
                                  Icons.add_photo_alternate_outlined,
                                ),
                                label: Text(
                                  _extraImages.isEmpty
                                      ? 'Combine Multiple Images into One PDF'
                                      : 'Combine ${_extraImages.length + 1} Images into PDF',
                                ),
                              ),
                            ),
                        ],

                        const SizedBox(height: 12),
                        // Save Destination Options
                        Wrap(
                          spacing: 8,
                          children: [
                            FilterChip(
                              key: const ValueKey(
                                'smart_share_save_vault_chip',
                              ),
                              label: const Text('Save to Local Vault'),
                              selected: _saveToVault,
                              onSelected: (v) => setState(() {
                                _saveToVault = v;
                                if (!v) _uploadToCloud = false;
                              }),
                            ),
                            FilterChip(
                              key: const ValueKey('smart_share_cloud_chip'),
                              label: const Text('Also Upload Cloud'),
                              selected: _uploadToCloud,
                              onSelected: hasCloudAccess
                                  ? (v) => setState(() {
                                      _uploadToCloud = v;
                                      if (v) _saveToVault = true;
                                    })
                                  : null,
                            ),
                          ],
                        ),

                        if (_isConverting) ...[
                          const SizedBox(height: 12),
                          LinearProgressIndicator(
                            value: _progress,
                            color: JmEditorTheme.forestGreen,
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  _statusMessage,
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                              ),
                              TextButton(
                                onPressed: () =>
                                    setState(() => _cancelRequested = true),
                                child: const Text('Cancel'),
                              ),
                            ],
                          ),
                        ],

                        const SizedBox(height: 14),
                        // Bottom CTAs: Save Copy & Share File
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                key: const ValueKey('smart_share_save_btn'),
                                onPressed: _isConverting
                                    ? null
                                    : () => _executeAction(shareAfter: false),
                                icon: const Icon(
                                  Icons.save_alt_rounded,
                                  size: 18,
                                ),
                                label: const Text('Save Copy'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: ElevatedButton.icon(
                                key: const ValueKey('smart_share_primary_btn'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: JmEditorTheme.forestGreen,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                  ),
                                ),
                                onPressed: _isConverting
                                    ? null
                                    : () => _executeAction(shareAfter: true),
                                icon: const Icon(Icons.share_rounded, size: 18),
                                label: Text(
                                  'Share ${_selectedFormat.toUpperCase()}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFormatTile(SmartExportOption opt) {
    final selected = _selectedFormat == opt.formatExt;
    return InkWell(
      key: ValueKey('smart_share_opt_${opt.formatExt}'),
      onTap: _isConverting
          ? null
          : () => setState(() => _selectedFormat = opt.formatExt),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFE8F5E9) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? JmEditorTheme.forestGreen
                : const Color(0xFFCBD5E1),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(opt.icon, color: JmEditorTheme.forestGreen),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    opt.label,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    opt.subtitle,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF475569),
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              const Icon(
                Icons.check_circle_rounded,
                color: JmEditorTheme.forestGreen,
                size: 18,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFormatChip(SmartExportOption opt) {
    final selected = _selectedFormat == opt.formatExt;
    return ChoiceChip(
      key: ValueKey('smart_share_opt_${opt.formatExt}'),
      avatar: Icon(
        opt.icon,
        size: 16,
        color: selected ? Colors.white : JmEditorTheme.forestGreen,
      ),
      label: Text(opt.label),
      selected: selected,
      selectedColor: JmEditorTheme.forestGreen,
      labelStyle: TextStyle(
        color: selected ? Colors.white : const Color(0xFF1E293B),
        fontWeight: FontWeight.w700,
      ),
      onSelected: _isConverting
          ? null
          : (_) => setState(() => _selectedFormat = opt.formatExt),
    );
  }
}
