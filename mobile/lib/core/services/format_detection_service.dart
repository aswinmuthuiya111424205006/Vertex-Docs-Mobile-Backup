import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../constants/file_type_registry.dart';

class DetectedFileFormat {
  final String detectedExtension;
  final String declaredExtension;
  final String mimeType;
  final String displayName;
  final bool isValid;
  final bool hasExtensionMismatch;
  final String? warningMessage;
  final int fileSizeBytes;

  const DetectedFileFormat({
    required this.detectedExtension,
    required this.declaredExtension,
    required this.mimeType,
    required this.displayName,
    required this.isValid,
    required this.hasExtensionMismatch,
    this.warningMessage,
    required this.fileSizeBytes,
  });

  bool get isSupported =>
      detectedExtension.isNotEmpty && detectedExtension != 'unknown';
}

/// Content-based format detection & validation engine using magic bytes,
/// OpenXML/ODF archive inspection, OLE2 signatures, MIME metadata, and text
/// heuristics — never relying blindly on filename extensions.
class FormatDetectionService {
  FormatDetectionService._();

  static const Set<String> _imageExts = {
    'png',
    'jpg',
    'jpeg',
    'webp',
    'gif',
    'bmp',
  };

  static Future<DetectedFileFormat> detectFile(
    File file, {
    String? declaredMimeType,
  }) async {
    if (!await file.exists()) {
      final ext = FileTypeRegistry.extractExtension(file.path);
      return DetectedFileFormat(
        detectedExtension: 'unknown',
        declaredExtension: ext,
        mimeType: declaredMimeType ?? 'application/octet-stream',
        displayName: 'Missing File',
        isValid: false,
        hasExtensionMismatch: false,
        warningMessage: 'File does not exist on device.',
        fileSizeBytes: 0,
      );
    }

    final size = await file.length();
    final declaredExt = _normalizeExt(
      FileTypeRegistry.extractExtension(file.path),
    );
    if (size == 0) {
      return DetectedFileFormat(
        detectedExtension: declaredExt,
        declaredExtension: declaredExt,
        mimeType: FileTypeRegistry.getMimeType(declaredExt),
        displayName: 'Empty File',
        isValid: false,
        hasExtensionMismatch: false,
        warningMessage: 'File is empty (0 bytes) or corrupted.',
        fileSizeBytes: 0,
      );
    }

    // Read full file if reasonably small (< 12MB for ZIP entry inspection), else first 64KB
    Uint8List sampleBytes;
    if (size <= 12 * 1024 * 1024) {
      sampleBytes = await file.readAsBytes();
    } else {
      final raf = await file.open();
      try {
        sampleBytes = await raf.read(65536);
      } finally {
        await raf.close();
      }
    }

    return detectBytes(
      sampleBytes,
      fileName: file.uri.pathSegments.last,
      declaredMimeType: declaredMimeType,
      totalFileSize: size,
    );
  }

