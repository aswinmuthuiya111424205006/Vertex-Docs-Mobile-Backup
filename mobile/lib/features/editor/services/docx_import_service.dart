import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show TextAlign;

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../models/docx_document_model.dart';

/// Legacy flat paragraph representation kept for backwards compatibility with
/// existing preview/tool callers.
class DocxParagraph {
  final String text;
  final bool isHeading;
  final int headingLevel;
  final bool isTitle;
  final bool isBullet;
  final bool isNumbered;
  final bool isBold;
  final bool isItalic;
  final bool isTableRow;
  final List<String>? tableCells;
  final TextAlign alignment;
  final String? listMarker;

  const DocxParagraph({
    required this.text,
    this.isHeading = false,
    this.headingLevel = 0,
    this.isTitle = false,
    this.isBullet = false,
    this.isNumbered = false,
    this.isBold = false,
    this.isItalic = false,
    this.isTableRow = false,
    this.tableCells,
    this.alignment = TextAlign.left,
    this.listMarker,
  });

  bool get isListItem => isBullet || isNumbered;
}

/// Legacy parsed representation kept for backwards compatibility.
class ParsedDocxDocument {
  final String title;
  final String author;
  final List<DocxParagraph> paragraphs;
  final int wordCount;
  final int characterCount;
  final int pageCount;
  final bool isValid;
  final String? errorMessage;
  final List<List<String>>? primaryTable;
  final List<List<List<String>>> allTables;
  final bool isBold;
  final bool isItalic;
  final TextAlign alignment;
  final double fontSize;
  final Map<String, dynamic> metadata;

  const ParsedDocxDocument({
    required this.title,
    this.author = 'JM Doxs User',
    required this.paragraphs,
    required this.wordCount,
    required this.characterCount,
    required this.pageCount,
    this.isValid = true,
    this.errorMessage,
    this.primaryTable,
    this.allTables = const [],
    this.isBold = false,
    this.isItalic = false,
    this.alignment = TextAlign.left,
    this.fontSize = 11.0,
    this.metadata = const {},
  });

  String get plainText => paragraphs.map((p) => p.text).join('\n');
  String get fullText => plainText;
  bool get isEmpty =>
      fullText.trim().isEmpty &&
      (primaryTable == null || primaryTable!.isEmpty);
}

/// Pure-Dart OpenXML (.docx) & legacy (.doc) importer with rich formatting,
/// tables, images, headers/footers, lists, hyperlinks, page layout, and
/// lossless preservation of unedited archive parts and unknown XML elements.
class DocxImportService {
  static int _idSeed = 0;
  static String _nextId(String prefix) => '${prefix}_${_idSeed++}';

  /// Verifies whether [file] exists and contains a valid OOXML `.docx` ZIP archive.
  static Future<bool> isValidDocxFile(File file) async {
    if (!await file.exists()) return false;
    final length = await file.length();
    if (length < 100) return false;
    try {
      final bytes = await file.readAsBytes();
      return isValidDocxBytes(bytes);
    } catch (_) {
      return false;
    }
  }

