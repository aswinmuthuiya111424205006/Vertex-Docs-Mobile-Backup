import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../../core/storage/local_storage_service.dart';
import '../models/docx_document_model.dart';

/// Genuine OpenXML (.docx) generator & roundtrip serializer.
///
/// Produces valid WordprocessingML ZIP packages readable by Microsoft Word,
/// Google Docs, LibreOffice, and JM Vertex Docs. Preserves unedited archive
/// entries (themes, fonts, customXml) and unknown XML elements from opened
/// `.docx` files.
class DocxExportService {
  /// Legacy flat export API preserved for existing callers.
  static Future<File> exportDocx({
    required String title,
    required String content,
    File? targetFile,
    String? author,
    String? userId,
    double fontSize = 11.0,
    bool isBold = false,
    bool isItalic = false,
    String alignment = 'left',
    String? headerText,
    String? footerText,
    List<List<String>>? tableData,
  }) async {
    final blocks = <DocxBlock>[];
    int idx = 0;
    final trimmedTitle = title.trim();
    final contentLines = content.split('\n');
    final firstNonEmptyLine = contentLines
        .map((e) => e.trim())
        .firstWhere((e) => e.isNotEmpty, orElse: () => '');
    if (trimmedTitle.isNotEmpty &&
        !trimmedTitle.startsWith('Untitled') &&
        firstNonEmptyLine != trimmedTitle) {
      blocks.add(
        DocxParagraphBlock(
          id: 'p_${idx++}',
          styleId: 'Title',
          alignment: DocxAlignment.center,
          runs: [
            DocxRun(
              text: trimmedTitle,
              fontSize: fontSize > 16 ? fontSize : 18.0,
              bold: true,
            ),
          ],
        ),
      );
    }
    for (final line in contentLines) {
      blocks.add(
        DocxParagraphBlock(
          id: 'p_${idx++}',
          alignment: DocxAlignmentX.fromOoxml(alignment),
          runs: [
            DocxRun(
              text: line,
              fontSize: fontSize,
              bold: isBold,
              italic: isItalic,
            ),
          ],
        ),
      );
    }
    if (tableData != null && tableData.isNotEmpty) {
      blocks.add(
        DocxTableBlock(
          id: 'tbl_legacy',
          rows: [
            for (int r = 0; r < tableData.length; r++)
              [
                for (final cellText in tableData[r])
                  DocxTableCell(
                    isHeader: r == 0,
                    backgroundColorHex: r == 0 ? 'E8F5E9' : null,
                    paragraphs: [
                      DocxParagraphBlock(
                        id: 'cp_${r}_${idx++}',
                        runs: [DocxRun(text: cellText, bold: r == 0)],
                      ),
                    ],
                  ),
              ],
          ],
        ),
      );
    }

    final resolvedAuthor = (author != null && author.trim().isNotEmpty)
        ? author.trim()
        : 'JM Vertex Docs';

    final doc = DocxDocument(
      title: title,
      author: resolvedAuthor,
      blocks: blocks,
      headerText: headerText ?? '',
      footerText: footerText ?? '',
    );

    final String targetPath;
    if (targetFile != null) {
      targetPath = targetFile.path;
    } else {
      final safeName = _sanitizeFileName(title);
      final dir = await LocalStorageService.getLocalVaultDirectory(userId);
      targetPath =
          '${dir.path}${Platform.pathSeparator}${safeName}_${DateTime.now().millisecondsSinceEpoch}.docx';
    }
    return exportRichDocx(document: doc, filePath: targetPath);
  }

  /// Exports [document] to a genuine `.docx` file at [filePath].
  /// Writes atomically via a temporary `.tmp` file then renames so an
  /// interrupted write never corrupts an existing document.
  static Future<File> exportRichDocx({
    required DocxDocument document,
    required String filePath,
  }) async {
    final bytes = serializeRichDocx(document);
    final targetFile = File(filePath);
    if (!await targetFile.parent.exists()) {
      await targetFile.parent.create(recursive: true);
    }
    final tempFile = File('$filePath.tmp');
    await tempFile.writeAsBytes(bytes, flush: true);
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    return tempFile.rename(filePath);
  }

