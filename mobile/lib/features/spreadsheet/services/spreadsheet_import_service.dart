import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../models/spreadsheet_models.dart';
import 'spreadsheet_calculation_service.dart';

/// Thrown when a legacy binary BIFF8 `.xls` file is opened.
class LegacyXlsUnsupportedException implements Exception {
  final String message;
  const LegacyXlsUnsupportedException([
    this.message = 'Legacy binary .xls files cannot be edited natively offline. Convert the file to .xlsx or open it in Collabora Online.',
  ]);

  @override
  String toString() => message;
}

/// Imports `.xlsx` and `.csv` workbooks into [SpreadsheetWorkbook] models.
class SpreadsheetImportService {
  static Future<SpreadsheetWorkbook> importFile(File file) async {
    final bytes = await file.readAsBytes();
    final fileName = file.path.split(RegExp(r'[\\/]')).last;
    return importBytes(bytes, fileName: fileName);
  }

  static SpreadsheetWorkbook importBytes(
    Uint8List bytes, {
    required String fileName,
  }) {
    if (bytes.isEmpty) {
      return SpreadsheetWorkbook(
        fileName: fileName,
        sourceFormat: 'xlsx',
        sheets: [SpreadsheetSheet(name: 'Sheet1', sheetId: 1)],
      );
    }

    // Detect OLE2 Compound Document (.xls) magic bytes: D0 CF 11 E0 A1 B1 1A E1
    if (bytes.length >= 8 &&
        bytes[0] == 0xD0 &&
        bytes[1] == 0xCF &&
        bytes[2] == 0x11 &&
        bytes[3] == 0xE0) {
      throw const LegacyXlsUnsupportedException();
    }

    final lower = fileName.toLowerCase();
    // ZIP signature (PK) -> XLSX
    if (bytes.length >= 2 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
      return _parseXlsx(bytes, fileName);
    }
    if (lower.endsWith('.xls')) {
      throw const LegacyXlsUnsupportedException();
    }
    if (lower.endsWith('.csv')) {
      return _parseCsv(bytes, fileName);
    }

    throw FormatException('Unsupported spreadsheet format: $fileName');
  }

  static SpreadsheetWorkbook _parseCsv(Uint8List bytes, String fileName) {
    final content = utf8.decode(bytes, allowMalformed: true);
    final rows = _parseCsvRows(content);
    final cells = <String, SpreadsheetCell>{};

    for (int r = 0; r < rows.length; r++) {
      final row = rows[r];
      for (int c = 0; c < row.length; c++) {
        final v = row[c];
        if (v.isEmpty) continue;
        cells[SpreadsheetSheet.keyFor(r, c)] = SpreadsheetCell(rawValue: v);
      }
    }

    final wb = SpreadsheetWorkbook(
      fileName: fileName,
      sourceFormat: 'csv',
      sheets: [SpreadsheetSheet(name: 'Sheet1', sheetId: 1, cells: cells)],
    );
    SpreadsheetCalculationService.recalculateWorkbook(wb);
    return wb;
  }

  static List<List<String>> _parseCsvRows(String input) {
    final rows = <List<String>>[];
    var currentRow = <String>[];
    final field = StringBuffer();
    bool inQuotes = false;

    for (int i = 0; i < input.length; i++) {
      final ch = input[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < input.length && input[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(ch);
        }
      } else {
        if (ch == '"') {
          inQuotes = true;
        } else if (ch == ',') {
          currentRow.add(field.toString());
          field.clear();
        } else if (ch == '\r') {
          if (i + 1 < input.length && input[i + 1] == '\n') i++;
          currentRow.add(field.toString());
          field.clear();
          rows.add(currentRow);
          currentRow = <String>[];
        } else if (ch == '\n') {
          currentRow.add(field.toString());
          field.clear();
          rows.add(currentRow);
          currentRow = <String>[];
        } else {
          field.write(ch);
        }
      }
    }
    if (field.isNotEmpty || currentRow.isNotEmpty) {
      currentRow.add(field.toString());
      rows.add(currentRow);
    }
    return rows;
  }