  /// Verifies whether byte payload represents a valid `.docx` OpenXML archive.
  static bool isValidDocxBytes(Uint8List bytes) {
    if (bytes.length < 4) return false;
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

  static Future<String> extractPlainText(File file) async {
    try {
      final doc = await importRichDocxFile(file);
      return doc.plainText;
    } catch (_) {
      return '';
    }
  }

  /// Converts a rich [DocxDocument] into the legacy flat [ParsedDocxDocument].
  static ParsedDocxDocument _toParsedDocxDocument(DocxDocument doc) {
    final paragraphs = <DocxParagraph>[];
    final allTables = <List<List<String>>>[];
    bool overallBold = false;
    bool overallItalic = false;
    TextAlign overallAlignment = TextAlign.left;
    double overallFontSize = 11.0;
    bool capturedFont = false;

    for (final block in doc.blocks) {
      if (block is DocxParagraphBlock) {
        final hasBold = block.runs.any((r) => r.bold);
        final hasItalic = block.runs.any((r) => r.italic);
        if (hasBold) overallBold = true;
        if (hasItalic) overallItalic = true;
        if (!capturedFont && block.runs.isNotEmpty) {
          overallAlignment = block.alignment.toFlutter();
          overallFontSize = block.runs.first.fontSize ?? 11.0;
          capturedFont = true;
        }
        paragraphs.add(
          DocxParagraph(
            text: block.plainText,
            isHeading: block.headingLevel > 0,
            headingLevel: block.headingLevel,
            isTitle: block.headingLevel == 1,
            isBullet: block.listType == DocxListType.bullet,
            isNumbered: block.listType == DocxListType.numbered,
            isBold: hasBold,
            isItalic: hasItalic,
            alignment: block.alignment.toFlutter(),
            listMarker: block.listType == DocxListType.bullet ? '•' : null,
          ),
        );
      } else if (block is DocxTableBlock) {
        final tableRows = <List<String>>[];
        for (final row in block.rows) {
          final cells = row
              .map((c) => c.plainText.replaceAll('\n', ' '))
              .toList();
          tableRows.add(cells);
          paragraphs.add(
            DocxParagraph(
              text: cells.join(' | '),
              isTableRow: true,
              tableCells: cells,
            ),
          );
        }
        if (tableRows.isNotEmpty) {
          allTables.add(tableRows);
        }
      }
    }

    return ParsedDocxDocument(
      title: doc.title,
      author: doc.author,
      paragraphs: paragraphs,
      wordCount: doc.wordCount,
      characterCount: doc.characterCount,
      pageCount: (doc.wordCount / 280).ceil().clamp(1, 9999),
      isValid: true,
      primaryTable: allTables.isNotEmpty ? allTables.first : null,
      allTables: allTables,
      isBold: overallBold,
      isItalic: overallItalic,
      alignment: overallAlignment,
      fontSize: overallFontSize,
      metadata: <String, dynamic>{'title': doc.title, 'creator': doc.author},
    );
  }

  /// Legacy flat API preserved for existing callers.
  static Future<ParsedDocxDocument> importDocxFile(File file) async {
    final doc = await importRichDocxFile(file);
    return _toParsedDocxDocument(doc);
  }

  /// Legacy bytes API preserved for existing callers.
  static ParsedDocxDocument importDocxBytes(Uint8List bytes) {
    final doc = importRichDocxBytes(bytes);
    return _toParsedDocxDocument(doc);
  }

  /// Imports a `.docx` or legacy `.doc` file into a rich [DocxDocument].
  static Future<DocxDocument> importRichDocxFile(File file) async {
    if (!await file.exists()) {
      throw Exception('File does not exist: ${file.path}');
    }
    final lower = file.path.toLowerCase();
    final bytes = await file.readAsBytes();
    final fallbackTitle = file.uri.pathSegments.last.replaceAll(
      RegExp(r'\.(docx|doc)$', caseSensitive: false),
      '',
    );

    if (lower.endsWith('.doc') && !_looksLikeZip(bytes)) {
      return importLegacyDocBytes(bytes, fallbackTitle: fallbackTitle);
    }
    return importRichDocxBytes(bytes, fallbackTitle: fallbackTitle);
  }

  static bool _looksLikeZip(Uint8List bytes) {
    return bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        (bytes[2] == 0x03 || bytes[2] == 0x05 || bytes[2] == 0x07);
  }

  /// Safe import workflow for legacy binary `.doc` files (or RTF disguised as .doc).
  /// Extracts readable text without altering the original `.doc` file.
  static DocxDocument importLegacyDocBytes(
    Uint8List bytes, {
    String fallbackTitle = 'Legacy Word Document',
  }) {
    final text = _extractReadableTextFromLegacyDoc(bytes);
    final lines = text
        .split('\n')
        .map((e) => e.trimRight())
        .where((e) => e.isNotEmpty)
        .toList();
    final blocks = lines.isEmpty
        ? <DocxBlock>[
            DocxParagraphBlock(
              id: _nextId('p'),
              runs: const [
                DocxRun(
                  text: 'Unable to extract formatted content from this legacy binary .doc file. Save or convert to .docx to edit.',
                ),
              ],
            ),
          ]
        : lines
              .map(
                (line) => DocxParagraphBlock(
                  id: _nextId('p'),
                  runs: [DocxRun(text: line)],
                ),
              )
              .toList();

    return DocxDocument(
      title: fallbackTitle,
      blocks: blocks,
      sourceFormat: 'doc',
      isLegacyDoc: true,
      warnings: const [
        'Opened legacy .doc in safe read-only mode. Editing or saving will create a modern .docx copy while preserving your original .doc file.',
      ],
    );
  }

  static String _extractReadableTextFromLegacyDoc(Uint8List bytes) {
    // Check UTF-16LE runs or ASCII runs commonly present in MS Word .doc WordDocument streams.
    final sb = StringBuffer();
    int asciiRun = 0;
    final asciiBuf = StringBuffer();
    for (int i = 0; i < bytes.length; i++) {
      final b = bytes[i];
      if ((b >= 32 && b <= 126) || b == 10 || b == 13 || b == 9) {
        asciiBuf.writeCharCode(b == 13 ? 10 : b);
        asciiRun++;
      } else {
        if (asciiRun >= 8) {
          final chunk = asciiBuf.toString().trim();
          if (chunk.isNotEmpty && !chunk.startsWith('Root Entry')) {
            sb.writeln(chunk);
          }
        }
        asciiBuf.clear();
        asciiRun = 0;
      }
    }
    if (asciiRun >= 8) {
      sb.writeln(asciiBuf.toString().trim());
    }
    return sb.toString().trim();
  }

  /// Imports genuine OpenXML `.docx` bytes into [DocxDocument].
  static DocxDocument importRichDocxBytes(
    Uint8List bytes, {
    String? fallbackTitle,
  }) {
    final archive = ZipDecoder().decodeBytes(bytes);

    final Map<String, ArchiveFile> entriesByName = {};
    final Map<String, List<int>> preservedEntries = {};
    const regeneratedPaths = <String>{
      '[Content_Types].xml',
      '_rels/.rels',
      'docProps/core.xml',
      'word/document.xml',
      'word/_rels/document.xml.rels',
      'word/numbering.xml',
      'word/header1.xml',
      'word/footer1.xml',
    };

    for (final file in archive.files) {
      if (!file.isFile) continue;
      entriesByName[file.name] = file;
      if (!regeneratedPaths.contains(file.name)) {
        preservedEntries[file.name] = List<int>.from(file.content as List<int>);
      }
    }

    // 1. Parse docProps/core.xml
    String title = fallbackTitle ?? 'Untitled Document';
    String author = 'JM Vertex Docs';
    final coreFile = entriesByName['docProps/core.xml'];
    if (coreFile != null) {
      try {
        final coreXml = XmlDocument.parse(
          utf8.decode(coreFile.content as List<int>, allowMalformed: true),
        );
        final t = _findFirstByLocalName(coreXml, 'title')?.innerText.trim();
        if (t != null && t.isNotEmpty) title = t;
        final c = _findFirstByLocalName(coreXml, 'creator')?.innerText.trim();
        if (c != null && c.isNotEmpty) author = c;
      } catch (_) {}
    }

    // 2. Parse word/_rels/document.xml.rels
    final Map<String, _RelTarget> rels = {};
    final relsFile = entriesByName['word/_rels/document.xml.rels'];
    if (relsFile != null) {
      try {
        final relsXml = XmlDocument.parse(
          utf8.decode(relsFile.content as List<int>, allowMalformed: true),
        );
        for (final el in relsXml.findAllElements('Relationship')) {
          final id = el.getAttribute('Id');
          final target = el.getAttribute('Target');
          final type = el.getAttribute('Type') ?? '';
          final mode = el.getAttribute('TargetMode') ?? '';
          if (id != null && target != null) {
            rels[id] = _RelTarget(
              id: id,
              target: target,
              type: type,
              isExternal: mode.toLowerCase() == 'external',
            );
          }
        }
      } catch (_) {}
    }

    // 2b. Parse word/theme/theme*.xml for Office theme colors (dk1, lt1, accent1..6)
    final Map<String, String> themeColors = _parseThemeColors(entriesByName);

    // 3. Parse word/styles.xml (docDefaults + named styles + inheritance)
    final _StylesCatalog stylesCatalog = _parseStylesCatalog(
      entriesByName['word/styles.xml'],
      themeColors: themeColors,
    );
    final String defaultFontFamily =
        stylesCatalog.docDefaults.rPr.fontFamily ?? 'Calibri';
    final double defaultFontSize =
        stylesCatalog.docDefaults.rPr.fontSize ?? 11.0;

    // 4. Parse word/numbering.xml (per-level formats, lvlText markers, start, indents)
    final _NumberingCatalog numberingCatalog = _parseNumberingCatalog(
      entriesByName['word/numbering.xml'],
    );

    // 5. Parse word/document.xml
    final docFile = entriesByName['word/document.xml'];
    if (docFile == null) {
      throw Exception('Invalid .docx file: word/document.xml not found.');
    }

    final docXml = XmlDocument.parse(
      utf8.decode(docFile.content as List<int>, allowMalformed: true),
    );
    final body = _findFirstByLocalName(docXml, 'body');
    if (body == null) {
      throw Exception('Invalid .docx file: <w:body> missing.');
    }

    final blocks = <DocxBlock>[];
    DocxPageSettings pageSettings = const DocxPageSettings();
    final List<String> headerRefIds = [];
    final List<String> footerRefIds = [];
    final warnings = <String>[];

    for (final child in body.children.whereType<XmlElement>()) {
      final local = child.name.local;
      if (local == 'p') {
        final parsed = _parseParagraphBlock(
          child,
          rels: rels,
          entriesByName: entriesByName,
          stylesCatalog: stylesCatalog,
          numberingCatalog: numberingCatalog,
          themeColors: themeColors,
          defaultFontFamily: defaultFontFamily,
          defaultFontSize: defaultFontSize,
        );
        blocks.addAll(parsed);
      } else if (local == 'tbl') {
        blocks.add(
          _parseTableBlock(
            child,
            rels: rels,
            entriesByName: entriesByName,
            stylesCatalog: stylesCatalog,
            numberingCatalog: numberingCatalog,
            themeColors: themeColors,
            defaultFontFamily: defaultFontFamily,
            defaultFontSize: defaultFontSize,
          ),
        );
      } else if (local == 'sectPr') {
        pageSettings = _parseSectPr(child, themeColors: themeColors);
        _collectHeaderFooterRefs(
          child,
          headerRefIds: headerRefIds,
          footerRefIds: footerRefIds,
        );
      } else {
        blocks.add(
          DocxUnknownBlock(
            id: _nextId('unk'),
            rawXml: child.toXmlString(),
            summaryLabel: 'Word Element (<$local>)',
          ),
        );
      }
    }

    // Also inspect paragraph-level sectPr if document ends inside final <w:pPr><w:sectPr>
    if (headerRefIds.isEmpty && footerRefIds.isEmpty) {
      final bodySect = _findFirstByLocalName(body, 'sectPr');
      if (bodySect != null) {
        pageSettings = _parseSectPr(bodySect, themeColors: themeColors);
        _collectHeaderFooterRefs(
          bodySect,
          headerRefIds: headerRefIds,
          footerRefIds: footerRefIds,
        );
      }
    }

    // 6. Resolve header & footer XML via sectPr relationships (or fallback files)
    bool showPageNumbers = false;
    final headerParsed = _resolveAndParseHeaderFooter(
      entriesByName: entriesByName,
      rels: rels,
      refIds: headerRefIds,
      fallbackPrefix: 'word/header',
      themeColors: themeColors,
      onFoundPageNumber: () => showPageNumbers = true,
    );
    final footerParsed = _resolveAndParseHeaderFooter(
      entriesByName: entriesByName,
      rels: rels,
      refIds: footerRefIds,
      fallbackPrefix: 'word/footer',
      themeColors: themeColors,
      onFoundPageNumber: () => showPageNumbers = true,
    );

    if (blocks.isEmpty) {
      blocks.add(
        DocxParagraphBlock(
          id: _nextId('p'),
          runs: const [DocxRun(text: '')],
        ),
      );
    }

    return DocxDocument(
      title: title,
      author: author,
      pageSettings: pageSettings,
      blocks: blocks,
      headerText: headerParsed.text,
      footerText: footerParsed.text,
      showPageNumbers: showPageNumbers,
      defaultFontFamily: defaultFontFamily,
      defaultFontSize: defaultFontSize,
      sourceFormat: 'docx',
      isLegacyDoc: false,
      preservedArchiveEntries: preservedEntries,
      warnings: warnings,
      headerAlignment: headerParsed.alignment,
      footerAlignment: footerParsed.alignment,
      headerTextColorHex: headerParsed.colorHex,
      footerTextColorHex: footerParsed.colorHex,
    );
  }

  static void _collectHeaderFooterRefs(
    XmlElement sectPr, {
    required List<String> headerRefIds,
    required List<String> footerRefIds,
  }) {
    String? defaultHeader;
    String? anyHeader;
    String? defaultFooter;
    String? anyFooter;

    for (final child in sectPr.children.whereType<XmlElement>()) {
      final local = child.name.local;
      final type =
          (child.getAttribute('type') ??
                  child.getAttribute('w:type') ??
                  'default')
              .toLowerCase();
      final rId = child.getAttribute('id') ?? child.getAttribute('r:id');
      if (rId == null || rId.isEmpty) continue;
      if (local == 'headerReference') {
        anyHeader ??= rId;
        if (type == 'default') defaultHeader = rId;
      } else if (local == 'footerReference') {
        anyFooter ??= rId;
        if (type == 'default') defaultFooter = rId;
      }
    }

    final resolvedHeader = defaultHeader ?? anyHeader;
    final resolvedFooter = defaultFooter ?? anyFooter;
    if (resolvedHeader != null) headerRefIds.add(resolvedHeader);
    if (resolvedFooter != null) footerRefIds.add(resolvedFooter);
  }

  static _HeaderFooterData _resolveAndParseHeaderFooter({
    required Map<String, ArchiveFile> entriesByName,
    required Map<String, _RelTarget> rels,
    required List<String> refIds,
    required String fallbackPrefix,
    required Map<String, String> themeColors,
    required void Function() onFoundPageNumber,
  }) {
    String entryPath = '';
    for (final rId in refIds) {
      final rel = rels[rId];
      if (rel != null) {
        final candidate = _normalizeWordTargetPath(rel.target);
        if (entriesByName.containsKey(candidate)) {
          entryPath = candidate;
          break;
        }
      }
    }
    if (entryPath.isEmpty) {
      entryPath = entriesByName.keys.firstWhere(
        (k) => k.startsWith(fallbackPrefix) && k.endsWith('.xml'),
        orElse: () => '',
      );
    }
    if (entryPath.isEmpty) return const _HeaderFooterData();

    final f = entriesByName[entryPath];
    if (f == null) return const _HeaderFooterData();
    try {
      final xml = XmlDocument.parse(
        utf8.decode(f.content as List<int>, allowMalformed: true),
      );
      final sb = StringBuffer();
      DocxAlignment alignment = DocxAlignment.left;
      String? colorHex;

      for (final p in _findAllByLocalName(xml, 'p')) {
        final pPr = _findDirectChild(p, 'pPr');
        if (pPr != null) {
          final jc = _findDirectChild(pPr, 'jc');
          final jcVal = jc?.getAttribute('val') ?? jc?.getAttribute('w:val');
          if (jcVal != null) {
            alignment = DocxAlignmentX.fromOoxml(jcVal);
          }
        }
        final line = p.descendants
            .whereType<XmlElement>()
            .where(
              (e) =>
                  e.name.local == 't' ||
                  e.name.local == 'instrText' ||
                  e.name.local == 'fldSimple',
            )
            .map((e) {
              if (colorHex == null && e.name.local == 't') {
                final parentRun = e.parentElement;
                final rPr = parentRun != null
                    ? _findDirectChild(parentRun, 'rPr')
                    : null;
                final colorEl = rPr != null
                    ? _findDirectChild(rPr, 'color')
                    : null;
                colorHex = _resolveOoxmlColor(
                  colorEl,
                  themeColors,
                  valAttr: 'val',
                );
              }
              if (e.name.local == 'fldSimple') {
                final instr =
                    e.getAttribute('instr') ?? e.getAttribute('w:instr') ?? '';
                if (instr.toUpperCase().contains('PAGE')) {
                  onFoundPageNumber();
                  return '{page}';
                }
              }
              if (e.name.local == 'instrText') {
                if (e.innerText.toUpperCase().contains('NUMPAGES')) {
                  onFoundPageNumber();
                  return '{total}';
                }
                if (e.innerText.toUpperCase().contains('PAGE')) {
                  onFoundPageNumber();
                  return '{page}';
                }
                return '';
              }
              return e.innerText;
            })
            .join();
        if (line.trim().isNotEmpty) {
          if (sb.isNotEmpty) sb.write(' ');
          sb.write(line.trim());
        }
      }
      return _HeaderFooterData(
        text: sb.toString(),
        alignment: alignment,
        colorHex: colorHex,
      );
    } catch (_) {
      return const _HeaderFooterData();
    }
  }

  static DocxPageSettings _parseSectPr(
    XmlElement sectPr, {
    required Map<String, String> themeColors,
  }) {
    DocxPageSize pageSize = DocxPageSize.a4;
    DocxOrientation orientation = DocxOrientation.portrait;
    double mTop = 72.0;
    double mBottom = 72.0;
    double mLeft = 72.0;
    double mRight = 72.0;
    DocxBorderStyle borderStyle = DocxBorderStyle.none;
    String borderColor = '1B5E20';

    final pgSz = _findFirstByLocalName(sectPr, 'pgSz');
    if (pgSz != null) {
      final w =
          int.tryParse(
            pgSz.getAttribute('w') ?? pgSz.getAttribute('w:w') ?? '',
          ) ??
          11906;
      final h =
          int.tryParse(
            pgSz.getAttribute('h') ?? pgSz.getAttribute('w:h') ?? '',
          ) ??
          16838;
      final orient =
          pgSz.getAttribute('orient') ?? pgSz.getAttribute('w:orient') ?? '';
      orientation = orient == 'landscape' || w > h
          ? DocxOrientation.landscape
          : DocxOrientation.portrait;
      pageSize = DocxPageSizeX.fromTwips(w, h);
    }

    final pgMar = _findFirstByLocalName(sectPr, 'pgMar');
    if (pgMar != null) {
      double? twipToPt(String name) {
        final raw = pgMar.getAttribute(name) ?? pgMar.getAttribute('w:$name');
        final val = int.tryParse(raw ?? '');
        return val != null ? val / 20.0 : null;
      }

      mTop = twipToPt('top') ?? mTop;
      mBottom = twipToPt('bottom') ?? mBottom;
      mLeft = twipToPt('left') ?? mLeft;
      mRight = twipToPt('right') ?? mRight;
    }

    final pgBorders = _findFirstByLocalName(sectPr, 'pgBorders');
    if (pgBorders != null) {
      final top = _findFirstByLocalName(pgBorders, 'top');
      if (top != null) {
        borderStyle = DocxBorderStyleX.fromOoxml(
          top.getAttribute('val') ?? top.getAttribute('w:val'),
        );
        final col = _resolveOoxmlColor(top, themeColors, valAttr: 'color');
        if (col != null && col.isNotEmpty) {
          borderColor = col;
        }
      }
    }

    return DocxPageSettings(
      pageSize: pageSize,
      orientation: orientation,
      marginTopPt: mTop,
      marginBottomPt: mBottom,
      marginLeftPt: mLeft,
      marginRightPt: mRight,
      pageBorderStyle: borderStyle,
      pageBorderColorHex: borderColor,
    );
  }

  static List<DocxBlock> _parseParagraphBlock(
    XmlElement pElement, {
    required Map<String, _RelTarget> rels,
    required Map<String, ArchiveFile> entriesByName,
    required _StylesCatalog stylesCatalog,
    required _NumberingCatalog numberingCatalog,
    required Map<String, String> themeColors,
    required String defaultFontFamily,
    required double defaultFontSize,
    _RPrStyle? containerRPr,
  }) {
    final pPr = _findDirectChild(pElement, 'pPr');
    final pStyleEl = pPr != null ? _findDirectChild(pPr, 'pStyle') : null;
    final styleId =
        pStyleEl?.getAttribute('val') ?? pStyleEl?.getAttribute('w:val');

    final resolvedParaStyle = stylesCatalog.resolveParagraphStyle(styleId);
    final basePPr = resolvedParaStyle.pPr;
    final directPPr = _parsePPr(pPr, themeColors: themeColors);
    final effectivePPr = basePPr.merge(directPPr);

    int headingLevel = 0;
    final effectiveStyleName = (resolvedParaStyle.name ?? styleId ?? '')
        .toLowerCase();
    final effectiveOutline = effectivePPr.outlineLvl;
    if (effectiveOutline != null &&
        effectiveOutline >= 0 &&
        effectiveOutline <= 5) {
      headingLevel = effectiveOutline + 1;
    } else if (effectiveStyleName.startsWith('heading')) {
      headingLevel =
          int.tryParse(effectiveStyleName.replaceAll(RegExp(r'[^0-9]'), '')) ??
          1;
      headingLevel = headingLevel.clamp(1, 6);
    } else if ((styleId ?? '').toLowerCase() == 'title' ||
        effectiveStyleName == 'title') {
      headingLevel = 1;
    }

    final bool hasResolvedHeadingStyle =
        headingLevel > 0 &&
        (resolvedParaStyle.hasExplicitStyle || containerRPr != null);

    final DocxAlignment alignment =
        effectivePPr.alignment ?? DocxAlignment.left;
    double lineSpacing = effectivePPr.lineSpacing ?? 1.15;
    double spaceBeforePt = effectivePPr.spaceBeforePt ?? 0.0;
    double spaceAfterPt = effectivePPr.spaceAfterPt ?? 6.0;

    // Resolve numbering (explicit numPr on paragraph overrides style numPr)
    String? numId = effectivePPr.numId;
    int? numIlvl = effectivePPr.numIlvl;
    DocxListType listType = DocxListType.none;
    int indentLevel = 0;
    String? listFormat;
    String? listMarker;
    int listStart = 1;
    double? indentLeftPt = effectivePPr.indentLeftPt;
    double? firstLineIndentPt = effectivePPr.firstLineIndentPt;
    final double? indentRightPt = effectivePPr.indentRightPt;

    if (numId != null && numId != '0') {
      final lvl = numIlvl ?? 0;
      indentLevel = lvl.clamp(0, 6);
      final lvlSpec = numberingCatalog.resolveLevel(numId, lvl);
      if (lvlSpec != null) {
        listFormat = lvlSpec.numFmt;
        listType = lvlSpec.numFmt == 'bullet'
            ? DocxListType.bullet
            : DocxListType.numbered;
        listMarker = lvlSpec.lvlText;
        listStart = lvlSpec.start;
        indentLeftPt ??= lvlSpec.indentLeftPt;
        firstLineIndentPt ??= lvlSpec.firstLineIndentPt;
      } else {
        listType = DocxListType.bullet;
      }
    } else if (indentLeftPt != null && indentLeftPt > 0) {
      indentLevel = (indentLeftPt / 36.0).round().clamp(0, 6);
    }

    // Combined base run style for runs in this paragraph:
    // docDefaults -> container (e.g. table style) -> paragraph style chain -> pPr rPr
    _RPrStyle paragraphBaseRPr = stylesCatalog.docDefaults.rPr;
    if (containerRPr != null) {
      paragraphBaseRPr = paragraphBaseRPr.merge(containerRPr);
    }
    paragraphBaseRPr = paragraphBaseRPr.merge(resolvedParaStyle.rPr);
    paragraphBaseRPr = paragraphBaseRPr.merge(effectivePPr.rPr);

    final resultBlocks = <DocxBlock>[];
    final currentRuns = <DocxRun>[];

    void flushParagraphIfNeeded({bool force = false}) {
      if (currentRuns.isNotEmpty || force) {
        resultBlocks.add(
          DocxParagraphBlock(
            id: _nextId('p'),
            runs: DocxParagraphBlock.normalizeRuns(currentRuns),
            headingLevel: headingLevel,
            alignment: alignment,
            listType: listType,
            indentLevel: indentLevel,
            lineSpacing: lineSpacing,
            spaceBeforePt: spaceBeforePt,
            spaceAfterPt: spaceAfterPt,
            rawPPrXml: pPr?.toXmlString(),
            styleId: styleId,
            numId: (numId != null && numId != '0') ? numId : null,
            listMarker: listMarker,
            listFormat: listFormat,
            listStart: listStart,
            indentLeftPt: indentLeftPt,
            firstLineIndentPt: firstLineIndentPt,
            indentRightPt: indentRightPt,
            backgroundColorHex: effectivePPr.backgroundColorHex,
            bottomBorderColorHex: effectivePPr.bottomBorderColorHex,
            pageBreakBefore: effectivePPr.pageBreakBefore,
            hasResolvedHeadingStyle: hasResolvedHeadingStyle,
          ),
        );
        currentRuns.clear();
      }
    }

    void processRunElement(XmlElement rEl, {String? hyperlinkUrl}) {
      final rPrEl = _findDirectChild(rEl, 'rPr');
      final rStyleEl = rPrEl != null ? _findDirectChild(rPrEl, 'rStyle') : null;
      final rStyleId =
          rStyleEl?.getAttribute('val') ?? rStyleEl?.getAttribute('w:val');
      final charStyle = rStyleId != null
          ? stylesCatalog.resolveCharacterStyle(rStyleId)
          : const _RPrStyle();
      final directRPr = _parseRPr(rPrEl, themeColors: themeColors);

      final resolved = paragraphBaseRPr.merge(charStyle).merge(directRPr);

      final bool bold = resolved.bold ?? false;
      final bool italic = resolved.italic ?? false;
      final bool underline = resolved.underline ?? (hyperlinkUrl != null);
      final bool strikethrough = resolved.strikethrough ?? false;
      final bool superscript = resolved.superscript ?? false;
      final bool subscript = resolved.subscript ?? false;

      final String? fontFamily =
          (resolved.fontFamily != null &&
              resolved.fontFamily != defaultFontFamily)
          ? resolved.fontFamily
          : null;
      final double? fontSize =
          (resolved.fontSize != null &&
              (resolved.fontSize! - defaultFontSize).abs() > 0.01)
          ? resolved.fontSize
          : null;

      String? textColorHex = resolved.textColorHex;
      if (hyperlinkUrl != null && textColorHex == null) {
        textColorHex = '1D4ED8';
      }
      final String? highlightColorHex = resolved.highlightColorHex;

      for (final node in rEl.children.whereType<XmlElement>()) {
        final local = node.name.local;
        if (local == 't' || local == 'delText') {
          currentRuns.add(
            DocxRun(
              text: node.innerText,
              fontFamily: fontFamily,
              fontSize: fontSize,
              bold: bold,
              italic: italic,
              underline: underline,
              strikethrough: strikethrough,
              superscript: superscript,
              subscript: subscript,
              textColorHex: textColorHex,
              highlightColorHex: highlightColorHex,
              hyperlinkUrl: hyperlinkUrl,
            ),
          );
        } else if (local == 'tab') {
          currentRuns.add(
            DocxRun(
              text: '    ',
              fontFamily: fontFamily,
              fontSize: fontSize,
              bold: bold,
              italic: italic,
              underline: underline,
              strikethrough: strikethrough,
              textColorHex: textColorHex,
              highlightColorHex: highlightColorHex,
              hyperlinkUrl: hyperlinkUrl,
            ),
          );
        } else if (local == 'br') {
          final brType =
              node.getAttribute('type') ?? node.getAttribute('w:type');
          if (brType == 'page') {
            flushParagraphIfNeeded();
            resultBlocks.add(DocxPageBreakBlock(id: _nextId('pb')));
          } else {
            currentRuns.add(
              DocxRun(
                text: '\n',
                fontFamily: fontFamily,
                fontSize: fontSize,
                bold: bold,
                italic: italic,
                underline: underline,
                strikethrough: strikethrough,
                textColorHex: textColorHex,
                highlightColorHex: highlightColorHex,
              ),
            );
          }
        } else if (local == 'drawing' || local == 'pict') {
          final img = _extractImageFromDrawing(
            node,
            rels: rels,
            entriesByName: entriesByName,
            alignment: alignment,
          );
          if (img != null) {
            flushParagraphIfNeeded();
            resultBlocks.add(img);
          }
        }
      }
    }

    for (final child in pElement.children.whereType<XmlElement>()) {
      final local = child.name.local;
      if (local == 'r') {
        processRunElement(child);
      } else if (local == 'hyperlink') {
        final rId = child.getAttribute('id') ?? child.getAttribute('r:id');
        final url = rId != null ? rels[rId]?.target : null;
        for (final subRun in _findAllByLocalName(child, 'r')) {
          processRunElement(subRun, hyperlinkUrl: url);
        }
      } else if (local == 'sdt') {
        // Unwrap inline structured document tag content runs
        final sdtContent = _findFirstByLocalName(child, 'sdtContent');
        if (sdtContent != null) {
          for (final subRun in _findAllByLocalName(sdtContent, 'r')) {
            processRunElement(subRun);
          }
        }
      }
    }

    if (resultBlocks.isEmpty || currentRuns.isNotEmpty) {
      flushParagraphIfNeeded(force: resultBlocks.isEmpty);
    }

    return resultBlocks;
  }

  static DocxImageBlock? _extractImageFromDrawing(
    XmlElement drawingEl, {
    required Map<String, _RelTarget> rels,
    required Map<String, ArchiveFile> entriesByName,
    required DocxAlignment alignment,
  }) {
    final blip = _findFirstByLocalName(drawingEl, 'blip');
    String? embedId =
        blip?.getAttribute('embed') ?? blip?.getAttribute('r:embed');

    // Legacy VML <w:pict><v:shape><v:imagedata r:id="..."/>
    if (embedId == null) {
      final imageData = _findFirstByLocalName(drawingEl, 'imagedata');
      embedId =
          imageData?.getAttribute('id') ?? imageData?.getAttribute('r:id');
    }
    if (embedId == null) return null;
    final rel = rels[embedId];
    if (rel == null) return null;

    final normalizedPath = _normalizeWordTargetPath(rel.target);
    final mediaFile = entriesByName[normalizedPath];
    if (mediaFile == null) return null;

    DocxAlignment effectiveAlign = alignment;
    final posH = _findFirstByLocalName(drawingEl, 'positionH');
    final hAlignEl = posH != null ? _findDirectChild(posH, 'align') : null;
    final hAlign = hAlignEl?.innerText.trim().toLowerCase();
    if (hAlign == 'center') effectiveAlign = DocxAlignment.center;
    if (hAlign == 'left') effectiveAlign = DocxAlignment.left;
    if (hAlign == 'right') effectiveAlign = DocxAlignment.right;

    double widthPt = 280.0;
    double heightPt = 180.0;
    final extent = _findFirstByLocalName(drawingEl, 'extent');
    if (extent != null) {
      final cx = int.tryParse(extent.getAttribute('cx') ?? '');
      final cy = int.tryParse(extent.getAttribute('cy') ?? '');
      // 1 pt = 12700 EMU
      if (cx != null && cx > 0) widthPt = (cx / 12700.0).clamp(24.0, 560.0);
      if (cy != null && cy > 0) heightPt = (cy / 12700.0).clamp(24.0, 720.0);
    }

    final fileName = normalizedPath.split('/').last;
    final ext = fileName.split('.').last.toLowerCase();
    final mime = switch (ext) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'gif' => 'image/gif',
      'webp' => 'image/webp',
      'bmp' => 'image/bmp',
      _ => 'image/png',
    };

    return DocxImageBlock(
      id: _nextId('img'),
      imageBytes: Uint8List.fromList(mediaFile.content as List<int>),
      fileName: fileName,
      mimeType: mime,
      widthPt: widthPt,
      heightPt: heightPt,
      alignment: effectiveAlign,
    );
  }