  /// Serializes [document] into genuine `.docx` OpenXML archive bytes.
  static Uint8List serializeRichDocx(DocxDocument document) {
    final archive = Archive();

    // Track image & hyperlink relationships
    final List<_OutRel> docRels = [];
    int relCounter = 1;
    String nextRelId() => 'rId${relCounter++}';

    final stylesRelId = nextRelId();
    docRels.add(
      _OutRel(
        id: stylesRelId,
        type: 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles',
        target: 'styles.xml',
      ),
    );

    final numberingRelId = nextRelId();
    docRels.add(
      _OutRel(
        id: numberingRelId,
        type: 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/numbering',
        target: 'numbering.xml',
      ),
    );

    final bool hasHeader = document.headerText.trim().isNotEmpty;
    final bool hasFooter =
        document.footerText.trim().isNotEmpty || document.showPageNumbers;

    String? headerRelId;
    if (hasHeader) {
      headerRelId = nextRelId();
      docRels.add(
        _OutRel(
          id: headerRelId,
          type: 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/header',
          target: 'header1.xml',
        ),
      );
    }

    String? footerRelId;
    if (hasFooter) {
      footerRelId = nextRelId();
      docRels.add(
        _OutRel(
          id: footerRelId,
          type: 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer',
          target: 'footer1.xml',
        ),
      );
    }

    // Collect media files and hyperlinks from blocks
    final Map<String, String> imageBlockToRelId = {};
    final Map<String, String> hyperlinkToRelId = {};
    final Map<String, List<int>> mediaEntries = {};
    final Set<String> imageExtensions = {};
    int mediaCounter = 1;
    int docPrCounter = 1;

    void collectParagraphRels(DocxParagraphBlock p) {
      for (final run in p.runs) {
        final url = run.hyperlinkUrl?.trim();
        if (url != null &&
            url.isNotEmpty &&
            !hyperlinkToRelId.containsKey(url)) {
          final rId = nextRelId();
          hyperlinkToRelId[url] = rId;
          docRels.add(
            _OutRel(
              id: rId,
              type: 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink',
              target: url,
              isExternal: true,
            ),
          );
        }
      }
    }

    for (final block in document.blocks) {
      if (block is DocxParagraphBlock) {
        collectParagraphRels(block);
      } else if (block is DocxTableBlock) {
        for (final row in block.rows) {
          for (final cell in row) {
            for (final p in cell.paragraphs) {
              collectParagraphRels(p);
            }
          }
        }
      } else if (block is DocxImageBlock) {
        final ext = _imageExtension(block.fileName, block.mimeType);
        imageExtensions.add(ext);
        final mediaName = 'image${mediaCounter++}.$ext';
        final relId = nextRelId();
        imageBlockToRelId[block.id] = relId;
        mediaEntries['word/media/$mediaName'] = block.imageBytes;
        docRels.add(
          _OutRel(
            id: relId,
            type: 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/image',
            target: 'media/$mediaName',
          ),
        );
      }
    }

    // Preserve untouched original archive entries (excluding regenerated files & old media)
    for (final entry in document.preservedArchiveEntries.entries) {
      if (entry.key.startsWith('word/media/')) continue;
      if (entry.key == 'word/styles.xml') continue;
      archive.addFile(ArchiveFile(entry.key, entry.value.length, entry.value));
    }

    // Preserve styles.xml from source if available, else generate default styles.xml
    final stylesBytes =
        document.preservedArchiveEntries['word/styles.xml'] ??
        utf8.encode(
          _buildStylesXml(
            defaultFontFamily: document.defaultFontFamily,
            defaultFontSize: document.defaultFontSize,
          ),
        );
    archive.addFile(
      ArchiveFile('word/styles.xml', stylesBytes.length, stylesBytes),
    );

    // 1. [Content_Types].xml
    final contentTypesBytes = utf8.encode(
      _buildContentTypesXml(
        hasHeader: hasHeader,
        hasFooter: hasFooter,
        imageExtensions: imageExtensions,
      ),
    );
    archive.addFile(
      ArchiveFile(
        '[Content_Types].xml',
        contentTypesBytes.length,
        contentTypesBytes,
      ),
    );

    // 2. _rels/.rels
    final rootRelsBytes = utf8.encode(_buildRootRelsXml());
    archive.addFile(
      ArchiveFile('_rels/.rels', rootRelsBytes.length, rootRelsBytes),
    );

    // 3. docProps/core.xml
    final coreBytes = utf8.encode(
      _buildCorePropsXml(title: document.title, author: document.author),
    );
    archive.addFile(
      ArchiveFile('docProps/core.xml', coreBytes.length, coreBytes),
    );

    // 4. word/_rels/document.xml.rels
    final docRelsBytes = utf8.encode(_buildDocRelsXml(docRels));
    archive.addFile(
      ArchiveFile(
        'word/_rels/document.xml.rels',
        docRelsBytes.length,
        docRelsBytes,
      ),
    );

    // 5. word/numbering.xml
    final numberingBytes = utf8.encode(_buildNumberingXml());
    archive.addFile(
      ArchiveFile('word/numbering.xml', numberingBytes.length, numberingBytes),
    );

    // 6. Optional header1.xml & footer1.xml
    if (hasHeader) {
      final headerBytes = utf8.encode(
        _buildHeaderFooterXml(
          rootTag: 'w:hdr',
          text: document.headerText,
          align: document.headerAlignment.ooxmlVal,
          colorHex: document.headerTextColorHex,
        ),
      );
      archive.addFile(
        ArchiveFile('word/header1.xml', headerBytes.length, headerBytes),
      );
    }

    if (hasFooter) {
      final footerText = document.footerText.trim().isNotEmpty
          ? (document.showPageNumbers && !document.footerText.contains('{page}')
                ? '${document.footerText}  |  Page {page} of {total}'
                : document.footerText)
          : 'Page {page} of {total}';
      final footerBytes = utf8.encode(
        _buildHeaderFooterXml(
          rootTag: 'w:ftr',
          text: footerText,
          align: document.footerAlignment.ooxmlVal,
          colorHex: document.footerTextColorHex,
        ),
      );
      archive.addFile(
        ArchiveFile('word/footer1.xml', footerBytes.length, footerBytes),
      );
    }

    // 7. word/media/*
    for (final media in mediaEntries.entries) {
      archive.addFile(ArchiveFile(media.key, media.value.length, media.value));
    }

    // 8. word/document.xml
    final docXmlStr = _buildDocumentXml(
      document: document,
      hyperlinkToRelId: hyperlinkToRelId,
      imageBlockToRelId: imageBlockToRelId,
      nextDocPrId: () => docPrCounter++,
      headerRelId: headerRelId,
      footerRelId: footerRelId,
    );
    final docXmlBytes = utf8.encode(docXmlStr);
    archive.addFile(
      ArchiveFile('word/document.xml', docXmlBytes.length, docXmlBytes),
    );

    final zipped = ZipEncoder().encode(archive);
    return Uint8List.fromList(zipped);
  }

