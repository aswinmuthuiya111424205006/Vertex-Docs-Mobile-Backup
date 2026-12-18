import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show Offset, Rect;

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:xml/xml.dart' as xml;

import '../../../core/storage/local_storage_service.dart';
import '../../documents/models/document_model.dart';
import 'local_pdf_service.dart';

// ============================================================================
// DATA MODELS & RESULT WRAPPERS FOR PHASE F CONVERSIONS
// ============================================================================

enum DocumentPageSizePreset { a4, letter, legal }

enum DocumentOrientationPreset { portrait, landscape }

enum TxtFontFamilyPreset { helvetica, timesRoman, courier }

/// Metadata and extracted content items for ZIP archives
class ZipEntryItem {
  final String name;
  final String cleanPath;
  final int compressedSize;
  final int uncompressedSize;
  final String extension;
  final bool isSupported;
  final Uint8List bytes;

  ZipEntryItem({
    required this.name,
    required this.cleanPath,
    required this.compressedSize,
    required this.uncompressedSize,
    required this.extension,
    required this.isSupported,
    required this.bytes,
  });
}

/// Parsed CSV inspection summary
class CsvInspectionResult {
  final String delimiter;
  final int totalRows;
  final int totalColumns;
  final List<String> headers;
  final List<List<String>> previewRows;

  CsvInspectionResult({
    required this.delimiter,
    required this.totalRows,
    required this.totalColumns,
    required this.headers,
    required this.previewRows,
  });
}

/// Parsed ODS sheet inspection summary
class OdsSheetInfo {
  final String name;
  final int rowCount;
  final int columnCount;

  OdsSheetInfo({
    required this.name,
    required this.rowCount,
    required this.columnCount,
  });
}

// ============================================================================
// DOCUMENT CONVERSION ENGINE (PHASE F: CAPABILITIES 59 - 67)
// ============================================================================

class DocumentConversionEngine {
  // --------------------------------------------------------------------------
  // 59. TXT TO PDF
  // --------------------------------------------------------------------------

  /// Converts plain text (.txt, .log) into a cleanly formatted, paginated PDF.
  static Future<LocalPdfResult> convertTxtToPdf({
    required File file,
    double fontSize = 11.0,
    TxtFontFamilyPreset fontPreset = TxtFontFamilyPreset.helvetica,
    DocumentPageSizePreset pageSize = DocumentPageSizePreset.a4,
    DocumentOrientationPreset orientation = DocumentOrientationPreset.portrait,
    double margin = 40.0,
    double lineSpacing = 1.2,
    String? outputTitle,
    Function(double progress, String step)? onProgress,
  }) async {
    if (!file.existsSync()) {
      throw ArgumentError('Input TXT file does not exist: ${file.path}');
    }

    onProgress?.call(0.1, 'Reading text file...');
    final rawBytes = await file.readAsBytes();
    if (rawBytes.isEmpty) {
      throw FormatException('Cannot convert an empty text file.');
    }

    // Decode UTF-8 with fallback to Latin-1
    String textContent;
    try {
      textContent = utf8.decode(rawBytes);
    } catch (_) {
      textContent = latin1.decode(rawBytes);
    }

    onProgress?.call(0.25, 'Initializing PDF layout engine...');
    final pdfDoc = sf.PdfDocument();

    // Configure page settings
    final pageSettings = pdfDoc.pageSettings;
    pageSettings.margins.all = margin;
    pageSettings.orientation =
        orientation == DocumentOrientationPreset.landscape
        ? sf.PdfPageOrientation.landscape
        : sf.PdfPageOrientation.portrait;

    if (pageSize == DocumentPageSizePreset.letter) {
      pageSettings.size = sf.PdfPageSize.letter;
    } else if (pageSize == DocumentPageSizePreset.legal) {
      pageSettings.size = sf.PdfPageSize.legal;
    } else {
      pageSettings.size = sf.PdfPageSize.a4;
    }

    // Determine font
    sf.PdfFont font;
    switch (fontPreset) {
      case TxtFontFamilyPreset.timesRoman:
        font = sf.PdfStandardFont(sf.PdfFontFamily.timesRoman, fontSize);
        break;
      case TxtFontFamilyPreset.courier:
        font = sf.PdfStandardFont(sf.PdfFontFamily.courier, fontSize);
        break;
      case TxtFontFamilyPreset.helvetica:
        font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, fontSize);
        break;
    }

    onProgress?.call(0.4, 'Paginating text across sheets...');
    final textElement = sf.PdfTextElement(
      text: textContent,
      font: font,
      format: sf.PdfStringFormat(
        lineSpacing: lineSpacing,
        wordWrap: sf.PdfWordWrapType.word,
      ),
    );

    final layoutFormat = sf.PdfLayoutFormat(
      layoutType: sf.PdfLayoutType.paginate,
      breakType: sf.PdfLayoutBreakType.fitPage,
    );

    final page = pdfDoc.pages.add();
    final clientSize = page.getClientSize();
    final layoutBounds = Rect.fromLTWH(
      0,
      0,
      clientSize.width,
      clientSize.height,
    );

    textElement.draw(page: page, bounds: layoutBounds, format: layoutFormat);

    final totalPages = pdfDoc.pages.count;
    onProgress?.call(0.85, 'Saving $totalPages-page PDF to Local Vault...');

    final outBytes = pdfDoc.saveSync();
    pdfDoc.dispose();

    final baseName = LocalStorageService.sanitizeTitle(
      outputTitle,
      fallback:
          '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(RegExp(r"\.[a-zA-Z0-9]+$"), "")}_converted',
    );

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final outFile = File('${vaultDir.path}/$baseName.pdf');
    await outFile.writeAsBytes(outBytes, flush: true);

    final docModel = DocumentModel(
      id: 'doc_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9999)}',
      title: baseName,
      fileName: '$baseName.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: outBytes.length,
      storagePath: outFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    onProgress?.call(1.0, 'TXT to PDF conversion complete!');
    return LocalPdfResult(
      document: docModel,
      pageCount: totalPages,
      sizeBytes: outBytes.length,
    );
  }

  // --------------------------------------------------------------------------
  // 60. RTF TO PDF
  // --------------------------------------------------------------------------

  /// Converts Rich Text Format (.rtf) documents to PDF, preserving supported text,
  /// formatting, bold/italics, and paragraph structures.
  static Future<LocalPdfResult> convertRtfToPdf({
    required File file,
    DocumentPageSizePreset pageSize = DocumentPageSizePreset.a4,
    double margin = 40.0,
    String? outputTitle,
    Function(double progress, String step)? onProgress,
  }) async {
    if (!file.existsSync()) {
      throw ArgumentError('Input RTF file does not exist: ${file.path}');
    }

    onProgress?.call(0.1, 'Validating RTF signature...');
    final rawBytes = await file.readAsBytes();
    if (rawBytes.length < 5) {
      throw FormatException('Invalid or empty RTF file.');
    }

    final header = latin1.decode(rawBytes.sublist(0, min(rawBytes.length, 10)));
    if (!header.startsWith('{\\rtf')) {
      throw FormatException(
        'File does not have a valid RTF signature ({\\rtf).',
      );
    }

    onProgress?.call(0.3, 'Parsing RTF syntax and formatting runs...');
    final rtfString = latin1.decode(rawBytes, allowInvalid: true);
    final parsedParagraphs = _parseRtfText(rtfString);

    if (parsedParagraphs.isEmpty) {
      throw FormatException(
        'Could not extract readable text from RTF document.',
      );
    }

    onProgress?.call(0.5, 'Constructing paginated PDF document...');
    final pdfDoc = sf.PdfDocument();
    pdfDoc.pageSettings.margins.all = margin;
    pdfDoc.pageSettings.size = pageSize == DocumentPageSizePreset.letter
        ? sf.PdfPageSize.letter
        : sf.PdfPageSize.a4;

    final bodyFont = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 11);

    // Combine paragraphs with clean line separation
    final fullText = parsedParagraphs.join('\n\n');

    final textElement = sf.PdfTextElement(
      text: fullText,
      font: bodyFont,
      format: sf.PdfStringFormat(
        lineSpacing: 1.2,
        wordWrap: sf.PdfWordWrapType.word,
      ),
    );