  static DocxTableBlock _parseTableBlock(
    XmlElement tblEl, {
    required Map<String, _RelTarget> rels,
    required Map<String, ArchiveFile> entriesByName,
    required _StylesCatalog stylesCatalog,
    required _NumberingCatalog numberingCatalog,
    required Map<String, String> themeColors,
    required String defaultFontFamily,
    required double defaultFontSize,
  }) {
    final tblPr = _findDirectChild(tblEl, 'tblPr');
    final tblStyleEl = tblPr != null
        ? _findDirectChild(tblPr, 'tblStyle')
        : null;
    final tblStyleId =
        tblStyleEl?.getAttribute('val') ?? tblStyleEl?.getAttribute('w:val');
    final tableStyleInfo = stylesCatalog.resolveTableStyle(tblStyleId);

    // Table column widths from <w:tblGrid><w:gridCol w:w="..."/>
    List<double>? colWidthsPt;
    final tblGrid = _findDirectChild(tblEl, 'tblGrid');
    if (tblGrid != null) {
      final cols = tblGrid.children
          .whereType<XmlElement>()
          .where((e) => e.name.local == 'gridCol')
          .map((e) {
            final wTwips = int.tryParse(
              e.getAttribute('w') ?? e.getAttribute('w:w') ?? '',
            );
            return (wTwips != null && wTwips > 0) ? (wTwips / 20.0) : 0.0;
          })
          .toList();
      if (cols.isNotEmpty && cols.any((w) => w > 0)) {
        colWidthsPt = cols;
      }
    }

    // Table border detection (respect borderless tables val="none"/"nil" and TableNormal)
    final directBorders = tblPr != null
        ? _findDirectChild(tblPr, 'tblBorders')
        : null;
    bool showBorders = true;
    String borderColorHex = 'CBD5E1';
    double borderWidthPt = 0.75;

    if (directBorders != null) {
      final info = _parseBorderGroup(directBorders, themeColors: themeColors);
      showBorders = info.hasVisibleBorder;
      if (info.colorHex != null) borderColorHex = info.colorHex!;
      if (info.widthPt != null) borderWidthPt = info.widthPt!;
    } else if (tableStyleInfo.hasExplicitBorders) {
      showBorders = tableStyleInfo.showBorders;
      if (tableStyleInfo.borderColorHex != null) {
        borderColorHex = tableStyleInfo.borderColorHex!;
      }
      if (tableStyleInfo.borderWidthPt != null) {
        borderWidthPt = tableStyleInfo.borderWidthPt!;
      }
    } else if ((tblStyleId ?? '').toLowerCase() == 'tablenormal') {
      showBorders = false;
    }

    final rows = <List<DocxTableCell>>[];
    final trElements = tblEl.children
        .whereType<XmlElement>()
        .where((e) => e.name.local == 'tr')
        .toList();

    for (int rIdx = 0; rIdx < trElements.length; rIdx++) {
      final tr = trElements[rIdx];
      final trPr = _findDirectChild(tr, 'trPr');
      final isExplicitHeaderRow =
          trPr != null && _findDirectChild(trPr, 'tblHeader') != null;

      final cells = <DocxTableCell>[];
      for (final tc in tr.children.whereType<XmlElement>().where(
        (e) => e.name.local == 'tc',
      )) {
        final tcPr = _findDirectChild(tc, 'tcPr');
        String? bgHex;
        final shd = tcPr != null ? _findDirectChild(tcPr, 'shd') : null;
        if (shd != null) {
          bgHex = _resolveOoxmlColor(shd, themeColors, valAttr: 'fill');
        }
        if (bgHex == null && isExplicitHeaderRow) {
          bgHex = tableStyleInfo.headerFillHex;
        }

        final gridSpanEl = tcPr != null
            ? _findDirectChild(tcPr, 'gridSpan')
            : null;
        final colSpan =
            int.tryParse(
              gridSpanEl?.getAttribute('val') ??
                  gridSpanEl?.getAttribute('w:val') ??
                  '1',
            )?.clamp(1, 20) ??
            1;

        final vAlignEl = tcPr != null ? _findDirectChild(tcPr, 'vAlign') : null;
        final verticalAlign =
            vAlignEl?.getAttribute('val') ?? vAlignEl?.getAttribute('w:val');

        final tcBordersEl = tcPr != null
            ? _findDirectChild(tcPr, 'tcBorders')
            : null;
        bool? cellHasBorders;
        String? cellBorderColorHex;
        if (tcBordersEl != null) {
          final bInfo = _parseBorderGroup(
            tcBordersEl,
            themeColors: themeColors,
          );
          cellHasBorders = bInfo.hasVisibleBorder;
          cellBorderColorHex = bInfo.colorHex;
        }

        final cellRPr =
            (isExplicitHeaderRow && tableStyleInfo.headerRPr != null)
            ? tableStyleInfo.rPr?.merge(tableStyleInfo.headerRPr!)
            : tableStyleInfo.rPr;

        final cellParagraphs = <DocxParagraphBlock>[];
        for (final p in tc.children.whereType<XmlElement>().where(
          (e) => e.name.local == 'p',
        )) {
          final parsed = _parseParagraphBlock(
            p,
            rels: rels,
            entriesByName: entriesByName,
            stylesCatalog: stylesCatalog,
            numberingCatalog: numberingCatalog,
            themeColors: themeColors,
            defaultFontFamily: defaultFontFamily,
            defaultFontSize: defaultFontSize,
            containerRPr: cellRPr,
          );
          cellParagraphs.addAll(parsed.whereType<DocxParagraphBlock>());
        }
        if (cellParagraphs.isEmpty) {
          cellParagraphs.add(
            DocxParagraphBlock(
              id: _nextId('cp'),
              runs: const [DocxRun(text: '')],
            ),
          );
        }
        cells.add(
          DocxTableCell(
            paragraphs: cellParagraphs,
            backgroundColorHex: bgHex,
            isHeader: isExplicitHeaderRow,
            verticalAlign: verticalAlign,
            colSpan: colSpan,
            hasBorders: cellHasBorders,
            borderColorHex: cellBorderColorHex,
          ),
        );
      }
      if (cells.isNotEmpty) {
        rows.add(cells);
      }
    }

    return DocxTableBlock(
      id: _nextId('tbl'),
      rows: rows,
      borderColorHex: borderColorHex,
      rawTblPrXml: tblPr?.toXmlString(),
      showBorders: showBorders,
      borderWidthPt: borderWidthPt,
      columnWidthsPt: colWidthsPt,
    );
  }

