import 'dart:typed_data';
import 'dart:ui' show Color, TextAlign;

/// Mode in which the Word Document Editor opens and operates.
enum WordEditorMode { reading, editing }

/// Supported physical page sizes in points (1 pt = 1/72 inch).
enum DocxPageSize { a4, letter, legal, a3 }

extension DocxPageSizeX on DocxPageSize {
  String get label {
    switch (this) {
      case DocxPageSize.a4:
        return 'A4';
      case DocxPageSize.letter:
        return 'Letter';
      case DocxPageSize.legal:
        return 'Legal';
      case DocxPageSize.a3:
        return 'A3';
    }
  }

  double get widthPt {
    switch (this) {
      case DocxPageSize.a4:
        return 595.28;
      case DocxPageSize.letter:
        return 612.0;
      case DocxPageSize.legal:
        return 612.0;
      case DocxPageSize.a3:
        return 841.89;
    }
  }

  double get heightPt {
    switch (this) {
      case DocxPageSize.a4:
        return 841.89;
      case DocxPageSize.letter:
        return 792.0;
      case DocxPageSize.legal:
        return 1008.0;
      case DocxPageSize.a3:
        return 1190.55;
    }
  }

  int get widthTwips => (widthPt * 20).round();
  int get heightTwips => (heightPt * 20).round();

  static DocxPageSize fromTwips(int widthTwips, int heightTwips) {
    final w = widthTwips > heightTwips ? heightTwips : widthTwips;
    final h = widthTwips > heightTwips ? widthTwips : heightTwips;
    if ((w - 16838).abs() < 300 || (h - 23811).abs() < 300) {
      return DocxPageSize.a3;
    }
    if ((w - 12240).abs() < 300 && (h - 20160).abs() < 300) {
      return DocxPageSize.legal;
    }
    if ((w - 12240).abs() < 300 && (h - 15840).abs() < 300) {
      return DocxPageSize.letter;
    }
    return DocxPageSize.a4;
  }
}

enum DocxOrientation { portrait, landscape }

enum DocxBorderStyle { none, single, doubleLine, thick }

extension DocxBorderStyleX on DocxBorderStyle {
  String get label {
    switch (this) {
      case DocxBorderStyle.none:
        return 'None';
      case DocxBorderStyle.single:
        return 'Single';
      case DocxBorderStyle.doubleLine:
        return 'Double';
      case DocxBorderStyle.thick:
        return 'Thick';
    }
  }

  String get ooxmlVal {
    switch (this) {
      case DocxBorderStyle.none:
        return 'none';
      case DocxBorderStyle.single:
        return 'single';
      case DocxBorderStyle.doubleLine:
        return 'double';
      case DocxBorderStyle.thick:
        return 'thick';
    }
  }

  static DocxBorderStyle fromOoxml(String? val) {
    switch (val) {
      case 'single':
        return DocxBorderStyle.single;
      case 'double':
        return DocxBorderStyle.doubleLine;
      case 'thick':
        return DocxBorderStyle.thick;
      default:
        return DocxBorderStyle.none;
    }
  }
}

enum DocxMarginPreset { normal, narrow, moderate, wide }

extension DocxMarginPresetX on DocxMarginPreset {
  String get label {
    switch (this) {
      case DocxMarginPreset.normal:
        return 'Normal (1")';
      case DocxMarginPreset.narrow:
        return 'Narrow (0.5")';
      case DocxMarginPreset.moderate:
        return 'Moderate';
      case DocxMarginPreset.wide:
        return 'Wide';
    }
  }
}

class DocxPageSettings {
  final DocxPageSize pageSize;
  final DocxOrientation orientation;
  final double marginTopPt;
  final double marginBottomPt;
  final double marginLeftPt;
  final double marginRightPt;
  final DocxBorderStyle pageBorderStyle;
  final String pageBorderColorHex;