  static SpreadsheetWorkbook _parseXlsx(Uint8List bytes, String fileName) {
    final archive = ZipDecoder().decodeBytes(bytes);

    // 1. Shared Strings
    final sharedStrings = <String>[];
    final ssEntry = archive.findFile('xl/sharedStrings.xml');
    if (ssEntry != null) {
      final ssDoc = XmlDocument.parse(
        utf8.decode(ssEntry.content as List<int>, allowMalformed: true),
      );
      for (final si in ssDoc.findAllElements('si')) {
        sharedStrings.add(
          si.findAllElements('t').map((e) => e.innerText).join(),
        );
      }
    }

    // 2. Styles (cellXfs)
    final styles = _parseStyles(archive);

    // 3. Workbook relationships (rId -> Target path)
    final relMap = <String, String>{};
    final relsEntry = archive.findFile('xl/_rels/workbook.xml.rels');
    if (relsEntry != null) {
      final relDoc = XmlDocument.parse(
        utf8.decode(relsEntry.content as List<int>, allowMalformed: true),
      );
      for (final rel in relDoc.findAllElements('Relationship')) {
        final id = rel.getAttribute('Id');
        final target = rel.getAttribute('Target');
        if (id != null && target != null) {
          relMap[id] = target.startsWith('/')
              ? target.substring(1)
              : (target.startsWith('xl/') ? target : 'xl/$target');
        }
      }
    }

    // 4. Workbook sheet entries
    final sheets = <SpreadsheetSheet>[];
    final wbEntry = archive.findFile('xl/workbook.xml');
    if (wbEntry != null) {
      final wbDoc = XmlDocument.parse(
        utf8.decode(wbEntry.content as List<int>, allowMalformed: true),
      );
      int fallbackIndex = 1;
      for (final sEl in wbDoc.findAllElements('sheet')) {
        final name = sEl.getAttribute('name') ?? 'Sheet$fallbackIndex';
        final sheetId =
            int.tryParse(sEl.getAttribute('sheetId') ?? '') ?? fallbackIndex;
        final stateAttr = sEl.getAttribute('state');
        final isHidden = stateAttr == 'hidden' || stateAttr == 'veryHidden';
        final rId =
            sEl.getAttribute('r:id') ??
            sEl.getAttribute(
              'id',
              namespace: 'http://schemas.openxmlformats.org/officeDocument/2006/relationships',
            );

        final sheetPath =
            (rId != null ? relMap[rId] : null) ??
            'xl/worksheets/sheet$fallbackIndex.xml';
        final sheetFile = archive.findFile(sheetPath);
        if (sheetFile != null) {
          sheets.add(
            _parseWorksheet(
              name: name,
              sheetId: sheetId,
              isHidden: isHidden,
              sheetXmlBytes: sheetFile.content as List<int>,
              sharedStrings: sharedStrings,
              styles: styles,
            ),
          );
        }
        fallbackIndex++;
      }
    }

    if (sheets.isEmpty) {
      final fallbackFiles =
          archive.files
              .where(
                (f) =>
                    f.name.startsWith('xl/worksheets/sheet') &&
                    f.name.endsWith('.xml'),
              )
              .toList()
            ..sort((a, b) => a.name.compareTo(b.name));
      for (int i = 0; i < fallbackFiles.length; i++) {
        sheets.add(
          _parseWorksheet(
            name: 'Sheet${i + 1}',
            sheetId: i + 1,
            isHidden: false,
            sheetXmlBytes: fallbackFiles[i].content as List<int>,
            sharedStrings: sharedStrings,
            styles: styles,
          ),
        );
      }
    }

    if (sheets.isEmpty) {
      sheets.add(SpreadsheetSheet(name: 'Sheet1', sheetId: 1));
    }

    final wb = SpreadsheetWorkbook(
      fileName: fileName,
      sourceFormat: 'xlsx',
      sheets: sheets,
      originalArchiveBytes: bytes,
    );
    SpreadsheetCalculationService.recalculateWorkbook(wb);
    return wb;
  }