  static Map<String, String> _parseThemeColors(
    Map<String, ArchiveFile> entriesByName,
  ) {
    final map = <String, String>{};
    final themeKey = entriesByName.keys.firstWhere(
      (k) => k.startsWith('word/theme/theme') && k.endsWith('.xml'),
      orElse: () => '',
    );
    if (themeKey.isEmpty) return map;
    final themeFile = entriesByName[themeKey];
    if (themeFile == null) return map;

    try {
      final xml = XmlDocument.parse(
        utf8.decode(themeFile.content as List<int>, allowMalformed: true),
      );
      final clrScheme = _findFirstByLocalName(xml, 'clrScheme');
      if (clrScheme == null) return map;
      for (final slot in clrScheme.children.whereType<XmlElement>()) {
        final key = slot.name.local.toLowerCase();
        final srgb = _findFirstByLocalName(slot, 'srgbClr');
        final sys = _findFirstByLocalName(slot, 'sysClr');
        final rawHex =
            srgb?.getAttribute('val') ?? sys?.getAttribute('lastClr');
        final hex = _normalizeHexColor(rawHex);
        if (hex != null) {
          map[key] = hex;
        }
      }
    } catch (_) {}
    return map;
  }

  static _StylesCatalog _parseStylesCatalog(
    ArchiveFile? stylesFile, {
    required Map<String, String> themeColors,
  }) {
    if (stylesFile == null) {
      return _StylesCatalog.empty();
    }
    try {
      final stylesXml = XmlDocument.parse(
        utf8.decode(stylesFile.content as List<int>, allowMalformed: true),
      );

      _StyleEntry docDefaults = _StyleEntry(
        styleId: '__docDefaults__',
        type: 'defaults',
      );
      final defaultsEl = _findFirstByLocalName(stylesXml, 'docDefaults');
      if (defaultsEl != null) {
        final rPrDefault = _findFirstByLocalName(defaultsEl, 'rPrDefault');
        final rPrEl = rPrDefault != null
            ? _findFirstByLocalName(rPrDefault, 'rPr')
            : null;
        final pPrDefault = _findFirstByLocalName(defaultsEl, 'pPrDefault');
        final pPrEl = pPrDefault != null
            ? _findFirstByLocalName(pPrDefault, 'pPr')
            : null;
        docDefaults = _StyleEntry(
          styleId: '__docDefaults__',
          type: 'defaults',
          rPr: _parseRPr(rPrEl, themeColors: themeColors),
          pPr: _parsePPr(pPrEl, themeColors: themeColors),
        );
      }

      final stylesById = <String, _StyleEntry>{};
      String? defaultParagraphStyleId;
      for (final styleEl in _findAllByLocalName(stylesXml, 'style')) {
        final styleId =
            styleEl.getAttribute('styleId') ??
            styleEl.getAttribute('w:styleId');
        if (styleId == null || styleId.isEmpty) continue;
        final type =
            (styleEl.getAttribute('type') ??
                    styleEl.getAttribute('w:type') ??
                    'paragraph')
                .toLowerCase();
        final isDefault =
            (styleEl.getAttribute('default') ??
                styleEl.getAttribute('w:default')) ==
            '1';
        if (isDefault && type == 'paragraph') {
          defaultParagraphStyleId = styleId;
        }
        final nameEl = _findDirectChild(styleEl, 'name');
        final name =
            nameEl?.getAttribute('val') ?? nameEl?.getAttribute('w:val');
        final basedOnEl = _findDirectChild(styleEl, 'basedOn');
        final basedOn =
            basedOnEl?.getAttribute('val') ?? basedOnEl?.getAttribute('w:val');

        final pPr = _parsePPr(
          _findDirectChild(styleEl, 'pPr'),
          themeColors: themeColors,
        );
        final rPr = _parseRPr(
          _findDirectChild(styleEl, 'rPr'),
          themeColors: themeColors,
        );

        _TableStyleInfo? tableInfo;
        if (type == 'table') {
          tableInfo = _parseTableStyleElement(
            styleEl,
            baseRPr: rPr,
            themeColors: themeColors,
          );
        }

        stylesById[styleId] = _StyleEntry(
          styleId: styleId,
          type: type,
          name: name,
          basedOn: basedOn,
          pPr: pPr,
          rPr: rPr,
          tableInfo: tableInfo,
        );
      }

      return _StylesCatalog(
        docDefaults: docDefaults,
        stylesById: stylesById,
        defaultParagraphStyleId: defaultParagraphStyleId,
      );
    } catch (_) {
      return _StylesCatalog.empty();
    }
  }