  const DocxPageSettings({
    this.pageSize = DocxPageSize.a4,
    this.orientation = DocxOrientation.portrait,
    this.marginTopPt = 72.0,
    this.marginBottomPt = 72.0,
    this.marginLeftPt = 72.0,
    this.marginRightPt = 72.0,
    this.pageBorderStyle = DocxBorderStyle.none,
    this.pageBorderColorHex = '1B5E20',
  });

  double get effectiveWidthPt => orientation == DocxOrientation.portrait
      ? pageSize.widthPt
      : pageSize.heightPt;

  double get effectiveHeightPt => orientation == DocxOrientation.portrait
      ? pageSize.heightPt
      : pageSize.widthPt;

  double get contentWidthPt =>
      (effectiveWidthPt - marginLeftPt - marginRightPt).clamp(120.0, 2000.0);

  double get contentHeightPt =>
      (effectiveHeightPt - marginTopPt - marginBottomPt).clamp(120.0, 2000.0);

  DocxPageSettings copyWith({
    DocxPageSize? pageSize,
    DocxOrientation? orientation,
    double? marginTopPt,
    double? marginBottomPt,
    double? marginLeftPt,
    double? marginRightPt,
    DocxBorderStyle? pageBorderStyle,
    String? pageBorderColorHex,
  }) {
    return DocxPageSettings(
      pageSize: pageSize ?? this.pageSize,
      orientation: orientation ?? this.orientation,
      marginTopPt: marginTopPt ?? this.marginTopPt,
      marginBottomPt: marginBottomPt ?? this.marginBottomPt,
      marginLeftPt: marginLeftPt ?? this.marginLeftPt,
      marginRightPt: marginRightPt ?? this.marginRightPt,
      pageBorderStyle: pageBorderStyle ?? this.pageBorderStyle,
      pageBorderColorHex: pageBorderColorHex ?? this.pageBorderColorHex,
    );
  }

  DocxPageSettings withMarginPreset(DocxMarginPreset preset) {
    switch (preset) {
      case DocxMarginPreset.normal:
        return copyWith(
          marginTopPt: 72,
          marginBottomPt: 72,
          marginLeftPt: 72,
          marginRightPt: 72,
        );
      case DocxMarginPreset.narrow:
        return copyWith(
          marginTopPt: 36,
          marginBottomPt: 36,
          marginLeftPt: 36,
          marginRightPt: 36,
        );
      case DocxMarginPreset.moderate:
        return copyWith(
          marginTopPt: 72,
          marginBottomPt: 72,
          marginLeftPt: 54,
          marginRightPt: 54,
        );
      case DocxMarginPreset.wide:
        return copyWith(
          marginTopPt: 72,
          marginBottomPt: 72,
          marginLeftPt: 108,
          marginRightPt: 108,
        );
    }
  }
}

enum DocxAlignment { left, center, right, justify }

extension DocxAlignmentX on DocxAlignment {
  TextAlign toFlutter() {
    switch (this) {
      case DocxAlignment.left:
        return TextAlign.left;
      case DocxAlignment.center:
        return TextAlign.center;
      case DocxAlignment.right:
        return TextAlign.right;
      case DocxAlignment.justify:
        return TextAlign.justify;
    }
  }

  String get ooxmlVal {
    switch (this) {
      case DocxAlignment.left:
        return 'left';
      case DocxAlignment.center:
        return 'center';
      case DocxAlignment.right:
        return 'right';
      case DocxAlignment.justify:
        return 'both';
    }
  }

  static DocxAlignment fromFlutter(TextAlign align) {
    switch (align) {
      case TextAlign.center:
        return DocxAlignment.center;
      case TextAlign.right:
      case TextAlign.end:
        return DocxAlignment.right;
      case TextAlign.justify:
        return DocxAlignment.justify;
      default:
        return DocxAlignment.left;
    }
  }

  static DocxAlignment fromOoxml(String? val) {
    switch (val) {
      case 'center':
        return DocxAlignment.center;
      case 'right':
      case 'end':
        return DocxAlignment.right;
      case 'both':
      case 'distribute':
        return DocxAlignment.justify;
      default:
        return DocxAlignment.left;
    }
  }
}

