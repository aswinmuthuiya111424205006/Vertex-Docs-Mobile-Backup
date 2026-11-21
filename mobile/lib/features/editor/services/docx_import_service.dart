import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:xml/xml.dart';

/// Represents a parsed paragraph from a Microsoft Word (.docx) document.
class DocxParagraph {
  final String text;
  final bool isTitle;
  final bool isHeading;
  final int headingLevel;
  final bool isListItem;
  final String? listMarker;
  final TextAlign alignment;
  final bool isBold;
  final bool isItalic;
  final bool isUnderline;
  final double fontSize;

  const DocxParagraph({
    required this.text,
    this.isTitle = false,
    this.isHeading = false,
    this.headingLevel = 0,
    this.isListItem = false,
    this.listMarker,
    this.alignment = TextAlign.left,
    this.isBold = false,
    this.isItalic = false,
    this.isUnderline = false,
    this.fontSize = 12.0,
  });

  @override
  String toString() => text;
}

/// Structured representation of an imported DOCX document.
class ParsedDocxDocument {
  final String title;
  final String fullText;
  final List<DocxParagraph> paragraphs;
  final List<List<String>>? primaryTable;
  final List<List<List<String>>> allTables;
  final bool isBold;
  final bool isItalic;
  final TextAlign alignment;
  final double fontSize;
  final int pageCount;
  final int wordCount;
  final int characterCount;
  final bool isValid;
  final String? errorMessage;
  final Map<String, dynamic> metadata;

  const ParsedDocxDocument({
    required this.title,
    required this.fullText,
    required this.paragraphs,
    this.primaryTable,
    this.allTables = const [],
    this.isBold = false,
    this.isItalic = false,
    this.alignment = TextAlign.left,
    this.fontSize = 12.0,
    this.pageCount = 1,
    this.wordCount = 0,
    this.characterCount = 0,
    this.isValid = true,
    this.errorMessage,
    this.metadata = const {},
  });

  bool get isEmpty => fullText.trim().isEmpty && (primaryTable == null || primaryTable!.isEmpty);

  factory ParsedDocxDocument.error(String message, {String title = 'Untitled Document'}) {
    return ParsedDocxDocument(
      title: title,
      fullText: '',
      paragraphs: const [],
      isValid: false,
      errorMessage: message,
    );
  }
}

/// Service to inspect, validate, and parse Microsoft Word OpenXML (.docx) documents.
class DocxImportService {
  /// Verifies whether [file] is a readable, valid DOCX package.
  static Future<bool> isValidDocxFile(File file) async {
    if (!file.existsSync()) return false;
    final length = file.lengthSync();
    if (length < 100) return false;

    try {
      final bytes = file.readAsBytesSync();
      return isValidDocxBytes(bytes);
    } catch (_) {
      return false;
    }
  }

