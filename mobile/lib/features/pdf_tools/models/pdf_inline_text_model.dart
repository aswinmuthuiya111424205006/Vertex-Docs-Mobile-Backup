import 'dart:math' as math;
import 'dart:ui';

import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

/// Content classification for a PDF page before enabling inline editing.
enum PdfPageContentType { textBased, scannedOrImage, mixed }

/// Represents a word or contiguous styled text run within a PDF line.
class PdfTextRun {
  final String runId;
  final String text;
  final Rect bounds;
  final String fontName;
  final double fontSize;
  final bool isBold;
  final bool isItalic;
  final bool isUnderline;
  final int startOffsetInLine;
  final int endOffsetInLine;
  final List<Rect> glyphBounds;

  const PdfTextRun({
    required this.runId,
    required this.text,
    required this.bounds,
    required this.fontName,
    required this.fontSize,
    this.isBold = false,
    this.isItalic = false,
    this.isUnderline = false,
    required this.startOffsetInLine,
    required this.endOffsetInLine,
    this.glyphBounds = const [],
  });
}

/// Represents a single extracted PDF line with word runs and character offsets.
class PdfTextLineModel {
  final String lineId;
  final int pageNumber;
  final String text;
  final Rect bounds;
  final String fontName;
  final double fontSize;
  final bool isBold;
  final bool isItalic;
  final bool isUnderline;
  final List<PdfTextRun> runs;

  const PdfTextLineModel({
    required this.lineId,
    required this.pageNumber,
    required this.text,
    required this.bounds,
    required this.fontName,
    required this.fontSize,
    this.isBold = false,
    this.isItalic = false,
    this.isUnderline = false,
    this.runs = const [],
  });
}

/// Represents a logical editable paragraph or cell block on a PDF page.
class PdfTextBlockModel {
  final String blockId;
  final int documentId;
  final int pageNumber;
  final Rect bounds;
  final List<PdfTextLineModel> lines;
  final String text;
  final double fontSize;
  final String fontFamily;
  final bool isBold;
  final bool isItalic;
  final bool isUnderline;
  final TextAlign textAlign;
  final double lineSpacing;
  final bool isScannedOcr;

  const PdfTextBlockModel({
    required this.blockId,
    required this.documentId,
    required this.pageNumber,
    required this.bounds,
    required this.lines,
    required this.text,
    required this.fontSize,
    required this.fontFamily,
    this.isBold = false,
    this.isItalic = false,
    this.isUnderline = false,
    this.textAlign = TextAlign.left,
    this.lineSpacing = 1.2,
    this.isScannedOcr = false,
  });

  /// Maps a tap point in PDF page coordinates to the nearest character offset
  /// within [text].
  int characterOffsetAtPdfPoint(Offset pdfPoint) {
    if (text.isEmpty || lines.isEmpty) return 0;

    // 1. Find the closest line vertically.
    int bestLineIdx = 0;
    double bestDistY = double.infinity;
    for (int i = 0; i < lines.length; i++) {
      final lineRect = lines[i].bounds;
      final distY = pdfPoint.dy < lineRect.top
          ? lineRect.top - pdfPoint.dy
          : pdfPoint.dy > lineRect.bottom
          ? pdfPoint.dy - lineRect.bottom
          : 0.0;
      if (distY < bestDistY) {
        bestDistY = distY;
        bestLineIdx = i;
      }
    }

    // Compute starting offset of bestLineIdx within block text.
    int lineStartOffset = 0;
    for (int i = 0; i < bestLineIdx; i++) {
      lineStartOffset += lines[i].text.length + 1; // +1 for '\n'
    }

    final targetLine = lines[bestLineIdx];
    final lineOffset = _characterOffsetInLine(targetLine, pdfPoint.dx);
    return (lineStartOffset + lineOffset).clamp(0, text.length);
  }

