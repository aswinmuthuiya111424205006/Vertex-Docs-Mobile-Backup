import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

class PdfExportService {
  static Future<File> generatePdfFromText({
    required String title,
    required String content,
    double fontSize = 12.0,
    bool isBold = false,
    bool isItalic = false,
    String alignment = 'left',
  }) async {
    final pdf = pw.Document();

    pw.TextAlign pwAlign;
    switch (alignment) {
      case 'center':
        pwAlign = pw.TextAlign.center;
        break;
      case 'right':
        pwAlign = pw.TextAlign.right;
        break;
      case 'justify':
        pwAlign = pw.TextAlign.justify;
        break;
      default:
        pwAlign = pw.TextAlign.left;
    }

    // Split content by paragraphs
    final paragraphs = content.split('\n');

    // Pre-load embedded images found in markdown format: ![caption](path)
    final imageRegExp = RegExp(r'!\[(.*?)\]\((.*?)\)');
    final Map<String, Uint8List> loadedImages = {};
    for (final p in paragraphs) {
      final match = imageRegExp.firstMatch(p.trim());
      if (match != null) {
        final path = match.group(2)?.trim() ?? '';
        if (path.isNotEmpty && File(path).existsSync()) {
          try {
            loadedImages[path] = await File(path).readAsBytes();
          } catch (_) {}
        }
      }
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        header: (context) {
          return pw.Container(
            padding: const pw.EdgeInsets.only(bottom: 12),
            decoration: const pw.BoxDecoration(
              border: pw.Border(
                bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5),
              ),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  title.toUpperCase(),
                  style: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.grey700,
                  ),
                ),
                pw.Text(
                  'VERTEX DOCS SECURE EXPORT',
                  style: const pw.TextStyle(
                    fontSize: 8,
                    color: PdfColors.grey500,
                  ),
                ),
              ],
            ),
          );
        },
        footer: (context) {
          return pw.Container(
            padding: const pw.EdgeInsets.only(top: 12),
            decoration: const pw.BoxDecoration(
              border: pw.Border(
                top: pw.BorderSide(color: PdfColors.grey300, width: 0.5),
              ),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Created with Vertex Docs Mobile',
                  style: const pw.TextStyle(
                    fontSize: 8,
                    color: PdfColors.grey500,
                  ),
                ),
                pw.Text(
                  'Page ${context.pageNumber} of ${context.pagesCount}',
                  style: const pw.TextStyle(
                    fontSize: 9,
                    color: PdfColors.grey700,
                  ),
                ),
              ],
            ),
          );
        },
        build: (context) {
          return [
            pw.Text(
              title,
              style: pw.TextStyle(
                fontSize: 22,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.blueGrey900,
              ),
            ),
            pw.SizedBox(height: 16),
            ...paragraphs.map((p) {
              final trimmed = p.trim();
              if (trimmed.isEmpty) {
                return pw.SizedBox(height: 8);
              }

              // Check if embedded image ![caption](path)
              final imgMatch = imageRegExp.firstMatch(trimmed);
              if (imgMatch != null) {
                final caption = imgMatch.group(1)?.trim() ?? '';
                final path = imgMatch.group(2)?.trim() ?? '';
                if (loadedImages.containsKey(path)) {
                  return pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(vertical: 8),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.center,
                      children: [
                        pw.Container(
                          constraints: const pw.BoxConstraints(maxHeight: 220),
                          child: pw.Image(
                            pw.MemoryImage(loadedImages[path]!),
                            fit: pw.BoxFit.contain,
                          ),
                        ),
                        if (caption.isNotEmpty) ...[
                          pw.SizedBox(height: 4),
                          pw.Text(
                            caption,
                            style: const pw.TextStyle(
                              fontSize: 9,
                              color: PdfColors.grey600,
                              fontStyle: pw.FontStyle.italic,
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                }
              }

              // Check if bullet point
              if (trimmed.startsWith('• ') || trimmed.startsWith('- ')) {
                return pw.Padding(
                  padding: const pw.EdgeInsets.only(left: 14, bottom: 4),
                  child: pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        '• ',
                        style: pw.TextStyle(
                          fontSize: fontSize,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.Expanded(
                        child: pw.Text(
                          trimmed.substring(2),
                          style: pw.TextStyle(fontSize: fontSize),
                        ),
                      ),
                    ],
                  ),
                );
              }

              // Check if numbered list (e.g. "1. ")
              final numMatch = RegExp(r'^(\d+\.)\s+(.+)').firstMatch(trimmed);
              if (numMatch != null) {
                return pw.Padding(
                  padding: const pw.EdgeInsets.only(left: 14, bottom: 4),
                  child: pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        '${numMatch.group(1)} ',
                        style: pw.TextStyle(
                          fontSize: fontSize,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.Expanded(
                        child: pw.Text(
                          numMatch.group(2)!,
                          style: pw.TextStyle(fontSize: fontSize),
                        ),
                      ),
                    ],
                  ),
                );
              }

              // Regular paragraph
              return pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 8),
                child: pw.Text(
                  p,
                  textAlign: pwAlign,
                  style: pw.TextStyle(
                    fontSize: fontSize,
                    fontWeight: isBold
                        ? pw.FontWeight.bold
                        : pw.FontWeight.normal,
                    fontStyle: isItalic
                        ? pw.FontStyle.italic
                        : pw.FontStyle.normal,
                    lineSpacing: 1.4,
                  ),
                ),
              );
            }),
          ];
        },
      ),
    );

    final dir = await getApplicationDocumentsDirectory();
    final sanitizedTitle = title.replaceAll(RegExp(r'[^\w\s\.-]'), '_');
    final filePath =
        '${dir.path}/${sanitizedTitle}_${DateTime.now().millisecondsSinceEpoch}.pdf';
    final file = File(filePath);
    await file.writeAsBytes(await pdf.save());

    return file;
  }
}