enum DocxListType { none, bullet, numbered }

/// Inline styled text run within a paragraph.
class DocxRun {
  final String text;
  final String? fontFamily;
  final double? fontSize;
  final bool bold;
  final bool italic;
  final bool underline;
  final bool strikethrough;
  final bool superscript;
  final bool subscript;
  final String? textColorHex;
  final String? highlightColorHex;
  final String? hyperlinkUrl;

  const DocxRun({
    required this.text,
    this.fontFamily,
    this.fontSize,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strikethrough = false,
    this.superscript = false,
    this.subscript = false,
    this.textColorHex,
    this.highlightColorHex,
    this.hyperlinkUrl,
  });

  DocxRun copyWith({
    String? text,
    String? fontFamily,
    bool clearFontFamily = false,
    double? fontSize,
    bool clearFontSize = false,
    bool? bold,
    bool? italic,
    bool? underline,
    bool? strikethrough,
    bool? superscript,
    bool? subscript,
    String? textColorHex,
    bool clearTextColor = false,
    String? highlightColorHex,
    bool clearHighlightColor = false,
    String? hyperlinkUrl,
    bool clearHyperlink = false,
  }) {
    return DocxRun(
      text: text ?? this.text,
      fontFamily: clearFontFamily ? null : (fontFamily ?? this.fontFamily),
      fontSize: clearFontSize ? null : (fontSize ?? this.fontSize),
      bold: bold ?? this.bold,
      italic: italic ?? this.italic,
      underline: underline ?? this.underline,
      strikethrough: strikethrough ?? this.strikethrough,
      superscript: superscript ?? this.superscript,
      subscript: subscript ?? this.subscript,
      textColorHex: clearTextColor ? null : (textColorHex ?? this.textColorHex),
      highlightColorHex: clearHighlightColor
          ? null
          : (highlightColorHex ?? this.highlightColorHex),
      hyperlinkUrl: clearHyperlink ? null : (hyperlinkUrl ?? this.hyperlinkUrl),
    );
  }

  bool hasSameStyle(DocxRun other) {
    return fontFamily == other.fontFamily &&
        fontSize == other.fontSize &&
        bold == other.bold &&
        italic == other.italic &&
        underline == other.underline &&
        strikethrough == other.strikethrough &&
        superscript == other.superscript &&
        subscript == other.subscript &&
        textColorHex == other.textColorHex &&
        highlightColorHex == other.highlightColorHex &&
        hyperlinkUrl == other.hyperlinkUrl;
  }

  static Color? parseHexColor(String? hex) {
    if (hex == null || hex.isEmpty || hex.toLowerCase() == 'auto') return null;
    final clean = hex.replaceAll('#', '').trim();
    if (clean.length == 6) {
      final value = int.tryParse('FF$clean', radix: 16);
      return value != null ? Color(value) : null;
    }
    if (clean.length == 8) {
      final value = int.tryParse(clean, radix: 16);
      return value != null ? Color(value) : null;
    }
    return null;
  }

  static String colorToHex(Color color) {
    final rgb = color.toARGB32() & 0x00FFFFFF;
    return rgb.toRadixString(16).padLeft(6, '0').toUpperCase();
  }
}

sealed class DocxBlock {
  final String id;
  const DocxBlock({required this.id});

  DocxBlock clone();
}

class DocxParagraphBlock extends DocxBlock {
  final List<DocxRun> runs;
  final int headingLevel; // 0 = normal, 1..6 = Heading
  final DocxAlignment alignment;
  final DocxListType listType;
  final int indentLevel; // 0..6
  final double lineSpacing;
  final double spaceBeforePt;
  final double spaceAfterPt;
  final String? rawPPrXml;
  final String? styleId;
  final String? numId;
  final String? listMarker;
  final String? listFormat;
  final int listStart;
  final double? indentLeftPt;
  final double? firstLineIndentPt;
  final double? indentRightPt;
  final String? backgroundColorHex;
  final String? bottomBorderColorHex;
  final bool pageBreakBefore;
  final bool hasResolvedHeadingStyle;

