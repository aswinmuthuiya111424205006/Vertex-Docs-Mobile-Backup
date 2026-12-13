import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/storage/local_storage_service.dart';
import '../models/docx_document_model.dart';

class PdfExportService {
  static Future<File> generatePdfFromText({
    required String title,
    required String content,
    String? userId,
    double fontSize = 12.0,
    bool isBold = false,
    bool isItalic = false,
    bool isUnderline = false,
    bool isStrikethrough = false,
    String alignment = 'left',
    String? headerText,
    String? footerText,
    String? watermarkText,
    List<List<String>>? tableData,
    List<String>? imagePaths,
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

    final paragraphs = content.split('\n');

    // Pre-load images
    final Map<String, Uint8List> loadedImages = {};
    if (imagePaths != null) {
      for (final path in imagePaths) {
        if (File(path).existsSync()) {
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
          final headerDisplay =
              (headerText?.isNotEmpty == true ? headerText! : title)
                  .toUpperCase();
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
                  headerDisplay,
                  style: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.grey700,
                  ),
                ),
                pw.Text(
                  'JM DOXS SECURE EXPORT',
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
          final footerDisplay = footerText?.isNotEmpty == true
              ? footerText!
              : 'Created with JM Doxs Mobile';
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
                  footerDisplay,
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
            // Title
            pw.Text(
              title,
              textAlign: pwAlign,
              style: pw.TextStyle(
                fontSize: 22,
                fontWeight: pw.FontWeight.bold,
                color: PdfColor.fromHex('003B20'),
              ),
            ),
            pw.SizedBox(height: 16),

            // Optional Watermark banner
            if (watermarkText != null && watermarkText.isNotEmpty)
              pw.Center(
                child: pw.Transform.rotate(
                  angle: -0.4,
                  child: pw.Text(
                    watermarkText.toUpperCase(),
                    style: pw.TextStyle(
                      fontSize: 48,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.grey200,
                    ),
                  ),
                ),
              ),

            // Content paragraphs
            ...paragraphs.map((p) {
              final trimmed = p.trim();
              if (trimmed.isEmpty) {
                return pw.SizedBox(height: 8);
              }

              // Bullet points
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

              // Numbered list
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

              // Regular text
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
                    decoration: isUnderline
                        ? pw.TextDecoration.underline
                        : isStrikethrough
                        ? pw.TextDecoration.lineThrough
                        : pw.TextDecoration.none,
                    lineSpacing: 1.4,
                  ),
                ),
              );
            }),

            // Table Data
            if (tableData != null && tableData.isNotEmpty) ...[
              pw.SizedBox(height: 16),
              pw.Table(
                border: pw.TableBorder.all(
                  color: PdfColors.grey400,
                  width: 0.5,
                ),
                children: tableData.asMap().entries.map((entry) {
                  final isHeader = entry.key == 0;
                  return pw.TableRow(
                    decoration: isHeader
                        ? pw.BoxDecoration(color: PdfColor.fromHex('EDF3EF'))
                        : null,
                    children: entry.value.map((cellText) {
                      return pw.Padding(
                        padding: const pw.EdgeInsets.all(6),
                        child: pw.Text(
                          cellText,
                          style: pw.TextStyle(
                            fontSize: 10,
                            fontWeight: isHeader
                                ? pw.FontWeight.bold
                                : pw.FontWeight.normal,
                            color: isHeader
                                ? PdfColor.fromHex('003B20')
                                : PdfColors.black,
                          ),
                        ),
                      );
                    }).toList(),
                  );
                }).toList(),
              ),
            ],

            // Embedded Images
            ...loadedImages.values.map((bytes) {
              return pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 10),
                child: pw.Center(
                  child: pw.Image(
                    pw.MemoryImage(bytes),
                    height: 200,
                    fit: pw.BoxFit.contain,
                  ),
                ),
              );
            }),
          ];
        },
      ),
    );

    // Save in user vault or persistent app directory
    Directory dir;
    try {
      dir = await LocalStorageService.getLocalVaultDirectory(userId);
    } catch (_) {
      dir = await getApplicationDocumentsDirectory();
    }

    final sanitizedTitle = title.replaceAll(RegExp(r'[^\w\s\.-]'), '_');
    final filePath =
        '${dir.path}/${sanitizedTitle}_${DateTime.now().millisecondsSinceEpoch}.pdf';
    final file = File(filePath);
    await file.writeAsBytes(await pdf.save());

    return file;
  }

  /// Exports a rich [DocxDocument] into a formatted multi-page PDF preserving
  /// page size, orientation, margins, borders, headers/footers, rich text
  /// runs, alignments, lists, tables, images, and explicit page breaks.
  static Future<File> generatePdfFromRichDocument({
    required DocxDocument document,
    String? userId,
    String? outputPath,
    String? watermarkText,
  }) async {
    final pdf = pw.Document();
    final ps = document.pageSettings;

    PdfPageFormat baseFormat = switch (ps.pageSize) {
      DocxPageSize.letter => PdfPageFormat.letter,
      DocxPageSize.legal => PdfPageFormat.legal,
      DocxPageSize.a3 => PdfPageFormat.a3,
      DocxPageSize.a4 => PdfPageFormat.a4,
    };
    if (ps.orientation == DocxOrientation.landscape) {
      baseFormat = baseFormat.landscape;
    }

    final pageTheme = pw.PageTheme(
      pageFormat: baseFormat,
      margin: pw.EdgeInsets.fromLTRB(
        ps.marginLeftPt,
        ps.marginTopPt,
        ps.marginRightPt,
        ps.marginBottomPt,
      ),
      buildBackground: (context) {
        if (ps.pageBorderStyle == DocxBorderStyle.none) {
          return pw.SizedBox();
        }
        final borderCol = PdfColor.fromHex(ps.pageBorderColorHex);
        final width = ps.pageBorderStyle == DocxBorderStyle.thick ? 2.5 : 1.0;
        return pw.Container(
          margin: const pw.EdgeInsets.all(14),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: borderCol, width: width),
          ),
        );
      },
    );

    pw.TextAlign toPwAlign(DocxAlignment a) => switch (a) {
      DocxAlignment.center => pw.TextAlign.center,
      DocxAlignment.right => pw.TextAlign.right,
      DocxAlignment.justify => pw.TextAlign.justify,
      DocxAlignment.left => pw.TextAlign.left,
    };

    pw.Widget buildRichParagraph(DocxParagraphBlock p, {int numberIndex = 1}) {
      final headingBaseSize = switch (p.headingLevel) {
        1 => 20.0,
        2 => 16.0,
        3 => 13.5,
        4 => 12.0,
        _ => document.defaultFontSize,
      };

      final spans = p.runs.map((run) {
        final col = run.textColorHex != null
            ? PdfColor.fromHex(run.textColorHex!)
            : PdfColors.black;
        final bg = run.highlightColorHex != null
            ? PdfColor.fromHex(run.highlightColorHex!)
            : null;
        final decs = <pw.TextDecoration>[];
        if (run.underline) decs.add(pw.TextDecoration.underline);
        if (run.strikethrough) decs.add(pw.TextDecoration.lineThrough);

        final baseFontSz = p.hasResolvedHeadingStyle
            ? document.defaultFontSize
            : headingBaseSize;
        return pw.TextSpan(
          text: run.text,
          style: pw.TextStyle(
            fontSize: run.fontSize ?? baseFontSz,
            fontWeight:
                (run.bold || (p.headingLevel > 0 && !p.hasResolvedHeadingStyle))
                ? pw.FontWeight.bold
                : pw.FontWeight.normal,
            fontStyle: run.italic ? pw.FontStyle.italic : pw.FontStyle.normal,
            color: col,
            background: bg != null ? pw.BoxDecoration(color: bg) : null,
            decoration: decs.isEmpty
                ? pw.TextDecoration.none
                : pw.TextDecoration.combine(decs),
            lineSpacing: p.lineSpacing,
          ),
        );
      }).toList();

      final rich = pw.RichText(
        textAlign: toPwAlign(p.alignment),
        text: pw.TextSpan(children: spans),
      );

      final leftPad = p.indentLevel * 18.0;
      if (p.listType == DocxListType.bullet ||
          p.listType == DocxListType.numbered) {
        final marker = p.listType == DocxListType.bullet
            ? '•  '
            : '$numberIndex.  ';
        return pw.Padding(
          padding: pw.EdgeInsets.only(
            left: leftPad + 12,
            top: p.spaceBeforePt,
            bottom: p.spaceAfterPt,
          ),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                marker,
                style: pw.TextStyle(
                  fontSize: headingBaseSize,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.Expanded(child: rich),
            ],
          ),
        );
      }

      return pw.Padding(
        padding: pw.EdgeInsets.only(
          left: leftPad,
          top: p.spaceBeforePt,
          bottom: p.spaceAfterPt,
        ),
        child: rich,
      );
    }

    int numberedCounter = 0;
    final widgets = <pw.Widget>[];

    if (watermarkText != null && watermarkText.isNotEmpty) {
      widgets.add(
        pw.Center(
          child: pw.Transform.rotate(
            angle: -0.35,
            child: pw.Text(
              watermarkText.toUpperCase(),
              style: pw.TextStyle(
                fontSize: 40,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.grey200,
              ),
            ),
          ),
        ),
      );
    }

    for (final block in document.blocks) {
      if (block is DocxParagraphBlock) {
        if (block.listType == DocxListType.numbered) {
          numberedCounter++;
        } else {
          numberedCounter = 0;
        }
        widgets.add(buildRichParagraph(block, numberIndex: numberedCounter));
      } else if (block is DocxTableBlock) {
        numberedCounter = 0;
        widgets.add(
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 8),
            child: pw.Table(
              border: block.showBorders
                  ? pw.TableBorder.all(
                      color: PdfColor.fromHex(block.borderColorHex),
                      width: block.borderWidthPt,
                    )
                  : const pw.TableBorder(),
              children: block.rows.map((row) {
                return pw.TableRow(
                  children: row.map((cell) {
                    final bg = cell.backgroundColorHex != null
                        ? PdfColor.fromHex(cell.backgroundColorHex!)
                        : null;
                    return pw.Container(
                      color: bg,
                      padding: const pw.EdgeInsets.all(6),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: cell.paragraphs
                            .map((cp) => buildRichParagraph(cp))
                            .toList(),
                      ),
                    );
                  }).toList(),
                );
              }).toList(),
            ),
          ),
        );
      } else if (block is DocxImageBlock) {
        numberedCounter = 0;
        try {
          final memImg = pw.MemoryImage(block.imageBytes);
          final align = switch (block.alignment) {
            DocxAlignment.left => pw.Alignment.centerLeft,
            DocxAlignment.right => pw.Alignment.centerRight,
            _ => pw.Alignment.center,
          };
          widgets.add(
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 8),
              child: pw.Align(
                alignment: align,
                child: pw.Image(
                  memImg,
                  width: block.widthPt.clamp(40.0, ps.contentWidthPt),
                  height: block.heightPt.clamp(40.0, ps.contentHeightPt * 0.8),
                  fit: pw.BoxFit.contain,
                ),
              ),
            ),
          );
        } catch (_) {}
      } else if (block is DocxPageBreakBlock) {
        numberedCounter = 0;
        widgets.add(pw.NewPage());
      }
    }

    pdf.addPage(
      pw.MultiPage(
        pageTheme: pageTheme,
        header: document.headerText.trim().isEmpty
            ? null
            : (context) => pw.Container(
                padding: const pw.EdgeInsets.only(bottom: 8),
                decoration: const pw.BoxDecoration(
                  border: pw.Border(
                    bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5),
                  ),
                ),
                child: pw.Text(
                  document.headerText
                      .replaceAll('{page}', '${context.pageNumber}')
                      .replaceAll('{total}', '${context.pagesCount}'),
                  style: const pw.TextStyle(
                    fontSize: 9,
                    color: PdfColors.grey600,
                  ),
                ),
              ),
        footer:
            (document.footerText.trim().isEmpty && !document.showPageNumbers)
            ? null
            : (context) {
                final raw = document.footerText.trim().isNotEmpty
                    ? document.footerText
                    : 'Page {page} of {total}';
                final resolved = raw
                    .replaceAll('{page}', '${context.pageNumber}')
                    .replaceAll('{total}', '${context.pagesCount}');
                return pw.Container(
                  padding: const pw.EdgeInsets.only(top: 8),
                  decoration: const pw.BoxDecoration(
                    border: pw.Border(
                      top: pw.BorderSide(color: PdfColors.grey300, width: 0.5),
                    ),
                  ),
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text(
                        resolved,
                        style: const pw.TextStyle(
                          fontSize: 9,
                          color: PdfColors.grey600,
                        ),
                      ),
                      if (document.showPageNumbers && !raw.contains('{page}'))
                        pw.Text(
                          'Page ${context.pageNumber} of ${context.pagesCount}',
                          style: const pw.TextStyle(
                            fontSize: 9,
                            color: PdfColors.grey600,
                          ),
                        ),
                    ],
                  ),
                );
              },
        build: (context) => widgets.isEmpty ? [pw.SizedBox()] : widgets,
      ),
    );

    String resolvedPath = outputPath ?? '';
    if (resolvedPath.isEmpty) {
      Directory dir;
      try {
        dir = await LocalStorageService.getLocalVaultDirectory(userId);
      } catch (_) {
        dir = await getApplicationDocumentsDirectory();
      }
      final sanitizedTitle = document.title.replaceAll(
        RegExp(r'[^\w\s\.-]'),
        '_',
      );
      resolvedPath =
          '${dir.path}/${sanitizedTitle}_${DateTime.now().millisecondsSinceEpoch}.pdf';
    }

    final file = File(resolvedPath);
    if (!await file.parent.exists()) {
      await file.parent.create(recursive: true);
    }
    await file.writeAsBytes(await pdf.save());
    return file;
  }
}
