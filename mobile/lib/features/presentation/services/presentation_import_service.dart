import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../models/presentation_models.dart';

/// Thrown when a legacy binary `.ppt` file is opened natively offline.
class LegacyPptUnsupportedException implements Exception {
  final String message;
  const LegacyPptUnsupportedException([
    this.message = 'Legacy binary .ppt files cannot be edited natively offline. Open in Collabora Online or convert to .pptx.',
  ]);

  @override
  String toString() => message;
}

/// Imports `.pptx` presentations into [PresentationDeck] models.
class PresentationImportService {
  static const double _emuPerPt = 12700.0;

  static PresentationDeck createBlankDeck({
    String fileName = 'Presentation.pptx',
  }) {
    return PresentationDeck(
      fileName: fileName,
      sourceFormat: 'pptx',
      slides: [
        const PresentationSlide(
          id: 'slide_1',
          layout: SlideLayoutType.title,
          objects: [
            SlideObject(
              id: 'txt_title_1',
              type: SlideObjectType.textBox,
              x: 76.8,
              y: 151.2,
              width: 806.4,
              height: 97.2,
              text: 'Presentation Title',
              fontSize: 36,
              bold: true,
              isTitle: true,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ],
    );
  }

  static Future<PresentationDeck> importFile(File file) async {
    final bytes = await file.readAsBytes();
    final fileName = file.path.split(RegExp(r'[\\/]')).last;
    return importBytes(bytes, fileName: fileName);
  }

  static PresentationDeck importBytes(
    Uint8List bytes, {
    required String fileName,
  }) {
    if (bytes.isEmpty) {
      return PresentationDeck(
        fileName: fileName,
        sourceFormat: 'pptx',
        slides: [
          const PresentationSlide(id: 'slide_1', layout: SlideLayoutType.title),
        ],
      );
    }

    // Legacy binary OLE2 (.ppt) magic bytes: D0 CF 11 E0
    if (bytes.length >= 8 &&
        bytes[0] == 0xD0 &&
        bytes[1] == 0xCF &&
        bytes[2] == 0x11 &&
        bytes[3] == 0xE0) {
      throw const LegacyPptUnsupportedException();
    }

    if (bytes.length >= 2 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
      return _parsePptx(bytes, fileName);
    }

    if (fileName.toLowerCase().endsWith('.ppt')) {
      throw const LegacyPptUnsupportedException();
    }

    throw FormatException('Unsupported presentation format: $fileName');
  }

  static PresentationDeck _parsePptx(Uint8List bytes, String fileName) {
    final archive = ZipDecoder().decodeBytes(bytes);

    double slideW = 960.0;
    double slideH = 540.0;

    // 1. Parse presentation rels (rId -> Target)
    final presRels = <String, String>{};
    final presRelsEntry = archive.findFile('ppt/_rels/presentation.xml.rels');
    if (presRelsEntry != null) {
      final relDoc = XmlDocument.parse(
        utf8.decode(presRelsEntry.content as List<int>, allowMalformed: true),
      );
      for (final rel in relDoc.findAllElements('Relationship')) {
        final id = rel.getAttribute('Id');
        final target = rel.getAttribute('Target');
        if (id != null && target != null) {
          presRels[id] = target.startsWith('/')
              ? target.substring(1)
              : (target.startsWith('ppt/') ? target : 'ppt/$target');
        }
      }
    }

    // 2. Parse ppt/presentation.xml for slide size & ordered slide paths
    final slidePaths = <String>[];
    final presEntry = archive.findFile('ppt/presentation.xml');
    if (presEntry != null) {
      final presDoc = XmlDocument.parse(
        utf8.decode(presEntry.content as List<int>, allowMalformed: true),
      );
      final sldSz = presDoc
          .findAllElements('sldSz', namespace: '*')
          .firstOrNull;
      if (sldSz != null) {
        final cx = double.tryParse(sldSz.getAttribute('cx') ?? '');
        final cy = double.tryParse(sldSz.getAttribute('cy') ?? '');
        if (cx != null && cy != null && cx > 0 && cy > 0) {
          slideW = cx / _emuPerPt;
          slideH = cy / _emuPerPt;
        }
      }
      for (final sldId in presDoc.findAllElements('sldId', namespace: '*')) {
        final rId =
            sldId.getAttribute('r:id') ??
            sldId.getAttribute(
              'id',
              namespaceUri: 'http://schemas.openxmlformats.org/officeDocument/2006/relationships',
            );
        if (rId != null && presRels.containsKey(rId)) {
          slidePaths.add(presRels[rId]!);
        }
      }
    }

    if (slidePaths.isEmpty) {
      final fallback =
          archive.files
              .where(
                (f) =>
                    f.name.startsWith('ppt/slides/slide') &&
                    f.name.endsWith('.xml'),
              )
              .map((f) => f.name)
              .toList()
            ..sort();
      slidePaths.addAll(fallback);
    }

    final slides = <PresentationSlide>[];
    for (int i = 0; i < slidePaths.length; i++) {
      final slidePath = slidePaths[i];
      final slideEntry = archive.findFile(slidePath);
      if (slideEntry == null) continue;

      final slideName = slidePath.split('/').last;
      final relPath = 'ppt/slides/_rels/$slideName.rels';
      final slideRels = <String, String>{};
      final relEntry = archive.findFile(relPath);
      if (relEntry != null) {
        final relDoc = XmlDocument.parse(
          utf8.decode(relEntry.content as List<int>, allowMalformed: true),
        );
        for (final rel in relDoc.findAllElements('Relationship')) {
          final id = rel.getAttribute('Id');
          final target = rel.getAttribute('Target');
          if (id != null && target != null) {
            slideRels[id] = _resolveSlideTarget(target);
          }
        }
      }

      slides.add(
        _parseSlideXml(
          slideIndex: i,
          xmlBytes: slideEntry.content as List<int>,
          slideRels: slideRels,
          archive: archive,
        ),
      );
    }

    if (slides.isEmpty) {
      slides.add(
        const PresentationSlide(id: 'slide_1', layout: SlideLayoutType.title),
      );
    }

    return PresentationDeck(
      fileName: fileName,
      sourceFormat: 'pptx',
      slideWidth: slideW,
      slideHeight: slideH,
      slides: slides,
      originalArchiveBytes: bytes,
    );
  }

  static String _resolveSlideTarget(String target) {
    if (target.startsWith('../')) {
      return 'ppt/${target.substring(3)}';
    }
    if (target.startsWith('/')) {
      return target.substring(1);
    }
    if (target.startsWith('ppt/')) {
      return target;
    }
    return 'ppt/slides/$target';
  }

  static PresentationSlide _parseSlideXml({
    required int slideIndex,
    required List<int> xmlBytes,
    required Map<String, String> slideRels,
    required Archive archive,
  }) {
    final doc = XmlDocument.parse(utf8.decode(xmlBytes, allowMalformed: true));
    final root = doc.rootElement;
    final isHidden = root.getAttribute('show') == '0';

    // Background color
    Color bgColor = const Color(0xFFFFFFFF);
    final bgEl = doc.findAllElements('bg', namespace: '*').firstOrNull;
    if (bgEl != null) {
      final srgb = bgEl
          .findAllElements('srgbClr', namespace: '*')
          .firstOrNull
          ?.getAttribute('val');
      final parsed = _parseHexRgb(srgb);
      if (parsed != null) bgColor = parsed;
    }

    // Transition
    SlideTransitionType transition = SlideTransitionType.none;
    final transEl = doc.descendants
        .whereType<XmlElement>()
        .where((e) => e.name.local == 'transition')
        .firstOrNull;
    if (transEl != null) {
      final childLocals = transEl.childElements.map((e) => e.name.local);
      if (childLocals.contains('fade')) {
        transition = SlideTransitionType.fade;
      } else if (childLocals.contains('push')) {
        transition = SlideTransitionType.push;
      } else if (childLocals.contains('wipe')) {
        transition = SlideTransitionType.wipe;
      }
    }

    final objects = <SlideObject>[];
    final spTree = doc.findAllElements('spTree', namespace: '*').firstOrNull;
    if (spTree != null) {
      int objCounter = 0;
      for (final child in spTree.children.whereType<XmlElement>()) {
        final local = child.name.local;
        if (local == 'sp') {
          final parsed = _parseShapeOrTextBox(
            child,
            's${slideIndex}_obj_${objCounter++}',
          );
          if (parsed != null) objects.add(parsed);
        } else if (local == 'pic') {
          final parsed = _parsePicture(
            child,
            's${slideIndex}_img_${objCounter++}',
            slideRels,
            archive,
          );
          if (parsed != null) objects.add(parsed);
        } else if (local == 'graphicFrame') {
          final parsed = _parseTableFrame(
            child,
            's${slideIndex}_tbl_${objCounter++}',
          );
          if (parsed != null) objects.add(parsed);
        }
      }
    }

    return PresentationSlide(
      id: 'slide_${slideIndex + 1}',
      backgroundColor: bgColor,
      transition: transition,
      isHidden: isHidden,
      objects: objects,
    );
  }

  static ({double x, double y, double w, double h, double rot}) _parseXfrm(
    XmlElement el,
  ) {
    final xfrm = el.findAllElements('xfrm', namespace: '*').firstOrNull;
    if (xfrm == null) {
      return (x: 48.0, y: 48.0, w: 320.0, h: 120.0, rot: 0.0);
    }
    final off = xfrm.findElements('off', namespace: '*').firstOrNull;
    final ext = xfrm.findElements('ext', namespace: '*').firstOrNull;
    final x = (double.tryParse(off?.getAttribute('x') ?? '') ?? 0) / _emuPerPt;
    final y = (double.tryParse(off?.getAttribute('y') ?? '') ?? 0) / _emuPerPt;
    final w =
        (double.tryParse(ext?.getAttribute('cx') ?? '') ?? 320 * _emuPerPt) /
        _emuPerPt;
    final h =
        (double.tryParse(ext?.getAttribute('cy') ?? '') ?? 100 * _emuPerPt) /
        _emuPerPt;
    final rotRaw = double.tryParse(xfrm.getAttribute('rot') ?? '') ?? 0.0;
    final rotDeg = rotRaw / 60000.0;
    return (
      x: x.clamp(0.0, 2000.0),
      y: y.clamp(0.0, 2000.0),
      w: w.clamp(16.0, 2000.0),
      h: h.clamp(16.0, 2000.0),
      rot: rotDeg,
    );
  }

  static SlideObject? _parseShapeOrTextBox(XmlElement sp, String id) {
    final box = _parseXfrm(sp);
    final spPr = sp.findElements('spPr', namespace: '*').firstOrNull;
    final prst = spPr
        ?.findElements('prstGeom', namespace: '*')
        .firstOrNull
        ?.getAttribute('prst');

    final phType = sp
        .findAllElements('ph', namespace: '*')
        .firstOrNull
        ?.getAttribute('type');
    final isTitle = phType == 'title' || phType == 'ctrTitle';

    // Fill color
    Color? fillColor;
    final solidFill = spPr
        ?.findElements('solidFill', namespace: '*')
        .firstOrNull;
    if (solidFill != null) {
      fillColor = _parseHexRgb(
        solidFill
            .findElements('srgbClr', namespace: '*')
            .firstOrNull
            ?.getAttribute('val'),
      );
    }

    // Border
    Color borderColor = const Color(0xFF1B4332);
    double borderWidth = 0.0;
    final ln = spPr?.findElements('ln', namespace: '*').firstOrNull;
    if (ln != null && ln.findElements('noFill', namespace: '*').isEmpty) {
      final wEmu = double.tryParse(ln.getAttribute('w') ?? '');
      borderWidth = wEmu != null ? (wEmu / _emuPerPt).clamp(0.5, 8.0) : 1.5;
      final lnHex = ln
          .findElements('solidFill', namespace: '*')
          .firstOrNull
          ?.findElements('srgbClr', namespace: '*')
          .firstOrNull
          ?.getAttribute('val');
      borderColor = _parseHexRgb(lnHex) ?? borderColor;
    }

    // Text body
    final txBody = sp.findElements('txBody', namespace: '*').firstOrNull;
    final paragraphs =
        txBody?.findElements('p', namespace: '*').toList() ?? const [];
    final textLines = <String>[];
    double fontSize = isTitle ? 28.0 : 16.0;
    String fontFamily = 'Calibri';
    bool bold = isTitle;
    bool italic = false;
    bool underline = false;
    Color textColor = const Color(0xFF111827);
    TextAlign textAlign = TextAlign.left;
    bool bulleted = false;

    for (final p in paragraphs) {
      final pPr = p.findElements('pPr', namespace: '*').firstOrNull;
      if (pPr != null) {
        final algn = pPr.getAttribute('algn');
        if (algn == 'ctr') textAlign = TextAlign.center;
        if (algn == 'r') textAlign = TextAlign.right;
        if (pPr.findElements('buChar', namespace: '*').isNotEmpty ||
            pPr.findElements('buAutoNum', namespace: '*').isNotEmpty) {
          bulleted = true;
        }
      }
      final runBuf = StringBuffer();
      for (final r in p.findElements('r', namespace: '*')) {
        final rPr = r.findElements('rPr', namespace: '*').firstOrNull;
        if (rPr != null) {
          final szAttr = int.tryParse(rPr.getAttribute('sz') ?? '');
          if (szAttr != null && szAttr > 0) fontSize = szAttr / 100.0;
          if (rPr.getAttribute('b') == '1') bold = true;
          if (rPr.getAttribute('i') == '1') italic = true;
          if (rPr.getAttribute('u') == 'sng') underline = true;
          final hex = rPr
              .findElements('solidFill', namespace: '*')
              .firstOrNull
              ?.findElements('srgbClr', namespace: '*')
              .firstOrNull
              ?.getAttribute('val');
          final c = _parseHexRgb(hex);
          if (c != null) textColor = c;
          final typeface = rPr
              .findElements('latin', namespace: '*')
              .firstOrNull
              ?.getAttribute('typeface');
          if (typeface != null && typeface.isNotEmpty) fontFamily = typeface;
        }
        runBuf.write(
          r.findElements('t', namespace: '*').map((t) => t.innerText).join(),
        );
      }
      textLines.add(runBuf.toString());
    }

    final fullText = textLines.join('\n').trimRight();
    final isGeometricShape =
        prst != null &&
            prst != 'rect' &&
            (fillColor != null || borderWidth > 0 || fullText.isEmpty) ||
        (prst == 'rect' &&
            (fillColor != null || borderWidth > 0) &&
            fullText.isEmpty);

    if (fullText.isEmpty &&
        !isGeometricShape &&
        fillColor == null &&
        borderWidth == 0) {
      return null;
    }

    final shapeKind = switch (prst) {
      'roundRect' => SlideShapeKind.roundedRect,
      'ellipse' => SlideShapeKind.ellipse,
      'line' => SlideShapeKind.line,
      'rightArrow' => SlideShapeKind.arrow,
      _ => SlideShapeKind.rectangle,
    };

    return SlideObject(
      id: id,
      type: isGeometricShape ? SlideObjectType.shape : SlideObjectType.textBox,
      x: box.x,
      y: box.y,
      width: box.w,
      height: box.h,
      rotationDeg: box.rot,
      text: fullText,
      fontFamily: fontFamily,
      fontSize: fontSize.clamp(8.0, 72.0),
      bold: bold,
      italic: italic,
      underline: underline,
      textColor: textColor,
      textAlign: textAlign,
      bulleted: bulleted,
      isTitle: isTitle,
      shapeKind: shapeKind,
      fillColor: fillColor,
      borderColor: borderColor,
      borderWidth: borderWidth > 0 ? borderWidth : 1.5,
    );
  }

  static SlideObject? _parsePicture(
    XmlElement pic,
    String id,
    Map<String, String> slideRels,
    Archive archive,
  ) {
    final box = _parseXfrm(pic);
    final blip = pic.findAllElements('blip', namespace: '*').firstOrNull;
    final rId =
        blip?.getAttribute('r:embed') ??
        blip?.getAttribute(
          'embed',
          namespaceUri: 'http://schemas.openxmlformats.org/officeDocument/2006/relationships',
        );
    if (rId == null) return null;
    final mediaPath = slideRels[rId];
    if (mediaPath == null) return null;
    final mediaFile = archive.findFile(mediaPath);
    if (mediaFile == null) return null;

    return SlideObject(
      id: id,
      type: SlideObjectType.image,
      x: box.x,
      y: box.y,
      width: box.w,
      height: box.h,
      rotationDeg: box.rot,
      imageBytes: Uint8List.fromList(mediaFile.content as List<int>),
      imageExt: mediaPath.split('.').last.toLowerCase(),
      imageRelPath: mediaPath,
    );
  }

  static SlideObject? _parseTableFrame(XmlElement frame, String id) {
    final tbl = frame.findAllElements('tbl', namespace: '*').firstOrNull;
    if (tbl == null) return null;
    final box = _parseXfrm(frame);
    final rows = <List<String>>[];
    for (final tr in tbl.findElements('tr', namespace: '*')) {
      final cells = <String>[];
      for (final tc in tr.findElements('tc', namespace: '*')) {
        final txt = tc
            .findAllElements('t', namespace: '*')
            .map((t) => t.innerText)
            .join();
        cells.add(txt);
      }
      if (cells.isNotEmpty) rows.add(cells);
    }
    if (rows.isEmpty) return null;

    return SlideObject(
      id: id,
      type: SlideObjectType.table,
      x: box.x,
      y: box.y,
      width: box.w,
      height: box.h,
      rotationDeg: box.rot,
      tableRows: rows,
    );
  }

  static Color? _parseHexRgb(String? hex) {
    if (hex == null || hex.isEmpty) return null;
    final clean = hex.replaceFirst('#', '').trim();
    if (clean.length == 6) {
      final v = int.tryParse('FF$clean', radix: 16);
      if (v != null) return Color(v);
    }
    return null;
  }
}