  const DocxParagraphBlock({
    required super.id,
    required this.runs,
    this.headingLevel = 0,
    this.alignment = DocxAlignment.left,
    this.listType = DocxListType.none,
    this.indentLevel = 0,
    this.lineSpacing = 1.15,
    this.spaceBeforePt = 0.0,
    this.spaceAfterPt = 6.0,
    this.rawPPrXml,
    this.styleId,
    this.numId,
    this.listMarker,
    this.listFormat,
    this.listStart = 1,
    this.indentLeftPt,
    this.firstLineIndentPt,
    this.indentRightPt,
    this.backgroundColorHex,
    this.bottomBorderColorHex,
    this.pageBreakBefore = false,
    this.hasResolvedHeadingStyle = false,
  });

  String get plainText => runs.map((r) => r.text).join();

  DocxParagraphBlock copyWith({
    String? id,
    List<DocxRun>? runs,
    int? headingLevel,
    DocxAlignment? alignment,
    DocxListType? listType,
    int? indentLevel,
    double? lineSpacing,
    double? spaceBeforePt,
    double? spaceAfterPt,
    String? rawPPrXml,
    String? styleId,
    String? numId,
    String? listMarker,
    String? listFormat,
    int? listStart,
    double? indentLeftPt,
    double? firstLineIndentPt,
    double? indentRightPt,
    String? backgroundColorHex,
    String? bottomBorderColorHex,
    bool? pageBreakBefore,
    bool? hasResolvedHeadingStyle,
  }) {
    return DocxParagraphBlock(
      id: id ?? this.id,
      runs: runs ?? List<DocxRun>.from(this.runs),
      headingLevel: headingLevel ?? this.headingLevel,
      alignment: alignment ?? this.alignment,
      listType: listType ?? this.listType,
      indentLevel: indentLevel ?? this.indentLevel,
      lineSpacing: lineSpacing ?? this.lineSpacing,
      spaceBeforePt: spaceBeforePt ?? this.spaceBeforePt,
      spaceAfterPt: spaceAfterPt ?? this.spaceAfterPt,
      rawPPrXml: rawPPrXml ?? this.rawPPrXml,
      styleId: styleId ?? this.styleId,
      numId: numId ?? this.numId,
      listMarker: listMarker ?? this.listMarker,
      listFormat: listFormat ?? this.listFormat,
      listStart: listStart ?? this.listStart,
      indentLeftPt: indentLeftPt ?? this.indentLeftPt,
      firstLineIndentPt: firstLineIndentPt ?? this.firstLineIndentPt,
      indentRightPt: indentRightPt ?? this.indentRightPt,
      backgroundColorHex: backgroundColorHex ?? this.backgroundColorHex,
      bottomBorderColorHex: bottomBorderColorHex ?? this.bottomBorderColorHex,
      pageBreakBefore: pageBreakBefore ?? this.pageBreakBefore,
      hasResolvedHeadingStyle:
          hasResolvedHeadingStyle ?? this.hasResolvedHeadingStyle,
    );
  }

  @override
  DocxParagraphBlock clone() => DocxParagraphBlock(
    id: id,
    runs: List<DocxRun>.from(runs),
    headingLevel: headingLevel,
    alignment: alignment,
    listType: listType,
    indentLevel: indentLevel,
    lineSpacing: lineSpacing,
    spaceBeforePt: spaceBeforePt,
    spaceAfterPt: spaceAfterPt,
    rawPPrXml: rawPPrXml,
    styleId: styleId,
    numId: numId,
    listMarker: listMarker,
    listFormat: listFormat,
    listStart: listStart,
    indentLeftPt: indentLeftPt,
    firstLineIndentPt: firstLineIndentPt,
    indentRightPt: indentRightPt,
    backgroundColorHex: backgroundColorHex,
    bottomBorderColorHex: bottomBorderColorHex,
    pageBreakBefore: pageBreakBefore,
    hasResolvedHeadingStyle: hasResolvedHeadingStyle,
  );