  static _TableStyleInfo _parseTableStyleElement(
    XmlElement styleEl, {
    required _RPrStyle baseRPr,
    required Map<String, String> themeColors,
  }) {
    final tblPr = _findDirectChild(styleEl, 'tblPr');
    final tblBorders = tblPr != null
        ? _findDirectChild(tblPr, 'tblBorders')
        : null;
    bool hasExplicitBorders = false;
    bool showBorders = true;
    String? borderColorHex;
    double? borderWidthPt;
    if (tblBorders != null) {
      hasExplicitBorders = true;
      final b = _parseBorderGroup(tblBorders, themeColors: themeColors);
      showBorders = b.hasVisibleBorder;
      borderColorHex = b.colorHex;
      borderWidthPt = b.widthPt;
    }

    String? headerFillHex;
    _RPrStyle? headerRPr;
    for (final tblStylePr in _findAllByLocalName(styleEl, 'tblStylePr')) {
      final type =
          (tblStylePr.getAttribute('type') ??
                  tblStylePr.getAttribute('w:type') ??
                  '')
              .toLowerCase();
      if (type == 'firstRow'.toLowerCase()) {
        final tcPr = _findDirectChild(tblStylePr, 'tcPr');
        final shd = tcPr != null ? _findDirectChild(tcPr, 'shd') : null;
        if (shd != null) {
          headerFillHex = _resolveOoxmlColor(shd, themeColors, valAttr: 'fill');
        }
        final rPrEl = _findDirectChild(tblStylePr, 'rPr');
        if (rPrEl != null) {
          headerRPr = _parseRPr(rPrEl, themeColors: themeColors);
        }
      }
    }

    return _TableStyleInfo(
      hasExplicitBorders: hasExplicitBorders,
      showBorders: showBorders,
      borderColorHex: borderColorHex,
      borderWidthPt: borderWidthPt,
      rPr: baseRPr,
      headerFillHex: headerFillHex,
      headerRPr: headerRPr,
    );
  }

