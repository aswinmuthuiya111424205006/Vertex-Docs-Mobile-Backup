import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Lightweight, pure-Dart Microsoft Word (.docx) generator.
/// Generates standard OpenXML Word documents compatible with MS Word, LibreOffice, and Google Docs.
class DocxBuilder {
  /// Builds a valid .docx byte array from title and paragraphs.
  static Uint8List createDocx({
    required String title,
    required List<String> paragraphs,
  }) {
    final archive = Archive();

    // 1. [Content_Types].xml
    const contentTypesXml =
        '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
</Types>''';
    archive.addFile(
      ArchiveFile(
        '[Content_Types].xml',
        contentTypesXml.length,
        utf8.encode(contentTypesXml),
      ),
    );

    // 2. _rels/.rels
    const rootRelsXml =
        '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>''';
    archive.addFile(
      ArchiveFile('_rels/.rels', rootRelsXml.length, utf8.encode(rootRelsXml)),
    );

    // 3. word/document.xml
    final sb = StringBuffer();
    sb.write('''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
''');

    // Title paragraph
    final cleanTitle = _escapeXml(title);
    sb.write('''    <w:p>
      <w:pPr>
        <w:pStyle w:val="Title"/>
        <w:jc w:val="center"/>
      </w:pPr>
      <w:r>
        <w:rPr>
          <w:b/>
          <w:sz w:val="36"/>
          <w:color w:val="4A3AFF"/>
        </w:rPr>
        <w:t>$cleanTitle</w:t>
      </w:r>
    </w:p>
    <w:p/>
''');

    // Content paragraphs
    for (final p in paragraphs) {
      final cleanText = _escapeXml(p.trim());
      if (cleanText.isEmpty) continue;

      final isHeading =
          cleanText.startsWith('---') || cleanText.startsWith('===');
      if (isHeading) {
        sb.write('''    <w:p>
      <w:r>
        <w:rPr>
          <w:b/>
          <w:sz w:val="26"/>
          <w:color w:val="2D3748"/>
        </w:rPr>
        <w:t>$cleanText</w:t>
      </w:r>
    </w:p>
''');
      } else {
        sb.write('''    <w:p>
      <w:r>
        <w:rPr>
          <w:sz w:val="22"/>
        </w:rPr>
        <w:t xml:space="preserve">$cleanText</w:t>
      </w:r>
    </w:p>
''');
      }
    }

    sb.write('''    <w:sectPr>
      <w:pgSz w:w="11906" w:h="16838"/>
      <w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440"/>
    </w:sectPr>
  </w:body>
</w:document>''');

    final docXml = sb.toString();
    final docBytes = utf8.encode(docXml);
    archive.addFile(
      ArchiveFile('word/document.xml', docBytes.length, docBytes),
    );

    // Encode as zip
    final zipEncoder = ZipEncoder();
    final zipData = zipEncoder.encode(archive);
    return Uint8List.fromList(zipData);
  }

  /// Saves a DOCX file directly to disk.
  static Future<File> saveDocxFile({
    required File targetFile,
    required String title,
    required List<String> paragraphs,
  }) async {
    final bytes = createDocx(title: title, paragraphs: paragraphs);
    return await targetFile.writeAsBytes(bytes);
  }

  static String _escapeXml(String text) {
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }
}