  /// Merges adjacent runs that share identical styling.
  static List<DocxRun> normalizeRuns(List<DocxRun> input) {
    if (input.isEmpty) return const [DocxRun(text: '')];
    final result = <DocxRun>[];
    for (final run in input) {
      if (run.text.isEmpty && input.length > 1) continue;
      if (result.isNotEmpty && result.last.hasSameStyle(run)) {
        result[result.length - 1] = result.last.copyWith(
          text: result.last.text + run.text,
        );
      } else {
        result.add(run);
      }
    }
    return result.isEmpty ? const [DocxRun(text: '')] : result;
  }
}

class DocxTableCell {
  final List<DocxParagraphBlock> paragraphs;
  final String? backgroundColorHex;
  final bool isHeader;
  final String? verticalAlign;
  final int colSpan;
  final bool? hasBorders;
  final String? borderColorHex;
  final double paddingHorizontalPt;
  final double paddingVerticalPt;

  const DocxTableCell({
    required this.paragraphs,
    this.backgroundColorHex,
    this.isHeader = false,
    this.verticalAlign,
    this.colSpan = 1,
    this.hasBorders,
    this.borderColorHex,
    this.paddingHorizontalPt = 6.0,
    this.paddingVerticalPt = 4.0,
  });

  String get plainText => paragraphs.map((p) => p.plainText).join('\n');

  DocxTableCell copyWith({
    List<DocxParagraphBlock>? paragraphs,
    String? backgroundColorHex,
    bool? isHeader,
    String? verticalAlign,
    int? colSpan,
    bool? hasBorders,
    String? borderColorHex,
    double? paddingHorizontalPt,
    double? paddingVerticalPt,
  }) {
    return DocxTableCell(
      paragraphs:
          paragraphs?.map((p) => p.clone()).toList() ??
          this.paragraphs.map((p) => p.clone()).toList(),
      backgroundColorHex: backgroundColorHex ?? this.backgroundColorHex,
      isHeader: isHeader ?? this.isHeader,
      verticalAlign: verticalAlign ?? this.verticalAlign,
      colSpan: colSpan ?? this.colSpan,
      hasBorders: hasBorders ?? this.hasBorders,
      borderColorHex: borderColorHex ?? this.borderColorHex,
      paddingHorizontalPt: paddingHorizontalPt ?? this.paddingHorizontalPt,
      paddingVerticalPt: paddingVerticalPt ?? this.paddingVerticalPt,
    );
  }

  DocxTableCell clone() => DocxTableCell(
    paragraphs: paragraphs.map((p) => p.clone()).toList(),
    backgroundColorHex: backgroundColorHex,
    isHeader: isHeader,
    verticalAlign: verticalAlign,
    colSpan: colSpan,
    hasBorders: hasBorders,
    borderColorHex: borderColorHex,
    paddingHorizontalPt: paddingHorizontalPt,
    paddingVerticalPt: paddingVerticalPt,
  );
}

class DocxTableBlock extends DocxBlock {
  final List<List<DocxTableCell>> rows;
  final String borderColorHex;
  final String? rawTblPrXml;
  final bool showBorders;
  final double borderWidthPt;
  final List<double>? columnWidthsPt;

  const DocxTableBlock({
    required super.id,
    required this.rows,
    this.borderColorHex = 'CBD5E1',
    this.rawTblPrXml,
    this.showBorders = true,
    this.borderWidthPt = 0.75,
    this.columnWidthsPt,
  });

  DocxTableBlock copyWith({
    String? id,
    List<List<DocxTableCell>>? rows,
    String? borderColorHex,
    String? rawTblPrXml,
    bool? showBorders,
    double? borderWidthPt,
    List<double>? columnWidthsPt,
  }) {
    return DocxTableBlock(
      id: id ?? this.id,
      rows:
          rows ??
          this.rows.map((r) => r.map((c) => c.clone()).toList()).toList(),
      borderColorHex: borderColorHex ?? this.borderColorHex,
      rawTblPrXml: rawTblPrXml ?? this.rawTblPrXml,
      showBorders: showBorders ?? this.showBorders,
      borderWidthPt: borderWidthPt ?? this.borderWidthPt,
      columnWidthsPt: columnWidthsPt ?? this.columnWidthsPt,
    );
  }