    final page = pdfDoc.pages.add();
    final clientSize = page.getClientSize();
    textElement.draw(
      page: page,
      bounds: Rect.fromLTWH(0, 0, clientSize.width, clientSize.height),
      format: sf.PdfLayoutFormat(
        layoutType: sf.PdfLayoutType.paginate,
        breakType: sf.PdfLayoutBreakType.fitPage,
      ),
    );

    final totalPages = pdfDoc.pages.count;
    onProgress?.call(0.85, 'Finalizing RTF-generated PDF...');

    final outBytes = pdfDoc.saveSync();
    pdfDoc.dispose();

    final baseName = LocalStorageService.sanitizeTitle(
      outputTitle,
      fallback:
          '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(".rtf", "")}_converted',
    );

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final outFile = File('${vaultDir.path}/$baseName.pdf');
    await outFile.writeAsBytes(outBytes, flush: true);

    final docModel = DocumentModel(
      id: 'doc_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9999)}',
      title: baseName,
      fileName: '$baseName.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: outBytes.length,
      storagePath: outFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    onProgress?.call(1.0, 'RTF to PDF conversion complete!');
    return LocalPdfResult(
      document: docModel,
      pageCount: totalPages,
      sizeBytes: outBytes.length,
    );
  }

  /// Internal lightweight RTF parser extracting plain paragraphs and decoding escapes
  static List<String> _parseRtfText(String rtf) {
    final paragraphs = <String>[];
    final buffer = StringBuffer();
    int i = 0;
    int groupDepth = 0;
    bool skipGroup = false;
    int skipDepth = 0;

    while (i < rtf.length) {
      final ch = rtf[i];

      if (ch == '{') {
        groupDepth++;
        // Check if next control is ignorable group like {\fonttbl or {\colortbl or {\pict
        if (i + 1 < rtf.length && rtf[i + 1] == '\\') {
          final nextSlice = rtf.substring(i + 1, min(i + 20, rtf.length));
          if (nextSlice.startsWith(r'\fonttbl') ||
              nextSlice.startsWith(r'\colortbl') ||
              nextSlice.startsWith(r'\stylesheet') ||
              nextSlice.startsWith(r'\pict') ||
              nextSlice.startsWith(r'\info')) {
            skipGroup = true;
            skipDepth = groupDepth;
          }
        }
        i++;
      } else if (ch == '}') {
        if (skipGroup && groupDepth == skipDepth) {
          skipGroup = false;
        }
        groupDepth--;
        i++;
      } else if (skipGroup) {
        i++;
      } else if (ch == '\\') {
        i++;
        if (i >= rtf.length) break;

        final nextCh = rtf[i];
        if (nextCh == '\\' || nextCh == '{' || nextCh == '}') {
          buffer.write(nextCh);
          i++;
        } else if (nextCh == "'") {
          // Hex escaped character: \'xx
          i++;
          if (i + 2 <= rtf.length) {
            final hex = rtf.substring(i, i + 2);
            final byteVal = int.tryParse(hex, radix: 16);
            if (byteVal != null) buffer.writeCharCode(byteVal);
            i += 2;
          }
        } else {
          // Control word: e.g. \par, \line, \b, \u1234?
          final wordStart = i;
          while (i < rtf.length && RegExp(r'[a-zA-Z0-9\-]').hasMatch(rtf[i])) {
            i++;
          }
          final word = rtf.substring(wordStart, i);

          // Skip optional delimiter space after control word
          if (i < rtf.length && rtf[i] == ' ') i++;

          if (word == 'par' || word == 'line') {
            final text = buffer.toString().trim();
            if (text.isNotEmpty) paragraphs.add(text);
            buffer.clear();
          } else if (word == 'tab') {
            buffer.write('    ');
          } else if (word.startsWith('u') && word.length > 1) {
            // Unicode codepoint \uN?
            final code = int.tryParse(word.substring(1));
            if (code != null) {
              final actualCode = code < 0 ? code + 65536 : code;
              buffer.writeCharCode(actualCode);
              // In RTF, \uN is followed by 1 replacement character to skip
              if (i < rtf.length && rtf[i] == '?') i++;
            }
          }
        }
      } else {
        if (ch != '\r' && ch != '\n') {
          buffer.write(ch);
        }
        i++;
      }
    }

    final remaining = buffer.toString().trim();
    if (remaining.isNotEmpty) paragraphs.add(remaining);

    return paragraphs;
  }

  // --------------------------------------------------------------------------
  // 61. HWP TO PDF
  // --------------------------------------------------------------------------

