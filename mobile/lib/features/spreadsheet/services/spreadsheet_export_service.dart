import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:archive/archive.dart';

import '../models/spreadsheet_models.dart';
import 'spreadsheet_calculation_service.dart';
import 'spreadsheet_import_service.dart';

/// Exports [SpreadsheetWorkbook] to real `.xlsx` or `.csv` bytes and files.
class SpreadsheetExportService {
  static Uint8List exportToXlsxBytes(SpreadsheetWorkbook workbook) {
    SpreadsheetCalculationService.recalculateWorkbook(workbook);

    final archive = Archive();
    final preservedFiles = <String, ArchiveFile>{};

    if (workbook.originalArchiveBytes != null &&
        workbook.originalArchiveBytes!.isNotEmpty) {
      try {
        final orig = ZipDecoder().decodeBytes(workbook.originalArchiveBytes!);
        for (final f in orig.files) {
          if (!f.isFile) continue;
          // Preserve untouched parts (charts, media, drawings, theme, docProps).
          if (f.name == '[Content_Types].xml' ||
              f.name == 'xl/workbook.xml' ||
              f.name == 'xl/_rels/workbook.xml.rels' ||
              f.name == 'xl/sharedStrings.xml' ||
              f.name == 'xl/styles.xml' ||
              (f.name.startsWith('xl/worksheets/sheet') &&
                  f.name.endsWith('.xml'))) {
            continue;
          }
          preservedFiles[f.name] = f;
        }
      } catch (_) {}
    }

    // 1. Build SharedStrings & Style table
    final sharedStrings = <String>[];
    final sharedMap = <String, int>{};
    int internString(String s) {
      return sharedMap.putIfAbsent(s, () {
        sharedStrings.add(s);
        return sharedStrings.length - 1;
      });
    }

    final styles = <SpreadsheetCellStyle>[const SpreadsheetCellStyle()];
    final styleMap = <SpreadsheetCellStyle, int>{
      const SpreadsheetCellStyle(): 0,
    };
    int internStyle(SpreadsheetCellStyle st) {
      return styleMap.putIfAbsent(st, () {
        styles.add(st);
        return styles.length - 1;
      });
    }

    // 2. Generate worksheet XMLs
    final sheetEntries =
        <({String name, int sheetId, bool isHidden, String xml})>[];
    for (int i = 0; i < workbook.sheets.length; i++) {
      final sheet = workbook.sheets[i];
      final xml = _buildWorksheetXml(sheet, internString, internStyle);
      sheetEntries.add((
        name: sheet.name,
        sheetId: sheet.sheetId > 0 ? sheet.sheetId : i + 1,
        isHidden: sheet.isHidden,
        xml: xml,
      ));
    }

    // 3. Add root rels if not preserved
    if (!preservedFiles.containsKey('_rels/.rels')) {
      _addUtf8File(archive, '_rels/.rels', _rootRelsXml());
    }

    // 4. Add preserved files
    for (final f in preservedFiles.values) {
      archive.addFile(ArchiveFile(f.name, f.size, f.content));
    }

    // 5. Add [Content_Types].xml, workbook.xml, workbook.xml.rels, styles.xml, sharedStrings.xml, sheets
    _addUtf8File(
      archive,
      '[Content_Types].xml',
      _contentTypesXml(sheetEntries.length, preservedFiles.keys),
    );
    _addUtf8File(archive, 'xl/workbook.xml', _workbookXml(sheetEntries));
    _addUtf8File(
      archive,
      'xl/_rels/workbook.xml.rels',
      _workbookRelsXml(sheetEntries.length),
    );
    _addUtf8File(archive, 'xl/styles.xml', _stylesXml(styles));
    _addUtf8File(
      archive,
      'xl/sharedStrings.xml',
      _sharedStringsXml(sharedStrings),
    );

    for (int i = 0; i < sheetEntries.length; i++) {
      _addUtf8File(
        archive,
        'xl/worksheets/sheet${i + 1}.xml',
        sheetEntries[i].xml,
      );
    }

    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded);
  }

  static String exportSheetToCsv(SpreadsheetSheet sheet) {
    final maxR = sheet.maxUsedRow;
    final maxC = sheet.maxUsedCol;
    if (sheet.cells.isEmpty) return '';

    final buf = StringBuffer();
    for (int r = 0; r <= maxR; r++) {
      final rowValues = <String>[];
      for (int c = 0; c <= maxC; c++) {
        final cell = sheet.cellAt(r, c);
        final v = cell?.displayText ?? '';
        rowValues.add(_csvEscape(v));
      }
      // Trim trailing empty cells per row
      while (rowValues.isNotEmpty && rowValues.last.isEmpty) {
        rowValues.removeLast();
      }
      buf.writeln(rowValues.join(','));
    }
    return buf.toString();
  }

  /// Atomically writes [workbook] to [targetFile] and verifies it reopens cleanly.
  static Future<File> saveToFile(
    SpreadsheetWorkbook workbook,
    File targetFile, {
    bool asCsv = false,
  }) async {
    final bytes = asCsv
        ? Uint8List.fromList(
            utf8.encode(exportSheetToCsv(workbook.activeSheet)),
          )
        : exportToXlsxBytes(workbook);

    final tmpFile = File('${targetFile.path}.tmp');
    try {
      await tmpFile.writeAsBytes(bytes, flush: true);
      if (!asCsv) {
        final verifyBytes = await tmpFile.readAsBytes();
        SpreadsheetImportService.importBytes(
          verifyBytes,
          fileName: targetFile.path.split(RegExp(r'[\\/]')).last,
        );
      }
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

  static void _addUtf8File(Archive archive, String path, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(path, bytes.length, bytes));
  }

  static String _csvEscape(String value) {
    if (value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  static String _xmlEscape(String s) {
    return s
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  static String _argbHex(Color c) {
    final a = (c.a * 255)
        .round()
        .clamp(0, 255)
        .toRadixString(16)
        .padLeft(2, '0');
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
    return '$a$r$g$b'.toUpperCase();
  }

  static String _buildWorksheetXml(
    SpreadsheetSheet sheet,
    int Function(String) internString,
    int Function(SpreadsheetCellStyle) internStyle,
  ) {
    final buf = StringBuffer();
    buf.write(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">',
    );

    // Frozen panes
    if (sheet.frozenRows > 0 || sheet.frozenCols > 0) {
      final topLeft = SpreadsheetCoord.cellRef(
        sheet.frozenRows,
        sheet.frozenCols,
      );
      buf.write('<sheetViews><sheetView workbookViewId="0">');
      buf.write(
        '<pane xSplit="${sheet.frozenCols}" ySplit="${sheet.frozenRows}" '
        'topLeftCell="$topLeft" activePane="bottomRight" state="frozen"/>',
      );
      buf.write('</sheetView></sheetViews>');
    } else {
      buf.write('<sheetViews><sheetView workbookViewId="0"/></sheetViews>');
    }

    // Column widths & hidden columns
    final allCols = <int>{...sheet.columnWidths.keys, ...sheet.hiddenCols}
      ..removeWhere((c) => c < 0);
    if (allCols.isNotEmpty) {
      final sortedCols = allCols.toList()..sort();
      buf.write('<cols>');
      for (final c in sortedCols) {
        final px = sheet.columnWidth(c);
        final chars = ((px - 12.0) / 8.0).clamp(4.0, 60.0);
        final hiddenAttr = sheet.hiddenCols.contains(c) ? ' hidden="1"' : '';
        buf.write(
          '<col min="${c + 1}" max="${c + 1}" width="${chars.toStringAsFixed(2)}" customWidth="1"$hiddenAttr/>',
        );
      }
      buf.write('</cols>');
    }

    // SheetData
    buf.write('<sheetData>');
    final rowMap = <int, List<int>>{};
    for (final k in sheet.cells.keys) {
      final sep = k.indexOf(':');
      if (sep <= 0) continue;
      final r = int.tryParse(k.substring(0, sep));
      final c = int.tryParse(k.substring(sep + 1));
      if (r == null || c == null) continue;
      rowMap.putIfAbsent(r, () => <int>[]).add(c);
    }
    for (final r in sheet.rowHeights.keys) {
      rowMap.putIfAbsent(r, () => <int>[]);
    }
    for (final r in sheet.hiddenRows) {
      rowMap.putIfAbsent(r, () => <int>[]);
    }

    final sortedRows = rowMap.keys.toList()..sort();
    for (final r in sortedRows) {
      final cols = (rowMap[r]!..sort());
      final htPx = sheet.rowHeights[r];
      final htAttr = htPx != null
          ? ' ht="${(htPx / 1.45).toStringAsFixed(1)}" customHeight="1"'
          : '';
      final hiddenAttr = sheet.hiddenRows.contains(r) ? ' hidden="1"' : '';
      buf.write('<row r="${r + 1}"$htAttr$hiddenAttr>');

      for (final c in cols) {
        final cell = sheet.cellAt(r, c);
        if (cell == null) continue;
        final ref = SpreadsheetCoord.cellRef(r, c);
        final styleIdx = internStyle(cell.style);
        final sAttr = styleIdx > 0 ? ' s="$styleIdx"' : '';

        if (cell.hasFormula) {
          final fStr = _xmlEscape(cell.formula!.substring(1));
          final comp = cell.computedValue;
          if (comp is num) {
            buf.write('<c r="$ref"$sAttr><f>$fStr</f><v>$comp</v></c>');
          } else if (comp is bool) {
            buf.write(
              '<c r="$ref"$sAttr t="b"><f>$fStr</f><v>${comp ? 1 : 0}</v></c>',
            );
          } else {
            final compStr = _xmlEscape(comp?.toString() ?? '');
            buf.write(
              '<c r="$ref"$sAttr t="str"><f>$fStr</f><v>$compStr</v></c>',
            );
          }
        } else {
          final raw = cell.rawValue;
          if (raw.isEmpty) {
            if (styleIdx > 0) {
              buf.write('<c r="$ref"$sAttr/>');
            }
          } else {
            final numVal = num.tryParse(raw);
            if (numVal != null) {
              buf.write('<c r="$ref"$sAttr><v>$numVal</v></c>');
            } else if (raw.toUpperCase() == 'TRUE' ||
                raw.toUpperCase() == 'FALSE') {
              buf.write(
                '<c r="$ref"$sAttr t="b"><v>${raw.toUpperCase() == 'TRUE' ? 1 : 0}</v></c>',
              );
            } else {
              final ssIdx = internString(raw);
              buf.write('<c r="$ref"$sAttr t="s"><v>$ssIdx</v></c>');
            }
          }
        }
      }
      buf.write('</row>');
    }
    buf.write('</sheetData>');

    // Merged cells
    if (sheet.mergedRanges.isNotEmpty) {
      buf.write('<mergeCells count="${sheet.mergedRanges.length}">');
      for (final mc in sheet.mergedRanges) {
        buf.write('<mergeCell ref="${mc.toA1Range()}"/>');
      }
      buf.write('</mergeCells>');
    }

    // Preserved extras (conditionalFormatting, dataValidations, autoFilter, etc.)
    for (final extra in sheet.preservedXmlExtras) {
      buf.write(extra);
    }

    buf.write('</worksheet>');
    return buf.toString();
  }

  static String _stylesXml(List<SpreadsheetCellStyle> styles) {
    final fonts = <({bool b, bool i, bool u, double sz, String rgb})>[];
    final fontIndexMap = <String, int>{};
    int internFont(SpreadsheetCellStyle s) {
      final rgb = _argbHex(s.fontColor);
      final k = '${s.bold}_${s.italic}_${s.underline}_${s.fontSize}_$rgb';
      return fontIndexMap.putIfAbsent(k, () {
        fonts.add((
          b: s.bold,
          i: s.italic,
          u: s.underline,
          sz: s.fontSize,
          rgb: rgb,
        ));
        return fonts.length - 1;
      });
    }

    final fills = <String?>[null, 'gray125'];
    final fillIndexMap = <String, int>{};
    int internFill(Color? bg) {
      if (bg == null) return 0;
      final rgb = _argbHex(bg);
      return fillIndexMap.putIfAbsent(rgb, () {
        fills.add(rgb);
        return fills.length - 1;
      });
    }

    final xfEntries = <String>[];
    for (final st in styles) {
      final fId = internFont(st);
      final flId = internFill(st.backgroundColor);
      final bId = st.hasBorder ? 1 : 0;
      final numFmtId = switch (st.numberFormat) {
        SpreadsheetNumberFormat.number => 2,
        SpreadsheetNumberFormat.currency => 7,
        SpreadsheetNumberFormat.percentage => 10,
        SpreadsheetNumberFormat.date => 14,
        SpreadsheetNumberFormat.general => 0,
      };
      final hStr = switch (st.hAlign) {
        SpreadsheetHAlign.center => 'center',
        SpreadsheetHAlign.right => 'right',
        SpreadsheetHAlign.left => 'left',
      };
      final vStr = switch (st.vAlign) {
        SpreadsheetVAlign.top => 'top',
        SpreadsheetVAlign.bottom => 'bottom',
        SpreadsheetVAlign.middle => 'center',
      };
      final wrapAttr = st.wrapText ? ' wrapText="1"' : '';
      xfEntries.add(
        '<xf numFmtId="$numFmtId" fontId="$fId" fillId="$flId" borderId="$bId" '
        'xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1">'
        '<alignment horizontal="$hStr" vertical="$vStr"$wrapAttr/>'
        '</xf>',
      );
    }

    final buf = StringBuffer();
    buf.write(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">',
    );

    buf.write('<fonts count="${fonts.length}">');
    for (final f in fonts) {
      buf.write('<font>');
      if (f.b) buf.write('<b/>');
      if (f.i) buf.write('<i/>');
      if (f.u) buf.write('<u/>');
      buf.write(
        '<sz val="${f.sz}"/><color rgb="${f.rgb}"/><name val="Calibri"/></font>',
      );
    }
    buf.write('</fonts>');

    buf.write('<fills count="${fills.length}">');
    for (final fl in fills) {
      if (fl == null) {
        buf.write('<fill><patternFill patternType="none"/></fill>');
      } else if (fl == 'gray125') {
        buf.write('<fill><patternFill patternType="gray125"/></fill>');
      } else {
        buf.write(
          '<fill><patternFill patternType="solid"><fgColor rgb="$fl"/><bgColor indexed="64"/></patternFill></fill>',
        );
      }
    }
    buf.write('</fills>');

    buf.write(
      '<borders count="2">'
      '<border><left/><right/><top/><bottom/><diagonal/></border>'
      '<border>'
      '<left style="thin"><color auto="1"/></left>'
      '<right style="thin"><color auto="1"/></right>'
      '<top style="thin"><color auto="1"/></top>'
      '<bottom style="thin"><color auto="1"/></bottom>'
      '<diagonal/>'
      '</border>'
      '</borders>',
    );

    buf.write(
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>',
    );
    buf.write(
      '<cellXfs count="${xfEntries.length}">${xfEntries.join()}</cellXfs>',
    );
    buf.write('</styleSheet>');
    return buf.toString();
  }

  static String _sharedStringsXml(List<String> strings) {
    final buf = StringBuffer();
    buf.write(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'count="${strings.length}" uniqueCount="${strings.length}">',
    );
    for (final s in strings) {
      buf.write('<si><t xml:space="preserve">${_xmlEscape(s)}</t></si>');
    }
    buf.write('</sst>');
    return buf.toString();
  }

  static String _workbookXml(
    List<({String name, int sheetId, bool isHidden, String xml})> sheets,
  ) {
    final buf = StringBuffer();
    buf.write(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<sheets>',
    );
    for (int i = 0; i < sheets.length; i++) {
      final s = sheets[i];
      final stateAttr = s.isHidden ? ' state="hidden"' : '';
      buf.write(
        '<sheet name="${_xmlEscape(s.name)}" sheetId="${s.sheetId}"$stateAttr r:id="rId${i + 1}"/>',
      );
    }
    buf.write('</sheets></workbook>');
    return buf.toString();
  }

  static String _workbookRelsXml(int sheetCount) {
    final buf = StringBuffer();
    buf.write(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">',
    );
    for (int i = 0; i < sheetCount; i++) {
      buf.write(
        '<Relationship Id="rId${i + 1}" '
        'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" '
        'Target="worksheets/sheet${i + 1}.xml"/>',
      );
    }
    buf.write(
      '<Relationship Id="rId${sheetCount + 1}" '
      'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" '
      'Target="styles.xml"/>'
      '<Relationship Id="rId${sheetCount + 2}" '
      'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings" '
      'Target="sharedStrings.xml"/>'
      '</Relationships>',
    );
    return buf.toString();
  }

  static String _contentTypesXml(int sheetCount, Iterable<String> extraPaths) {
    final buf = StringBuffer();
    buf.write(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Default Extension="png" ContentType="image/png"/>'
      '<Default Extension="jpeg" ContentType="image/jpeg"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
      '<Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>',
    );
    for (int i = 0; i < sheetCount; i++) {
      buf.write(
        '<Override PartName="/xl/worksheets/sheet${i + 1}.xml" '
        'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>',
      );
    }
    for (final p in extraPaths) {
      if (p.startsWith('xl/charts/') && p.endsWith('.xml')) {
        buf.write(
          '<Override PartName="/$p" ContentType="application/vnd.openxmlformats-officedocument.drawingml.chart+xml"/>',
        );
      } else if (p.startsWith('xl/drawings/') && p.endsWith('.xml')) {
        buf.write(
          '<Override PartName="/$p" ContentType="application/vnd.openxmlformats-officedocument.drawing+xml"/>',
        );
      }
    }
    buf.write('</Types>');
    return buf.toString();
  }

  static String _rootRelsXml() {
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" '
        'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" '
        'Target="xl/workbook.xml"/>'
        '</Relationships>';
  }
}