  static int _characterOffsetInLine(PdfTextLineModel line, double pdfX) {
    if (line.text.isEmpty) return 0;
    if (pdfX <= line.bounds.left) return 0;
    if (pdfX >= line.bounds.right) return line.text.length;

    // Prefer exact glyph bounds when available from Syncfusion TextWord.glyphs.
    for (final run in line.runs) {
      if (pdfX >= run.bounds.left - 2 && pdfX <= run.bounds.right + 2) {
        if (run.glyphBounds.isNotEmpty &&
            run.glyphBounds.length == run.text.length) {
          for (int g = 0; g < run.glyphBounds.length; g++) {
            final gb = run.glyphBounds[g];
            final midX = gb.left + gb.width / 2;
            if (pdfX <= midX) {
              return (run.startOffsetInLine + g).clamp(0, line.text.length);
            }
          }
          return run.endOffsetInLine.clamp(0, line.text.length);
        }
        final runWidth = run.bounds.width > 0 ? run.bounds.width : 1.0;
        final ratio = ((pdfX - run.bounds.left) / runWidth).clamp(0.0, 1.0);
        final charInRun = (ratio * run.text.length).round();
        return (run.startOffsetInLine + charInRun).clamp(0, line.text.length);
      }
    }

    final lineWidth = line.bounds.width > 0 ? line.bounds.width : 1.0;
    final ratio = ((pdfX - line.bounds.left) / lineWidth).clamp(0.0, 1.0);
    return (ratio * line.text.length).round().clamp(0, line.text.length);
  }
}

/// Builds logical [PdfTextBlockModel]s and hit-tests taps in PDF coordinates.
class PdfInlineTextBuilder {
  /// Groups extracted [sf.TextLine]s on [pageNumber] into paragraph/cell blocks.
  /// Lines in separate columns or table cells are kept distinct by checking
  /// horizontal overlap and vertical proximity.
  static List<PdfTextBlockModel> buildBlocks({
    required int documentId,
    required int pageNumber,
    required List<sf.TextLine> rawLines,
    bool isScannedOcr = false,
  }) {
    final nonEmpty = rawLines
        .where((l) => l.text.trim().isNotEmpty && !l.bounds.isEmpty)
        .toList();
    if (nonEmpty.isEmpty) return const [];

    // Sort top-to-bottom, then left-to-right.
    nonEmpty.sort((a, b) {
      final dy = a.bounds.top.compareTo(b.bounds.top);
      if (dy.abs() > 0 && (a.bounds.top - b.bounds.top).abs() > 3.0) {
        return dy;
      }
      return a.bounds.left.compareTo(b.bounds.left);
    });

    final lineModels = <PdfTextLineModel>[];
    for (int i = 0; i < nonEmpty.length; i++) {
      final raw = nonEmpty[i];
      final words = raw.wordCollection
          .where((w) => w.text.trim().isNotEmpty && !w.bounds.isEmpty)
          .toList();

      // Split horizontally separated table cells / columns on the same baseline.
      if (words.length >= 2) {
        final segments = <List<sf.TextWord>>[
          <sf.TextWord>[words.first],
        ];
        for (int w = 1; w < words.length; w++) {
          final prevWord = segments.last.last;
          final nextWord = words[w];
          final gap = nextWord.bounds.left - prevWord.bounds.right;
          if (gap > 36.0) {
            segments.add(<sf.TextWord>[nextWord]);
          } else {
            segments.last.add(nextWord);
          }
        }
        if (segments.length > 1) {
          for (int s = 0; s < segments.length; s++) {
            final segWords = segments[s];
            final segText = segWords.map((w) => w.text).join(' ').trim();
            Rect segBounds = segWords.first.bounds;
            for (int sw = 1; sw < segWords.length; sw++) {
              segBounds = segBounds.expandToInclude(segWords[sw].bounds);
            }
            lineModels.add(
              PdfTextLineModel(
                lineId: 'doc_${documentId}_p_${pageNumber}_l_${i}_s_$s',
                pageNumber: pageNumber,
                text: segText,
                bounds: segBounds,
                fontName: raw.fontName,
                fontSize: raw.fontSize > 0 ? raw.fontSize : 12.0,
                isBold: raw.fontStyle.contains(sf.PdfFontStyle.bold),
                isItalic: raw.fontStyle.contains(sf.PdfFontStyle.italic),
                isUnderline: raw.fontStyle.contains(sf.PdfFontStyle.underline),
                runs: _buildRunsFromWords(
                  documentId: documentId,
                  pageNumber: pageNumber,
                  lineIndex: i,
                  words: segWords,
                  lineText: segText,
                  fallbackFontSize: raw.fontSize,
                ),
              ),
            );
          }
          continue;
        }
      }

      final trimmed = raw.text.trimRight();
      final runs = _buildRuns(
        documentId: documentId,
        pageNumber: pageNumber,
        lineIndex: i,
        rawLine: raw,
        lineText: trimmed,
      );
      lineModels.add(
        PdfTextLineModel(
          lineId: 'doc_${documentId}_p_${pageNumber}_l_$i',
          pageNumber: pageNumber,
          text: trimmed,
          bounds: raw.bounds,
          fontName: raw.fontName,
          fontSize: raw.fontSize > 0 ? raw.fontSize : 12.0,
          isBold: raw.fontStyle.contains(sf.PdfFontStyle.bold),
          isItalic: raw.fontStyle.contains(sf.PdfFontStyle.italic),
          isUnderline: raw.fontStyle.contains(sf.PdfFontStyle.underline),
          runs: runs,
        ),
      );
    }

    final blocks = <PdfTextBlockModel>[];
    var currentGroup = <PdfTextLineModel>[lineModels.first];

    for (int i = 1; i < lineModels.length; i++) {
      final prev = currentGroup.last;
      final next = lineModels[i];

      if (_shouldMergeIntoSameBlock(prev, next)) {
        currentGroup.add(next);
      } else {
        blocks.add(
          _finalizeBlock(
            documentId: documentId,
            pageNumber: pageNumber,
            blockIndex: blocks.length,
            lines: currentGroup,
            isScannedOcr: isScannedOcr,
          ),
        );
        currentGroup = [next];
      }
    }

    blocks.add(
      _finalizeBlock(
        documentId: documentId,
        pageNumber: pageNumber,
        blockIndex: blocks.length,
        lines: currentGroup,
        isScannedOcr: isScannedOcr,
      ),
    );

    return blocks;
  }