  static String _buildDocumentXml({
    required DocxDocument document,
    required Map<String, String> hyperlinkToRelId,
    required Map<String, String> imageBlockToRelId,
    required int Function() nextDocPrId,
    String? headerRelId,
    String? footerRelId,
  }) {
    final body = StringBuffer();

    for (final block in document.blocks) {
      if (block is DocxParagraphBlock) {
        body.write(_serializeParagraph(block, hyperlinkToRelId));
      } else if (block is DocxTableBlock) {
        body.write(_serializeTable(block, hyperlinkToRelId));
      } else if (block is DocxImageBlock) {
        final relId = imageBlockToRelId[block.id];
        if (relId != null) {
          body.write(
            _serializeImageParagraph(
              block,
              relId: relId,
              docPrId: nextDocPrId(),
            ),
          );
        }
      } else if (block is DocxPageBreakBlock) {
        body.write('<w:p><w:r><w:br w:type="page"/></w:r></w:p>');
      } else if (block is DocxUnknownBlock) {
        body.write(block.rawXml);
      }
    }

    // Section properties (page size, orientation, margins, borders, header/footer)
    final ps = document.pageSettings;
    final isLandscape = ps.orientation == DocxOrientation.landscape;
    final pgW = isLandscape ? ps.pageSize.heightTwips : ps.pageSize.widthTwips;
    final pgH = isLandscape ? ps.pageSize.widthTwips : ps.pageSize.heightTwips;
    final mTop = (ps.marginTopPt * 20).round();
    final mBottom = (ps.marginBottomPt * 20).round();
    final mLeft = (ps.marginLeftPt * 20).round();
    final mRight = (ps.marginRightPt * 20).round();

    final sect = StringBuffer('<w:sectPr>');
    if (headerRelId != null) {
      sect.write(
        '<w:headerReference w:type="default" r:id="${_esc(headerRelId)}"/>',
      );
    }
    if (footerRelId != null) {
      sect.write(
        '<w:footerReference w:type="default" r:id="${_esc(footerRelId)}"/>',
      );
    }
    sect.write(
      '<w:pgSz w:w="$pgW" w:h="$pgH"${isLandscape ? ' w:orient="landscape"' : ''}/>',
    );
    sect.write(
      '<w:pgMar w:top="$mTop" w:right="$mRight" w:bottom="$mBottom" w:left="$mLeft" w:header="720" w:footer="720" w:gutter="0"/>',
    );
    if (ps.pageBorderStyle != DocxBorderStyle.none) {
      final bVal = ps.pageBorderStyle.ooxmlVal;
      final bCol = _esc(ps.pageBorderColorHex);
      final bSz = ps.pageBorderStyle == DocxBorderStyle.thick ? '18' : '8';
      sect.write(
        '<w:pgBorders w:offsetFrom="page">'
        '<w:top w:val="$bVal" w:sz="$bSz" w:space="24" w:color="$bCol"/>'
        '<w:left w:val="$bVal" w:sz="$bSz" w:space="24" w:color="$bCol"/>'
        '<w:bottom w:val="$bVal" w:sz="$bSz" w:space="24" w:color="$bCol"/>'
        '<w:right w:val="$bVal" w:sz="$bSz" w:space="24" w:color="$bCol"/>'
        '</w:pgBorders>',
      );
    }
    sect.write('</w:sectPr>');

    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document '
        'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
        'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
        'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
        'xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">'
        '<w:body>${body.toString()}${sect.toString()}</w:body>'
        '</w:document>';
  }