  static _NumberingCatalog _parseNumberingCatalog(ArchiveFile? numberingFile) {
    if (numberingFile == null) return _NumberingCatalog.empty();
    try {
      final numXml = XmlDocument.parse(
        utf8.decode(numberingFile.content as List<int>, allowMalformed: true),
      );
      final Map<String, Map<int, _NumberingLevel>> abstractLevels = {};

      for (final abs in _findAllByLocalName(numXml, 'abstractNum')) {
        final absId =
            abs.getAttribute('abstractNumId') ??
            abs.getAttribute('w:abstractNumId');
        if (absId == null) continue;
        final levels = <int, _NumberingLevel>{};
        for (final lvlEl in _findAllByLocalName(abs, 'lvl')) {
          final ilvl =
              int.tryParse(
                lvlEl.getAttribute('ilvl') ??
                    lvlEl.getAttribute('w:ilvl') ??
                    '0',
              ) ??
              0;
          final numFmtEl = _findDirectChild(lvlEl, 'numFmt');
          final numFmt =
              numFmtEl?.getAttribute('val') ??
              numFmtEl?.getAttribute('w:val') ??
              'bullet';
          final lvlTextEl = _findDirectChild(lvlEl, 'lvlText');
          final lvlText =
              lvlTextEl?.getAttribute('val') ??
              lvlTextEl?.getAttribute('w:val');
          final startEl = _findDirectChild(lvlEl, 'start');
          final start =
              int.tryParse(
                startEl?.getAttribute('val') ??
                    startEl?.getAttribute('w:val') ??
                    '1',
              ) ??
              1;
          final pPr = _findDirectChild(lvlEl, 'pPr');
          final ind = pPr != null ? _findDirectChild(pPr, 'ind') : null;
          double? indentLeftPt;
          double? firstLinePt;
          if (ind != null) {
            final leftTwips = int.tryParse(
              ind.getAttribute('left') ?? ind.getAttribute('w:left') ?? '',
            );
            final hangingTwips = int.tryParse(
              ind.getAttribute('hanging') ??
                  ind.getAttribute('w:hanging') ??
                  '',
            );
            if (leftTwips != null) indentLeftPt = leftTwips / 20.0;
            if (hangingTwips != null) firstLinePt = -(hangingTwips / 20.0);
          }
          levels[ilvl] = _NumberingLevel(
            numFmt: numFmt,
            lvlText: lvlText,
            start: start,
            indentLeftPt: indentLeftPt,
            firstLineIndentPt: firstLinePt,
          );
        }
        abstractLevels[absId] = levels;
      }

      final Map<String, _NumberingBinding> numBindings = {};
      for (final num in _findAllByLocalName(numXml, 'num')) {
        final numId = num.getAttribute('numId') ?? num.getAttribute('w:numId');
        final absRef = _findFirstByLocalName(num, 'abstractNumId');
        final absId =
            absRef?.getAttribute('val') ?? absRef?.getAttribute('w:val');
        if (numId == null || absId == null) continue;
        final Map<int, int> startOverrides = {};
        for (final ov in _findAllByLocalName(num, 'lvlOverride')) {
          final ilvl = int.tryParse(
            ov.getAttribute('ilvl') ?? ov.getAttribute('w:ilvl') ?? '',
          );
          final startOv = _findDirectChild(ov, 'startOverride');
          final startVal = int.tryParse(
            startOv?.getAttribute('val') ??
                startOv?.getAttribute('w:val') ??
                '',
          );
          if (ilvl != null && startVal != null) {
            startOverrides[ilvl] = startVal;
          }
        }
        numBindings[numId] = _NumberingBinding(
          abstractNumId: absId,
          startOverrides: startOverrides,
        );
      }

      return _NumberingCatalog(
        abstractLevels: abstractLevels,
        numBindings: numBindings,
      );
    } catch (_) {
      return _NumberingCatalog.empty();
    }
  }

  static _PPrStyle _parsePPr(
    XmlElement? pPr, {
    required Map<String, String> themeColors,
  }) {
    if (pPr == null) return const _PPrStyle();

    DocxAlignment? alignment;
    final jc = _findDirectChild(pPr, 'jc');
    final jcVal = jc?.getAttribute('val') ?? jc?.getAttribute('w:val');
    if (jcVal != null && jcVal.isNotEmpty) {
      alignment = DocxAlignmentX.fromOoxml(jcVal);
    }

    String? numId;
    int? numIlvl;
    final numPr = _findDirectChild(pPr, 'numPr');
    if (numPr != null) {
      final ilvlEl = _findDirectChild(numPr, 'ilvl');
      numIlvl = int.tryParse(
        ilvlEl?.getAttribute('val') ?? ilvlEl?.getAttribute('w:val') ?? '0',
      );
      final numIdEl = _findDirectChild(numPr, 'numId');
      numId = numIdEl?.getAttribute('val') ?? numIdEl?.getAttribute('w:val');
      // If OOXML omits numId inside numPr (e.g. legacy test), fallback to '1'
      numId ??= '1';
    }

    double? indentLeftPt;
    double? firstLineIndentPt;
    double? indentRightPt;
    final ind = _findDirectChild(pPr, 'ind');
    if (ind != null) {
      final leftTwips = int.tryParse(
        ind.getAttribute('left') ??
            ind.getAttribute('w:left') ??
            ind.getAttribute('start') ??
            ind.getAttribute('w:start') ??
            '',
      );
      final rightTwips = int.tryParse(
        ind.getAttribute('right') ??
            ind.getAttribute('w:right') ??
            ind.getAttribute('end') ??
            ind.getAttribute('w:end') ??
            '',
      );
      final firstLineTwips = int.tryParse(
        ind.getAttribute('firstLine') ?? ind.getAttribute('w:firstLine') ?? '',
      );
      final hangingTwips = int.tryParse(
        ind.getAttribute('hanging') ?? ind.getAttribute('w:hanging') ?? '',
      );
      if (leftTwips != null) {
        indentLeftPt = (leftTwips / 20.0).clamp(0.0, 240.0);
      }
      if (rightTwips != null) {
        indentRightPt = (rightTwips / 20.0).clamp(0.0, 240.0);
      }
      if (firstLineTwips != null) {
        firstLineIndentPt = (firstLineTwips / 20.0).clamp(-120.0, 120.0);
      } else if (hangingTwips != null) {
        firstLineIndentPt = -(hangingTwips / 20.0).clamp(0.0, 120.0);
      }
    }

    double? spaceBeforePt;
    double? spaceAfterPt;
    double? lineSpacing;
    final spacing = _findDirectChild(pPr, 'spacing');
    if (spacing != null) {
      final before = int.tryParse(
        spacing.getAttribute('before') ??
            spacing.getAttribute('w:before') ??
            '',
      );
      final after = int.tryParse(
        spacing.getAttribute('after') ?? spacing.getAttribute('w:after') ?? '',
      );
      final line = int.tryParse(
        spacing.getAttribute('line') ?? spacing.getAttribute('w:line') ?? '',
      );
      final lineRule =
          (spacing.getAttribute('lineRule') ??
                  spacing.getAttribute('w:lineRule') ??
                  'auto')
              .toLowerCase();
      if (before != null) spaceBeforePt = (before / 20.0).clamp(0.0, 120.0);
      if (after != null) spaceAfterPt = (after / 20.0).clamp(0.0, 120.0);
      if (line != null && line > 0) {
        if (lineRule == 'auto') {
          lineSpacing = (line / 240.0).clamp(0.9, 3.0);
        } else {
          // exact / atLeast specifies twips vs 11pt baseline
          lineSpacing = ((line / 20.0) / 13.0).clamp(0.9, 3.0);
        }
      }
    }

    int? outlineLvl;
    final outlineEl = _findDirectChild(pPr, 'outlineLvl');
    if (outlineEl != null) {
      outlineLvl = int.tryParse(
        outlineEl.getAttribute('val') ?? outlineEl.getAttribute('w:val') ?? '',
      );
    }

    String? backgroundColorHex;
    final shd = _findDirectChild(pPr, 'shd');
    if (shd != null) {
      backgroundColorHex = _resolveOoxmlColor(
        shd,
        themeColors,
        valAttr: 'fill',
      );
    }

    String? bottomBorderColorHex;
    final pBdr = _findDirectChild(pPr, 'pBdr');
    if (pBdr != null) {
      final bottom = _findDirectChild(pBdr, 'bottom');
      if (bottom != null) {
        final bVal =
            (bottom.getAttribute('val') ??
                    bottom.getAttribute('w:val') ??
                    'single')
                .toLowerCase();
        if (bVal != 'none' && bVal != 'nil') {
          bottomBorderColorHex =
              _resolveOoxmlColor(bottom, themeColors, valAttr: 'color') ??
              'CBD5E1';
        }
      }
    }

    final pageBreakBefore = _findDirectChild(pPr, 'pageBreakBefore') != null;
    final rPrEl = _findDirectChild(pPr, 'rPr');
    final rPr = _parseRPr(rPrEl, themeColors: themeColors);

    return _PPrStyle(
      alignment: alignment,
      numId: numId,
      numIlvl: numIlvl,
      indentLeftPt: indentLeftPt,
      firstLineIndentPt: firstLineIndentPt,
      indentRightPt: indentRightPt,
      spaceBeforePt: spaceBeforePt,
      spaceAfterPt: spaceAfterPt,
      lineSpacing: lineSpacing,
      outlineLvl: outlineLvl,
      backgroundColorHex: backgroundColorHex,
      bottomBorderColorHex: bottomBorderColorHex,
      pageBreakBefore: pageBreakBefore,
      rPr: rPr,
    );
  }