  /// Hit-tests a tap point in PDF page coordinates against [blocks].
  static PdfTextBlockModel? hitTestBlock(
    List<PdfTextBlockModel> blocks,
    Offset pdfPoint, {
    double tolerance = 6.0,
  }) {
    for (final block in blocks) {
      if (block.bounds.inflate(tolerance).contains(pdfPoint)) {
        return block;
      }
    }
    return null;
  }

  static bool _shouldMergeIntoSameBlock(
    PdfTextLineModel prev,
    PdfTextLineModel next,
  ) {
    // Keep distinct columns / table cells separate if they sit on roughly the
    // same baseline or have a large horizontal offset mismatch.
    final sameRow =
        (next.bounds.top - prev.bounds.top).abs() <
        math.max(prev.bounds.height, next.bounds.height) * 0.45;
    if (sameRow) return false;

    // Never merge headings/bold/italic lines with plain body text or different font families.
    if (prev.isBold != next.isBold || prev.isItalic != next.isItalic) {
      return false;
    }
    if (mapPdfFontFamily(prev.fontName) != mapPdfFontFamily(next.fontName)) {
      return false;
    }

    final fontSizeDiff = (prev.fontSize - next.fontSize).abs();
    if (fontSizeDiff > 1.5) return false;

    // Keep distinct bullet/numbered list items separate.
    final nextTrimmed = next.text.trimLeft();
    if (RegExp(r'^([•\-\*]|\d+[\.\)])\s+').hasMatch(nextTrimmed)) {
      return false;
    }

    final verticalGap = next.bounds.top - prev.bounds.bottom;
    final maxAllowedGap = math.max(prev.fontSize, prev.bounds.height) * 0.65;
    if (verticalGap < -2.0 || verticalGap > maxAllowedGap) return false;

    final leftDiff = (next.bounds.left - prev.bounds.left).abs();
    final horizontalOverlap =
        math.min(prev.bounds.right, next.bounds.right) -
        math.max(prev.bounds.left, next.bounds.left);
    if (leftDiff > 24.0 && horizontalOverlap <= 0) return false;

    return true;
  }