  static String _serializeParagraph(
    DocxParagraphBlock p,
    Map<String, String> hyperlinkToRelId,
  ) {
    final sb = StringBuffer('<w:p><w:pPr>');
    if (p.styleId != null && p.styleId!.isNotEmpty) {
      sb.write('<w:pStyle w:val="${_esc(p.styleId!)}"/>');
    } else if (p.headingLevel > 0) {
      sb.write('<w:pStyle w:val="Heading${p.headingLevel}"/>');
    }
    if (p.pageBreakBefore) {
      sb.write('<w:pageBreakBefore/>');
    }
    if (p.listType != DocxListType.none) {
      final numId = (p.numId != null && p.numId!.isNotEmpty)
          ? _esc(p.numId!)
          : (p.listType == DocxListType.bullet ? '1' : '2');
      sb.write(
        '<w:numPr><w:ilvl w:val="${p.indentLevel.clamp(0, 5)}"/><w:numId w:val="$numId"/></w:numPr>',
      );
    }

    final leftTwips = p.indentLeftPt != null
        ? (p.indentLeftPt! * 20).round()
        : (p.listType == DocxListType.none && p.indentLevel > 0
              ? p.indentLevel * 720
              : null);
    final rightTwips = p.indentRightPt != null
        ? (p.indentRightPt! * 20).round()
        : null;
    final firstLineTwips = p.firstLineIndentPt != null
        ? (p.firstLineIndentPt! * 20).round()
        : null;
    if (leftTwips != null || rightTwips != null || firstLineTwips != null) {
      sb.write('<w:ind');
      if (leftTwips != null) sb.write(' w:left="$leftTwips"');
      if (rightTwips != null) sb.write(' w:right="$rightTwips"');
      if (firstLineTwips != null) {
        if (firstLineTwips < 0) {
          sb.write(' w:hanging="${-firstLineTwips}"');
        } else {
          sb.write(' w:firstLine="$firstLineTwips"');
        }
      }
      sb.write('/>');
    }

    if (p.backgroundColorHex != null && p.backgroundColorHex!.isNotEmpty) {
      sb.write(
        '<w:shd w:val="clear" w:color="auto" w:fill="${_esc(p.backgroundColorHex!)}"/>',
      );
    }
    if (p.bottomBorderColorHex != null && p.bottomBorderColorHex!.isNotEmpty) {
      sb.write(
        '<w:pBdr><w:bottom w:val="single" w:sz="6" w:space="4" w:color="${_esc(p.bottomBorderColorHex!)}"/></w:pBdr>',
      );
    }

    final beforeTwips = (p.spaceBeforePt * 20).round();
    final afterTwips = (p.spaceAfterPt * 20).round();
    final line240 = (p.lineSpacing * 240).round();
    sb.write(
      '<w:spacing w:before="$beforeTwips" w:after="$afterTwips" w:line="$line240" w:lineRule="auto"/>',
    );
    sb.write('<w:jc w:val="${p.alignment.ooxmlVal}"/>');
    sb.write('</w:pPr>');

    for (final run in p.runs) {
      final runXml = _serializeRun(
        run,
        explicitNonBold: p.hasResolvedHeadingStyle && !run.bold,
      );
      final url = run.hyperlinkUrl?.trim();
      if (url != null && url.isNotEmpty && hyperlinkToRelId.containsKey(url)) {
        final rId = hyperlinkToRelId[url]!;
        sb.write('<w:hyperlink r:id="${_esc(rId)}">$runXml</w:hyperlink>');
      } else {
        sb.write(runXml);
      }
    }

    sb.write('</w:p>');
    return sb.toString();
  }