  /// Verifies whether byte payload represents a valid DOCX OpenXML archive.
  static bool isValidDocxBytes(Uint8List bytes) {
    if (bytes.length < 4) return false;
    // Magic bytes for ZIP: PK\x03\x04 or PK\x05\x06
    if (bytes[0] != 0x50 || bytes[1] != 0x4B) return false;

    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      final hasDocXml = archive.findFile('word/document.xml') != null;
      final hasContentTypes = archive.findFile('[Content_Types].xml') != null;
      return hasDocXml && hasContentTypes;
    } catch (_) {
      return false;
    }
  }

  /// Quick extraction of readable text from a DOCX file.
  static Future<String> extractPlainText(File file) async {
    if (!file.existsSync()) return '';
    try {
      final parsed = await importDocxFile(file);
      return parsed.fullText;
    } catch (_) {
      return '';
    }
  }

  /// Parses a complete DOCX document from [file] into structured format.
  static Future<ParsedDocxDocument> importDocxFile(File file) async {
    if (!file.existsSync()) {
      return ParsedDocxDocument.error('File not found: ${file.path}');
    }

    final length = file.lengthSync();
    if (length == 0) {
      return ParsedDocxDocument.error('File is empty (0 bytes).');
    }

    try {
      final bytes = file.readAsBytesSync();
      final baseTitle = file.path
          .split(RegExp(r'[\\/]'))
          .last
          .replaceAll(RegExp(r'\.docx$', caseSensitive: false), '');
      return importDocxBytes(bytes, fallbackTitle: baseTitle);
    } catch (e) {
      return ParsedDocxDocument.error('Failed to read DOCX file: $e');
    }
  }

  /// Parses DOCX bytes into structured [ParsedDocxDocument].
  static ParsedDocxDocument importDocxBytes(
    Uint8List bytes, {
    String fallbackTitle = 'Untitled Document',
  }) {
    if (bytes.length < 4 || bytes[0] != 0x50 || bytes[1] != 0x4B) {
      return ParsedDocxDocument.error('Invalid DOCX format: missing ZIP signature.');
    }

    Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (e) {
      return ParsedDocxDocument.error('Failed to unpack DOCX archive: $e');
    }

    final docEntry = archive.findFile('word/document.xml');
    if (docEntry == null) {
      return ParsedDocxDocument.error('Corrupted DOCX: missing word/document.xml.');
    }

    // 1. Extract Core Metadata (Title, Creator)
    String resolvedTitle = fallbackTitle;
    final metadata = <String, dynamic>{};
    final coreEntry = archive.findFile('docProps/core.xml');
    if (coreEntry != null) {
      try {
        final coreXml = utf8.decode(coreEntry.content as List<int>, allowMalformed: true);
        final coreDoc = XmlDocument.parse(coreXml);
        for (final el in coreDoc.findAllElements('*')) {
          if (el.name.local == 'title' && el.innerText.trim().isNotEmpty) {
            resolvedTitle = el.innerText.trim();
            metadata['title'] = resolvedTitle;
          } else if (el.name.local == 'creator' && el.innerText.trim().isNotEmpty) {
            metadata['creator'] = el.innerText.trim();
          }
        }
      } catch (_) {}
    }

    // 2. Parse word/document.xml
    XmlDocument xmlDoc;
    try {
      final xmlString = utf8.decode(docEntry.content as List<int>, allowMalformed: true);
      xmlDoc = XmlDocument.parse(xmlString);
    } catch (e) {
      return ParsedDocxDocument.error('Failed to parse document XML: $e');
    }

    // Find body element regardless of namespace prefix
    XmlElement? bodyElement;
    for (final el in xmlDoc.findAllElements('*')) {
      if (el.name.local == 'body') {
        bodyElement = el;
        break;
      }
    }

    if (bodyElement == null) {
      return ParsedDocxDocument.error('Corrupted DOCX: missing document body element.');
    }

    final paragraphs = <DocxParagraph>[];
    final allTables = <List<List<String>>>[];
    final textBuffer = StringBuffer();
    int explicitPageBreaks = 0;

    bool overallBold = false;
    bool overallItalic = false;
    TextAlign overallAlignment = TextAlign.left;
    double overallFontSize = 12.0;

    int listItemIndex = 1;

    // Traverse body children in exact document order
    for (final node in bodyElement.children) {
      if (node is! XmlElement) continue;

      if (node.name.local == 'p') {
        // --- PARAGRAPH ---
        final p = _parseParagraph(node, defaultListNumber: listItemIndex);
        if (p != null) {
          if (p.isListItem) listItemIndex++;
          paragraphs.add(p);

          // Update predominant formatting
          if (paragraphs.length == 1) {
            overallBold = p.isBold;
            overallItalic = p.isItalic;
            overallAlignment = p.alignment;
            overallFontSize = p.fontSize > 0 ? p.fontSize : 12.0;
          }

          if (textBuffer.isNotEmpty) textBuffer.writeln();
          textBuffer.write(p.text);

          // If document title not set from metadata and this is Title or first Heading
          if ((resolvedTitle.isEmpty || resolvedTitle == fallbackTitle) && (p.isTitle || p.isHeading)) {
            resolvedTitle = p.text;
          }
        }

        // Check for explicit page breaks inside paragraph
        for (final br in node.findAllElements('*')) {
          if (br.name.local == 'br' && br.getAttribute('w:type') == 'page') {
            explicitPageBreaks++;
          }
        }
      } else if (node.name.local == 'tbl') {
        // --- TABLE ---
        final table = _parseTable(node);
        if (table.isNotEmpty) {
          allTables.add(table);

          // Represent table cleanly in fullText stream
          if (textBuffer.isNotEmpty) textBuffer.writeln();
          for (final row in table) {
            textBuffer.writeln(row.join(' | '));
          }
        }
      }
    }

    final fullText = textBuffer.toString().trim();
    final wordCount = fullText.isEmpty ? 0 : fullText.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    final charCount = fullText.length;

    // Calculate realistic page count
    final estimatedByLength = (charCount / 2200).ceil();
    final totalPageCount = explicitPageBreaks > 0
        ? explicitPageBreaks + 1
        : (estimatedByLength < 1 ? 1 : estimatedByLength);

    return ParsedDocxDocument(
      title: resolvedTitle,
      fullText: fullText,
      paragraphs: paragraphs,
      primaryTable: allTables.isNotEmpty ? allTables.first : null,
      allTables: allTables,
      isBold: overallBold,
      isItalic: overallItalic,
      alignment: overallAlignment,
      fontSize: overallFontSize,
      pageCount: totalPageCount,
      wordCount: wordCount,
      characterCount: charCount,
      isValid: true,
      metadata: metadata,
    );
  }

  static DocxParagraph? _parseParagraph(XmlElement pElement, {int defaultListNumber = 1}) {
    bool isTitle = false;
    bool isHeading = false;
    int headingLevel = 0;
    bool isListItem = false;
    String? listMarker;
    TextAlign alignment = TextAlign.left;

    // 1. Inspect Paragraph Properties (w:pPr)
    for (final child in pElement.children) {
      if (child is! XmlElement || child.name.local != 'pPr') continue;

      for (final prop in child.children) {
        if (prop is! XmlElement) continue;

        final localName = prop.name.local;
        if (localName == 'pStyle') {
          final styleVal = (prop.getAttribute('w:val') ?? '').toLowerCase();
          if (styleVal.contains('title')) {
            isTitle = true;
          } else if (styleVal.contains('heading')) {
            isHeading = true;
            final match = RegExp(r'\d+').firstMatch(styleVal);
            headingLevel = match != null ? int.tryParse(match.group(0)!) ?? 1 : 1;
          }
        } else if (localName == 'jc') {
          final jcVal = (prop.getAttribute('w:val') ?? '').toLowerCase();
          if (jcVal == 'center') {
            alignment = TextAlign.center;
          } else if (jcVal == 'right') {
            alignment = TextAlign.right;
          } else if (jcVal == 'both' || jcVal == 'justify') {
            alignment = TextAlign.justify;
          } else {
            alignment = TextAlign.left;
          }
        } else if (localName == 'numPr') {
          isListItem = true;
        }
      }
    }

    // 2. Extract Text Runs (w:r)
    final textBuffer = StringBuffer();
    bool pBold = false;
    bool pItalic = false;
    bool pUnderline = false;
    double pFontSize = 12.0;

    for (final child in pElement.children) {
      if (child is! XmlElement) continue;

      if (child.name.local == 'r') {
        // Inspect Run Properties (w:rPr)
        for (final rChild in child.children) {
          if (rChild is! XmlElement || rChild.name.local != 'rPr') continue;

          for (final prop in rChild.children) {
            if (prop is! XmlElement) continue;
            final name = prop.name.local;
            if (name == 'b') {
              final val = prop.getAttribute('w:val');
              pBold = val == null || val == '1' || val == 'true';
            } else if (name == 'i') {
              final val = prop.getAttribute('w:val');
              pItalic = val == null || val == '1' || val == 'true';
            } else if (name == 'u') {
              pUnderline = true;
            } else if (name == 'sz') {
              final val = prop.getAttribute('w:val');
              if (val != null) {
                final halfPoints = double.tryParse(val);
                if (halfPoints != null && halfPoints > 0) {
                  pFontSize = halfPoints / 2.0;
                }
              }
            }
          }
        }

        // Extract Text (<w:t>), Tabs (<w:tab>), Line Breaks (<w:br>)
        for (final rChild in child.children) {
          if (rChild is! XmlElement) continue;
          final name = rChild.name.local;
          if (name == 't') {
            textBuffer.write(rChild.innerText);
          } else if (name == 'tab') {
            textBuffer.write('    ');
          } else if (name == 'br') {
            textBuffer.write('\n');
          }
        }
      }
    }

    final text = textBuffer.toString();
    if (text.trim().isEmpty) return null;

    // Detect bullet or numbered list from text prefix if numPr was omitted
    if (!isListItem) {
      final trimmed = text.trim();
      if (trimmed.startsWith('•') || trimmed.startsWith('- ') || trimmed.startsWith('* ')) {
        isListItem = true;
        listMarker = '•';
      } else if (RegExp(r'^\d+[\.\)]\s').hasMatch(trimmed)) {
        isListItem = true;
        listMarker = '$defaultListNumber.';
      }
    }

    return DocxParagraph(
      text: text,
      isTitle: isTitle,
      isHeading: isHeading,
      headingLevel: headingLevel,
      isListItem: isListItem,
      listMarker: listMarker,
      alignment: alignment,
      isBold: pBold,
      isItalic: pItalic,
      isUnderline: pUnderline,
      fontSize: pFontSize,
    );
  }

  static List<List<String>> _parseTable(XmlElement tblElement) {
    final rows = <List<String>>[];

    for (final child in tblElement.children) {
      if (child is! XmlElement || child.name.local != 'tr') continue;

      final row = <String>[];
      for (final cellChild in child.children) {
        if (cellChild is! XmlElement || cellChild.name.local != 'tc') continue;

        final cellTextBuffer = StringBuffer();
        for (final p in cellChild.children) {
          if (p is! XmlElement || p.name.local != 'p') continue;

          for (final r in p.children) {
            if (r is! XmlElement || r.name.local != 'r') continue;

            for (final t in r.children) {
              if (t is! XmlElement || t.name.local != 't') continue;
              cellTextBuffer.write(t.innerText);
            }
          }
        }

        row.add(cellTextBuffer.toString().trim());
      }

      if (row.isNotEmpty) {
        rows.add(row);
      }
    }

    return rows;
  }
}