  static DetectedFileFormat detectBytes(
    Uint8List bytes, {
    required String fileName,
    String? declaredMimeType,
    int? totalFileSize,
  }) {
    final declaredExt = _normalizeExt(
      FileTypeRegistry.extractExtension(fileName),
    );
    final size = totalFileSize ?? bytes.length;
    if (bytes.isEmpty) {
      return DetectedFileFormat(
        detectedExtension: declaredExt,
        declaredExtension: declaredExt,
        mimeType: FileTypeRegistry.getMimeType(declaredExt),
        displayName: 'Empty File',
        isValid: false,
        hasExtensionMismatch: false,
        warningMessage: 'File is empty (0 bytes).',
        fileSizeBytes: size,
      );
    }

    String? detected;
    bool valid = true;
    String? warning;

    // 1. PDF signature (%PDF-)
    if (bytes.length >= 4 &&
        bytes[0] == 0x25 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x44 &&
        bytes[3] == 0x46) {
      detected = 'pdf';
    }
    // 2. PNG signature (89 50 4E 47 0D 0A 1A 0A)
    else if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      detected = 'png';
    }
    // 3. JPEG signature (FF D8 FF)
    else if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      detected = 'jpg';
    }
    // 4. WEBP signature (RIFF....WEBP)
    else if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      detected = 'webp';
    }
    // 5. GIF87a / GIF89a
    else if (bytes.length >= 6 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46) {
      detected = 'gif';
    }
    // 6. RTF ({\rtf)
    else if (bytes.length >= 5 &&
        ascii
            .decode(bytes.sublist(0, 5), allowInvalid: true)
            .startsWith('{\\rtf')) {
      detected = 'rtf';
    }
    // 7. OLE2 Compound Binary (DOC / XLS / PPT)
    else if (bytes.length >= 8 &&
        bytes[0] == 0xD0 &&
        bytes[1] == 0xCF &&
        bytes[2] == 0x11 &&
        bytes[3] == 0xE0 &&
        bytes[4] == 0xA1 &&
        bytes[5] == 0xB1 &&
        bytes[6] == 0x1A &&
        bytes[7] == 0xE1) {
      detected = _detectOleSubType(bytes, declaredExt, declaredMimeType);
    }
    // 8. ZIP / OpenXML / OpenDocument (PK\x03\x04)
    else if (bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        (bytes[2] == 0x03 || bytes[2] == 0x05 || bytes[2] == 0x07)) {
      detected = _detectZipSubType(bytes, declaredExt);
      if (detected == 'corrupted_zip') {
        detected = declaredExt;
        valid = false;
        warning = 'Archive/Document container appears corrupted or truncated.';
      }
    }
    // 9. Plain Text / CSV / HTML heuristic
    else if (_looksLikePlainText(bytes)) {
      final sampleText = utf8.decode(
        bytes.length > 8192 ? bytes.sublist(0, 8192) : bytes,
        allowMalformed: true,
      );
      final trimmed = sampleText.trimLeft().toLowerCase();
      if (trimmed.startsWith('<!doctype html') ||
          trimmed.startsWith('<html') ||
          declaredExt == 'html') {
        detected = 'html';
      } else if (declaredExt == 'csv' || _looksLikeCsv(sampleText)) {
        detected = 'csv';
      } else {
        detected = 'txt';
      }
    }

    // Check explicit corruption when extension declares binary container
    if (detected == null) {
      detected = 'unknown';
      valid = false;
      warning =
          'Unrecognized or corrupted binary content (declared as .${declaredExt.isEmpty ? 'unknown' : declaredExt}).';
    }

    // Mismatch check (allow jpg == jpeg equivalent)
    final normalizedDeclared = declaredExt == 'jpeg' ? 'jpg' : declaredExt;
    final normalizedDetected = detected == 'jpeg' ? 'jpg' : detected;
    final bool mismatch =
        normalizedDeclared.isNotEmpty &&
        normalizedDetected != 'unknown' &&
        normalizedDeclared != normalizedDetected &&
        // CSV <-> TXT is soft overlap, flag mismatch only if meaningful
        !(_imageExts.contains(normalizedDeclared) &&
            normalizedDeclared == normalizedDetected);

    if (mismatch && warning == null) {
      warning =
          'File content is $normalizedDetected, though filename ends with .$declaredExt. Vertex Docs will handle it safely as $normalizedDetected.';
    }

    final mime = FileTypeRegistry.getMimeType(normalizedDetected);
    final info = FileTypeRegistry.lookup(normalizedDetected);

    return DetectedFileFormat(
      detectedExtension: normalizedDetected,
      declaredExtension: normalizedDeclared,
      mimeType: mime,
      displayName:
          info?.displayName ?? '${normalizedDetected.toUpperCase()} Document',
      isValid: valid,
      hasExtensionMismatch: mismatch,
      warningMessage: warning,
      fileSizeBytes: size,
    );
  }

  static String _detectOleSubType(
    Uint8List bytes,
    String declaredExt,
    String? mimeType,
  ) {
    final lowerMime = (mimeType ?? '').toLowerCase();
    if (declaredExt == 'xls' || lowerMime.contains('excel')) return 'xls';
    if (declaredExt == 'ppt' || lowerMime.contains('powerpoint')) return 'ppt';
    // Scan readable UTF-16LE/ASCII markers for WordDocument / Workbook / PowerPoint Document
    final asciiText = latin1
        .decode(bytes.length > 65536 ? bytes.sublist(0, 65536) : bytes)
        .replaceAll('\x00', '');
    if (asciiText.contains('Workbook')) return 'xls';
    if (asciiText.contains('PowerPoint Document')) return 'ppt';
    return 'doc';
  }

  static String _detectZipSubType(Uint8List bytes, String declaredExt) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      if (archive.files.isEmpty) return 'corrupted_zip';
      final names = archive.files.map((f) => f.name).toSet();
      if (names.any((n) => n.startsWith('word/'))) return 'docx';
      if (names.any((n) => n.startsWith('xl/'))) return 'xlsx';
      if (names.any((n) => n.startsWith('ppt/'))) return 'pptx';

      final mimetypeFile = archive.findFile('mimetype');
      if (mimetypeFile != null) {
        final mt = utf8
            .decode(mimetypeFile.content as List<int>, allowMalformed: true)
            .trim()
            .toLowerCase();
        if (mt.contains('opendocument.text')) return 'odt';
        if (mt.contains('opendocument.spreadsheet')) return 'ods';
        if (mt.contains('opendocument.presentation')) return 'odp';
      }
      return declaredExt.isNotEmpty ? declaredExt : 'zip';
    } catch (_) {
      return 'corrupted_zip';
    }
  }

  static bool _looksLikePlainText(Uint8List bytes) {
    final len = bytes.length > 4096 ? 4096 : bytes.length;
    int controlBytes = 0;
    for (int i = 0; i < len; i++) {
      final b = bytes[i];
      if (b == 0) return false; // binary NUL byte
      if (b < 32 && b != 9 && b != 10 && b != 13) {
        controlBytes++;
      }
    }
    return controlBytes == 0 || (controlBytes / len) < 0.02;
  }

  static bool _looksLikeCsv(String sample) {
    final lines = sample
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .take(5)
        .toList();
    if (lines.length < 2) return false;
    final commaCounts = lines.map((l) => ','.allMatches(l).length).toList();
    return commaCounts.first >= 1 &&
        commaCounts.every((c) => c == commaCounts.first);
  }

  static String _normalizeExt(String raw) {
    if (raw.contains('/') || raw.contains('\\') || raw.isEmpty) return '';
    return raw.toLowerCase().trim();
  }
}