  @override
  DocxTableBlock clone() => DocxTableBlock(
    id: id,
    rows: rows.map((r) => r.map((c) => c.clone()).toList()).toList(),
    borderColorHex: borderColorHex,
    rawTblPrXml: rawTblPrXml,
    showBorders: showBorders,
    borderWidthPt: borderWidthPt,
    columnWidthsPt: columnWidthsPt == null
        ? null
        : List<double>.from(columnWidthsPt!),
  );
}

class DocxImageBlock extends DocxBlock {
  final Uint8List imageBytes;
  final String fileName;
  final String mimeType;
  final double widthPt;
  final double heightPt;
  final DocxAlignment alignment;
  final String? altText;

  const DocxImageBlock({
    required super.id,
    required this.imageBytes,
    required this.fileName,
    this.mimeType = 'image/png',
    this.widthPt = 280.0,
    this.heightPt = 180.0,
    this.alignment = DocxAlignment.center,
    this.altText,
  });

  DocxImageBlock copyWith({
    String? id,
    Uint8List? imageBytes,
    String? fileName,
    String? mimeType,
    double? widthPt,
    double? heightPt,
    DocxAlignment? alignment,
    String? altText,
  }) {
    return DocxImageBlock(
      id: id ?? this.id,
      imageBytes: imageBytes ?? this.imageBytes,
      fileName: fileName ?? this.fileName,
      mimeType: mimeType ?? this.mimeType,
      widthPt: widthPt ?? this.widthPt,
      heightPt: heightPt ?? this.heightPt,
      alignment: alignment ?? this.alignment,
      altText: altText ?? this.altText,
    );
  }

  @override
  DocxImageBlock clone() => DocxImageBlock(
    id: id,
    imageBytes: Uint8List.fromList(imageBytes),
    fileName: fileName,
    mimeType: mimeType,
    widthPt: widthPt,
    heightPt: heightPt,
    alignment: alignment,
    altText: altText,
  );
}

class DocxPageBreakBlock extends DocxBlock {
  const DocxPageBreakBlock({required super.id});

  @override
  DocxPageBreakBlock clone() => DocxPageBreakBlock(id: id);
}

/// Preserves unrecognized top-level OOXML body elements (shapes, content controls, etc.)
/// across import/export without losing data.
class DocxUnknownBlock extends DocxBlock {
  final String rawXml;
  final String summaryLabel;

  const DocxUnknownBlock({
    required super.id,
    required this.rawXml,
    this.summaryLabel = 'Embedded Word Element',
  });

  @override
  DocxUnknownBlock clone() =>
      DocxUnknownBlock(id: id, rawXml: rawXml, summaryLabel: summaryLabel);
}

class DocxDocument {
  final String title;
  final String author;
  final DocxPageSettings pageSettings;
  final List<DocxBlock> blocks;
  final String headerText;
  final String footerText;
  final bool showPageNumbers;
  final String defaultFontFamily;
  final double defaultFontSize;
  final String sourceFormat; // 'docx', 'doc', 'draft'
  final bool isLegacyDoc;
  final Map<String, List<int>> preservedArchiveEntries;
  final List<String> warnings;
  final DocxAlignment headerAlignment;
  final DocxAlignment footerAlignment;
  final String? headerTextColorHex;
  final String? footerTextColorHex;

  const DocxDocument({
    required this.title,
    this.author = 'JM Vertex Docs',
    this.pageSettings = const DocxPageSettings(),
    required this.blocks,
    this.headerText = '',
    this.footerText = '',
    this.showPageNumbers = false,
    this.defaultFontFamily = 'Calibri',
    this.defaultFontSize = 11.0,
    this.sourceFormat = 'docx',
    this.isLegacyDoc = false,
    this.preservedArchiveEntries = const {},
    this.warnings = const [],
    this.headerAlignment = DocxAlignment.left,
    this.footerAlignment = DocxAlignment.left,
    this.headerTextColorHex,
    this.footerTextColorHex,
  });