  static _RPrStyle _parseRPr(
    XmlElement? rPr, {
    required Map<String, String> themeColors,
  }) {
    if (rPr == null) return const _RPrStyle();

    bool? readToggle(String localName) {
      final el = _findDirectChild(rPr, localName);
      if (el == null) return null;
      final val = el.getAttribute('val') ?? el.getAttribute('w:val');
      if (val == null) return true;
      return val != '0' && val.toLowerCase() != 'false';
    }

    final bool? bold = readToggle('b');
    final bool? italic = readToggle('i');
    final bool? strikethrough = readToggle('strike') ?? readToggle('dstrike');

    bool? underline;
    final u = _findDirectChild(rPr, 'u');
    if (u != null) {
      final uVal =
          (u.getAttribute('val') ?? u.getAttribute('w:val') ?? 'single')
              .toLowerCase();
      underline = uVal != 'none';
    }

    bool? superscript;
    bool? subscript;
    final vert = _findDirectChild(rPr, 'vertAlign');
    final vertVal = vert?.getAttribute('val') ?? vert?.getAttribute('w:val');
    if (vertVal == 'superscript') superscript = true;
    if (vertVal == 'subscript') subscript = true;

    String? fontFamily;
    final rFonts = _findDirectChild(rPr, 'rFonts');
    final f =
        rFonts?.getAttribute('ascii') ??
        rFonts?.getAttribute('w:ascii') ??
        rFonts?.getAttribute('hAnsi') ??
        rFonts?.getAttribute('w:hAnsi') ??
        rFonts?.getAttribute('cs') ??
        rFonts?.getAttribute('w:cs');
    if (f != null && f.isNotEmpty) {
      fontFamily = f;
    }

    double? fontSize;
    final sz = _findDirectChild(rPr, 'sz');
    final szVal = int.tryParse(
      sz?.getAttribute('val') ?? sz?.getAttribute('w:val') ?? '',
    );
    if (szVal != null && szVal > 0) {
      fontSize = szVal / 2.0;
    }

    final colorEl = _findDirectChild(rPr, 'color');
    final String? textColorHex = _resolveOoxmlColor(
      colorEl,
      themeColors,
      valAttr: 'val',
    );

    String? highlightColorHex;
    final hlEl = _findDirectChild(rPr, 'highlight');
    final hlVal = hlEl?.getAttribute('val') ?? hlEl?.getAttribute('w:val');
    if (hlVal != null && hlVal != 'none') {
      highlightColorHex = _ooxmlHighlightToHex(hlVal);
    } else {
      final shd = _findDirectChild(rPr, 'shd');
      if (shd != null) {
        highlightColorHex = _resolveOoxmlColor(
          shd,
          themeColors,
          valAttr: 'fill',
        );
      }
    }

    return _RPrStyle(
      fontFamily: fontFamily,
      fontSize: fontSize,
      bold: bold,
      italic: italic,
      underline: underline,
      strikethrough: strikethrough,
      superscript: superscript,
      subscript: subscript,
      textColorHex: textColorHex,
      highlightColorHex: highlightColorHex,
    );
  }

  static String? _resolveOoxmlColor(
    XmlElement? el,
    Map<String, String> themeColors, {
    required String valAttr,
  }) {
    if (el == null) return null;
    final rawVal = el.getAttribute(valAttr) ?? el.getAttribute('w:$valAttr');
    final normalized = _normalizeHexColor(rawVal);

    final themeAttrName = valAttr == 'fill' ? 'themeFill' : 'themeColor';
    final rawTheme =
        el.getAttribute(themeAttrName) ?? el.getAttribute('w:$themeAttrName');
    if (rawTheme != null && rawTheme.isNotEmpty) {
      final mappedKey = switch (rawTheme.toLowerCase()) {
        'text1' => 'dk1',
        'background1' => 'lt1',
        'text2' => 'dk2',
        'background2' => 'lt2',
        _ => rawTheme.toLowerCase(),
      };
      final baseHex = themeColors[mappedKey];
      if (baseHex != null) {
        final tintAttr = valAttr == 'fill' ? 'themeFillTint' : 'themeTint';
        final shadeAttr = valAttr == 'fill' ? 'themeFillShade' : 'themeShade';
        final tint =
            el.getAttribute(tintAttr) ?? el.getAttribute('w:$tintAttr');
        final shade =
            el.getAttribute(shadeAttr) ?? el.getAttribute('w:$shadeAttr');
        return _applyTintShade(baseHex, tintHex: tint, shadeHex: shade);
      }
    }

    return normalized;
  }

  static String? _normalizeHexColor(String? raw) {
    if (raw == null) return null;
    final clean = raw.replaceAll('#', '').trim().toUpperCase();
    if (clean.isEmpty ||
        clean == 'AUTO' ||
        clean == 'NONE' ||
        clean == 'TRANSPARENT') {
      return null;
    }
    if (clean.length == 6 && int.tryParse(clean, radix: 16) != null) {
      return clean;
    }
    return null;
  }

  static String _applyTintShade(
    String hex, {
    String? tintHex,
    String? shadeHex,
  }) {
    int r = int.parse(hex.substring(0, 2), radix: 16);
    int g = int.parse(hex.substring(2, 4), radix: 16);
    int b = int.parse(hex.substring(4, 6), radix: 16);

    final tintVal = tintHex != null ? int.tryParse(tintHex, radix: 16) : null;
    if (tintVal != null && tintVal >= 0 && tintVal <= 255) {
      final f = tintVal / 255.0;
      r = (255 - (255 - r) * f).round().clamp(0, 255);
      g = (255 - (255 - g) * f).round().clamp(0, 255);
      b = (255 - (255 - b) * f).round().clamp(0, 255);
    }

    final shadeVal = shadeHex != null
        ? int.tryParse(shadeHex, radix: 16)
        : null;
    if (shadeVal != null && shadeVal >= 0 && shadeVal <= 255) {
      final f = shadeVal / 255.0;
      r = (r * f).round().clamp(0, 255);
      g = (g * f).round().clamp(0, 255);
      b = (b * f).round().clamp(0, 255);
    }

    return '${r.toRadixString(16).padLeft(2, '0')}'
            '${g.toRadixString(16).padLeft(2, '0')}'
            '${b.toRadixString(16).padLeft(2, '0')}'
        .toUpperCase();
  }

  static _BorderSummary _parseBorderGroup(
    XmlElement bordersEl, {
    required Map<String, String> themeColors,
  }) {
    bool hasAnyChild = false;
    bool anyVisible = false;
    String? colorHex;
    double? widthPt;

    for (final edgeName in const [
      'top',
      'left',
      'bottom',
      'right',
      'insideH',
      'insideV',
    ]) {
      final edge = _findDirectChild(bordersEl, edgeName);
      if (edge == null) continue;
      hasAnyChild = true;
      final val =
          (edge.getAttribute('val') ?? edge.getAttribute('w:val') ?? 'single')
              .toLowerCase();
      if (val != 'none' && val != 'nil') {
        anyVisible = true;
        colorHex ??= _resolveOoxmlColor(edge, themeColors, valAttr: 'color');
        final szEighth = int.tryParse(
          edge.getAttribute('sz') ?? edge.getAttribute('w:sz') ?? '',
        );
        if (szEighth != null && szEighth > 0) {
          widthPt ??= math.max(0.5, (szEighth / 8.0).clamp(0.5, 3.0));
        }
      }
    }

    return _BorderSummary(
      hasVisibleBorder: hasAnyChild ? anyVisible : true,
      colorHex: colorHex,
      widthPt: widthPt,
    );
  }

  static String _normalizeWordTargetPath(String target) {
    var normalized = target.replaceAll('\\', '/');
    while (normalized.startsWith('../')) {
      normalized = normalized.substring(3);
    }
    if (normalized.startsWith('/')) {
      normalized = normalized.substring(1);
    }
    if (!normalized.startsWith('word/') &&
        !normalized.startsWith('customXml/')) {
      normalized = 'word/$normalized';
    }
    return normalized;
  }

  static XmlElement? _findDirectChild(XmlElement parent, String localName) {
    for (final child in parent.children.whereType<XmlElement>()) {
      if (child.name.local == localName) return child;
    }
    return null;
  }

  static XmlElement? _findFirstByLocalName(XmlNode node, String localName) {
    for (final el in node.descendants.whereType<XmlElement>()) {
      if (el.name.local == localName) return el;
    }
    return null;
  }

  static Iterable<XmlElement> _findAllByLocalName(
    XmlNode node,
    String localName,
  ) {
    return node.descendants.whereType<XmlElement>().where(
      (e) => e.name.local == localName,
    );
  }

