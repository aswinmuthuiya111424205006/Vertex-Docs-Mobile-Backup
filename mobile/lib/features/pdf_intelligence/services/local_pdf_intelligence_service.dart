import 'dart:io';
import 'dart:ui';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import '../../documents/models/document_model.dart';
import '../../pdf_tools/services/local_pdf_service.dart';
import '../models/markdown_conversion_model.dart';

class LocalPdfIntelligenceService {
  /// Extracts page-by-page text directly on device using Syncfusion.
  static Future<Map<int, String>> extractPagesText(List<int> pdfBytes) async {
    final document = sf.PdfDocument(inputBytes: pdfBytes);
    final extractor = sf.PdfTextExtractor(document);
    final Map<int, String> pagesMap = {};

    try {
      for (int i = 0; i < document.pages.count; i++) {
        final pageText = extractor.extractText(startPageIndex: i, endPageIndex: i);
        pagesMap[i + 1] = pageText.trim();
      }
    } finally {
      document.dispose();
    }

    return pagesMap;
  }

  /// Extracts combined full text from PDF bytes.
  static Future<String> extractFullText(List<int> pdfBytes) async {
    final pagesMap = await extractPagesText(pdfBytes);
    final buffer = StringBuffer();
    pagesMap.forEach((pageNum, text) {
      if (text.isNotEmpty) {
        buffer.writeln('<!-- Page $pageNum -->');
        buffer.writeln(text);
        buffer.writeln();
      }
    });
    return buffer.toString().trim();
  }

  /// Converts a PDF document directly to Markdown on device without cloud dependencies.
  static Future<MarkdownConversionResult> convertToMarkdownOnDevice(
    List<int> pdfBytes,
    String fileName, {
    bool includePageBreaks = true,
    bool detectTables = true,
  }) async {
    final startTime = DateTime.now();
    final pagesMap = await extractPagesText(pdfBytes);
    final buffer = StringBuffer();

    final cleanTitle = fileName.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
    buffer.writeln('# $cleanTitle\n');

    int headingCount = 1;
    int tableCount = 0;
    final List<int> unprocessablePages = [];

    pagesMap.forEach((pageNum, pageText) {
      if (pageText.length < 15) {
        unprocessablePages.add(pageNum);
      }

      if (includePageBreaks) {
        buffer.writeln('---');
        buffer.writeln('### Page $pageNum\n');
        headingCount++;
      }

      final lines = pageText.split('\n');
      bool inTable = false;
      final List<List<String>> tableRows = [];

      for (int i = 0; i < lines.length; i++) {
        final line = lines[i].trim();
        if (line.isEmpty) {
          if (inTable && tableRows.isNotEmpty) {
            buffer.writeln(_renderTable(tableRows));
            buffer.writeln();
            tableCount++;
            inTable = false;
            tableRows.clear();
          }
          continue;
        }

        final columns = line
            .split(RegExp(r'\s{2,}|\t|\|'))
            .map((c) => c.trim())
            .where((c) => c.isNotEmpty)
            .toList();

        if (detectTables && columns.length >= 2 && columns.every((c) => c.length < 50)) {
          inTable = true;
          tableRows.add(columns);
          continue;
        } else if (inTable) {
          buffer.writeln(_renderTable(tableRows));
          buffer.writeln();
          tableCount++;
          inTable = false;
          tableRows.clear();
        }

        // Heading detection heuristic
        if (line.length < 60 &&
            !line.endsWith('.') &&
            !line.startsWith('-') &&
            !line.startsWith('*') &&
            RegExp(r'^[A-Z0-9\s:_-]+$').hasMatch(line) &&
            line.length > 3) {
          buffer.writeln('## $line\n');
          headingCount++;
        } else if (line.startsWith('•') || line.startsWith('- ') || line.startsWith('* ')) {
          buffer.writeln('- ${line.replaceFirst(RegExp(r'^[•\-\*]\s*'), '')}');
        } else if (RegExp(r'^\d+[\.\)]\s+').hasMatch(line)) {
          buffer.writeln(line);
        } else {
          buffer.writeln('$line\n');
        }
      }

      if (inTable && tableRows.isNotEmpty) {
        buffer.writeln(_renderTable(tableRows));
        buffer.writeln();
        tableCount++;
      }
    });

    final mdString = buffer.toString().trim();
    final wordCount = mdString.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    final durationMs = DateTime.now().difference(startTime).inMilliseconds;

    return MarkdownConversionResult(
      documentTitle: fileName,
      markdown: mdString,
      headingCount: headingCount,
      tableCount: tableCount,
      wordCount: wordCount,
      pageCount: pagesMap.length,
      unprocessablePages: unprocessablePages,
      durationMs: durationMs,
    );
  }

