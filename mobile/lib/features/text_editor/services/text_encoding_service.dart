import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../models/text_file_model.dart';

/// Handles encoding detection, decoding, line-ending preservation, and
/// re-encoding for UTF-8, UTF-8 BOM, UTF-16 LE, UTF-16 BE, and Windows-1252.
class TextEncodingService {
  /// Files above 2 MB enable large-file optimizations (lazy rendering / no
  /// whole-file syntax rebuilds).
  static const int largeFileThresholdBytes = 2 * 1024 * 1024;

  /// Files above 10 MB open in read-only large-file viewer mode to avoid OOM.
  static const int maxEditableBytes = 10 * 1024 * 1024;

  /// Windows-1252 mapping for bytes 0x80..0x9F.
  static const List<int> _cp1252Extras = [
    0x20AC,
    0x0081,
    0x201A,
    0x0192,
    0x201E,
    0x2026,
    0x2020,
    0x2021,
    0x02C6,
    0x2030,
    0x0160,
    0x2039,
    0x0152,
    0x008D,
    0x017D,
    0x008F,
    0x0090,
    0x2018,
    0x2019,
    0x201C,
    0x201D,
    0x2022,
    0x2013,
    0x2014,
    0x02DC,
    0x2122,
    0x0161,
    0x203A,
    0x0153,
    0x009D,
    0x017E,
    0x0178,
  ];

  static final Map<int, int> _cp1252Reverse = {
    for (int i = 0; i < _cp1252Extras.length; i++) _cp1252Extras[i]: 0x80 + i,
  };

  /// Reads [file] safely; for files larger than [maxEditableBytes], reads a
  /// bounded preview chunk so UI stays responsive without OOM.
  static Future<TextDocumentData> readFile(File file) async {
    final len = await file.length();
    if (len > maxEditableBytes) {
      final raf = await file.open();
      try {
        final previewBytes = await raf.read(largeFileThresholdBytes);
        final decoded = decodeBytes(Uint8List.fromList(previewBytes));
        return TextDocumentData(
          text: decoded.text,
          encoding: decoded.encoding,
          lineEnding: decoded.lineEnding,
          byteLength: len,
          isLargeFile: true,
          isReadOnlyTooLarge: true,
        );
      } finally {
        await raf.close();
      }
    }
    final bytes = await file.readAsBytes();
    return decodeBytes(bytes);
  }

  /// Synchronous variant for fast local / test reads.
  static TextDocumentData readFileSync(File file) {
    final len = file.lengthSync();
    if (len > maxEditableBytes) {
      final raf = file.openSync();
      try {
        final previewBytes = raf.readSync(largeFileThresholdBytes);
        final decoded = decodeBytes(previewBytes);
        return TextDocumentData(
          text: decoded.text,
          encoding: decoded.encoding,
          lineEnding: decoded.lineEnding,
          byteLength: len,
          isLargeFile: true,
          isReadOnlyTooLarge: true,
        );
      } finally {
        raf.closeSync();
      }
    }
    return decodeBytes(file.readAsBytesSync());
  }