  factory DocxDocument.empty({
    String title = 'Untitled Document',
    String initialText = '',
  }) {
    final lines = initialText.isEmpty ? [''] : initialText.split('\n');
    int counter = 0;
    final blocks = lines
        .map(
          (line) => DocxParagraphBlock(
            id: 'p_${counter++}',
            runs: [DocxRun(text: line)],
          ),
        )
        .toList();
    return DocxDocument(title: title, blocks: blocks);
  }

  DocxDocument copyWith({
    String? title,
    String? author,
    DocxPageSettings? pageSettings,
    List<DocxBlock>? blocks,
    String? headerText,
    String? footerText,
    bool? showPageNumbers,
    String? defaultFontFamily,
    double? defaultFontSize,
    String? sourceFormat,
    bool? isLegacyDoc,
    Map<String, List<int>>? preservedArchiveEntries,
    List<String>? warnings,
    DocxAlignment? headerAlignment,
    DocxAlignment? footerAlignment,
    String? headerTextColorHex,
    String? footerTextColorHex,
  }) {
    return DocxDocument(
      title: title ?? this.title,
      author: author ?? this.author,
      pageSettings: pageSettings ?? this.pageSettings,
      blocks: blocks ?? this.blocks.map((b) => b.clone()).toList(),
      headerText: headerText ?? this.headerText,
      footerText: footerText ?? this.footerText,
      showPageNumbers: showPageNumbers ?? this.showPageNumbers,
      defaultFontFamily: defaultFontFamily ?? this.defaultFontFamily,
      defaultFontSize: defaultFontSize ?? this.defaultFontSize,
      sourceFormat: sourceFormat ?? this.sourceFormat,
      isLegacyDoc: isLegacyDoc ?? this.isLegacyDoc,
      preservedArchiveEntries:
          preservedArchiveEntries ?? this.preservedArchiveEntries,
      warnings: warnings ?? this.warnings,
      headerAlignment: headerAlignment ?? this.headerAlignment,
      footerAlignment: footerAlignment ?? this.footerAlignment,
      headerTextColorHex: headerTextColorHex ?? this.headerTextColorHex,
      footerTextColorHex: footerTextColorHex ?? this.footerTextColorHex,
    );
  }

  DocxDocument clone() => DocxDocument(
    title: title,
    author: author,
    pageSettings: pageSettings,
    blocks: blocks.map((b) => b.clone()).toList(),
    headerText: headerText,
    footerText: footerText,
    showPageNumbers: showPageNumbers,
    defaultFontFamily: defaultFontFamily,
    defaultFontSize: defaultFontSize,
    sourceFormat: sourceFormat,
    isLegacyDoc: isLegacyDoc,
    preservedArchiveEntries: preservedArchiveEntries,
    warnings: warnings,
    headerAlignment: headerAlignment,
    footerAlignment: footerAlignment,
    headerTextColorHex: headerTextColorHex,
    footerTextColorHex: footerTextColorHex,
  );

  String get plainText {
    final buf = StringBuffer();
    for (final block in blocks) {
      if (block is DocxParagraphBlock) {
        buf.writeln(block.plainText);
      } else if (block is DocxTableBlock) {
        for (final row in block.rows) {
          buf.writeln(
            row.map((c) => c.plainText.replaceAll('\n', ' ')).join(' | '),
          );
        }
      }
    }
    return buf.toString().trimRight();
  }

  int get wordCount {
    final text = plainText.trim();
    if (text.isEmpty) return 0;
    return text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
  }

  int get characterCount => plainText.length;

  int get paragraphCount => blocks.whereType<DocxParagraphBlock>().length;

  int get tableCount => blocks.whereType<DocxTableBlock>().length;

  int get imageCount => blocks.whereType<DocxImageBlock>().length;
}