  static String _renderTable(List<List<String>> rows) {
    if (rows.isEmpty) return '';
    int colCount = 0;
    for (final r in rows) {
      if (r.length > colCount) colCount = r.length;
    }
    if (colCount < 2) return rows.map((r) => r.join(' ')).join('\n');

    final header = List<String>.from(rows.first);
    while (header.length < colCount) {
      header.add('');
    }
    final separator = List<String>.filled(colCount, '---');

    final sb = StringBuffer();
    sb.writeln('| ${header.join(' | ')} |');
    sb.writeln('| ${separator.join(' | ')} |');

    for (int i = 1; i < rows.length; i++) {
      final r = List<String>.from(rows[i]);
      while (r.length < colCount) {
        r.add('');
      }
      sb.writeln('| ${r.join(' | ')} |');
    }
    return sb.toString();
  }

  /// Renders formatted text (summary or translation) into an official PDF and saves it to Local Vault.
  static Future<DocumentModel> exportTextToPdf({
    required String title,
    required String textContent,
    String? subtitle,
    List<String>? keyTopics,
  }) async {
    final pdfDocument = sf.PdfDocument();
    final page = pdfDocument.pages.add();
    final pageSize = page.getClientSize();

    // Fonts
    final titleFont = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 18, style: sf.PdfFontStyle.bold);
    final subFont = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12, style: sf.PdfFontStyle.italic);
    final bodyFont = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 10);
    final tagFont = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 9, style: sf.PdfFontStyle.bold);

    // Draw header banner
    final headerBrush = sf.PdfSolidBrush(sf.PdfColor(84, 37, 232)); // #5425E8 Primary Purple
    page.graphics.drawRectangle(
      brush: headerBrush,
      bounds: const Rect.fromLTWH(0, 0, 500, 4),
    );

    double currentY = 16.0;

    // Title
    page.graphics.drawString(
      title,
      titleFont,
      brush: sf.PdfSolidBrush(sf.PdfColor(16, 22, 56)), // Dark Navy
      bounds: Rect.fromLTWH(0, currentY, pageSize.width, 30),
    );
    currentY += 28.0;

    // Subtitle
    if (subtitle != null && subtitle.isNotEmpty) {
      page.graphics.drawString(
        subtitle,
        subFont,
        brush: sf.PdfSolidBrush(sf.PdfColor(100, 116, 139)),
        bounds: Rect.fromLTWH(0, currentY, pageSize.width, 20),
      );
      currentY += 22.0;
    }

    // Key topics pills
    if (keyTopics != null && keyTopics.isNotEmpty) {
      final topicText = 'TOPICS: ${keyTopics.join('  •  ')}';
      page.graphics.drawString(
        topicText,
        tagFont,
        brush: sf.PdfSolidBrush(sf.PdfColor(84, 37, 232)),
        bounds: Rect.fromLTWH(0, currentY, pageSize.width, 16),
      );
      currentY += 20.0;
    }

    // Divider line
    page.graphics.drawLine(
      sf.PdfPen(sf.PdfColor(226, 232, 240), width: 1),
      Offset(0, currentY),
      Offset(pageSize.width, currentY),
    );
    currentY += 14.0;

    // Body content with automatic multi-page layout
    final textElement = sf.PdfTextElement(
      text: textContent,
      font: bodyFont,
      brush: sf.PdfSolidBrush(sf.PdfColor(23, 23, 43)),
    );

    final layoutFormat = sf.PdfLayoutFormat(
      layoutType: sf.PdfLayoutType.paginate,
      breakType: sf.PdfLayoutBreakType.fitPage,
    );

    textElement.draw(
      page: page,
      bounds: Rect.fromLTWH(0, currentY, pageSize.width, pageSize.height - currentY),
      format: layoutFormat,
    );

    final List<int> savedBytes = await pdfDocument.save();
    pdfDocument.dispose();

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final safeFileName =
        '${title.replaceAll(RegExp(r'[^a-zA-Z0-9_\-\.]'), '_')}_$timestamp.pdf';
    final targetFile = File('${vaultDir.path}/$safeFileName');
    await targetFile.writeAsBytes(savedBytes, flush: true);

    return DocumentModel(
      id: 'local-intel-$timestamp',
      title: title,
      fileName: safeFileName,
      fileSizeBytes: savedBytes.length,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      mimeType: 'application/pdf',
      syncStatus: SyncStatus.localOnly,
      storagePath: targetFile.path,
    );
  }

  /// Saves a `.md` markdown string directly into Local Vault.
  static Future<File> saveMarkdownFile(String markdown, String fileName) async {
    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final cleanName = fileName.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final file = File('${vaultDir.path}/${cleanName}_$timestamp.md');
    await file.writeAsString(markdown, flush: true);
    return file;
  }
}