  static TextDocumentData decodeBytes(Uint8List bytes) {
    if (bytes.isEmpty) {
      return const TextDocumentData(
        text: '',
        encoding: TextEncodingType.utf8,
        lineEnding: TextLineEnding.lf,
        byteLength: 0,
      );
    }

    TextEncodingType encoding = TextEncodingType.utf8;
    String rawText;

    // 1. UTF-8 BOM: EF BB BF
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      encoding = TextEncodingType.utf8Bom;
      rawText = utf8.decode(bytes.sublist(3), allowMalformed: true);
    }
    // 2. UTF-16 LE BOM: FF FE
    else if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      encoding = TextEncodingType.utf16Le;
      rawText = _decodeUtf16(bytes.sublist(2), littleEndian: true);
    }
    // 3. UTF-16 BE BOM: FE FF
    else if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      encoding = TextEncodingType.utf16Be;
      rawText = _decodeUtf16(bytes.sublist(2), littleEndian: false);
    }
    // 4. Strict UTF-8, otherwise Windows-1252 fallback
    else {
      try {
        rawText = utf8.decode(bytes, allowMalformed: false);
        encoding = TextEncodingType.utf8;
      } catch (_) {
        encoding = TextEncodingType.windows1252;
        rawText = _decodeWindows1252(bytes);
      }
    }

    final lineEnding = rawText.contains('\r\n')
        ? TextLineEnding.crlf
        : TextLineEnding.lf;
    // Normalize internal TextEditingController text to LF so cursor math is
    // uniform across platforms; CRLF is restored on encodeText().
    final normalized = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

    return TextDocumentData(
      text: normalized,
      encoding: encoding,
      lineEnding: lineEnding,
      byteLength: bytes.length,
      isLargeFile: bytes.length >= largeFileThresholdBytes,
      isReadOnlyTooLarge: bytes.length > maxEditableBytes,
    );
  }

  static Uint8List encodeText(
    String normalizedLfText, {
    required TextEncodingType encoding,
    required TextLineEnding lineEnding,
  }) {
    final canonical = normalizedLfText.replaceAll('\r\n', '\n');
    final withEndings = lineEnding == TextLineEnding.crlf
        ? canonical.replaceAll('\n', '\r\n')
        : canonical;

    switch (encoding) {
      case TextEncodingType.utf8:
        return Uint8List.fromList(utf8.encode(withEndings));
      case TextEncodingType.utf8Bom:
        return Uint8List.fromList([
          0xEF,
          0xBB,
          0xBF,
          ...utf8.encode(withEndings),
        ]);
      case TextEncodingType.utf16Le:
        return _encodeUtf16(withEndings, littleEndian: true);
      case TextEncodingType.utf16Be:
        return _encodeUtf16(withEndings, littleEndian: false);
      case TextEncodingType.windows1252:
        return _encodeWindows1252(withEndings);
    }
  }

  static String _decodeUtf16(List<int> bytes, {required bool littleEndian}) {
    final codeUnits = <int>[];
    for (int i = 0; i + 1 < bytes.length; i += 2) {
      final unit = littleEndian
          ? (bytes[i] | (bytes[i + 1] << 8))
          : ((bytes[i] << 8) | bytes[i + 1]);
      codeUnits.add(unit);
    }
    return String.fromCharCodes(codeUnits);
  }

  static Uint8List _encodeUtf16(String text, {required bool littleEndian}) {
    final out = BytesBuilder();
    if (littleEndian) {
      out.add(const [0xFF, 0xFE]);
    } else {
      out.add(const [0xFE, 0xFF]);
    }
    for (final unit in text.codeUnits) {
      if (littleEndian) {
        out.addByte(unit & 0xFF);
        out.addByte((unit >> 8) & 0xFF);
      } else {
        out.addByte((unit >> 8) & 0xFF);
        out.addByte(unit & 0xFF);
      }
    }
    return out.toBytes();
  }

  static String _decodeWindows1252(List<int> bytes) {
    final buf = StringBuffer();
    for (final b in bytes) {
      if (b >= 0x80 && b <= 0x9F) {
        buf.writeCharCode(_cp1252Extras[b - 0x80]);
      } else {
        buf.writeCharCode(b);
      }
    }
    return buf.toString();
  }

  static Uint8List _encodeWindows1252(String text) {
    final out = <int>[];
    for (final rune in text.runes) {
      if (rune <= 0x7F || (rune >= 0xA0 && rune <= 0xFF)) {
        out.add(rune);
      } else if (_cp1252Reverse.containsKey(rune)) {
        out.add(_cp1252Reverse[rune]!);
      } else {
        // If user inserted Unicode (e.g., Tamil) into a Windows-1252 file,
        // fallback cleanly to '?' only per-rune; callers can also upgrade to UTF-8.
        out.add(0x3F);
      }
    }
    return Uint8List.fromList(out);
  }
}