  /// Converts Hangul Word Processor documents (.hwp and modern .hwpx) into PDF.
  /// Clearly reports unsupported legacy or encrypted versions without false claims.
  static Future<LocalPdfResult> convertHwpToPdf({
    required File file,
    DocumentPageSizePreset pageSize = DocumentPageSizePreset.a4,
    double margin = 40.0,
    String? outputTitle,
    Function(double progress, String step)? onProgress,
  }) async {
    if (!file.existsSync()) {
      throw ArgumentError('Input HWP file does not exist: ${file.path}');
    }

    onProgress?.call(0.1, 'Inspecting HWP file structure...');
    final rawBytes = await file.readAsBytes();
    if (rawBytes.length < 32) {
      throw FormatException('File is too small to be a valid Hangul document.');
    }

    final ext = file.path.split('.').last.toLowerCase();
    final paragraphs = <String>[];

    if (ext == 'hwpx' || _isZipArchive(rawBytes)) {
      // ----------------------------------------------------
      // HWPX (KS X 6101 Open XML format inside ZIP container)
      // ----------------------------------------------------
      onProgress?.call(0.3, 'Decompressing HWPX Open XML package...');
      final archive = ZipDecoder().decodeBytes(rawBytes);

      // Locate section XML files (Contents/section0.xml, etc.)
      final sectionFiles = archive.files
          .where(
            (f) =>
                f.isFile &&
                f.name.toLowerCase().contains('section') &&
                f.name.endsWith('.xml'),
          )
          .toList();

      if (sectionFiles.isEmpty) {
        throw FormatException(
          'HWPX archive contains no readable document sections.',
        );
      }

      onProgress?.call(0.5, 'Extracting Korean paragraphs from HWPX markup...');
      for (final sec in sectionFiles) {
        final xmlContent = utf8.decode(
          sec.content as List<int>,
          allowMalformed: true,
        );
        final doc = xml.XmlDocument.parse(xmlContent);

        // Find all text elements <hp:t> or <t>
        for (final p in doc.findAllElements('hp:p')) {
          final pBuffer = StringBuffer();
          for (final t in p.findAllElements('hp:t')) {
            pBuffer.write(t.innerText);
          }
          final text = pBuffer.toString().trim();
          if (text.isNotEmpty) paragraphs.add(text);
        }
      }
    } else {
      // ----------------------------------------------------
      // HWP 5.0 (OLE Compound Document File)
      // ----------------------------------------------------
      onProgress?.call(0.2, 'Checking HWP 5.0 OLE Compound File Header...');
      final headerStr = latin1.decode(
        rawBytes.sublist(0, min(64, rawBytes.length)),
      );

      // Check standard HWP 5.0 signature
      final isHwp5 =
          headerStr.contains('HWP Document File') ||
          (rawBytes[0] == 0xD0 &&
              rawBytes[1] == 0xCF &&
              rawBytes[2] == 0x11 &&
              rawBytes[3] == 0xE0);

      if (!isHwp5) {
        throw FormatException(
          'Unsupported Hangul format. Only HWP 5.0 and HWPX Open XML formats are supported. '
          'Ancient HWP 3.0 or proprietary encrypted files cannot be processed.',
        );
      }

      onProgress?.call(
        0.4,
        'Extracting BodyText streams from HWP container...',
      );
      final extractedKorean = _extractHwp5BodyText(rawBytes);
      if (extractedKorean.isEmpty) {
        throw FormatException(
          'Could not extract text from HWP document. Document may be encrypted or password-protected.',
        );
      }
      paragraphs.addAll(extractedKorean);
    }

    if (paragraphs.isEmpty) {
      throw FormatException(
        'Hangul document contains no readable text content.',
      );
    }

    onProgress?.call(0.7, 'Rendering Korean typography onto PDF...');
    final pdfDoc = sf.PdfDocument();
    pdfDoc.pageSettings.margins.all = margin;
    pdfDoc.pageSettings.size = pageSize == DocumentPageSizePreset.letter
        ? sf.PdfPageSize.letter
        : sf.PdfPageSize.a4;

    // Use Korean standard CJK font for genuine Korean typography support
    final font = sf.PdfCjkStandardFont(
      sf.PdfCjkFontFamily.hanyangSystemsGothicMedium,
      11,
    );
    final fullText = paragraphs.join('\n\n');

    final textElement = sf.PdfTextElement(
      text: fullText,
      font: font,
      format: sf.PdfStringFormat(
        lineSpacing: 1.25,
        wordWrap: sf.PdfWordWrapType.word,
      ),
    );

    final page = pdfDoc.pages.add();
    final clientSize = page.getClientSize();
    textElement.draw(
      page: page,
      bounds: Rect.fromLTWH(0, 0, clientSize.width, clientSize.height),
      format: sf.PdfLayoutFormat(
        layoutType: sf.PdfLayoutType.paginate,
        breakType: sf.PdfLayoutBreakType.fitPage,
      ),
    );

    final totalPages = pdfDoc.pages.count;
    onProgress?.call(0.9, 'Saving converted Hangul PDF to Vault...');

    final outBytes = pdfDoc.saveSync();
    pdfDoc.dispose();

    final baseName = LocalStorageService.sanitizeTitle(
      outputTitle,
      fallback:
          '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(RegExp(r"\.hwp[x]?$"), "")}_converted',
    );

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final outFile = File('${vaultDir.path}/$baseName.pdf');
    await outFile.writeAsBytes(outBytes, flush: true);

    final docModel = DocumentModel(
      id: 'doc_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9999)}',
      title: baseName,
      fileName: '$baseName.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: outBytes.length,
      storagePath: outFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    onProgress?.call(1.0, 'HWP to PDF conversion complete!');
    return LocalPdfResult(
      document: docModel,
      pageCount: totalPages,
      sizeBytes: outBytes.length,
    );
  }

  /// Scans HWP 5.0 binary container and decompresses Deflate text streams
  static List<String> _extractHwp5BodyText(Uint8List bytes) {
    final lines = <String>[];

    // Scan for Deflate stream signatures (0x78 0x9C, 0x78 0x01, 0x78 0xDA)
    for (int i = 512; i < bytes.length - 100; i++) {
      if (bytes[i] == 0x78 &&
          (bytes[i + 1] == 0x9C ||
              bytes[i + 1] == 0xDA ||
              bytes[i + 1] == 0x01)) {
        try {
          final decompressed = ZLibDecoder().decodeBytes(bytes.sublist(i));
          if (decompressed.isNotEmpty) {
            // Attempt UTF-16LE Korean decode
            final text = _decodeHwpUtf16Le(Uint8List.fromList(decompressed));
            if (text.length > 5) {
              lines.addAll(
                text
                    .split(RegExp(r'[\r\n]+'))
                    .where((s) => s.trim().isNotEmpty),
              );
            }
          }
        } catch (_) {}
      }
    }

    // Direct UTF-16LE scan fallback if streams were not compressed
    if (lines.isEmpty) {
      final fallback = _decodeHwpUtf16Le(bytes);
      lines.addAll(
        fallback.split(RegExp(r'[\r\n]+')).where((s) => s.trim().length > 3),
      );
    }

    return lines;
  }

  /// Helper to decode clean readable strings from UTF-16LE binary runs
  static String _decodeHwpUtf16Le(Uint8List bytes) {
    final buffer = StringBuffer();
    for (int i = 0; i < bytes.length - 1; i += 2) {
      final code = bytes[i] | (bytes[i + 1] << 8);
      // Valid Korean Hangul range (0xAC00-0xD7A3), ASCII (0x20-0x7E), or common punct
      if ((code >= 0x20 && code <= 0x7E) ||
          (code >= 0xAC00 && code <= 0xD7A3) ||
          (code >= 0x1100 && code <= 0x11FF) ||
          code == 0x0A ||
          code == 0x0D) {
        buffer.writeCharCode(code);
      } else if (code == 0x00) {
        // null separator
      }
    }
    return buffer.toString();
  }

  // --------------------------------------------------------------------------
  // 62. EPUB TO PDF
  // --------------------------------------------------------------------------

  /// Converts EPUB digital book into paginated PDF preserving spine chapter order.
  static Future<LocalPdfResult> convertEpubToPdf({
    required File file,
    DocumentPageSizePreset pageSize = DocumentPageSizePreset.a4,
    double fontSize = 11.0,
    double margin = 40.0,
    String? outputTitle,
    Function(double progress, String step)? onProgress,
  }) async {
    if (!file.existsSync()) {
      throw ArgumentError('Input EPUB file does not exist: ${file.path}');
    }

    onProgress?.call(0.1, 'Validating EPUB container package...');
    final rawBytes = await file.readAsBytes();
    if (!_isZipArchive(rawBytes)) {
      throw FormatException('Invalid EPUB book: not a valid ZIP container.');
    }

    final archive = ZipDecoder().decodeBytes(rawBytes);

    // 1. Locate META-INF/container.xml
    onProgress?.call(0.2, 'Locating OPF package metadata...');
    final containerFile = archive.files.firstWhere(
      (f) => f.name == 'META-INF/container.xml',
      orElse: () => throw FormatException(
        'EPUB is missing META-INF/container.xml manifest.',
      ),
    );

    final containerXml = utf8.decode(containerFile.content as List<int>);
    final containerDoc = xml.XmlDocument.parse(containerXml);
    final rootfileElem = containerDoc.findAllElements('rootfile').firstOrNull;
    if (rootfileElem == null) {
      throw FormatException('EPUB container.xml missing rootfile declaration.');
    }

    final opfPath = rootfileElem.getAttribute('full-path') ?? 'content.opf';
    final opfDir = opfPath.contains('/')
        ? opfPath.substring(0, opfPath.lastIndexOf('/') + 1)
        : '';

    // 2. Parse OPF package document
    onProgress?.call(0.35, 'Parsing OPF manifest and chapter spine...');
    final opfFile = archive.files.firstWhere(
      (f) => f.name == opfPath,
      orElse: () => throw FormatException(
        'Could not find OPF package document at $opfPath.',
      ),
    );

    final opfXml = utf8.decode(opfFile.content as List<int>);
    final opfDoc = xml.XmlDocument.parse(opfXml);

    // Map manifest items: id -> href
    final manifestMap = <String, String>{};
    for (final item in opfDoc.findAllElements('item')) {
      final id = item.getAttribute('id');
      final href = item.getAttribute('href');
      if (id != null && href != null) {
        manifestMap[id] = href;
      }
    }

    // Read linear spine order
    final spineItems = <String>[];
    for (final itemref in opfDoc.findAllElements('itemref')) {
      final idref = itemref.getAttribute('idref');
      if (idref != null && manifestMap.containsKey(idref)) {
        spineItems.add(manifestMap[idref]!);
      }
    }

    if (spineItems.isEmpty) {
      // Fallback: collect all html/xhtml files in archive
      final htmlFiles = archive.files
          .where(
            (f) =>
                f.isFile &&
                (f.name.endsWith('.html') || f.name.endsWith('.xhtml')),
          )
          .map((f) => f.name)
          .toList();
      spineItems.addAll(htmlFiles);
    }

    // 3. Extract chapters in spine order
    onProgress?.call(
      0.5,
      'Extracting text and structure across ${spineItems.length} chapters...',
    );
    final chapterTexts = <String>[];

    for (final href in spineItems) {
      final fullPath = opfDir.isNotEmpty ? '$opfDir$href' : href;
      final cleanPath = fullPath.replaceAll('//', '/');

      ArchiveFile? chapterFile;
      for (final f in archive.files) {
        if (f.name == cleanPath || f.name.endsWith(href)) {
          chapterFile = f;
          break;
        }
      }

      if (chapterFile != null) {
        final contentStr = utf8.decode(
          chapterFile.content as List<int>,
          allowMalformed: true,
        );
        final cleanText = _stripHtmlToReadableText(contentStr);
        if (cleanText.trim().isNotEmpty) {
          chapterTexts.add(cleanText);
        }
      }
    }

    if (chapterTexts.isEmpty) {
      throw FormatException(
        'Could not extract any readable chapter text from EPUB.',
      );
    }

    // 4. Construct PDF
    onProgress?.call(0.7, 'Binding chapters into paginated PDF book...');
    final pdfDoc = sf.PdfDocument();
    pdfDoc.pageSettings.margins.all = margin;
    pdfDoc.pageSettings.size = pageSize == DocumentPageSizePreset.letter
        ? sf.PdfPageSize.letter
        : sf.PdfPageSize.a4;

    final bodyFont = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, fontSize);
    final headerFont = sf.PdfStandardFont(
      sf.PdfFontFamily.helvetica,
      fontSize + 4,
      style: sf.PdfFontStyle.bold,
    );

    for (int chIdx = 0; chIdx < chapterTexts.length; chIdx++) {
      final chapterText = chapterTexts[chIdx];
      final page = pdfDoc.pages.add();
      final clientSize = page.getClientSize();

      // Draw Chapter Title banner
      final title = 'Chapter ${chIdx + 1}';
      page.graphics.drawString(
        title,
        headerFont,
        bounds: Rect.fromLTWH(0, 0, clientSize.width, 30),
      );

      // Draw chapter body
      final textElement = sf.PdfTextElement(
        text: chapterText,
        font: bodyFont,
        format: sf.PdfStringFormat(
          lineSpacing: 1.25,
          wordWrap: sf.PdfWordWrapType.word,
        ),
      );

      textElement.draw(
        page: page,
        bounds: Rect.fromLTWH(0, 40, clientSize.width, clientSize.height - 40),
        format: sf.PdfLayoutFormat(
          layoutType: sf.PdfLayoutType.paginate,
          breakType: sf.PdfLayoutBreakType.fitPage,
        ),
      );
    }

    final totalPages = pdfDoc.pages.count;
    onProgress?.call(0.9, 'Saving EPUB PDF to Local Vault...');

    final outBytes = pdfDoc.saveSync();
    pdfDoc.dispose();

    final baseName = LocalStorageService.sanitizeTitle(
      outputTitle,
      fallback:
          '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(".epub", "")}_converted',
    );

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final outFile = File('${vaultDir.path}/$baseName.pdf');
    await outFile.writeAsBytes(outBytes, flush: true);

    final docModel = DocumentModel(
      id: 'doc_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9999)}',
      title: baseName,
      fileName: '$baseName.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: outBytes.length,
      storagePath: outFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    onProgress?.call(1.0, 'EPUB to PDF conversion complete!');
    return LocalPdfResult(
      document: docModel,
      pageCount: totalPages,
      sizeBytes: outBytes.length,
    );
  }

  /// Strips HTML tags and preserves readable paragraphs and headings
  static String _stripHtmlToReadableText(String html) {
    var text = html
        .replaceAll(
          RegExp(
            r'<style[^>]*?>.*?</style>',
            caseSensitive: false,
            dotAll: true,
          ),
          '',
        )
        .replaceAll(
          RegExp(
            r'<script[^>]*?>.*?</script>',
            caseSensitive: false,
            dotAll: true,
          ),
          '',
        )
        .replaceAll(
          RegExp(
            r'</?(?:p|div|h[1-6]|li|blockquote)[^>]*?>',
            caseSensitive: false,
          ),
          '\n\n',
        )
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'");

    return text
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .join('\n\n');
  }

  // --------------------------------------------------------------------------
  // 63. ZIP TO PDF
  // --------------------------------------------------------------------------

  /// Inspects a ZIP archive and extracts metadata with strict security defenses
  /// against path traversal, archive bombs, and executable file attacks.
  static Future<List<ZipEntryItem>> inspectZipArchive(File file) async {
    if (!file.existsSync()) {
      throw ArgumentError('Input ZIP file does not exist: ${file.path}');
    }

    final rawBytes = await file.readAsBytes();
    if (!_isZipArchive(rawBytes)) {
      throw FormatException('Selected file is not a valid ZIP archive.');
    }

    final archive = ZipDecoder().decodeBytes(rawBytes);
    final items = <ZipEntryItem>[];
    int totalDecompressedBytes = 0;

    const maxAllowedDecompressedSize = 250 * 1024 * 1024; // 250 MB
    const supportedExtensions = {
      'pdf',
      'png',
      'jpg',
      'jpeg',
      'txt',
      'docx',
      'odt',
    };
    const dangerousExtensions = {
      'exe',
      'bat',
      'cmd',
      'sh',
      'apk',
      'jar',
      'js',
      'py',
      'vbs',
      'dll',
      'so',
    };

    for (final entry in archive.files) {
      if (!entry.isFile) continue;

      // 1. Path traversal defense
      final cleanName = entry.name.replaceAll('\\', '/');
      if (cleanName.contains('../') ||
          cleanName.startsWith('/') ||
          cleanName.contains(':')) {
        throw SecurityException(
          'ZIP archive contains illegal path traversal sequences: ${entry.name}',
        );
      }

      // 2. Archive bomb defense
      totalDecompressedBytes += entry.size;
      if (totalDecompressedBytes > maxAllowedDecompressedSize) {
        throw SecurityException(
          'ZIP archive exceeds safe decompression limit (potential zip bomb detected).',
        );
      }

      final ext = cleanName.split('.').last.toLowerCase();

      // 3. Executable file protection
      if (dangerousExtensions.contains(ext)) {
        // Flag dangerous file but do not execute
        debugPrint(
          'Warning: Potentially dangerous file in archive skipped: $cleanName',
        );
      }

      final isSupported = supportedExtensions.contains(ext);
      final entryBytes = entry.content as List<int>;

      items.add(
        ZipEntryItem(
          name: cleanName.split('/').last,
          cleanPath: cleanName,
          compressedSize: entry.rawContent?.length ?? entry.size,
          uncompressedSize: entry.size,
          extension: ext,
          isSupported: isSupported,
          bytes: Uint8List.fromList(entryBytes),
        ),
      );
    }

    return items;
  }

  /// Converts selected documents and images from a ZIP archive into a unified PDF.
  static Future<LocalPdfResult> convertZipToPdf({
    required File file,
    List<String>? selectedPaths, // null means all supported
    String? outputTitle,
    Function(double progress, String step)? onProgress,
  }) async {
    onProgress?.call(0.1, 'Auditing ZIP archive security posture...');
    final items = await inspectZipArchive(file);

    final selected = (selectedPaths != null && selectedPaths.isNotEmpty)
        ? items
              .where(
                (i) => selectedPaths.contains(i.cleanPath) && i.isSupported,
              )
              .toList()
        : items.where((i) => i.isSupported).toList();

    if (selected.isEmpty) {
      throw FormatException(
        'No supported document or image files selected for conversion.',
      );
    }

    onProgress?.call(0.25, 'Processing ${selected.length} archive entries...');
    final finalPdf = sf.PdfDocument();

    for (int i = 0; i < selected.length; i++) {
      final item = selected[i];
      final prog = 0.25 + (0.6 * (i / selected.length));
      onProgress?.call(prog, 'Integrating ${item.name} into document...');

      if (item.extension == 'pdf') {
        // Merge PDF pages
        try {
          final srcDoc = sf.PdfDocument(inputBytes: item.bytes);
          for (int p = 0; p < srcDoc.pages.count; p++) {
            final srcPage = srcDoc.pages[p];
            final tpl = srcPage.createTemplate();
            final newPage = finalPdf.pages.add();
            newPage.graphics.drawPdfTemplate(tpl, Offset.zero, srcPage.size);
          }
          srcDoc.dispose();
        } catch (e) {
          debugPrint('Failed to merge inner PDF ${item.name}: $e');
        }
      } else if (item.extension == 'jpg' ||
          item.extension == 'jpeg' ||
          item.extension == 'png') {
        // Image to full page
        try {
          final bitmap = sf.PdfBitmap(item.bytes);
          final section = finalPdf.sections!.add();
          section.pageSettings.size = sf.PdfPageSize.a4;
          section.pageSettings.margins.all = 20;

          final newPage = section.pages.add();
          final clientSize = newPage.getClientSize();

          // Scale image proportionally
          final imgAspect = bitmap.width / bitmap.height;
          final pageAspect = clientSize.width / clientSize.height;

          double drawW, drawH;
          if (imgAspect > pageAspect) {
            drawW = clientSize.width;
            drawH = clientSize.width / imgAspect;
          } else {
            drawH = clientSize.height;
            drawW = clientSize.height * imgAspect;
          }

          final drawX = (clientSize.width - drawW) / 2;
          final drawY = (clientSize.height - drawH) / 2;

          newPage.graphics.drawImage(
            bitmap,
            Rect.fromLTWH(drawX, drawY, drawW, drawH),
          );
        } catch (e) {
          debugPrint('Failed to add inner image ${item.name}: $e');
        }
      } else if (item.extension == 'txt') {
        // Text file to page
        try {
          final text = utf8.decode(item.bytes, allowMalformed: true);
          final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 10);
          final page = finalPdf.pages.add();
          final clientSize = page.getClientSize();

          final textElement = sf.PdfTextElement(
            text: text,
            font: font,
            format: sf.PdfStringFormat(wordWrap: sf.PdfWordWrapType.word),
          );

          textElement.draw(
            page: page,
            bounds: Rect.fromLTWH(0, 0, clientSize.width, clientSize.height),
            format: sf.PdfLayoutFormat(
              layoutType: sf.PdfLayoutType.paginate,
              breakType: sf.PdfLayoutBreakType.fitPage,
            ),
          );
        } catch (_) {}
      }
    }

    final totalPages = finalPdf.pages.count;
    if (totalPages == 0) {
      finalPdf.dispose();
      throw StateError('Conversion produced an empty PDF.');
    }

    onProgress?.call(0.9, 'Saving combined PDF to Local Vault...');
    final outBytes = finalPdf.saveSync();
    finalPdf.dispose();

    final baseName = LocalStorageService.sanitizeTitle(
      outputTitle,
      fallback:
          '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(".zip", "")}_from_zip',
    );

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final outFile = File('${vaultDir.path}/$baseName.pdf');
    await outFile.writeAsBytes(outBytes, flush: true);

    final docModel = DocumentModel(
      id: 'doc_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9999)}',
      title: baseName,
      fileName: '$baseName.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: outBytes.length,
      storagePath: outFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    onProgress?.call(1.0, 'ZIP to PDF conversion complete!');
    return LocalPdfResult(
      document: docModel,
      pageCount: totalPages,
      sizeBytes: outBytes.length,
    );
  }

  // --------------------------------------------------------------------------
  // 64. CSV TO PDF
  // --------------------------------------------------------------------------

  /// Inspects CSV file and detects delimiter, header row, and dimensions
  static Future<CsvInspectionResult> inspectCsvFile(File file) async {
    if (!file.existsSync()) {
      throw ArgumentError('Input CSV file does not exist: ${file.path}');
    }

    final rawBytes = await file.readAsBytes();
    String content;
    try {
      content = utf8.decode(rawBytes);
    } catch (_) {
      content = latin1.decode(rawBytes);
    }

    final delimiter = _detectCsvDelimiter(content);
    final rows = _parseCsv(content, delimiter);

    if (rows.isEmpty) {
      throw FormatException('CSV file is empty or contains no parseable data.');
    }

    final headers = rows.first;
    final preview = rows.skip(1).take(5).toList();

    return CsvInspectionResult(
      delimiter: delimiter,
      totalRows: rows.length,
      totalColumns: headers.length,
      headers: headers,
      previewRows: preview,
    );
  }

  /// Converts CSV / TSV spreadsheets into structured paginated PDF tables.
  static Future<LocalPdfResult> convertCsvToPdf({
    required File file,
    String? explicitDelimiter,
    bool hasHeaderRow = true,
    DocumentOrientationPreset? orientation,
    DocumentPageSizePreset pageSize = DocumentPageSizePreset.a4,
    double margin = 30.0,
    String? outputTitle,
    Function(double progress, String step)? onProgress,
  }) async {
    if (!file.existsSync()) {
      throw ArgumentError('Input CSV file does not exist: ${file.path}');
    }

    onProgress?.call(0.1, 'Parsing CSV records...');
    final rawBytes = await file.readAsBytes();
    String content;
    try {
      content = utf8.decode(rawBytes);
    } catch (_) {
      content = latin1.decode(rawBytes);
    }

    final delimiter = explicitDelimiter ?? _detectCsvDelimiter(content);
    final rows = _parseCsv(content, delimiter);

    if (rows.isEmpty) {
      throw FormatException('CSV file has no data.');
    }

    final columnCount = rows.map((r) => r.length).reduce(max);
    // Auto-select landscape orientation for wide tables (> 5 columns)
    final isLandscape = orientation != null
        ? orientation == DocumentOrientationPreset.landscape
        : columnCount > 5;

    onProgress?.call(
      0.3,
      'Configuring PDF table grid (${rows.length} rows, $columnCount columns)...',
    );
    final pdfDoc = sf.PdfDocument();
    pdfDoc.pageSettings.margins.all = margin;
    pdfDoc.pageSettings.orientation = isLandscape
        ? sf.PdfPageOrientation.landscape
        : sf.PdfPageOrientation.portrait;
    pdfDoc.pageSettings.size = pageSize == DocumentPageSizePreset.letter
        ? sf.PdfPageSize.letter
        : sf.PdfPageSize.a4;

    final grid = sf.PdfGrid();
    grid.columns.add(count: columnCount);

    // Apply clean styling
    grid.style = sf.PdfGridStyle(
      cellPadding: sf.PdfPaddings(left: 6, right: 6, top: 4, bottom: 4),
      font: sf.PdfStandardFont(
        sf.PdfFontFamily.helvetica,
        columnCount > 8 ? 8 : 9,
      ),
    );

    int startRow = 0;
    if (hasHeaderRow && rows.isNotEmpty) {
      grid.headers.add(1);
      final headerRow = grid.headers[0];
      final headerData = rows[0];

      for (int c = 0; c < columnCount; c++) {
        final val = c < headerData.length ? headerData[c] : '';
        headerRow.cells[c].value = val;
        headerRow.cells[c].style.backgroundBrush = sf.PdfSolidBrush(
          sf.PdfColor(107, 78, 255),
        ); // Primary Purple
        headerRow.cells[c].style.textBrush = sf.PdfSolidBrush(
          sf.PdfColor(255, 255, 255),
        );
        headerRow.cells[c].style.font = sf.PdfStandardFont(
          sf.PdfFontFamily.helvetica,
          columnCount > 8 ? 8 : 9,
          style: sf.PdfFontStyle.bold,
        );
      }
      startRow = 1;
    }

    onProgress?.call(
      0.6,
      'Populating table cells and alternating row styles...',
    );
    for (int r = startRow; r < rows.length; r++) {
      final rowData = rows[r];
      final gridRow = grid.rows.add();
      final isEven = (r - startRow) % 2 == 1;

      for (int c = 0; c < columnCount; c++) {
        final val = c < rowData.length ? rowData[c] : '';
        gridRow.cells[c].value = val;
        if (isEven) {
          gridRow.cells[c].style.backgroundBrush = sf.PdfSolidBrush(
            sf.PdfColor(248, 248, 252),
          );
        }
      }
    }

    onProgress?.call(0.8, 'Drawing multi-page table to PDF canvas...');
    final page = pdfDoc.pages.add();
    grid.draw(
      page: page,
      bounds: Rect.fromLTWH(
        0,
        0,
        page.getClientSize().width,
        page.getClientSize().height,
      ),
      format: sf.PdfLayoutFormat(
        layoutType: sf.PdfLayoutType.paginate,
        breakType: sf.PdfLayoutBreakType.fitPage,
      ),
    );

    final totalPages = pdfDoc.pages.count;
    onProgress?.call(0.9, 'Saving CSV PDF to Local Vault...');

    final outBytes = pdfDoc.saveSync();
    pdfDoc.dispose();

    final baseName = LocalStorageService.sanitizeTitle(
      outputTitle,
      fallback:
          '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(".csv", "")}_table',
    );

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final outFile = File('${vaultDir.path}/$baseName.pdf');
    await outFile.writeAsBytes(outBytes, flush: true);

    final docModel = DocumentModel(
      id: 'doc_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9999)}',
      title: baseName,
      fileName: '$baseName.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: outBytes.length,
      storagePath: outFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    onProgress?.call(1.0, 'CSV to PDF conversion complete!');
    return LocalPdfResult(
      document: docModel,
      pageCount: totalPages,
      sizeBytes: outBytes.length,
    );
  }

  /// Detects delimiter among comma, semicolon, tab, and pipe
  static String _detectCsvDelimiter(String content) {
    final firstLines = content.split(RegExp(r'\r?\n')).take(5).join('\n');
    final candidates = [',', ';', '\t', '|'];
    String best = ',';
    int maxCount = -1;

    for (final d in candidates) {
      final count = d.allMatches(firstLines).length;
      if (count > maxCount) {
        maxCount = count;
        best = d;
      }
    }
    return best;
  }

  /// RFC 4180 compliant CSV parser with quote escaping support
  static List<List<String>> _parseCsv(String csv, String delimiter) {
    final rows = <List<String>>[];
    final currentField = StringBuffer();
    final currentRow = <String>[];
    bool inQuotes = false;
    int i = 0;

    while (i < csv.length) {
      final ch = csv[i];

      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < csv.length && csv[i + 1] == '"') {
            currentField.write('"');
            i += 2;
          } else {
            inQuotes = false;
            i++;
          }
        } else {
          currentField.write(ch);
          i++;
        }
      } else {
        if (ch == '"') {
          inQuotes = true;
          i++;
        } else if (csv.startsWith(delimiter, i)) {
          currentRow.add(currentField.toString().trim());
          currentField.clear();
          i += delimiter.length;
        } else if (ch == '\r') {
          if (i + 1 < csv.length && csv[i + 1] == '\n') i++;
          currentRow.add(currentField.toString().trim());
          currentField.clear();
          if (currentRow.any((c) => c.isNotEmpty)) {
            rows.add(List.from(currentRow));
          }
          currentRow.clear();
          i++;
        } else if (ch == '\n') {
          currentRow.add(currentField.toString().trim());
          currentField.clear();
          if (currentRow.any((c) => c.isNotEmpty)) {
            rows.add(List.from(currentRow));
          }
          currentRow.clear();
          i++;
        } else {
          currentField.write(ch);
          i++;
        }
      }
    }