  static List<SpreadsheetCellStyle> _parseStyles(Archive archive) {
    final stylesEntry = archive.findFile('xl/styles.xml');
    if (stylesEntry == null) return const [];
    try {
      final doc = XmlDocument.parse(
        utf8.decode(stylesEntry.content as List<int>, allowMalformed: true),
      );

      final customNumFmts = <int, String>{};
      for (final nf in doc.findAllElements('numFmt')) {
        final id = int.tryParse(nf.getAttribute('numFmtId') ?? '');
        final code = nf.getAttribute('formatCode') ?? '';
        if (id != null) customNumFmts[id] = code;
      }

      // Fonts
      final fonts = <({bool b, bool i, bool u, double sz, Color col})>[];
      final fontsEl = doc.findAllElements('fonts').firstOrNull;
      if (fontsEl != null) {
        for (final f in fontsEl.findElements('font')) {
          final b = f.findElements('b').isNotEmpty;
          final i = f.findElements('i').isNotEmpty;
          final u = f.findElements('u').isNotEmpty;
          final sz =
              double.tryParse(
                f.findElements('sz').firstOrNull?.getAttribute('val') ?? '',
              ) ??
              11.0;
          final colHex = f
              .findElements('color')
              .firstOrNull
              ?.getAttribute('rgb');
          final col = _parseArgbHex(colHex) ?? const Color(0xFF111827);
          fonts.add((b: b, i: i, u: u, sz: sz, col: col));
        }
      }

      // Fills
      final fills = <Color?>[];
      final fillsEl = doc.findAllElements('fills').firstOrNull;
      if (fillsEl != null) {
        for (final fill in fillsEl.findElements('fill')) {
          final pf = fill.findElements('patternFill').firstOrNull;
          final patternType = pf?.getAttribute('patternType') ?? '';
          Color? bg;
          if (patternType == 'solid') {
            final fgHex = pf
                ?.findElements('fgColor')
                .firstOrNull
                ?.getAttribute('rgb');
            bg = _parseArgbHex(fgHex);
          }
          fills.add(bg);
        }
      }

      // Borders
      final borders = <bool>[];
      final bordersEl = doc.findAllElements('borders').firstOrNull;
      if (bordersEl != null) {
        for (final b in bordersEl.findElements('border')) {
          final hasSide = ['left', 'right', 'top', 'bottom'].any(
            (side) =>
                (b.findElements(side).firstOrNull?.getAttribute('style') ?? '')
                    .isNotEmpty,
          );
          borders.add(hasSide);
        }
      }

      // cellXfs
      final xfStyles = <SpreadsheetCellStyle>[];
      final cellXfsEl = doc.findAllElements('cellXfs').firstOrNull;
      if (cellXfsEl != null) {
        for (final xf in cellXfsEl.findElements('xf')) {
          final fontId = int.tryParse(xf.getAttribute('fontId') ?? '') ?? 0;
          final fillId = int.tryParse(xf.getAttribute('fillId') ?? '') ?? 0;
          final borderId = int.tryParse(xf.getAttribute('borderId') ?? '') ?? 0;
          final numFmtId = int.tryParse(xf.getAttribute('numFmtId') ?? '') ?? 0;

          final font = fontId >= 0 && fontId < fonts.length
              ? fonts[fontId]
              : (
                  b: false,
                  i: false,
                  u: false,
                  sz: 11.0,
                  col: const Color(0xFF111827),
                );
          final bg = fillId >= 0 && fillId < fills.length
              ? fills[fillId]
              : null;
          final hasBorder = borderId >= 0 && borderId < borders.length
              ? borders[borderId]
              : false;

          final alignEl = xf.findElements('alignment').firstOrNull;
          final hStr = alignEl?.getAttribute('horizontal') ?? '';
          final vStr = alignEl?.getAttribute('vertical') ?? '';
          final wrap = alignEl?.getAttribute('wrapText') == '1';

          final hAlign = switch (hStr) {
            'center' => SpreadsheetHAlign.center,
            'right' => SpreadsheetHAlign.right,
            _ => SpreadsheetHAlign.left,
          };
          final vAlign = switch (vStr) {
            'top' => SpreadsheetVAlign.top,
            'bottom' => SpreadsheetVAlign.bottom,
            _ => SpreadsheetVAlign.middle,
          };

          xfStyles.add(
            SpreadsheetCellStyle(
              bold: font.b,
              italic: font.i,
              underline: font.u,
              fontSize: font.sz,
              fontColor: font.col,
              backgroundColor: bg,
              hAlign: hAlign,
              vAlign: vAlign,
              wrapText: wrap,
              hasBorder: hasBorder,
              numberFormat: _mapNumFmt(numFmtId, customNumFmts[numFmtId]),
            ),
          );
        }
      }
      return xfStyles;
    } catch (_) {
      return const [];
    }
  }