  static List<PdfTextRun> _buildRuns({
    required int documentId,
    required int pageNumber,
    required int lineIndex,
    required sf.TextLine rawLine,
    required String lineText,
  }) {
    return _buildRunsFromWords(
      documentId: documentId,
      pageNumber: pageNumber,
      lineIndex: lineIndex,
      words: rawLine.wordCollection,
      lineText: lineText,
      fallbackFontSize: rawLine.fontSize,
    );
  }

  static List<PdfTextRun> _buildRunsFromWords({
    required int documentId,
    required int pageNumber,
    required int lineIndex,
    required List<sf.TextWord> words,
    required String lineText,
    required double fallbackFontSize,
  }) {
    if (words.isEmpty) return const [];
    final runs = <PdfTextRun>[];
    int searchFrom = 0;

    for (int w = 0; w < words.length; w++) {
      final word = words[w];
      final wText = word.text;
      if (wText.isEmpty) continue;
      final foundAt = lineText.indexOf(wText, searchFrom);
      final start = foundAt >= 0
          ? foundAt
          : searchFrom.clamp(0, lineText.length);
      final end = (start + wText.length).clamp(0, lineText.length);
      searchFrom = end;

      runs.add(
        PdfTextRun(
          runId: 'doc_${documentId}_p_${pageNumber}_l_${lineIndex}_w_$w',
          text: wText,
          bounds: word.bounds,
          fontName: word.fontName,
          fontSize: word.fontSize > 0 ? word.fontSize : fallbackFontSize,
          isBold: word.fontStyle.contains(sf.PdfFontStyle.bold),
          isItalic: word.fontStyle.contains(sf.PdfFontStyle.italic),
          isUnderline: word.fontStyle.contains(sf.PdfFontStyle.underline),
          startOffsetInLine: start,
          endOffsetInLine: end,
          glyphBounds: word.glyphs.map((g) => g.bounds).toList(),
        ),
      );
    }

    return runs;
  }

  static PdfTextBlockModel _finalizeBlock({
    required int documentId,
    required int pageNumber,
    required int blockIndex,
    required List<PdfTextLineModel> lines,
    required bool isScannedOcr,
  }) {
    Rect union = lines.first.bounds;
    for (int i = 1; i < lines.length; i++) {
      union = union.expandToInclude(lines[i].bounds);
    }

    final first = lines.first;
    final mappedFamily = mapPdfFontFamily(first.fontName);

    return PdfTextBlockModel(
      blockId: 'doc_${documentId}_p_${pageNumber}_b_$blockIndex',
      documentId: documentId,
      pageNumber: pageNumber,
      bounds: union,
      lines: List.unmodifiable(lines),
      text: lines.map((l) => l.text).join('\n'),
      fontSize: first.fontSize.clamp(6.0, 72.0),
      fontFamily: mappedFamily,
      isBold: first.isBold,
      isItalic: first.isItalic,
      isUnderline: first.isUnderline,
      isScannedOcr: isScannedOcr,
    );
  }

  /// Maps a PDF internal font name to one of the editor's supported standard
  /// vector font families.
  static String mapPdfFontFamily(String pdfFontName) {
    final lower = pdfFontName.toLowerCase();
    if (lower.contains('times') ||
        lower.contains('serif') ||
        lower.contains('georgia') ||
        lower.contains('garamond') ||
        lower.contains('cambria')) {
      return 'Times Roman';
    }
    if (lower.contains('courier') ||
        lower.contains('mono') ||
        lower.contains('consolas')) {
      return 'Courier';
    }
    return 'Helvetica';
  }
}