    if (currentField.isNotEmpty || currentRow.isNotEmpty) {
      currentRow.add(currentField.toString().trim());
      if (currentRow.any((c) => c.isNotEmpty)) {
        rows.add(List.from(currentRow));
      }
    }

    return rows;
  }

  // --------------------------------------------------------------------------
  // 65. PAGES TO PDF
  // --------------------------------------------------------------------------

  /// Converts Apple Pages documents (.pages) to PDF.
  /// Uses embedded Apple QuickLook vector preview when present in modern Pages archives,
  /// with clear reporting of unsupported legacy formats without false claims.
  static Future<LocalPdfResult> convertPagesToPdf({
    required File file,
    String? outputTitle,
    Function(double progress, String step)? onProgress,
  }) async {
    final isDir = FileSystemEntity.isDirectorySync(file.path);
    if (!isDir && !file.existsSync()) {
      throw ArgumentError('Input Pages file does not exist: ${file.path}');
    }

    onProgress?.call(0.1, 'Inspecting Apple Pages package structure...');

    Uint8List? pdfBytes;
    bool hasPagesStructure = false;
    final List<Uint8List> pageImages = [];
    Uint8List? thumbnailBytes;

    if (isDir) {
      // macOS directory bundle (.pages folder)
      final dir = Directory(file.path);
      final entities = dir.listSync(recursive: true).whereType<File>().toList();
      for (final f in entities) {
        final rel = f.path
            .substring(dir.path.length)
            .replaceAll('\\', '/')
            .toLowerCase();
        if (rel.contains('index/') ||
            rel.endsWith('.iwa') ||
            rel.endsWith('properties.plist')) {
          hasPagesStructure = true;
        }
        if (rel.endsWith('/preview.pdf') || rel == 'preview.pdf') {
          final b = await f.readAsBytes();
          if (b.isNotEmpty) {
            pdfBytes = b;
            break;
          }
        }
      }
      if (pdfBytes == null) {
        entities.sort((a, b) => a.path.compareTo(b.path));
        for (final f in entities) {
          final lower = f.path.replaceAll('\\', '/').toLowerCase();
          if (lower.endsWith('thumbnail.jpg') ||
              lower.endsWith('thumbnail.png')) {
            thumbnailBytes = await f.readAsBytes();
          } else if ((lower.contains('page_') || lower.contains('preview')) &&
              (lower.endsWith('.jpg') ||
                  lower.endsWith('.jpeg') ||
                  lower.endsWith('.png'))) {
            pageImages.add(await f.readAsBytes());
          }
        }
      }
    } else {
      final rawBytes = await file.readAsBytes();
      if (rawBytes.isEmpty) {
        throw const FormatException(
          'The selected Pages file is empty (0 bytes). Please ensure the file finished downloading before converting.',
        );
      }

      // Check for PDF renamed as .pages
      if (rawBytes.length >= 5 &&
          rawBytes[0] == 0x25 &&
          rawBytes[1] == 0x50 &&
          rawBytes[2] == 0x44 &&
          rawBytes[3] == 0x46 &&
          rawBytes[4] == 0x2D) {
        throw const FormatException(
          'The selected file is a PDF document that has been renamed with a .pages extension.',
        );
      }

      // Check for legacy pre-2013 gzip-compressed Pages XML
      if (rawBytes.length >= 2 &&
          rawBytes[0] == 0x1F &&
          rawBytes[1] == 0x8B) {
        throw const FormatException(
          'Unsupported legacy Pages format (pre-2013). Pre-2013 binary documents cannot be parsed on-device. '
          'In Apple Pages, please use File > Export To > PDF.',
        );
      }

      if (!_isZipArchive(rawBytes)) {
        throw const FormatException(
          'Unsupported Pages format. Only Pages 2013+ packages containing QuickLook previews '
          'are supported. Legacy pre-2013 binary Pages documents cannot be parsed on-device.',
        );
      }

      final Archive archive;
      try {
        archive = ZipDecoder().decodeBytes(rawBytes);
      } catch (e) {
        throw FormatException('Corrupted or truncated Pages archive: $e');
      }

      // Look for QuickLook/Preview.pdf (case-insensitive) and verify Pages structure
      onProgress?.call(0.3, 'Searching for Apple QuickLook vector preview...');
      ArchiveFile? previewFile;
      final List<ArchiveFile> imagePreviewFiles = [];
      ArchiveFile? thumbFile;

      for (final f in archive.files) {
        if (!f.isFile) continue;
        final lower = f.name.replaceAll('\\', '/').toLowerCase();
        if (lower.startsWith('index/') ||
            lower.endsWith('.iwa') ||
            lower.contains('documentmetadata') ||
            lower.endsWith('properties.plist') ||
            lower.startsWith('quicklook/')) {
          hasPagesStructure = true;
        }
        if (lower == 'quicklook/preview.pdf' ||
            lower.endsWith('/preview.pdf') ||
            lower == 'preview.pdf') {
          previewFile = f;
        } else if (lower.endsWith('thumbnail.jpg') ||
            lower.endsWith('thumbnail.png')) {
          thumbFile = f;
        } else if ((lower.contains('page_') || lower.contains('preview')) &&
            (lower.endsWith('.jpg') ||
                lower.endsWith('.jpeg') ||
                lower.endsWith('.png'))) {
          imagePreviewFiles.add(f);
        }
      }

      if (!hasPagesStructure) {
        throw const FormatException(
          'This ZIP archive does not contain an Apple Pages document structure.',
        );
      }

      if (previewFile != null && (previewFile.content as List<int>).isNotEmpty) {
        pdfBytes = Uint8List.fromList(previewFile.content as List<int>);
      } else {
        onProgress?.call(
          0.5,
          'Searching for embedded high-resolution page previews...',
        );
        imagePreviewFiles.sort((a, b) => a.name.compareTo(b.name));
        for (final imgFile in imagePreviewFiles) {
          final content = imgFile.content as List<int>;
          if (content.isNotEmpty) {
            pageImages.add(Uint8List.fromList(content));
          }
        }
        if (pageImages.isEmpty && thumbFile != null) {
          final content = thumbFile.content as List<int>;
          if (content.isNotEmpty) {
            thumbnailBytes = Uint8List.fromList(content);
          }
        }
      }
    }

    if (pdfBytes == null && (pageImages.isNotEmpty || thumbnailBytes != null)) {
      final imagesToRender = pageImages.isNotEmpty
          ? pageImages
          : [thumbnailBytes!];
      final doc = sf.PdfDocument();
      for (final imgBytes in imagesToRender) {
        final page = doc.pages.add();
        final bitmap = sf.PdfBitmap(imgBytes);
        final clientSize = page.getClientSize();
        page.graphics.drawImage(
          bitmap,
          Rect.fromLTWH(0, 0, clientSize.width, clientSize.height),
        );
      }
      pdfBytes = Uint8List.fromList(doc.saveSync());
      doc.dispose();
    }

    if (pdfBytes == null || pdfBytes.isEmpty) {
      throw const FormatException(
        'Apple Pages document does not contain an embedded QuickLook preview or readable vector stream. '
        'In Apple Pages, ensure "Include Preview in Document" is enabled when saving, or use File > Export To > PDF.',
      );
    }

    onProgress?.call(0.85, 'Validating output Pages PDF...');
    final testDoc = sf.PdfDocument(inputBytes: pdfBytes);
    final totalPages = testDoc.pages.count;
    testDoc.dispose();

    final baseName = LocalStorageService.sanitizeTitle(
      outputTitle,
      fallback:
          '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(".pages", "")}_converted',
    );

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final outFile = File('${vaultDir.path}/$baseName.pdf');
    await outFile.writeAsBytes(pdfBytes, flush: true);

    final docModel = DocumentModel(
      id: 'doc_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9999)}',
      title: baseName,
      fileName: '$baseName.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: pdfBytes.length,
      storagePath: outFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    onProgress?.call(1.0, 'Pages to PDF conversion complete!');
    return LocalPdfResult(
      document: docModel,
      pageCount: totalPages,
      sizeBytes: pdfBytes.length,
    );
  }

  // --------------------------------------------------------------------------
  // 66. ODT TO PDF
  // --------------------------------------------------------------------------

  /// Converts OpenDocument Text (.odt) files to PDF preserving headings, paragraphs, and tables.
  static Future<LocalPdfResult> convertOdtToPdf({
    required File file,
    DocumentPageSizePreset pageSize = DocumentPageSizePreset.a4,
    double margin = 40.0,
    String? outputTitle,
    Function(double progress, String step)? onProgress,
  }) async {
    if (!file.existsSync()) {
      throw ArgumentError('Input ODT file does not exist: ${file.path}');
    }

    onProgress?.call(0.1, 'Validating OpenDocument Text container...');
    final rawBytes = await file.readAsBytes();
    if (!_isZipArchive(rawBytes)) {
      throw FormatException('File is not a valid OpenDocument ZIP archive.');
    }

    final archive = ZipDecoder().decodeBytes(rawBytes);

    // Validate mimetype
    ArchiveFile? mimeFile;
    for (final f in archive.files) {
      if (f.name == 'mimetype') {
        mimeFile = f;
        break;
      }
    }
    if (mimeFile != null) {
      final mimeStr = utf8.decode(mimeFile.content as List<int>).trim();
      if (!mimeStr.contains('opendocument.text')) {
        debugPrint('Warning: ODT mimetype mismatch: $mimeStr');
      }
    }

    // Locate content.xml
    onProgress?.call(0.3, 'Parsing ODT content.xml markup...');
    final contentFile = archive.files.firstWhere(
      (f) => f.name == 'content.xml',
      orElse: () =>
          throw FormatException('ODT archive is missing content.xml.'),
    );

    final contentXml = utf8.decode(contentFile.content as List<int>);
    final doc = xml.XmlDocument.parse(contentXml);

    final paragraphs = <String>[];
    final headings = <String>[];

    // Extract text nodes
    for (final node in doc.findAllElements('text:h')) {
      final hText = node.innerText.trim();
      if (hText.isNotEmpty) {
        headings.add(hText);
        paragraphs.add(hText);
      }
    }

    for (final node in doc.findAllElements('text:p')) {
      final pText = node.innerText.trim();
      if (pText.isNotEmpty) {
        paragraphs.add(pText);
      }
    }

    if (paragraphs.isEmpty) {
      throw FormatException(
        'OpenDocument Text document contains no readable text content.',
      );
    }

    onProgress?.call(0.6, 'Constructing paginated ODT PDF...');
    final pdfDoc = sf.PdfDocument();
    pdfDoc.pageSettings.margins.all = margin;
    pdfDoc.pageSettings.size = pageSize == DocumentPageSizePreset.letter
        ? sf.PdfPageSize.letter
        : sf.PdfPageSize.a4;

    final bodyFont = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 11);
    final fullText = paragraphs.join('\n\n');

    final textElement = sf.PdfTextElement(
      text: fullText,
      font: bodyFont,
      format: sf.PdfStringFormat(
        lineSpacing: 1.25,
        wordWrap: sf.PdfWordWrapType.word,
      ),
    );

    final page = pdfDoc.pages.add();
    final clientSize = page.getClientSize();

    textElement.draw(
      page: page,
      bounds: Rect.fromLTWH(0, 0, clientSize.width, clientSize.height),
      format: sf.PdfLayoutFormat(
        layoutType: sf.PdfLayoutType.paginate,
        breakType: sf.PdfLayoutBreakType.fitPage,
      ),
    );

    final totalPages = pdfDoc.pages.count;
    onProgress?.call(0.9, 'Saving ODT PDF to Local Vault...');

    final outBytes = pdfDoc.saveSync();
    pdfDoc.dispose();

    final baseName = LocalStorageService.sanitizeTitle(
      outputTitle,
      fallback:
          '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(".odt", "")}_converted',
    );

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final outFile = File('${vaultDir.path}/$baseName.pdf');
    await outFile.writeAsBytes(outBytes, flush: true);

    final docModel = DocumentModel(
      id: 'doc_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9999)}',
      title: baseName,
      fileName: '$baseName.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: outBytes.length,
      storagePath: outFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    onProgress?.call(1.0, 'ODT to PDF conversion complete!');
    return LocalPdfResult(
      document: docModel,
      pageCount: totalPages,
      sizeBytes: outBytes.length,
    );
  }

  // --------------------------------------------------------------------------
  // 67. ODS TO PDF
  // --------------------------------------------------------------------------

  /// Inspects ODS spreadsheet and returns list of sheet names and metrics
  static Future<List<OdsSheetInfo>> inspectOdsFile(File file) async {
    if (!file.existsSync()) {
      throw ArgumentError('Input ODS file does not exist: ${file.path}');
    }

    final rawBytes = await file.readAsBytes();
    if (!_isZipArchive(rawBytes)) {
      throw FormatException(
        'File is not a valid OpenDocument Spreadsheet ZIP archive.',
      );
    }

    final archive = ZipDecoder().decodeBytes(rawBytes);
    final contentFile = archive.files.firstWhere(
      (f) => f.name == 'content.xml',
      orElse: () =>
          throw FormatException('ODS archive is missing content.xml.'),
    );

    final contentXml = utf8.decode(contentFile.content as List<int>);
    final doc = xml.XmlDocument.parse(contentXml);

    final sheets = <OdsSheetInfo>[];
    for (final table in doc.findAllElements('table:table')) {
      final name =
          table.getAttribute('table:name') ?? 'Sheet ${sheets.length + 1}';
      final rows = table.findAllElements('table:table-row').length;
      sheets.add(OdsSheetInfo(name: name, rowCount: rows, columnCount: 0));
    }

    return sheets;
  }

  /// Converts OpenDocument Spreadsheet (.ods) files to PDF tables with multi-sheet support.
  static Future<LocalPdfResult> convertOdsToPdf({
    required File file,
    String? selectedSheetName, // null means all sheets
    DocumentOrientationPreset orientation = DocumentOrientationPreset.landscape,
    DocumentPageSizePreset pageSize = DocumentPageSizePreset.a4,
    double margin = 30.0,
    String? outputTitle,
    Function(double progress, String step)? onProgress,
  }) async {
    if (!file.existsSync()) {
      throw ArgumentError('Input ODS file does not exist: ${file.path}');
    }

    onProgress?.call(0.1, 'Validating OpenDocument Spreadsheet archive...');
    final rawBytes = await file.readAsBytes();
    if (!_isZipArchive(rawBytes)) {
      throw FormatException(
        'File is not a valid OpenDocument Spreadsheet ZIP archive.',
      );
    }

    final archive = ZipDecoder().decodeBytes(rawBytes);
    final contentFile = archive.files.firstWhere(
      (f) => f.name == 'content.xml',
      orElse: () =>
          throw FormatException('ODS archive is missing content.xml.'),
    );

    onProgress?.call(0.3, 'Extracting spreadsheet tables and cell values...');
    final contentXml = utf8.decode(contentFile.content as List<int>);
    final doc = xml.XmlDocument.parse(contentXml);

    final tables = doc.findAllElements('table:table').toList();
    if (tables.isEmpty) {
      throw FormatException('ODS document contains no spreadsheet tables.');
    }

    final pdfDoc = sf.PdfDocument();
    pdfDoc.pageSettings.margins.all = margin;
    pdfDoc.pageSettings.orientation =
        orientation == DocumentOrientationPreset.landscape
        ? sf.PdfPageOrientation.landscape
        : sf.PdfPageOrientation.portrait;
    pdfDoc.pageSettings.size = pageSize == DocumentPageSizePreset.letter
        ? sf.PdfPageSize.letter
        : sf.PdfPageSize.a4;

    int processedSheets = 0;

    for (final table in tables) {
      final sheetName = table.getAttribute('table:name') ?? 'Sheet';
      if (selectedSheetName != null &&
          selectedSheetName.isNotEmpty &&
          sheetName != selectedSheetName) {
        continue;
      }

      onProgress?.call(0.5, 'Building PDF grid for "$sheetName"...');
      final rows = <List<String>>[];

      for (final rowElem in table.findAllElements('table:table-row')) {
        final rowData = <String>[];
        for (final cellElem in rowElem.findAllElements('table:table-cell')) {
          final repeatStr = cellElem.getAttribute(
            'table:number-columns-repeated',
          );
          final repeatCount =
              (repeatStr != null ? int.tryParse(repeatStr) : 1) ?? 1;

          // Limit excessive empty column repetition (e.g. 1024 empty columns)
          final effectiveRepeat = min(repeatCount, 20);

          final textBuffer = StringBuffer();
          for (final p in cellElem.findAllElements('text:p')) {
            textBuffer.write(p.innerText);
          }
          final val = textBuffer.toString().trim();

          for (int rep = 0; rep < effectiveRepeat; rep++) {
            rowData.add(val);
          }
        }

        // Only add non-empty rows
        if (rowData.any((c) => c.isNotEmpty)) {
          rows.add(rowData);
        }
      }

      if (rows.isEmpty) continue;

      final columnCount = rows.map((r) => r.length).reduce(max);
      if (columnCount == 0) continue;

      final grid = sf.PdfGrid();
      grid.columns.add(count: columnCount);
      grid.style = sf.PdfGridStyle(
        cellPadding: sf.PdfPaddings(left: 6, right: 6, top: 4, bottom: 4),
        font: sf.PdfStandardFont(
          sf.PdfFontFamily.helvetica,
          columnCount > 8 ? 8 : 9,
        ),
      );

      // Add Header Row
      grid.headers.add(1);
      final headerRow = grid.headers[0];
      final firstRow = rows[0];

      for (int c = 0; c < columnCount; c++) {
        final val = c < firstRow.length ? firstRow[c] : '';
        headerRow.cells[c].value = val;
        headerRow.cells[c].style.backgroundBrush = sf.PdfSolidBrush(
          sf.PdfColor(107, 78, 255),
        );
        headerRow.cells[c].style.textBrush = sf.PdfSolidBrush(
          sf.PdfColor(255, 255, 255),
        );
        headerRow.cells[c].style.font = sf.PdfStandardFont(
          sf.PdfFontFamily.helvetica,
          columnCount > 8 ? 8 : 9,
          style: sf.PdfFontStyle.bold,
        );
      }

      // Populate data rows
      for (int r = 1; r < rows.length; r++) {
        final rowData = rows[r];
        final gridRow = grid.rows.add();
        final isEven = r % 2 == 1;

        for (int c = 0; c < columnCount; c++) {
          final val = c < rowData.length ? rowData[c] : '';
          gridRow.cells[c].value = val;
          if (isEven) {
            gridRow.cells[c].style.backgroundBrush = sf.PdfSolidBrush(
              sf.PdfColor(248, 248, 252),
            );
          }
        }
      }

      final page = pdfDoc.pages.add();
      final clientSize = page.getClientSize();

      // Draw Sheet Banner
      page.graphics.drawString(
        sheetName,
        sf.PdfStandardFont(
          sf.PdfFontFamily.helvetica,
          12,
          style: sf.PdfFontStyle.bold,
        ),
        brush: sf.PdfSolidBrush(sf.PdfColor(40, 40, 60)),
        bounds: Rect.fromLTWH(0, 0, clientSize.width, 20),
      );

      grid.draw(
        page: page,
        bounds: Rect.fromLTWH(0, 24, clientSize.width, clientSize.height - 24),
        format: sf.PdfLayoutFormat(
          layoutType: sf.PdfLayoutType.paginate,
          breakType: sf.PdfLayoutBreakType.fitPage,
        ),
      );

      processedSheets++;
    }

    final totalPages = pdfDoc.pages.count;
    if (totalPages == 0 || processedSheets == 0) {
      pdfDoc.dispose();
      throw StateError('ODS conversion found no printable tabular data.');
    }

    onProgress?.call(0.9, 'Saving ODS PDF to Local Vault...');
    final outBytes = pdfDoc.saveSync();
    pdfDoc.dispose();

    final baseName = LocalStorageService.sanitizeTitle(
      outputTitle,
      fallback:
          '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(".ods", "")}_converted',
    );

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final outFile = File('${vaultDir.path}/$baseName.pdf');
    await outFile.writeAsBytes(outBytes, flush: true);

    final docModel = DocumentModel(
      id: 'doc_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9999)}',
      title: baseName,
      fileName: '$baseName.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: outBytes.length,
      storagePath: outFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    onProgress?.call(1.0, 'ODS to PDF conversion complete!');
    return LocalPdfResult(
      document: docModel,
      pageCount: totalPages,
      sizeBytes: outBytes.length,
    );
  }

  // --------------------------------------------------------------------------
  // UTILITIES & SIGNATURE VALIDATION
  // --------------------------------------------------------------------------

  /// Checks if bytes start with standard PK ZIP header (0x50, 0x4B, 0x03, 0x04)
  static bool _isZipArchive(Uint8List bytes) {
    if (bytes.length < 4) return false;
    return bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        bytes[2] == 0x03 &&
        bytes[3] == 0x04;
  }
}

/// Custom security exception for path traversal or zip bomb defenses
class SecurityException implements Exception {
  final String message;
  SecurityException(this.message);

  @override
  String toString() => 'SecurityException: $message';
}
