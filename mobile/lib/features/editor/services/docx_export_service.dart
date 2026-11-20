import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';

/// Service to generate genuine Microsoft Word (.docx) documents
/// using OpenXML standard specifications and ZIP archive packaging.
class DocxExportService {
  /// Generates a valid .docx file from styled text paragraphs and elements.
  static Future<File> exportDocx({
    required File targetFile,
    required String title,
    required String content,
    String? author = 'JM Doxs User',
    bool isBold = false,
    bool isItalic = false,
    String alignment = 'left',
    double fontSize = 12.0,
    List<List<String>>? tableData,
  }) async {
    final archive = Archive();

    // 1. [Content_Types].xml
    const contentTypesXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
  <Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>
</Types>''';
    _addArchiveFile(archive, '[Content_Types].xml', contentTypesXml);

    // 2. _rels/.rels
    const rootRelsXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>
</Relationships>''';
    _addArchiveFile(archive, '_rels/.rels', rootRelsXml);

    // 3. docProps/core.xml
    final dateStr = DateTime.now().toUtc().toIso8601String();
    final corePropsXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:dcmitype="http://purl.org/dc/dcmitype/">
  <dc:title>${_escapeXml(title)}</dc:title>
  <dc:creator>${_escapeXml(author ?? 'JM Doxs')}</dc:creator>
  <cp:lastModifiedBy>JM Doxs Mobile Editor</cp:lastModifiedBy>
  <dcterms:created xsi:type="dcterms:W3CDTF" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">$dateStr</dcterms:created>
  <dcterms:modified xsi:type="dcterms:W3CDTF" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">$dateStr</dcterms:modified>
</cp:coreProperties>''';
    _addArchiveFile(archive, 'docProps/core.xml', corePropsXml);

    // 4. word/_rels/document.xml.rels
    const docRelsXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>''';
    _addArchiveFile(archive, 'word/_rels/document.xml.rels', docRelsXml);

    // 5. word/styles.xml
    const stylesXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:docDefaults>
    <w:rPrDefault>
      <w:rPr>
        <w:rFonts w:ascii="Calibri" w:hAnsi="Calibri"/>
        <w:sz w:val="24"/>
        <w:lang w:val="en-US"/>
      </w:rPr>
    </w:rPrDefault>
  </w:docDefaults>
</w:styles>''';
    _addArchiveFile(archive, 'word/styles.xml', stylesXml);

    // 6. word/document.xml
    final buffer = StringBuffer();
    buffer.writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>');
    buffer.writeln('<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">');
    buffer.writeln('  <w:body>');

    // Document Title Heading
    buffer.writeln('    <w:p>');
    buffer.writeln('      <w:pPr><w:jc w:val="center"/><w:spacing w:after="240"/></w:pPr>');
    buffer.writeln('      <w:r>');
    buffer.writeln('        <w:rPr><w:b/><w:sz w:val="36"/><w:color w:val="003B20"/></w:rPr>');
    buffer.writeln('        <w:t>${_escapeXml(title)}</w:t>');
    buffer.writeln('      </w:r>');
    buffer.writeln('    </w:p>');

    // Alignment mapping
    String jcVal = 'left';
    if (alignment == 'center') jcVal = 'center';
    if (alignment == 'right') jcVal = 'right';
    if (alignment == 'justify') jcVal = 'both';

    // Font size in half-points (e.g. 12pt = 24 half-points)
    final szVal = (fontSize * 2).toInt();

    // Paragraphs
    final paragraphs = content.split('\n');
    for (final p in paragraphs) {
      final trimmed = p.trim();
      buffer.writeln('    <w:p>');
      buffer.writeln('      <w:pPr><w:jc w:val="$jcVal"/><w:spacing w:after="120"/></w:pPr>');
      if (trimmed.isNotEmpty) {
        buffer.writeln('      <w:r>');
        buffer.write('        <w:rPr>');
        if (isBold) buffer.write('<w:b/>');
        if (isItalic) buffer.write('<w:i/>');
        buffer.write('<w:sz w:val="$szVal"/>');
        buffer.writeln('</w:rPr>');
        buffer.writeln('        <w:t xml:space="preserve">${_escapeXml(p)}</w:t>');
        buffer.writeln('      </w:r>');
      }
      buffer.writeln('    </w:p>');
    }

    // Optional Table
    if (tableData != null && tableData.isNotEmpty) {
      buffer.writeln('    <w:tbl>');
      buffer.writeln('      <w:tblPr>');
      buffer.writeln('        <w:tblBorders>');
      buffer.writeln('          <w:top w:val="single" w:sz="4" w:space="0" w:color="00A844"/>');
      buffer.writeln('          <w:left w:val="single" w:sz="4" w:space="0" w:color="00A844"/>');
      buffer.writeln('          <w:bottom w:val="single" w:sz="4" w:space="0" w:color="00A844"/>');
      buffer.writeln('          <w:right w:val="single" w:sz="4" w:space="0" w:color="00A844"/>');
      buffer.writeln('          <w:insideH w:val="single" w:sz="4" w:space="0" w:color="D4E3DB"/>');
      buffer.writeln('          <w:insideV w:val="single" w:sz="4" w:space="0" w:color="D4E3DB"/>');
      buffer.writeln('        </w:tblBorders>');
      buffer.writeln('      </w:tblPr>');

      for (int r = 0; r < tableData.length; r++) {
        final row = tableData[r];
        buffer.writeln('      <w:tr>');
        for (final cell in row) {
          buffer.writeln('        <w:tc>');
          buffer.writeln('          <w:p>');
          buffer.writeln('            <w:r>');
          if (r == 0) {
            buffer.writeln('              <w:rPr><w:b/><w:color w:val="003B20"/></w:rPr>');
          }
          buffer.writeln('              <w:t>${_escapeXml(cell)}</w:t>');
          buffer.writeln('            </w:r>');
          buffer.writeln('          </w:p>');
          buffer.writeln('        </w:tc>');
        }
        buffer.writeln('      </w:tr>');
      }
      buffer.writeln('    </w:tbl>');
    }

    // A4 Section Properties
    buffer.writeln('    <w:sectPr>');
    buffer.writeln('      <w:pgSz w:w="11906" w:h="16838"/>'); // A4 in dxa
    buffer.writeln('      <w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440"/>'); // 1 inch
    buffer.writeln('    </w:sectPr>');
    buffer.writeln('  </w:body>');
    buffer.writeln('</w:document>');

    _addArchiveFile(archive, 'word/document.xml', buffer.toString());

    // Encode to ZIP (.docx)
    final zipEncoder = ZipEncoder();
    final encodedBytes = zipEncoder.encode(archive);

    await targetFile.writeAsBytes(encodedBytes);
    return targetFile;
  }

  static void _addArchiveFile(Archive archive, String path, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(path, bytes.length, bytes));
  }

  static String _escapeXml(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }
}