  static String _serializeRun(DocxRun run, {bool explicitNonBold = false}) {
    final rPr = StringBuffer();
    if (run.fontFamily != null && run.fontFamily!.isNotEmpty) {
      final f = _esc(run.fontFamily!);
      rPr.write('<w:rFonts w:ascii="$f" w:hAnsi="$f" w:cs="$f"/>');
    }
    if (run.bold) {
      rPr.write('<w:b/>');
    } else if (explicitNonBold) {
      rPr.write('<w:b w:val="0"/>');
    }
    if (run.italic) rPr.write('<w:i/>');
    if (run.underline) rPr.write('<w:u w:val="single"/>');
    if (run.strikethrough) rPr.write('<w:strike/>');
    if (run.superscript) {
      rPr.write('<w:vertAlign w:val="superscript"/>');
    } else if (run.subscript) {
      rPr.write('<w:vertAlign w:val="subscript"/>');
    }
    if (run.textColorHex != null && run.textColorHex!.isNotEmpty) {
      rPr.write('<w:color w:val="${_esc(run.textColorHex!)}"/>');
    }
    if (run.fontSize != null && run.fontSize! > 0) {
      final halfPts = (run.fontSize! * 2).round();
      rPr.write('<w:sz w:val="$halfPts"/><w:szCs w:val="$halfPts"/>');
    }
    if (run.highlightColorHex != null && run.highlightColorHex!.isNotEmpty) {
      final hl = _hexToOoxmlHighlight(run.highlightColorHex!);
      rPr.write('<w:highlight w:val="$hl"/>');
      rPr.write(
        '<w:shd w:val="clear" w:color="auto" w:fill="${_esc(run.highlightColorHex!)}"/>',
      );
    }

    final rPrXml = rPr.isNotEmpty ? '<w:rPr>${rPr.toString()}</w:rPr>' : '';
    final lines = run.text.split('\n');
    final content = StringBuffer();
    for (int i = 0; i < lines.length; i++) {
      if (i > 0) content.write('<w:br/>');
      content.write('<w:t xml:space="preserve">${_esc(lines[i])}</w:t>');
    }
    return '<w:r>$rPrXml${content.toString()}</w:r>';
  }

