import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:archive/archive.dart';
import 'package:pdf/pdf.dart' as pdf;
import 'package:pdf/widgets.dart' as pw;

import '../models/presentation_models.dart';
import 'presentation_import_service.dart';

/// Exports [PresentationDeck] to real `.pptx` packages and `.pdf` documents.
class PresentationExportService {
  static const double _emuPerPt = 12700.0;

  static Uint8List exportToPptxBytes(PresentationDeck deck) {
    final archive = Archive();
    final preservedFiles = <String, ArchiveFile>{};

    if (deck.originalArchiveBytes != null &&
        deck.originalArchiveBytes!.isNotEmpty) {
      try {
        final orig = ZipDecoder().decodeBytes(deck.originalArchiveBytes!);
        for (final f in orig.files) {
          if (!f.isFile) continue;
          if (f.name == '[Content_Types].xml' ||
              f.name == 'ppt/presentation.xml' ||
              f.name == 'ppt/_rels/presentation.xml.rels' ||
              f.name.startsWith('ppt/slides/slide') ||
              f.name.startsWith('ppt/slides/_rels/slide')) {
            continue;
          }
          preservedFiles[f.name] = f;
        }
      } catch (_) {}
    }

    if (!preservedFiles.containsKey('_rels/.rels')) {
      _addUtf8(archive, '_rels/.rels', _rootRelsXml());
    }
    for (final f in preservedFiles.values) {
      archive.addFile(ArchiveFile(f.name, f.size, f.content));
    }

    int mediaCounter = 1;
    final mediaFiles = <String, Uint8List>{};
    final extraImageExts = <String>{'png', 'jpg', 'jpeg'};

    for (int sIdx = 0; sIdx < deck.slides.length; sIdx++) {
      final slide = deck.slides[sIdx];
      final slideNum = sIdx + 1;
      final relEntries = <({String rId, String target})>[];
      int relIdx = 1;

      final slideBuf = StringBuffer();
      slideBuf.write(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
        'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"'
        '${slide.isHidden ? ' show="0"' : ''}>'
        '<p:cSld>',
      );

      // Slide background
      slideBuf.write(
        '<p:bg><p:bgPr><a:solidFill>'
        '<a:srgbClr val="${_hexRgb(slide.backgroundColor)}"/>'
        '</a:solidFill><a:effectLst/></p:bgPr></p:bg>',
      );

      slideBuf.write(
        '<p:spTree>'
        '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>'
        '<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/>'
        '<a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>',
      );

      int spId = 2;
      for (final obj in slide.objects) {
        final cx = (obj.x * _emuPerPt).round();
        final cy = (obj.y * _emuPerPt).round();
        final cw = (obj.width * _emuPerPt).round();
        final ch = (obj.height * _emuPerPt).round();
        final rotAttr = obj.rotationDeg != 0
            ? ' rot="${(obj.rotationDeg * 60000).round()}"'
            : '';

        if (obj.type == SlideObjectType.image && obj.imageBytes != null) {
          final ext = (obj.imageExt ?? 'png').toLowerCase();
          extraImageExts.add(ext);
          final mediaName = 'image_s${slideNum}_${mediaCounter++}.$ext';
          final mediaPath = 'ppt/media/$mediaName';
          mediaFiles[mediaPath] = obj.imageBytes!;
          final rId = 'rId${relIdx++}';
          relEntries.add((rId: rId, target: '../media/$mediaName'));

          slideBuf.write(
            '<p:pic>'
            '<p:nvPicPr><p:cNvPr id="${spId++}" name="Picture"/><p:cNvPicPr/><p:nvPr/></p:nvPicPr>'
            '<p:blipFill><a:blip r:embed="$rId"/><a:stretch><a:fillRect/></a:stretch></p:blipFill>'
            '<p:spPr><a:xfrm$rotAttr><a:off x="$cx" y="$cy"/><a:ext cx="$cw" cy="$ch"/></a:xfrm>'
            '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr>'
            '</p:pic>',
          );
          continue;
        }

        if (obj.type == SlideObjectType.table && obj.tableRows.isNotEmpty) {
          final colCount = obj.tableRows.first.length.clamp(1, 20);
          final colW = (cw / colCount).round();
          final rowH = (ch / obj.tableRows.length).round();

          slideBuf.write(
            '<p:graphicFrame>'
            '<p:nvGraphicFramePr><p:cNvPr id="${spId++}" name="Table"/><p:cNvGraphicFramePr/><p:nvPr/></p:nvGraphicFramePr>'
            '<p:xfrm$rotAttr><a:off x="$cx" y="$cy"/><a:ext cx="$cw" cy="$ch"/></p:xfrm>'
            '<a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/table">'
            '<a:tbl><a:tblPr firstRow="1" bandRow="1"/><a:tblGrid>',
          );
          for (int c = 0; c < colCount; c++) {
            slideBuf.write('<a:gridCol w="$colW"/>');
          }
          slideBuf.write('</a:tblGrid>');
          for (final r in obj.tableRows) {
            slideBuf.write('<a:tr h="$rowH">');
            for (final cellText in r) {
              slideBuf.write(
                '<a:tc><a:txBody><a:bodyPr/><a:lstStyle/><a:p>'
                '<a:r><a:rPr lang="en-US" sz="1200"/><a:t>${_xmlEscape(cellText)}</a:t></a:r>'
                '</a:p></a:txBody><a:tcPr/></a:tc>',
              );
            }
            slideBuf.write('</a:tr>');
          }
          slideBuf.write(
            '</a:tbl></a:graphicData></a:graphic></p:graphicFrame>',
          );
          continue;
        }

        // Shape or TextBox
        final prst = switch (obj.type == SlideObjectType.shape
            ? obj.shapeKind
            : SlideShapeKind.rectangle) {
          SlideShapeKind.roundedRect => 'roundRect',
          SlideShapeKind.ellipse => 'ellipse',
          SlideShapeKind.line => 'line',
          SlideShapeKind.arrow => 'rightArrow',
          SlideShapeKind.rectangle => 'rect',
        };

        slideBuf.write(
          '<p:sp>'
          '<p:nvSpPr><p:cNvPr id="${spId++}" name="${obj.isTitle ? 'Title' : 'Shape'}"/>'
          '<p:cNvSpPr${obj.type == SlideObjectType.textBox ? ' txBox="1"' : ''}/>'
          '<p:nvPr${obj.isTitle ? '><p:ph type="title"/></p:nvPr>' : '/>'}'
          '</p:nvSpPr>'
          '<p:spPr><a:xfrm$rotAttr><a:off x="$cx" y="$cy"/><a:ext cx="$cw" cy="$ch"/></a:xfrm>'
          '<a:prstGeom prst="$prst"><a:avLst/></a:prstGeom>',
        );

        if (obj.fillColor != null) {
          slideBuf.write(
            '<a:solidFill><a:srgbClr val="${_hexRgb(obj.fillColor!)}"/></a:solidFill>',
          );
        } else {
          slideBuf.write('<a:noFill/>');
        }

        if (obj.type == SlideObjectType.shape && obj.borderWidth > 0) {
          final wEmu = (obj.borderWidth * _emuPerPt).round();
          slideBuf.write(
            '<a:ln w="$wEmu"><a:solidFill><a:srgbClr val="${_hexRgb(obj.borderColor)}"/></a:solidFill></a:ln>',
          );
        } else {
          slideBuf.write('<a:ln><a:noFill/></a:ln>');
        }
        slideBuf.write('</p:spPr>');

        // Text body
        final lines = obj.text.split('\n');
        final algn = switch (obj.textAlign) {
          TextAlign.center => 'ctr',
          TextAlign.right => 'r',
          _ => 'l',
        };
        final szAttr = (obj.fontSize * 100).round();
        final bAttr = obj.bold ? ' b="1"' : '';
        final iAttr = obj.italic ? ' i="1"' : '';
        final uAttr = obj.underline ? ' u="sng"' : '';

        slideBuf.write('<p:txBody><a:bodyPr wrap="square"/><a:lstStyle/>');
        for (final line in lines) {
          slideBuf.write('<a:p><a:pPr algn="$algn">');
          if (obj.bulleted) slideBuf.write('<a:buChar char="•"/>');
          slideBuf.write(
            '</a:pPr><a:r><a:rPr lang="en-US" sz="$szAttr"$bAttr$iAttr$uAttr>'
            '<a:solidFill><a:srgbClr val="${_hexRgb(obj.textColor)}"/></a:solidFill>'
            '<a:latin typeface="${_xmlEscape(obj.fontFamily)}"/>'
            '</a:rPr><a:t>${_xmlEscape(line)}</a:t></a:r></a:p>',
          );
        }
        slideBuf.write('</p:txBody></p:sp>');
      }

      slideBuf.write('</p:spTree></p:cSld>');

      // Slide transition
      switch (slide.transition) {
        case SlideTransitionType.fade:
          slideBuf.write('<p:transition><p:fade/></p:transition>');
          break;
        case SlideTransitionType.push:
          slideBuf.write('<p:transition><p:push/></p:transition>');
          break;
        case SlideTransitionType.wipe:
          slideBuf.write('<p:transition><p:wipe/></p:transition>');
          break;
        case SlideTransitionType.none:
          break;
      }

      slideBuf.write('</p:sld>');
      _addUtf8(archive, 'ppt/slides/slide$slideNum.xml', slideBuf.toString());
      _addUtf8(
        archive,
        'ppt/slides/_rels/slide$slideNum.xml.rels',
        _slideRelsXml(relEntries),
      );
    }

    for (final entry in mediaFiles.entries) {
      archive.addFile(ArchiveFile(entry.key, entry.value.length, entry.value));
    }

    _addUtf8(archive, 'ppt/presentation.xml', _presentationXml(deck));
    _addUtf8(
      archive,
      'ppt/_rels/presentation.xml.rels',
      _presentationRelsXml(deck.slides.length),
    );
    _addUtf8(
      archive,
      '[Content_Types].xml',
      _contentTypesXml(deck.slides.length, extraImageExts),
    );

    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  /// Exports all visible slides into a multi-page PDF document.
  static Future<Uint8List> exportToPdfBytes(PresentationDeck deck) async {
    final doc = pw.Document();
    final pageFormat = pdf.PdfPageFormat(deck.slideWidth, deck.slideHeight);

    for (final slide in deck.slides) {
      if (slide.isHidden) continue;
      doc.addPage(
        pw.Page(
          pageFormat: pageFormat,
          margin: pw.EdgeInsets.zero,
          build: (_) {
            return pw.Container(
              width: deck.slideWidth,
              height: deck.slideHeight,
              color: _toPdfColor(slide.backgroundColor),
              child: pw.Stack(
                children: [
                  for (final obj in slide.objects) _buildPdfObject(obj),
                ],
              ),
            );
          },
        ),
      );
    }
    return doc.save();
  }

  static pw.Widget _buildPdfObject(SlideObject obj) {
    pw.Widget child;
    if (obj.type == SlideObjectType.image && obj.imageBytes != null) {
      child = pw.Image(pw.MemoryImage(obj.imageBytes!), fit: pw.BoxFit.contain);
    } else if (obj.type == SlideObjectType.table && obj.tableRows.isNotEmpty) {
      child = pw.TableHelper.fromTextArray(
        data: obj.tableRows,
        cellStyle: const pw.TextStyle(fontSize: 10),
      );
    } else if (obj.type == SlideObjectType.shape) {
      child = pw.Container(
        decoration: pw.BoxDecoration(
          color: obj.fillColor != null ? _toPdfColor(obj.fillColor!) : null,
          border: obj.borderWidth > 0
              ? pw.Border.all(
                  color: _toPdfColor(obj.borderColor),
                  width: obj.borderWidth,
                )
              : null,
          shape: obj.shapeKind == SlideShapeKind.ellipse
              ? pw.BoxShape.circle
              : pw.BoxShape.rectangle,
        ),
      );
    } else {
      child = pw.Text(
        obj.text,
        style: pw.TextStyle(
          fontSize: obj.fontSize,
          fontWeight: obj.bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          fontStyle: obj.italic ? pw.FontStyle.italic : pw.FontStyle.normal,
          color: _toPdfColor(obj.textColor),
        ),
      );
    }

    return pw.Positioned(
      left: obj.x,
      top: obj.y,
      child: pw.SizedBox(width: obj.width, height: obj.height, child: child),
    );
  }

  static pdf.PdfColor _toPdfColor(Color c) {
    return pdf.PdfColor(c.r, c.g, c.b, c.a);
  }

  /// Atomically saves `.pptx` to [targetFile] and verifies it reopens cleanly.
  static Future<File> saveToFile(PresentationDeck deck, File targetFile) async {
    final bytes = exportToPptxBytes(deck);
    final tmpFile = File('${targetFile.path}.tmp');
    try {
      await tmpFile.writeAsBytes(bytes, flush: true);
      final verifyBytes = await tmpFile.readAsBytes();
      PresentationImportService.importBytes(
        verifyBytes,
        fileName: targetFile.path.split(RegExp(r'[\\/]')).last,
      );
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      await tmpFile.rename(targetFile.path);
      return targetFile;
    } catch (e) {
      if (await tmpFile.exists()) {
        try {
          await tmpFile.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  static void _addUtf8(Archive archive, String path, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(path, bytes.length, bytes));
  }

  static String _hexRgb(Color c) {
    final r = (c.r * 255)
        .round()
        .clamp(0, 255)
        .toRadixString(16)
        .padLeft(2, '0');
    final g = (c.g * 255)
        .round()
        .clamp(0, 255)
        .toRadixString(16)
        .padLeft(2, '0');
    final b = (c.b * 255)
        .round()
        .clamp(0, 255)
        .toRadixString(16)
        .padLeft(2, '0');
    return '$r$g$b'.toUpperCase();
  }

  static String _xmlEscape(String s) {
    return s
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  static String _presentationXml(PresentationDeck deck) {
    final cx = (deck.slideWidth * _emuPerPt).round();
    final cy = (deck.slideHeight * _emuPerPt).round();
    final buf = StringBuffer();
    buf.write(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<p:presentation xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
      'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">'
      '<p:sldIdLst>',
    );
    for (int i = 0; i < deck.slides.length; i++) {
      buf.write('<p:sldId id="${256 + i}" r:id="rId${i + 1}"/>');
    }
    buf.write(
      '</p:sldIdLst>'
      '<p:sldSz cx="$cx" cy="$cy"/>'
      '<p:notesSz cx="$cy" cy="$cx"/>'
      '</p:presentation>',
    );
    return buf.toString();
  }

  static String _presentationRelsXml(int slideCount) {
    final buf = StringBuffer();
    buf.write(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">',
    );
    for (int i = 0; i < slideCount; i++) {
      buf.write(
        '<Relationship Id="rId${i + 1}" '
        'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" '
        'Target="slides/slide${i + 1}.xml"/>',
      );
    }
    buf.write('</Relationships>');
    return buf.toString();
  }

  static String _slideRelsXml(List<({String rId, String target})> entries) {
    final buf = StringBuffer();
    buf.write(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">',
    );
    for (final e in entries) {
      buf.write(
        '<Relationship Id="${e.rId}" '
        'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" '
        'Target="${_xmlEscape(e.target)}"/>',
      );
    }
    buf.write('</Relationships>');
    return buf.toString();
  }

  static String _contentTypesXml(int slideCount, Set<String> imgExts) {
    final buf = StringBuffer();
    buf.write(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>',
    );
    for (final ext in imgExts) {
      final mime = ext == 'jpg' || ext == 'jpeg' ? 'image/jpeg' : 'image/$ext';
      buf.write('<Default Extension="$ext" ContentType="$mime"/>');
    }
    buf.write(
      '<Override PartName="/ppt/presentation.xml" '
      'ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/>',
    );
    for (int i = 0; i < slideCount; i++) {
      buf.write(
        '<Override PartName="/ppt/slides/slide${i + 1}.xml" '
        'ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>',
      );
    }
    buf.write('</Types>');
    return buf.toString();
  }

  static String _rootRelsXml() {
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" '
        'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" '
        'Target="ppt/presentation.xml"/>'
        '</Relationships>';
  }
}