  static SpreadsheetNumberFormat _mapNumFmt(int id, String? code) {
    if (id == 9 || id == 10 || (code != null && code.contains('%'))) {
      return SpreadsheetNumberFormat.percentage;
    }
    if ((id >= 14 && id <= 22) ||
        (code != null && (code.contains('yy') || code.contains('mm/dd')))) {
      return SpreadsheetNumberFormat.date;
    }
    if (id == 5 ||
        id == 6 ||
        id == 7 ||
        id == 8 ||
        id == 44 ||
        (code != null && (code.contains('\$') || code.contains('¤')))) {
      return SpreadsheetNumberFormat.currency;
    }
    if (id == 2 || id == 3 || id == 4) {
      return SpreadsheetNumberFormat.number;
    }
    return SpreadsheetNumberFormat.general;
  }

  static Color? _parseArgbHex(String? hex) {
    if (hex == null || hex.isEmpty) return null;
    final clean = hex.replaceFirst('#', '').trim();
    if (clean.length == 8) {
      final val = int.tryParse(clean, radix: 16);
      if (val != null) return Color(val);
    } else if (clean.length == 6) {
      final val = int.tryParse('FF$clean', radix: 16);
      if (val != null) return Color(val);
    }
    return null;
  }

  static SpreadsheetSheet _parseWorksheet({
    required String name,
    required int sheetId,
    required bool isHidden,
    required List<int> sheetXmlBytes,
    required List<String> sharedStrings,
    required List<SpreadsheetCellStyle> styles,
  }) {
    final doc = XmlDocument.parse(
      utf8.decode(sheetXmlBytes, allowMalformed: true),
    );
    final cells = <String, SpreadsheetCell>{};
    final colWidths = <int, double>{};
    final rowHeights = <int, double>{};
    final hiddenRows = <int>{};
    final hiddenCols = <int>{};
    final mergedRanges = <MergedCellRange>[];
    final hyperlinks = <String, String>{};
    int frozenRows = 0;
    int frozenCols = 0;

    // Frozen panes
    final paneEl = doc.findAllElements('pane').firstOrNull;
    if (paneEl != null && paneEl.getAttribute('state') == 'frozen') {
      frozenCols =
          double.tryParse(paneEl.getAttribute('xSplit') ?? '')?.round() ?? 0;
      frozenRows =
          double.tryParse(paneEl.getAttribute('ySplit') ?? '')?.round() ?? 0;
    }

    // Column widths & hidden columns
    for (final colEl in doc.findAllElements('col')) {
      final minC = int.tryParse(colEl.getAttribute('min') ?? '');
      final maxC = int.tryParse(colEl.getAttribute('max') ?? '');
      final widthChars = double.tryParse(colEl.getAttribute('width') ?? '');
      final hidden = colEl.getAttribute('hidden') == '1';
      if (minC != null && maxC != null) {
        for (int c = minC - 1; c <= maxC - 1; c++) {
          if (widthChars != null && widthChars > 0) {
            colWidths[c] = (widthChars * 8.0 + 12.0).clamp(44.0, 420.0);
          }
          if (hidden) hiddenCols.add(c);
        }
      }
    }

    // Hyperlinks
    for (final hl in doc.findAllElements('hyperlink')) {
      final ref = hl.getAttribute('ref');
      final disp = hl.getAttribute('display') ?? hl.getAttribute('location');
      if (ref != null && disp != null) {
        hyperlinks[ref] = disp;
      }
    }

    // Rows & cells
    for (final rowEl in doc.findAllElements('row')) {
      final rAttr = int.tryParse(rowEl.getAttribute('r') ?? '');
      final rowIdx = rAttr != null ? rAttr - 1 : 0;
      final ht = double.tryParse(rowEl.getAttribute('ht') ?? '');
      if (ht != null && ht > 0) {
        rowHeights[rowIdx] = (ht * 1.45).clamp(24.0, 240.0);
      }
      if (rowEl.getAttribute('hidden') == '1') {
        hiddenRows.add(rowIdx);
      }

      int fallbackCol = 0;
      for (final cEl in rowEl.findElements('c')) {
        final ref = cEl.getAttribute('r');
        final parsed = ref != null ? SpreadsheetCoord.parseCellRef(ref) : null;
        final cRow = parsed?.row ?? rowIdx;
        final cCol = parsed?.col ?? fallbackCol;
        fallbackCol = cCol + 1;

        final tType = cEl.getAttribute('t');
        final styleIdx = int.tryParse(cEl.getAttribute('s') ?? '');
        final cellStyle =
            (styleIdx != null && styleIdx >= 0 && styleIdx < styles.length)
            ? styles[styleIdx]
            : const SpreadsheetCellStyle();

        final formulaText = cEl.findElements('f').firstOrNull?.innerText;
        final vText = cEl.findElements('v').firstOrNull?.innerText ?? '';
        String rawVal = '';

        if (tType == 's') {
          final idx = int.tryParse(vText);
          if (idx != null && idx >= 0 && idx < sharedStrings.length) {
            rawVal = sharedStrings[idx];
          }
        } else if (tType == 'inlineStr') {
          rawVal = cEl.findAllElements('t').map((e) => e.innerText).join();
        } else if (tType == 'b') {
          rawVal = vText == '1' ? 'TRUE' : 'FALSE';
        } else {
          rawVal = vText;
        }

        final hasFormula = formulaText != null && formulaText.isNotEmpty;
        if (rawVal.isEmpty &&
            !hasFormula &&
            cellStyle == const SpreadsheetCellStyle()) {
          continue;
        }

        cells[SpreadsheetSheet.keyFor(cRow, cCol)] = SpreadsheetCell(
          rawValue: hasFormula ? '' : rawVal,
          formula: hasFormula ? '=$formulaText' : null,
          computedValue: hasFormula ? rawVal : null,
          style: cellStyle,
          hyperlink: ref != null ? hyperlinks[ref] : null,
        );
      }
    }

    // Merged cells
    for (final mc in doc.findAllElements('mergeCell')) {
      final ref = mc.getAttribute('ref');
      if (ref == null) continue;
      final parts = ref.split(':');
      if (parts.length != 2) continue;
      final s = SpreadsheetCoord.parseCellRef(parts[0]);
      final e = SpreadsheetCoord.parseCellRef(parts[1]);
      if (s != null && e != null) {
        mergedRanges.add(
          MergedCellRange(
            startRow: s.row,
            startCol: s.col,
            endRow: e.row,
            endCol: e.col,
          ),
        );
      }
    }

    // Preserve extra XML features (conditionalFormatting, dataValidations, drawing, etc.)
    final preservedExtras = <String>[];
    final root = doc.rootElement;
    const extraTags = <String>{
      'conditionalFormatting',
      'dataValidations',
      'autoFilter',
      'drawing',
      'tableParts',
    };
    for (final child in root.children.whereType<XmlElement>()) {
      if (extraTags.contains(child.name.local)) {
        preservedExtras.add(child.toXmlString());
      }
    }

    return SpreadsheetSheet(
      name: name,
      sheetId: sheetId,
      cells: cells,
      columnWidths: colWidths,
      rowHeights: rowHeights,
      hiddenRows: hiddenRows,
      hiddenCols: hiddenCols,
      frozenRows: frozenRows,
      frozenCols: frozenCols,
      mergedRanges: mergedRanges,
      isHidden: isHidden,
      preservedXmlExtras: preservedExtras,
    );
  }
}