  static String _serializeTable(
    DocxTableBlock table,
    Map<String, String> hyperlinkToRelId,
  ) {
    final bCol = _esc(table.borderColorHex);
    final bSz = (table.borderWidthPt * 8).round().clamp(4, 24);
    final sb = StringBuffer('<w:tbl><w:tblPr>');
    sb.write('<w:tblW w:w="9000" w:type="dxa"/>');
    if (table.showBorders) {
      sb.write(
        '<w:tblBorders>'
        '<w:top w:val="single" w:sz="$bSz" w:space="0" w:color="$bCol"/>'
        '<w:left w:val="single" w:sz="$bSz" w:space="0" w:color="$bCol"/>'
        '<w:bottom w:val="single" w:sz="$bSz" w:space="0" w:color="$bCol"/>'
        '<w:right w:val="single" w:sz="$bSz" w:space="0" w:color="$bCol"/>'
        '<w:insideH w:val="single" w:sz="$bSz" w:space="0" w:color="$bCol"/>'
        '<w:insideV w:val="single" w:sz="$bSz" w:space="0" w:color="$bCol"/>'
        '</w:tblBorders>',
      );
    } else {
      sb.write(
        '<w:tblBorders>'
        '<w:top w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '<w:left w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '<w:bottom w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '<w:right w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '<w:insideH w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '<w:insideV w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '</w:tblBorders>',
      );
    }
    sb.write('</w:tblPr>');

    if (table.columnWidthsPt != null && table.columnWidthsPt!.isNotEmpty) {
      sb.write('<w:tblGrid>');
      for (final wPt in table.columnWidthsPt!) {
        final twips = (wPt * 20).round().clamp(240, 20000);
        sb.write('<w:gridCol w:w="$twips"/>');
      }
      sb.write('</w:tblGrid>');
    }

    for (final row in table.rows) {
      final isHeaderRow = row.any((c) => c.isHeader);
      sb.write('<w:tr>');
      if (isHeaderRow) {
        sb.write('<w:trPr><w:tblHeader/></w:trPr>');
      }
      for (final cell in row) {
        sb.write('<w:tc><w:tcPr>');
        if (cell.colSpan > 1) {
          sb.write('<w:gridSpan w:val="${cell.colSpan}"/>');
        }
        if (cell.backgroundColorHex != null &&
            cell.backgroundColorHex!.isNotEmpty) {
          sb.write(
            '<w:shd w:val="clear" w:color="auto" w:fill="${_esc(cell.backgroundColorHex!)}"/>',
          );
        }
        if (cell.verticalAlign != null && cell.verticalAlign!.isNotEmpty) {
          sb.write('<w:vAlign w:val="${_esc(cell.verticalAlign!)}"/>');
        }
        sb.write('</w:tcPr>');
        if (cell.paragraphs.isEmpty) {
          sb.write('<w:p/>');
        } else {
          for (final p in cell.paragraphs) {
            sb.write(_serializeParagraph(p, hyperlinkToRelId));
          }
        }
        sb.write('</w:tc>');
      }
      sb.write('</w:tr>');
    }

    sb.write('</w:tbl>');
    return sb.toString();
  }

