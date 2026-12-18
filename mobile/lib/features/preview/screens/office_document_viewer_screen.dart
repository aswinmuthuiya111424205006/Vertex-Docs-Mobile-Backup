import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:xml/xml.dart';

import '../../../core/constants/file_type_registry.dart';
import '../../../core/navigation/universal_document_opener.dart';
import '../../../core/services/format_detection_service.dart';
import '../../../core/theme/jm_editor_theme.dart';
import '../../../shared/widgets/smart_share_export_sheet.dart';
import '../../documents/models/document_model.dart';
import '../../office/screens/office_editor_screen.dart';
import '../../presentation/screens/presentation_editor_screen.dart';
import '../../spreadsheet/screens/spreadsheet_editor_screen.dart';

/// In-app Spreadsheet, Presentation, and Plain Text/ODT/RTF Viewer with
/// integrated Smart Share & Export controls.
class OfficeDocumentViewerScreen extends StatefulWidget {
  final File file;
  final DocumentModel? document;
  final String? title;

  const OfficeDocumentViewerScreen({
    super.key,
    required this.file,
    this.document,
    this.title,
  });

  @override
  State<OfficeDocumentViewerScreen> createState() =>
      _OfficeDocumentViewerScreenState();
}

class _OfficeDocumentViewerScreenState
    extends State<OfficeDocumentViewerScreen> {
  bool _isLoading = true;
  String? _error;
  DetectedFileFormat? _detected;

  List<List<String>> _sheetRows = const [];
  List<String> _slidesOrParagraphs = const [];

  @override
  void initState() {
    super.initState();
    _loadContent();
  }

  Future<void> _loadContent() async {
    try {
      final detected = await FormatDetectionService.detectFile(
        widget.file,
        declaredMimeType: widget.document?.mimeType,
      );
      if (!detected.isValid) {
        throw Exception(
          detected.warningMessage ?? 'Unable to read corrupted document.',
        );
      }

      final ext = detected.detectedExtension;
      final bytes = await widget.file.readAsBytes();

      List<List<String>> rows = [];
      List<String> paras = [];

      if (ext == 'xlsx') {
        rows = _parseXlsxRows(bytes);
      } else if (ext == 'csv') {
        final raw = utf8.decode(bytes, allowMalformed: true);
        rows = raw
            .split('\n')
            .where((l) => l.trim().isNotEmpty)
            .map((l) => l.split(',').map((c) => c.trim()).toList())
            .toList();
      } else if (ext == 'pptx') {
        paras = _parsePptxSlides(bytes);
      } else if (ext == 'odt') {
        paras = _parseOdtParagraphs(bytes);
      } else if (ext == 'xls' || ext == 'ppt') {
        paras = [
          'Offline quick preview is limited for legacy binary .${ext.toUpperCase()} files. Tap "Edit" above to open this document in the Collabora Office Editor, or use Open with Another App.',
        ];
      } else {
        final text = utf8.decode(bytes, allowMalformed: true);
        paras = text.split('\n');
      }

      if (mounted) {
        setState(() {
          _detected = detected;
          _sheetRows = rows;
          _slidesOrParagraphs = paras;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceAll('Exception: ', '');
          _isLoading = false;
        });
      }
    }
  }

  List<List<String>> _parseXlsxRows(List<int> bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final sharedStrings = <String>[];
    final ssFile = archive.findFile('xl/sharedStrings.xml');
    if (ssFile != null) {
      final doc = XmlDocument.parse(
        utf8.decode(ssFile.content as List<int>, allowMalformed: true),
      );
      for (final si in doc.findAllElements('si')) {
        sharedStrings.add(
          si.findAllElements('t').map((e) => e.innerText).join(),
        );
      }
    }
    ArchiveFile? sheet = archive.findFile('xl/worksheets/sheet1.xml');
    sheet ??= archive.files.where((f) {
      return f.name.startsWith('xl/worksheets/sheet') &&
          f.name.endsWith('.xml');
    }).firstOrNull;
    if (sheet == null) return [];

    final sheetDoc = XmlDocument.parse(
      utf8.decode(sheet.content as List<int>, allowMalformed: true),
    );
    final rows = <List<String>>[];
    for (final rowEl in sheetDoc.findAllElements('row')) {
      final rowCells = <String>[];
      for (final cEl in rowEl.findAllElements('c')) {
        final tType = cEl.getAttribute('t');
        String val = '';
        if (tType == 's') {
          final idx = int.tryParse(
            cEl.findElements('v').firstOrNull?.innerText ?? '',
          );
          if (idx != null && idx >= 0 && idx < sharedStrings.length) {
            val = sharedStrings[idx];
          }
        } else if (tType == 'inlineStr') {
          val = cEl.findAllElements('t').map((e) => e.innerText).join();
        } else {
          val = cEl.findElements('v').firstOrNull?.innerText ?? '';
        }
        rowCells.add(val.trim());
      }
      if (rowCells.any((c) => c.isNotEmpty)) rows.add(rowCells);
    }
    return rows;
  }

  List<String> _parsePptxSlides(List<int> bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final slides = archive.files
        .where((f) => RegExp(r'ppt/slides/slide(\d+)\.xml$').hasMatch(f.name))
        .toList();
    slides.sort((a, b) {
      final ma =
          int.tryParse(
            RegExp(r'slide(\d+)\.xml').firstMatch(a.name)?.group(1) ?? '0',
          ) ??
          0;
      final mb =
          int.tryParse(
            RegExp(r'slide(\d+)\.xml').firstMatch(b.name)?.group(1) ?? '0',
          ) ??
          0;
      return ma.compareTo(mb);
    });

    final out = <String>[];
    for (int i = 0; i < slides.length; i++) {
      final xmlDoc = XmlDocument.parse(
        utf8.decode(slides[i].content as List<int>, allowMalformed: true),
      );
      final lines = xmlDoc
          .findAllElements('a:p')
          .map(
            (p) =>
                p.findAllElements('a:t').map((t) => t.innerText).join().trim(),
          )
          .where((t) => t.isNotEmpty)
          .toList();
      out.add('Slide ${i + 1}\n${lines.join('\n')}');
    }
    return out;
  }

  List<String> _parseOdtParagraphs(List<int> bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final content = archive.findFile('content.xml');
    if (content == null) return [];
    final doc = XmlDocument.parse(
      utf8.decode(content.content as List<int>, allowMalformed: true),
    );
    return doc.descendants
        .whereType<XmlElement>()
        .where((e) => e.name.local == 'p' || e.name.local == 'h')
        .map((e) => e.innerText.trim())
        .where((t) => t.isNotEmpty)
        .toList();
  }

  Future<void> _openInCollaboraEditor(String displayTitle) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Open in Office Editor?'),
        content: Text(
          'Editing "$displayTitle" in Collabora Office Editor will temporarily upload a copy of this file over an authenticated session. Changes are saved locally when you choose Save or Save as Copy.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Allow & Edit'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final now = DateTime.now();
    final fileName =
        widget.document?.fileName ?? widget.file.uri.pathSegments.last;
    final ext = FileTypeRegistry.extractExtension(fileName);
    final docModel =
        widget.document ??
        DocumentModel(
          id: 'preview_office_${now.microsecondsSinceEpoch}',
          title: displayTitle,
          fileName: fileName,
          fileExtension: ext,
          mimeType: FileTypeRegistry.getMimeType(fileName),
          fileSizeBytes: widget.file.existsSync()
              ? widget.file.lengthSync()
              : 0,
          storagePath: widget.file.path,
          createdAt: now,
          updatedAt: now,
        );

    final sheetExt =
        (_detected?.detectedExtension ??
                FileTypeRegistry.extractExtension(widget.file.path))
            .toLowerCase();
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            (sheetExt == 'xlsx' || sheetExt == 'xls' || sheetExt == 'csv')
            ? SpreadsheetEditorScreen(
                document: docModel,
                file: widget.file,
                title: docModel.fileName,
              )
            : (sheetExt == 'ppt' || sheetExt == 'pptx')
            ? PresentationEditorScreen(
                document: docModel,
                file: widget.file,
                title: docModel.fileName,
              )
            : OfficeEditorScreen(
                document: docModel,
                file: widget.file,
                uploadConsentGranted: true,
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final displayTitle =
        widget.title ??
        widget.document?.title ??
        widget.file.uri.pathSegments.last;
    final isCollaboraSupported = FileTypeRegistry.isCollaboraOfficeFormat(
      widget.file.path,
    );

    return Scaffold(
      backgroundColor: const Color(0xFFF3F6F4),
      appBar: AppBar(
        backgroundColor: JmEditorTheme.forestGreen,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              displayTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            if (_detected != null)
              Text(
                _detected!.displayName,
                style: const TextStyle(fontSize: 10, color: Color(0xFFA7F3D0)),
              ),
          ],
        ),
        actions: [
          if (isCollaboraSupported)
            TextButton.icon(
              key: const ValueKey('office_viewer_edit_btn'),
              onPressed: () => unawaited(_openInCollaboraEditor(displayTitle)),
              icon: const Icon(
                Icons.edit_rounded,
                size: 18,
                color: Colors.white,
              ),
              label: const Text(
                'Edit',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          IconButton(
            key: const ValueKey('office_viewer_share_btn'),
            icon: const Icon(Icons.share_rounded),
            tooltip: 'Share & Export',
            onPressed: () => SmartShareExportSheet.show(
              context,
              file: widget.file,
              document: widget.document,
              title: displayTitle,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.open_in_new_rounded),
            tooltip: 'Open with Another App',
            onPressed: () => UniversalDocumentOpener.openWithAnotherApp(
              context,
              file: widget.file,
              title: displayTitle,
              document: widget.document,
            ),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.redAccent),
                ),
              ),
            )
          : _sheetRows.isNotEmpty
          ? _buildSpreadsheetView()
          : _buildTextOrSlidesView(),
    );
  }

  Widget _buildSpreadsheetView() {
    final maxCols = _sheetRows
        .map((r) => r.length)
        .fold<int>(1, (a, b) => a > b ? a : b);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(flex: 1),
          border: TableBorder.all(color: const Color(0xFFCBD5E1)),
          children: [
            for (int r = 0; r < _sheetRows.length; r++)
              TableRow(
                decoration: BoxDecoration(
                  color: r == 0 ? const Color(0xFFE8F5E9) : Colors.white,
                ),
                children: [
                  for (int c = 0; c < maxCols; c++)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Text(
                        c < _sheetRows[r].length ? _sheetRows[r][c] : '',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: r == 0
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTextOrSlidesView() {
    if (_slidesOrParagraphs.isEmpty) {
      return const Center(
        child: Text(
          'No previewable text found in this document. Use Share & Export or Open in External App.',
        ),
      );
    }

    final isPresentation =
        _detected?.detectedExtension == 'pptx' ||
        _detected?.detectedExtension == 'ppt';

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _slidesOrParagraphs.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, idx) {
        final item = _slidesOrParagraphs[idx];
        if (isPresentation) {
          return Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFCBD5E1)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0D000000),
                  blurRadius: 6,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: SelectableText(
              item,
              style: const TextStyle(fontSize: 13.5, height: 1.5),
            ),
          );
        }
        return SelectableText(
          item,
          style: const TextStyle(fontSize: 13.5, height: 1.5),
        );
      },
    );
  }
}