  static String? _ooxmlHighlightToHex(String val) {
    switch (val.toLowerCase()) {
      case 'yellow':
        return 'FEF08A';
      case 'green':
        return 'BBF7D0';
      case 'cyan':
        return 'BAE6FD';
      case 'magenta':
        return 'FBCFE8';
      case 'blue':
        return 'BFDBFE';
      case 'red':
        return 'FECACA';
      case 'lightgray':
      case 'lightgrey':
        return 'E2E8F0';
      case 'darkblue':
        return '1E3A8A';
      case 'darkcyan':
        return '155E75';
      case 'darkgreen':
        return '166534';
      case 'darkmagenta':
        return '86198F';
      case 'darkred':
        return '991B1B';
      case 'darkyellow':
        return 'A16207';
      case 'darkgray':
      case 'darkgrey':
        return '475569';
      case 'black':
        return '111827';
      default:
        return 'FEF08A';
    }
  }
}

class _RelTarget {
  final String id;
  final String target;
  final String type;
  final bool isExternal;

  const _RelTarget({
    required this.id,
    required this.target,
    required this.type,
    required this.isExternal,
  });
}

class _HeaderFooterData {
  final String text;
  final DocxAlignment alignment;
  final String? colorHex;

  const _HeaderFooterData({
    this.text = '',
    this.alignment = DocxAlignment.left,
    this.colorHex,
  });
}

class _BorderSummary {
  final bool hasVisibleBorder;
  final String? colorHex;
  final double? widthPt;

  const _BorderSummary({
    required this.hasVisibleBorder,
    this.colorHex,
    this.widthPt,
  });
}

class _RPrStyle {
  final String? fontFamily;
  final double? fontSize;
  final bool? bold;
  final bool? italic;
  final bool? underline;
  final bool? strikethrough;
  final bool? superscript;
  final bool? subscript;
  final String? textColorHex;
  final String? highlightColorHex;

  const _RPrStyle({
    this.fontFamily,
    this.fontSize,
    this.bold,
    this.italic,
    this.underline,
    this.strikethrough,
    this.superscript,
    this.subscript,
    this.textColorHex,
    this.highlightColorHex,
  });

  _RPrStyle merge(_RPrStyle other) {
    return _RPrStyle(
      fontFamily: other.fontFamily ?? fontFamily,
      fontSize: other.fontSize ?? fontSize,
      bold: other.bold ?? bold,
      italic: other.italic ?? italic,
      underline: other.underline ?? underline,
      strikethrough: other.strikethrough ?? strikethrough,
      superscript: other.superscript ?? superscript,
      subscript: other.subscript ?? subscript,
      textColorHex: other.textColorHex ?? textColorHex,
      highlightColorHex: other.highlightColorHex ?? highlightColorHex,
    );
  }
}

class _PPrStyle {
  final DocxAlignment? alignment;
  final String? numId;
  final int? numIlvl;
  final double? indentLeftPt;
  final double? firstLineIndentPt;
  final double? indentRightPt;
  final double? spaceBeforePt;
  final double? spaceAfterPt;
  final double? lineSpacing;
  final int? outlineLvl;
  final String? backgroundColorHex;
  final String? bottomBorderColorHex;
  final bool pageBreakBefore;
  final _RPrStyle rPr;

  const _PPrStyle({
    this.alignment,
    this.numId,
    this.numIlvl,
    this.indentLeftPt,
    this.firstLineIndentPt,
    this.indentRightPt,
    this.spaceBeforePt,
    this.spaceAfterPt,
    this.lineSpacing,
    this.outlineLvl,
    this.backgroundColorHex,
    this.bottomBorderColorHex,
    this.pageBreakBefore = false,
    this.rPr = const _RPrStyle(),
  });

  _PPrStyle merge(_PPrStyle other) {
    return _PPrStyle(
      alignment: other.alignment ?? alignment,
      numId: other.numId ?? numId,
      numIlvl: other.numIlvl ?? numIlvl,
      indentLeftPt: other.indentLeftPt ?? indentLeftPt,
      firstLineIndentPt: other.firstLineIndentPt ?? firstLineIndentPt,
      indentRightPt: other.indentRightPt ?? indentRightPt,
      spaceBeforePt: other.spaceBeforePt ?? spaceBeforePt,
      spaceAfterPt: other.spaceAfterPt ?? spaceAfterPt,
      lineSpacing: other.lineSpacing ?? lineSpacing,
      outlineLvl: other.outlineLvl ?? outlineLvl,
      backgroundColorHex: other.backgroundColorHex ?? backgroundColorHex,
      bottomBorderColorHex: other.bottomBorderColorHex ?? bottomBorderColorHex,
      pageBreakBefore: other.pageBreakBefore || pageBreakBefore,
      rPr: rPr.merge(other.rPr),
    );
  }
}

class _TableStyleInfo {
  final bool hasExplicitBorders;
  final bool showBorders;
  final String? borderColorHex;
  final double? borderWidthPt;
  final _RPrStyle? rPr;
  final String? headerFillHex;
  final _RPrStyle? headerRPr;

  const _TableStyleInfo({
    this.hasExplicitBorders = false,
    this.showBorders = true,
    this.borderColorHex,
    this.borderWidthPt,
    this.rPr,
    this.headerFillHex,
    this.headerRPr,
  });
}

class _StyleEntry {
  final String styleId;
  final String type;
  final String? name;
  final String? basedOn;
  final _PPrStyle pPr;
  final _RPrStyle rPr;
  final _TableStyleInfo? tableInfo;

  const _StyleEntry({
    required this.styleId,
    required this.type,
    this.name,
    this.basedOn,
    this.pPr = const _PPrStyle(),
    this.rPr = const _RPrStyle(),
    this.tableInfo,
  });
}

class _ResolvedParagraphStyle {
  final _PPrStyle pPr;
  final _RPrStyle rPr;
  final String? name;
  final bool hasExplicitStyle;

  const _ResolvedParagraphStyle({
    required this.pPr,
    required this.rPr,
    this.name,
    required this.hasExplicitStyle,
  });
}

class _StylesCatalog {
  final _StyleEntry docDefaults;
  final Map<String, _StyleEntry> stylesById;
  final String? defaultParagraphStyleId;

  const _StylesCatalog({
    required this.docDefaults,
    required this.stylesById,
    this.defaultParagraphStyleId,
  });

  factory _StylesCatalog.empty() => _StylesCatalog(
    docDefaults: const _StyleEntry(
      styleId: '__docDefaults__',
      type: 'defaults',
    ),
    stylesById: const {},
  );

  _ResolvedParagraphStyle resolveParagraphStyle(String? styleId) {
    final targetId = (styleId != null && styleId.isNotEmpty)
        ? styleId
        : defaultParagraphStyleId;
    if (targetId == null || !stylesById.containsKey(targetId)) {
      return _ResolvedParagraphStyle(
        pPr: docDefaults.pPr,
        rPr: const _RPrStyle(),
        hasExplicitStyle: false,
      );
    }

    final chain = <_StyleEntry>[];
    final visited = <String>{};
    String? curId = targetId;
    while (curId != null && !visited.contains(curId)) {
      visited.add(curId);
      final entry = stylesById[curId];
      if (entry == null) break;
      chain.add(entry);
      curId = entry.basedOn;
    }

    _PPrStyle pPr = docDefaults.pPr;
    _RPrStyle rPr = const _RPrStyle();
    for (final entry in chain.reversed) {
      pPr = pPr.merge(entry.pPr);
      rPr = rPr.merge(entry.rPr);
    }

    return _ResolvedParagraphStyle(
      pPr: pPr,
      rPr: rPr,
      name: stylesById[targetId]?.name,
      hasExplicitStyle: true,
    );
  }

  _RPrStyle resolveCharacterStyle(String styleId) {
    final chain = <_StyleEntry>[];
    final visited = <String>{};
    String? curId = styleId;
    while (curId != null && !visited.contains(curId)) {
      visited.add(curId);
      final entry = stylesById[curId];
      if (entry == null) break;
      chain.add(entry);
      curId = entry.basedOn;
    }
    _RPrStyle rPr = const _RPrStyle();
    for (final entry in chain.reversed) {
      rPr = rPr.merge(entry.rPr);
    }
    return rPr;
  }

  _TableStyleInfo resolveTableStyle(String? tblStyleId) {
    if (tblStyleId == null || !stylesById.containsKey(tblStyleId)) {
      return const _TableStyleInfo();
    }
    return stylesById[tblStyleId]?.tableInfo ?? const _TableStyleInfo();
  }
}

class _NumberingLevel {
  final String numFmt;
  final String? lvlText;
  final int start;
  final double? indentLeftPt;
  final double? firstLineIndentPt;

  const _NumberingLevel({
    required this.numFmt,
    this.lvlText,
    this.start = 1,
    this.indentLeftPt,
    this.firstLineIndentPt,
  });
}

class _NumberingBinding {
  final String abstractNumId;
  final Map<int, int> startOverrides;

  const _NumberingBinding({
    required this.abstractNumId,
    this.startOverrides = const {},
  });
}

class _NumberingCatalog {
  final Map<String, Map<int, _NumberingLevel>> abstractLevels;
  final Map<String, _NumberingBinding> numBindings;

  const _NumberingCatalog({
    required this.abstractLevels,
    required this.numBindings,
  });

  factory _NumberingCatalog.empty() =>
      const _NumberingCatalog(abstractLevels: {}, numBindings: {});

  _NumberingLevel? resolveLevel(String numId, int ilvl) {
    final binding = numBindings[numId];
    if (binding == null) return null;
    final levels = abstractLevels[binding.abstractNumId];
    if (levels == null) return null;
    final lvlSpec = levels[ilvl] ?? levels[0];
    if (lvlSpec == null) return null;
    final startOverride = binding.startOverrides[ilvl];
    if (startOverride != null) {
      return _NumberingLevel(
        numFmt: lvlSpec.numFmt,
        lvlText: lvlSpec.lvlText,
        start: startOverride,
        indentLeftPt: lvlSpec.indentLeftPt,
        firstLineIndentPt: lvlSpec.firstLineIndentPt,
      );
    }
    return lvlSpec;
  }
}