  static String _serializeImageParagraph(
    DocxImageBlock img, {
    required String relId,
    required int docPrId,
  }) {
    final cx = (img.widthPt * 12700).round();
    final cy = (img.heightPt * 12700).round();
    final name = _esc(img.fileName);
    final alt = _esc(img.altText ?? img.fileName);

    return '<w:p><w:pPr><w:jc w:val="${img.alignment.ooxmlVal}"/></w:pPr>'
        '<w:r><w:drawing>'
        '<wp:inline distT="0" distB="0" distL="0" distR="0">'
        '<wp:extent cx="$cx" cy="$cy"/>'
        '<wp:docPr id="$docPrId" name="$name" descr="$alt"/>'
        '<a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
        '<pic:pic>'
        '<pic:nvPicPr><pic:cNvPr id="$docPrId" name="$name"/><pic:cNvPicPr/></pic:nvPicPr>'
        '<pic:blipFill><a:blip r:embed="${_esc(relId)}"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
        '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm>'
        '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr>'
        '</pic:pic></a:graphicData></a:graphic>'
        '</wp:inline></w:drawing></w:r></w:p>';
  }

  static String _buildHeaderFooterXml({
    required String rootTag,
    required String text,
    required String align,
    String? colorHex,
  }) {
    final colAttr = _esc(colorHex ?? '64748B');
    final runs = StringBuffer();
    final parts = text.split(
      RegExp(r'(?=\{page\}|\{total\})|(?<=\{page\}|\{total\})'),
    );
    for (final part in parts) {
      if (part == '{page}') {
        runs.write(
          '<w:r><w:fldChar w:fldCharType="begin"/></w:r>'
          '<w:r><w:instrText xml:space="preserve"> PAGE </w:instrText></w:r>'
          '<w:r><w:fldChar w:fldCharType="separate"/></w:r>'
          '<w:r><w:t>1</w:t></w:r>'
          '<w:r><w:fldChar w:fldCharType="end"/></w:r>',
        );
      } else if (part == '{total}') {
        runs.write(
          '<w:r><w:fldChar w:fldCharType="begin"/></w:r>'
          '<w:r><w:instrText xml:space="preserve"> NUMPAGES </w:instrText></w:r>'
          '<w:r><w:fldChar w:fldCharType="separate"/></w:r>'
          '<w:r><w:t>1</w:t></w:r>'
          '<w:r><w:fldChar w:fldCharType="end"/></w:r>',
        );
      } else if (part.isNotEmpty) {
        runs.write(
          '<w:r><w:rPr><w:color w:val="$colAttr"/><w:sz w:val="18"/></w:rPr>'
          '<w:t xml:space="preserve">${_esc(part)}</w:t></w:r>',
        );
      }
    }

    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<$rootTag xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:p><w:pPr><w:jc w:val="$align"/></w:pPr>${runs.toString()}</w:p>'
        '</$rootTag>';
  }

  static String _buildContentTypesXml({
    required bool hasHeader,
    required bool hasFooter,
    required Set<String> imageExtensions,
  }) {
    final sb = StringBuffer(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>',
    );
    for (final ext in imageExtensions) {
      final ct = switch (ext) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'gif' => 'image/gif',
        'webp' => 'image/webp',
        _ => 'image/png',
      };
      sb.write('<Default Extension="$ext" ContentType="$ct"/>');
    }
    sb.write(
      '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
      '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
      '<Override PartName="/word/numbering.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml"/>'
      '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>',
    );
    if (hasHeader) {
      sb.write(
        '<Override PartName="/word/header1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml"/>',
      );
    }
    if (hasFooter) {
      sb.write(
        '<Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>',
      );
    }
    sb.write('</Types>');
    return sb.toString();
  }

  static String _buildRootRelsXml() {
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
        '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>'
        '</Relationships>';
  }

  static String _buildCorePropsXml({
    required String title,
    required String author,
  }) {
    final now = DateTime.now().toUtc().toIso8601String();
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<cp:coreProperties '
        'xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
        'xmlns:dc="http://purl.org/dc/elements/1.1/" '
        'xmlns:dcterms="http://purl.org/dc/terms/" '
        'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">'
        '<dc:title>${_esc(title)}</dc:title>'
        '<dc:creator>${_esc(author)}</dc:creator>'
        '<dcterms:created xsi:type="dcterms:W3CDTF">$now</dcterms:created>'
        '<dcterms:modified xsi:type="dcterms:W3CDTF">$now</dcterms:modified>'
        '</cp:coreProperties>';
  }

  static String _buildDocRelsXml(List<_OutRel> rels) {
    final sb = StringBuffer(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">',
    );
    for (final rel in rels) {
      final mode = rel.isExternal ? ' TargetMode="External"' : '';
      sb.write(
        '<Relationship Id="${_esc(rel.id)}" Type="${_esc(rel.type)}" Target="${_esc(rel.target)}"$mode/>',
      );
    }
    sb.write('</Relationships>');
    return sb.toString();
  }

  static String _buildStylesXml({
    required String defaultFontFamily,
    required double defaultFontSize,
  }) {
    final halfPts = (defaultFontSize * 2).round();
    final f = _esc(defaultFontFamily);
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:docDefaults><w:rPrDefault><w:rPr>'
        '<w:rFonts w:ascii="$f" w:hAnsi="$f" w:cs="$f"/>'
        '<w:sz w:val="$halfPts"/><w:szCs w:val="$halfPts"/>'
        '</w:rPr></w:rPrDefault></w:docDefaults>'
        '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>'
        '<w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/><w:rPr><w:b/><w:sz w:val="40"/></w:rPr></w:style>'
        '<w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/><w:basedOn w:val="Normal"/><w:rPr><w:b/><w:sz w:val="32"/></w:rPr></w:style>'
        '<w:style w:type="paragraph" w:styleId="Heading3"><w:name w:val="heading 3"/><w:basedOn w:val="Normal"/><w:rPr><w:b/><w:sz w:val="26"/></w:rPr></w:style>'
        '</w:styles>';
  }

  static String _buildNumberingXml() {
    final bulletLevels = List.generate(6, (lvl) {
      final indent = (lvl + 1) * 720;
      return '<w:lvl w:ilvl="$lvl"><w:start w:val="1"/><w:numFmt w:val="bullet"/>'
          '<w:lvlText w:val="•"/><w:lvlJc w:val="left"/>'
          '<w:pPr><w:ind w:left="$indent" w:hanging="360"/></w:pPr></w:lvl>';
    }).join();

    final decimalLevels = List.generate(6, (lvl) {
      final indent = (lvl + 1) * 720;
      return '<w:lvl w:ilvl="$lvl"><w:start w:val="1"/><w:numFmt w:val="decimal"/>'
          '<w:lvlText w:val="%${lvl + 1}."/><w:lvlJc w:val="left"/>'
          '<w:pPr><w:ind w:left="$indent" w:hanging="360"/></w:pPr></w:lvl>';
    }).join();

    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:numbering xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:abstractNum w:abstractNumId="1">$bulletLevels</w:abstractNum>'
        '<w:abstractNum w:abstractNumId="2">$decimalLevels</w:abstractNum>'
        '<w:num w:numId="1"><w:abstractNumId w:val="1"/></w:num>'
        '<w:num w:numId="2"><w:abstractNumId w:val="2"/></w:num>'
        '</w:numbering>';
  }

  static String _imageExtension(String fileName, String mimeType) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'jpeg';
    if (lower.endsWith('.gif')) return 'gif';
    if (lower.endsWith('.webp')) return 'webp';
    if (mimeType.contains('jpeg')) return 'jpeg';
    return 'png';
  }

  static String _hexToOoxmlHighlight(String hex) {
    switch (hex.toUpperCase()) {
      case 'FEF08A':
        return 'yellow';
      case 'BBF7D0':
        return 'green';
      case 'BAE6FD':
        return 'cyan';
      case 'FBCFE8':
        return 'magenta';
      case 'BFDBFE':
        return 'blue';
      case 'FECACA':
        return 'red';
      default:
        return 'yellow';
    }
  }

  static String _sanitizeFileName(String title) {
    final cleaned = title.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return cleaned.isEmpty ? 'Document' : cleaned;
  }

  static String _esc(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }
}

class _OutRel {
  final String id;
  final String type;
  final String target;
  final bool isExternal;

  const _OutRel({
    required this.id,
    required this.type,
    required this.target,
    this.isExternal = false,
  });
}
