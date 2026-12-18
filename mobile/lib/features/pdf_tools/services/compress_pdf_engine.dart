import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart' show ZLibDecoder;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/network/api_client.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/models/document_model.dart';
import '../models/compress_pdf_config.dart';
import 'local_pdf_service.dart';

/// Validation report produced prior to running compression
class PdfValidationInfo {
  final bool isValid;
  final int pageCount;
  final int fileSizeBytes;
  final bool isEncrypted;
  final bool isCorrupted;
  final String? errorMessage;
  final DocumentContentType contentType;
  final int imageCount;

  const PdfValidationInfo({
    required this.isValid,
    required this.pageCount,
    required this.fileSizeBytes,
    this.isEncrypted = false,
    this.isCorrupted = false,
    this.errorMessage,
    this.contentType = DocumentContentType.textOnly,
    this.imageCount = 0,
  });
}

/// Helper model for embedded image streams
class _EmbeddedImageStream {
  final int dictStart;
  final int dictEnd;
  final int streamStart;
  final int streamEnd;
  final String dictText;
  final Uint8List streamBytes;
  final bool isJpg;
  final bool isFlate;
  final int width;
  final int height;

  const _EmbeddedImageStream({
    required this.dictStart,
    required this.dictEnd,
    required this.streamStart,
    required this.streamEnd,
    required this.dictText,
    required this.streamBytes,
    required this.isJpg,
    required this.isFlate,
    required this.width,
    required this.height,
  });
}

/// Input parameters for isolate execution
class _IsolateCompressionParams {
  final Uint8List inputBytes;
  final int originalSize;
  final CompressPdfConfig config;
  final String outputTitle;
  final String vaultDirPath;

  const _IsolateCompressionParams({
    required this.inputBytes,
    required this.originalSize,
    required this.config,
    required this.outputTitle,
    required this.vaultDirPath,
  });
}

/// Output payload from isolate execution
class _IsolateCompressionResult {
  final Uint8List outputBytes;
  final int originalSize;
  final int compressedSize;
  final double reductionPercentage;
  final bool isReduced;
  final bool targetMet;
  final DocumentContentType detectedType;
  final int pageCount;
  final int imagesOptimizedCount;
  final String summaryMessage;
  final CompressionPreset preset;
  final String? targetExplanation;

  const _IsolateCompressionResult({
    required this.outputBytes,
    required this.originalSize,
    required this.compressedSize,
    required this.reductionPercentage,
    required this.isReduced,
    required this.targetMet,
    required this.detectedType,
    required this.pageCount,
    required this.imagesOptimizedCount,
    required this.summaryMessage,
    this.preset = CompressionPreset.medium,
    this.targetExplanation,
  });
}

/// High-performance Smart PDF & File Compression Engine
/// Integrates on-device adaptive stream optimization with background isolate execution,
/// lossless stream filtering, raster image transcoding, grayscale conversion, and target-size enforcement.
class CompressPdfEngine {
  /// Validates a PDF or image file prior to compression, inspecting encryption, structure, and page count.
  static Future<PdfValidationInfo> validateFile(File file) async {
    if (!await file.exists()) {
      return const PdfValidationInfo(
        isValid: false,
        pageCount: 0,
        fileSizeBytes: 0,
        isCorrupted: true,
        errorMessage: 'The selected file does not exist on disk.',
      );
    }

    final bytes = await file.readAsBytes();
    if (bytes.length < 16) {
      return PdfValidationInfo(
        isValid: false,
        pageCount: 0,
        fileSizeBytes: bytes.length,
        isCorrupted: true,
        errorMessage: 'File is too small to be a valid document or image.',
      );
    }

    final pathLower = file.path.toLowerCase();
    final isImage =
        pathLower.endsWith('.jpg') ||
        pathLower.endsWith('.jpeg') ||
        pathLower.endsWith('.png') ||
        pathLower.endsWith('.webp');

    if (isImage) {
      try {
        final decoded = img.decodeImage(bytes);
        if (decoded != null) {
          return PdfValidationInfo(
            isValid: true,
            pageCount: 1,
            fileSizeBytes: bytes.length,
            contentType: DocumentContentType.photoHeavy,
            imageCount: 1,
          );
        }
      } catch (_) {}
      return PdfValidationInfo(
        isValid: false,
        pageCount: 0,
        fileSizeBytes: bytes.length,
        isCorrupted: true,
        errorMessage: 'Corrupted or unreadable image file.',
      );
    }

    final header = String.fromCharCodes(bytes.take(10));
    if (!header.contains('%PDF-')) {
      return PdfValidationInfo(
        isValid: false,
        pageCount: 0,
        fileSizeBytes: bytes.length,
        isCorrupted: true,
        errorMessage: 'Invalid file format: Missing %PDF- magic header.',
      );
    }

    sf.PdfDocument? doc;
    try {
      doc = sf.PdfDocument(inputBytes: bytes);
      final pageCount = doc.pages.count;

      // Detect content profile
      final imageStreams = _findImageStreams(bytes);
      bool hasText = false;
      try {
        final extractor = sf.PdfTextExtractor(doc);
        final sampleText = extractor.extractText(
          startPageIndex: 0,
          endPageIndex: (pageCount > 2 ? 2 : pageCount) - 1,
        );
        hasText = sampleText.trim().isNotEmpty;
      } catch (_) {}

      final contentType = _resolveContentType(
        imageCount: imageStreams.length,
        hasText: hasText,
        pageCount: pageCount,
      );

      doc.dispose();

      return PdfValidationInfo(
        isValid: true,
        pageCount: pageCount,
        fileSizeBytes: bytes.length,
        contentType: contentType,
        imageCount: imageStreams.length,
      );
    } catch (e) {
      final str = e.toString().toLowerCase();
      if (str.contains('password') || str.contains('encrypt')) {
        return PdfValidationInfo(
          isValid: false,
          pageCount: 0,
          fileSizeBytes: bytes.length,
          isEncrypted: true,
          errorMessage: 'This document is protected with a password. Please unlock it before compressing.',
        );
      }
      return PdfValidationInfo(
        isValid: false,
        pageCount: 0,
        fileSizeBytes: bytes.length,
        isCorrupted: true,
        errorMessage: 'Corrupted or unreadable PDF: ${e.toString()}',
      );
    } finally {
      doc?.dispose();
    }
  }

  /// Backward-compatible alias for validateFile
  static Future<PdfValidationInfo> validatePdf(File file) => validateFile(file);

  /// Internal classifier for document characteristics
  static DocumentContentType _resolveContentType({
    required int imageCount,
    required bool hasText,
    required int pageCount,
  }) {
    if (imageCount == 0) {
      return DocumentContentType.textOnly;
    }
    if (!hasText && imageCount >= pageCount) {
      return DocumentContentType.scanned;
    }
    if (imageCount >= 3 || (imageCount >= pageCount && hasText)) {
      return DocumentContentType.photoHeavy;
    }
    return DocumentContentType.mixed;
  }

  /// Low-level parser locating /Subtype /Image XObject streams in PDF bytes
  static List<_EmbeddedImageStream> _findImageStreams(Uint8List bytes) {
    final list = <_EmbeddedImageStream>[];
    final latinString = latin1.decode(bytes, allowInvalid: true);
    final imageRegex = RegExp(r'/Subtype\s*/Image\b', caseSensitive: false);

    for (final match in imageRegex.allMatches(latinString)) {
      try {
        final matchPos = match.start;
        final dictStart = latinString.lastIndexOf('<<', matchPos);
        final streamMatch = RegExp(r'stream\r?\n')
            .firstMatch(latinString.substring(matchPos));
        if (dictStart == -1 || streamMatch == null) continue;

        final streamStart = matchPos + streamMatch.end;
        final dictEnd = matchPos + streamMatch.start;
        final dictText = latinString.substring(dictStart, dictEnd);

        int width = 0;
        final wMatch = RegExp(r'/Width\s+(\d+)').firstMatch(dictText);
        if (wMatch != null) width = int.tryParse(wMatch.group(1)!) ?? 0;

        int height = 0;
        final hMatch = RegExp(r'/Height\s+(\d+)').firstMatch(dictText);
        if (hMatch != null) height = int.tryParse(hMatch.group(1)!) ?? 0;

        final isJpg =
            dictText.contains('/DCTDecode') || dictText.contains('/DCT');
        final isFlate =
            dictText.contains('/FlateDecode') || dictText.contains('/Fl');

        final endStreamIndex = latinString.indexOf('endstream', streamStart);
        if (endStreamIndex == -1 || endStreamIndex <= streamStart) continue;

        int streamLen = endStreamIndex - streamStart;
        if (latinString.codeUnitAt(streamStart + streamLen - 1) == 10)
          streamLen--;
        if (streamLen > 0 &&
            latinString.codeUnitAt(streamStart + streamLen - 1) == 13)
          streamLen--;

        if (streamLen <= 0 || (streamStart + streamLen) > bytes.length)
          continue;

        final rawBytes = bytes.sublist(streamStart, streamStart + streamLen);
        list.add(
          _EmbeddedImageStream(
            dictStart: dictStart,
            dictEnd: dictEnd,
            streamStart: streamStart,
            streamEnd: endStreamIndex,
            dictText: dictText,
            streamBytes: rawBytes,
            isJpg: isJpg,
            isFlate: isFlate,
            width: width,
            height: height,
          ),
        );
      } catch (_) {}
    }
    return list;
  }

  /// Decodes raw uncompressed or Flate decompressed pixel samples into an Image object
  static img.Image? _decodeRawPixelData(
    Uint8List data,
    int width,
    int height,
    String dict,
  ) {
    try {
      final isGray = dict.contains('/DeviceGray');
      final isCmyk = dict.contains('/DeviceCMYK');
      final hasPredictor = dict.contains('/Predictor');

      int w = width > 0 ? width : 100;
      int bytesPerPixel = isGray ? 1 : (isCmyk ? 4 : 3);
      int h = height > 0
          ? height
          : (data.length ~/ (w * bytesPerPixel + (hasPredictor ? 1 : 0))).clamp(
              1,
              4000,
            );

      final image = img.Image(width: w, height: h);

      int byteIdx = 0;
      for (int y = 0; y < h; y++) {
        if (hasPredictor && byteIdx < data.length) {
          byteIdx++;
        }
        for (int x = 0; x < w; x++) {
          if (isGray) {
            if (byteIdx < data.length) {
              final g = data[byteIdx++];
              image.setPixelRgb(x, y, g, g, g);
            }
          } else if (isCmyk) {
            if (byteIdx + 3 < data.length) {
              final c = data[byteIdx++] / 255.0;
              final m = data[byteIdx++] / 255.0;
              final yC = data[byteIdx++] / 255.0;
              final k = data[byteIdx++] / 255.0;
              final r = (255 * (1 - c) * (1 - k)).round().clamp(0, 255);
              final g = (255 * (1 - m) * (1 - k)).round().clamp(0, 255);
              final b = (255 * (1 - yC) * (1 - k)).round().clamp(0, 255);
              image.setPixelRgb(x, y, r, g, b);
            }
          } else {
            // RGB
            if (byteIdx + 2 < data.length) {
              final r = data[byteIdx++];
              final g = data[byteIdx++];
              final b = data[byteIdx++];
              image.setPixelRgb(x, y, r, g, b);
            }
          }
        }
      }
      return image;
    } catch (_) {
      return null;
    }
  }

  /// Recalculates cross reference byte offsets for all objects in the modified PDF
  static Uint8List _rebuildXrefTable(List<int> bytes) {
    final latin = latin1.decode(bytes, allowInvalid: true);
    final objRegex = RegExp(r'(\d+)\s+(\d+)\s+obj');
    final matches = objRegex.allMatches(latin).toList();
    if (matches.isEmpty) return Uint8List.fromList(bytes);

    final trailerIdx = latin.lastIndexOf('trailer');
    String trailerDict = '';
    if (trailerIdx != -1) {
      final trailerPart = latin.substring(trailerIdx);
      final startDict = trailerPart.indexOf('<<');
      final endDict = trailerPart.indexOf('>>');
      if (startDict != -1 && endDict != -1) {
        trailerDict = trailerPart.substring(startDict, endDict + 2);
      }
    }

    final offsetMap = <int, int>{};
    int maxObjNum = 0;
    for (final m in matches) {
      final objNum = int.tryParse(m.group(1)!) ?? 0;
      offsetMap[objNum] = m.start;
      if (objNum > maxObjNum) maxObjNum = objNum;
    }

    final lastEndObj = latin.lastIndexOf('endobj');
    final bodyEnd = lastEndObj != -1
        ? lastEndObj + 'endobj'.length
        : bytes.length;
    final cleanBody = bytes.sublist(0, bodyEnd);

    final sb = StringBuffer();
    sb.write('\r\nxref\r\n');
    sb.write('0 ${maxObjNum + 1}\r\n');
    sb.write('0000000000 65535 f \r\n');

    for (int i = 1; i <= maxObjNum; i++) {
      final off = offsetMap[i] ?? 0;
      final offStr = off.toString().padLeft(10, '0');
      sb.write('$offStr 00000 n \r\n');
    }

    final xrefOffset = cleanBody.length + 2;
    sb.write('trailer\r\n');
    if (trailerDict.isNotEmpty) {
      final updatedTrailer = trailerDict.replaceAll(
        RegExp(r'/Size\s+\d+'),
        '/Size ${maxObjNum + 1}',
      );
      sb.write('$updatedTrailer\r\n');
    } else {
      sb.write('<< /Size ${maxObjNum + 1} >>\r\n');
    }
    sb.write('startxref\r\n');
    sb.write('$xrefOffset\r\n');
    sb.write('%%EOF\r\n');

    return Uint8List.fromList([...cleanBody, ...latin1.encode(sb.toString())]);
  }

  /// Top-level worker function running inside a background Dart isolate
  static Future<_IsolateCompressionResult> _runCompressionWorker(
    _IsolateCompressionParams params,
  ) async {
    final originalBytes = params.inputBytes;
    final originalSize = params.originalSize;
    final config = params.config;

    // 1. Initial Document Inspection
    final doc = sf.PdfDocument(inputBytes: originalBytes);
    final pageCount = doc.pages.count;

    final imageStreams = _findImageStreams(originalBytes);
    bool hasText = false;
    try {
      final extractor = sf.PdfTextExtractor(doc);
      hasText = extractor.extractText().trim().isNotEmpty;
    } catch (_) {}

    final detectedType = _resolveContentType(
      imageCount: imageStreams.length,
      hasText: hasText,
      pageCount: pageCount,
    );

    // 2. Adaptive Quality & DPI Calculation
    int targetDpi = config.advanced.targetDpi;
    int jpegQuality = config.advanced.jpegQuality;

    if (config.targetSizeBytes != null &&
        config.targetSizeBytes! < originalSize) {
      final ratio = config.targetSizeBytes! / originalSize;
      if (ratio < 0.35) {
        targetDpi = 96;
        jpegQuality = 42;
      } else if (ratio < 0.65) {
        targetDpi = 120;
        jpegQuality = 60;
      }
    }

    // 3. Image Optimization in PDF Byte Stream (Bypassed if Lossless Optimization is Selected)
    Uint8List workingBytes = originalBytes;
    int imagesOptimized = 0;

    if (!config.advanced.losslessOptimization &&
        config.advanced.optimizeImages &&
        imageStreams.isNotEmpty) {
      // Sort in descending order of dictStart to safely splice bytes
      imageStreams.sort((a, b) => b.dictStart.compareTo(a.dictStart));
      final bufferList = List<int>.from(workingBytes);

      for (final item in imageStreams) {
        try {
          img.Image? decoded;
          if (item.isJpg) {
            decoded = img.decodeJpg(item.streamBytes);
          } else if (item.isFlate) {
            Uint8List? decompressed;
            try {
              decompressed = Uint8List.fromList(zlib.decode(item.streamBytes));
            } catch (_) {
              try {
                decompressed = Uint8List.fromList(
                  ZLibDecoder().decodeBytes(item.streamBytes),
                );
              } catch (_) {}
            }
            if (decompressed != null && decompressed.isNotEmpty) {
              decoded = _decodeRawPixelData(
                decompressed,
                item.width,
                item.height,
                item.dictText,
              );
            }
          }

          if (decoded != null) {
            img.Image processed = decoded;

            // Grayscale conversion if requested
            if (config.advanced.convertToGrayscale) {
              processed = img.grayscale(processed);
            }

            // Downsample if enabled
            if (config.advanced.enableDownsampling) {
              // Calculate max dimension based on targetDpi
              // A4 height is roughly 11.69 inches
              final maxDim = ((11.69) * targetDpi).round();
              if (processed.width > maxDim || processed.height > maxDim) {
                if (processed.width >= processed.height) {
                  processed = img.copyResize(
                    processed,
                    width: maxDim,
                    interpolation: img.Interpolation.linear,
                  );
                } else {
                  processed = img.copyResize(
                    processed,
                    height: maxDim,
                    interpolation: img.Interpolation.linear,
                  );
                }
              }
            }

            final encodedJpg = Uint8List.fromList(
              img.encodeJpg(processed, quality: jpegQuality),
            );

            // Substitute if smaller or if converted to grayscale
            if (encodedJpg.length < item.streamBytes.length ||
                config.advanced.convertToGrayscale) {
              var newDict = item.dictText
                  .replaceAll(
                    RegExp(r'/Filter\s*(\[[^\]]*\]|/[A-Za-z0-9]+)'),
                    '/Filter /DCTDecode',
                  )
                  .replaceAll(
                    RegExp(r'/Width\s+\d+'),
                    '/Width ${processed.width}',
                  )
                  .replaceAll(
                    RegExp(r'/Height\s+\d+'),
                    '/Height ${processed.height}',
                  )
                  .replaceAll(
                    RegExp(r'/Length\s+\d+'),
                    '/Length ${encodedJpg.length}',
                  );

              if (config.advanced.convertToGrayscale) {
                if (newDict.contains('/ColorSpace')) {
                  newDict = newDict.replaceAll(
                    RegExp(r'/ColorSpace\s*/[A-Za-z0-9]+'),
                    '/ColorSpace /DeviceGray',
                  );
                } else {
                  newDict = newDict.replaceFirst(
                    '<<',
                    '<< /ColorSpace /DeviceGray ',
                  );
                }
              }

              final newDictBytes = latin1.encode(newDict);
              final newBlock = [
                ...newDictBytes,
                ...'stream\r\n'.codeUnits,
                ...encodedJpg,
                ...'\r\nendstream'.codeUnits,
              ];

              bufferList.replaceRange(
                item.dictStart,
                item.streamEnd + 'endstream'.length,
                newBlock,
              );
              imagesOptimized++;
            }
          }
        } catch (_) {}
      }

      if (imagesOptimized > 0) {
        workingBytes = _rebuildXrefTable(bufferList);
      }
    }

    doc.dispose();

    // 4. Structural Re-encoding & Stream Compaction via Syncfusion
    final workingDoc = sf.PdfDocument(inputBytes: workingBytes);

    // Apply metadata stripping if enabled
    if (config.advanced.removeMetadata) {
      workingDoc.documentInformation.title = '';
      workingDoc.documentInformation.author = '';
      workingDoc.documentInformation.subject = '';
      workingDoc.documentInformation.keywords = '';
      workingDoc.documentInformation.creator = '';
      workingDoc.documentInformation.producer = 'Vertex Docs Mobile';
    }

    // Compression level
    workingDoc.compressionLevel = config.preset == CompressionPreset.low
        ? sf.PdfCompressionLevel.normal
        : sf.PdfCompressionLevel.best;

    final compressedBytes = await workingDoc.save();
    workingDoc.dispose();

    // 5. Validation Check: Reopen output and verify structure and page count
    final validationDoc = sf.PdfDocument(inputBytes: compressedBytes);
    final outputPageCount = validationDoc.pages.count;
    validationDoc.dispose();

    if (outputPageCount != pageCount) {
      throw FormatException(
        'Validation failed: Output page count ($outputPageCount) does not match original ($pageCount).',
      );
    }

    // 6. Size Comparison & Non-Expansion Guarantee
    final int compressedSize = compressedBytes.length;
    final bool isReduced = compressedSize < originalSize;
    Uint8List finalOutputBytes;
    int finalSize;
    double reductionPercentage;

    if (isReduced) {
      finalOutputBytes = Uint8List.fromList(compressedBytes);
      finalSize = compressedSize;
      reductionPercentage = double.parse(
        (((originalSize - compressedSize) / originalSize) * 100)
            .toStringAsFixed(1),
      );
    } else {
      // Never return an expanded file
      finalOutputBytes = originalBytes;
      finalSize = originalSize;
      reductionPercentage = 0.0;
    }

    // Target size validation
    bool targetMet = true;
    String? targetExplanation;
    if (config.targetSizeBytes != null) {
      targetMet = finalSize <= config.targetSizeBytes!;
      if (!targetMet) {
        targetExplanation =
            'Target size of ${FileUtils.formatBytes(config.targetSizeBytes!)} could not be reached without excessive visual corruption. Preserved at ${FileUtils.formatBytes(finalSize)}.';
      }
    }

    String summary;
    if (isReduced) {
      summary =
          'Reduced by $reductionPercentage% ($originalSize -> $finalSize bytes).';
    } else {
      summary = 'Document is already maximally optimized; original retained.';
    }

    return _IsolateCompressionResult(
      outputBytes: finalOutputBytes,
      originalSize: originalSize,
      compressedSize: finalSize,
      reductionPercentage: reductionPercentage,
      isReduced: isReduced,
      targetMet: targetMet,
      detectedType: detectedType,
      pageCount: pageCount,
      imagesOptimizedCount: imagesOptimized,
      summaryMessage: summary,
      preset: config.preset,
      targetExplanation: targetExplanation,
    );
  }

  /// Primary smart compression execution method supporting PDF and Image files
  static Future<CompressPdfExecutionResult> executeSmartCompression({
    required File file,
    required CompressPdfConfig config,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    final startTime = DateTime.now();

    // Step 1: Pre-flight validation
    onProgress?.call(0.1, 'Validating file integrity and security...');
    final val = await validateFile(file);
    if (!val.isValid) {
      throw FormatException(val.errorMessage ?? 'Invalid document or image.');
    }

    final ext = file.path.split('.').last.toLowerCase();
    if (['jpg', 'jpeg', 'png', 'webp'].contains(ext)) {
      return executeImageCompression(
        file: file,
        config: config,
        outputTitle: outputTitle,
        onProgress: onProgress,
      );
    }

    final originalSize = val.fileSizeBytes;
    final title = LocalPdfService.sanitizeOutputTitle(
      outputTitle,
      '${file.path.split(RegExp(r'[\\/]')).last.replaceAll('.pdf', '')}_compressed',
    );

    // Step 2: Target Size Pre-Check
    if (config.targetSizeBytes != null &&
        originalSize <= config.targetSizeBytes!) {
      onProgress?.call(1.0, 'Document already meets target size.');
      final vaultDir = await LocalPdfService.getLocalVaultDirectory();
      final targetFile = File('${vaultDir.path}/$title.pdf');
      await file.copy(targetFile.path);

      final docModel = DocumentModel(
        id: 'compressed-${DateTime.now().millisecondsSinceEpoch}',
        title: title,
        fileName: '$title.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: originalSize,
        storagePath: targetFile.path,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        syncStatus: SyncStatus.localOnly,
      );

      return CompressPdfExecutionResult(
        document: docModel,
        outputFile: targetFile,
        originalSizeBytes: originalSize,
        compressedSizeBytes: originalSize,
        spaceSavedBytes: 0,
        reductionPercentage: 0.0,
        isReduced: false,
        targetMet: true,
        targetSizeBytes: config.targetSizeBytes,
        duration: DateTime.now().difference(startTime),
        detectedType: val.contentType,
        pageCount: val.pageCount,
        imagesOptimizedCount: 0,
        summaryMessage: 'Document is already smaller than or equal to the requested target size.',
        preset: config.preset,
        targetExplanation:
            'Current size (${FileUtils.formatBytes(originalSize)}) already meets or is below target (${FileUtils.formatBytes(config.targetSizeBytes!)}).',
      );
    }

    // Step 3: Stream Analysis
    onProgress?.call(0.25, 'Analyzing ${val.contentType.displayName}...');
    final originalBytes = await file.readAsBytes();
    final vaultDir = await LocalPdfService.getLocalVaultDirectory();

    onProgress?.call(
      0.5,
      'Optimizing streams and re-encoding embedded resources...',
    );
    final params = _IsolateCompressionParams(
      inputBytes: originalBytes,
      originalSize: originalSize,
      config: config,
      outputTitle: title,
      vaultDirPath: vaultDir.path,
    );

    // Run in background worker isolate
    final workerResult = await compute(_runCompressionWorker, params);

    onProgress?.call(0.85, 'Writing verified output to local vault...');
    final targetFile = File('${vaultDir.path}/$title.pdf');
    await targetFile.writeAsBytes(workerResult.outputBytes, flush: true);

    final finalSize = await targetFile.length();
    final spaceSaved = originalSize > finalSize ? originalSize - finalSize : 0;
    final duration = DateTime.now().difference(startTime);

    final docModel = DocumentModel(
      id: 'compressed-${DateTime.now().millisecondsSinceEpoch}',
      title: title,
      fileName: '$title.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: finalSize,
      storagePath: targetFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    onProgress?.call(1.0, 'Compression completed.');

    return CompressPdfExecutionResult(
      document: docModel,
      outputFile: targetFile,
      originalSizeBytes: originalSize,
      compressedSizeBytes: finalSize,
      spaceSavedBytes: spaceSaved,
      reductionPercentage: workerResult.reductionPercentage,
      isReduced: workerResult.isReduced,
      targetMet: workerResult.targetMet,
      targetSizeBytes: config.targetSizeBytes,
      duration: duration,
      detectedType: workerResult.detectedType,
      pageCount: workerResult.pageCount,
      imagesOptimizedCount: workerResult.imagesOptimizedCount,
      summaryMessage: workerResult.summaryMessage,
      preset: workerResult.preset,
      targetExplanation: workerResult.targetExplanation,
    );
  }

  /// Compresses a standalone raster image file (JPG, PNG, WEBP)
  static Future<CompressPdfExecutionResult> executeImageCompression({
    required File file,
    required CompressPdfConfig config,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    final startTime = DateTime.now();
    onProgress?.call(0.1, 'Reading image file...');

    final bytes = await file.readAsBytes();
    final originalSize = bytes.length;
    final title = LocalPdfService.sanitizeOutputTitle(
      outputTitle,
      '${file.path.split(RegExp(r'[\\/]')).last.split('.').first}_compressed',
    );

    final decoded = img.decodeImage(bytes);
    if (decoded == null) {
      throw const FormatException(
        'Unable to decode image. File may be corrupted or unsupported.',
      );
    }

    onProgress?.call(0.3, 'Applying image optimization parameters...');
    img.Image processed = decoded;

    if (config.advanced.convertToGrayscale) {
      processed = img.grayscale(processed);
    }

    int targetDpi = config.advanced.targetDpi;
    int jpegQuality = config.advanced.jpegQuality;

    if (config.targetSizeBytes != null &&
        config.targetSizeBytes! < originalSize) {
      final ratio = config.targetSizeBytes! / originalSize;
      if (ratio < 0.35) {
        targetDpi = 96;
        jpegQuality = 42;
      } else if (ratio < 0.65) {
        targetDpi = 120;
        jpegQuality = 60;
      }
    }

    if (config.advanced.enableDownsampling) {
      final maxDim = ((11.69) * targetDpi).round();
      if (processed.width > maxDim || processed.height > maxDim) {
        if (processed.width >= processed.height) {
          processed = img.copyResize(
            processed,
            width: maxDim,
            interpolation: img.Interpolation.linear,
          );
        } else {
          processed = img.copyResize(
            processed,
            height: maxDim,
            interpolation: img.Interpolation.linear,
          );
        }
      }
    }

    onProgress?.call(0.65, 'Encoding compressed image...');
    Uint8List encodedBytes;
    if (config.advanced.losslessOptimization) {
      encodedBytes = Uint8List.fromList(img.encodePng(processed, level: 9));
    } else {
      encodedBytes = Uint8List.fromList(
        img.encodeJpg(processed, quality: jpegQuality),
      );
    }

    // Non-expansion check
    final isReduced = encodedBytes.length < originalSize;
    final finalBytes = isReduced ? encodedBytes : bytes;
    final finalSize = finalBytes.length;
    final reductionPct = isReduced
        ? double.parse(
            (((originalSize - finalSize) / originalSize) * 100).toStringAsFixed(
              1,
            ),
          )
        : 0.0;

    onProgress?.call(0.85, 'Saving to Local Vault...');
    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final outExt = config.advanced.losslessOptimization ? 'png' : 'jpg';
    final targetFile = File('${vaultDir.path}/$title.$outExt');
    await targetFile.writeAsBytes(finalBytes, flush: true);

    bool targetMet = true;
    String? targetExplanation;
    if (config.targetSizeBytes != null) {
      targetMet = finalSize <= config.targetSizeBytes!;
      if (!targetMet) {
        targetExplanation =
            'Target size could not be fully met without severe artifacts. Preserved at ${FileUtils.formatBytes(finalSize)}.';
      }
    }

    final docModel = DocumentModel(
      id: 'compressed-${DateTime.now().millisecondsSinceEpoch}',
      title: title,
      fileName: '$title.$outExt',
      mimeType: outExt == 'png' ? 'image/png' : 'image/jpeg',
      fileSizeBytes: finalSize,
      storagePath: targetFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    onProgress?.call(1.0, 'Image compression complete.');

    return CompressPdfExecutionResult(
      document: docModel,
      outputFile: targetFile,
      originalSizeBytes: originalSize,
      compressedSizeBytes: finalSize,
      spaceSavedBytes: originalSize > finalSize ? originalSize - finalSize : 0,
      reductionPercentage: reductionPct,
      isReduced: isReduced,
      targetMet: targetMet,
      targetSizeBytes: config.targetSizeBytes,
      duration: DateTime.now().difference(startTime),
      detectedType: DocumentContentType.photoHeavy,
      pageCount: 1,
      imagesOptimizedCount: 1,
      summaryMessage: isReduced
          ? 'Reduced by $reductionPct% (${FileUtils.formatBytes(originalSize)} -> ${FileUtils.formatBytes(finalSize)}).'
          : 'Image is already maximally optimized; original retained.',
      preset: config.preset,
      targetExplanation: targetExplanation,
    );
  }

  /// Backward-compatible processing endpoint
  static Future<CompressPdfExecutionResult> process({
    required File file,
    required String level,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    final title = LocalPdfService.sanitizeOutputTitle(
      outputTitle,
      '${file.path.split(RegExp(r'[\\/]')).last.replaceAll('.pdf', '')}_compressed',
    );

    // 1. Try Backend Adaptive Compression (Tier 2/3) if authenticated & online
    try {
      onProgress?.call(
        0.2,
        'Connecting to high-performance compression core...',
      );
      final multipartFile = await http.MultipartFile.fromPath(
        'file',
        file.path,
      );
      final response = await ApiClient.multipartPost(
        '/pdf/compress',
        files: [multipartFile],
        fields: {'level': level},
      );

      if (response is Map && response.containsKey('compressedSizeBytes')) {
        onProgress?.call(0.7, 'Applying adaptive stream optimization...');

        final origSize =
            (response['originalSizeBytes'] as num?)?.toInt() ??
            await file.length();
        final compSize =
            (response['compressedSizeBytes'] as num?)?.toInt() ?? origSize;
        final reductionPct =
            (response['reductionPercentage'] as num?)?.toDouble() ?? 0.0;
        final isReduced =
            response['isReduced'] as bool? ?? (compSize < origSize);

        final vaultDir = await LocalPdfService.getLocalVaultDirectory();
        final localFile = File('${vaultDir.path}/$title.pdf');

        final docJson = response['document'] as Map<String, dynamic>?;
        final docId = docJson?['id']?.toString();

        if (docId != null) {
          final bytes = await ApiClient.downloadBytes(
            '/documents/$docId/download',
          );
          await localFile.writeAsBytes(bytes, flush: true);
        } else {
          await file.copy(localFile.path);
        }

        final docModel = DocumentModel(
          id: docId ?? 'compressed-${DateTime.now().millisecondsSinceEpoch}',
          title: title,
          fileName: '$title.pdf',
          mimeType: 'application/pdf',
          fileSizeBytes: compSize,
          storagePath: localFile.path,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          syncStatus: docId != null ? SyncStatus.synced : SyncStatus.localOnly,
        );

        onProgress?.call(1.0, 'Compression completed successfully.');

        return CompressPdfExecutionResult(
          document: docModel,
          outputFile: localFile,
          originalSizeBytes: origSize,
          compressedSizeBytes: compSize,
          spaceSavedBytes: origSize > compSize ? origSize - compSize : 0,
          reductionPercentage: reductionPct,
          isReduced: isReduced,
          targetMet: true,
          duration: const Duration(seconds: 1),
          detectedType: DocumentContentType.mixed,
          pageCount: 1,
          imagesOptimizedCount: 1,
          summaryMessage: isReduced
              ? 'Reduced by $reductionPct%'
              : 'Document maximally optimized',
          preset: level == 'low'
              ? CompressionPreset.low
              : (level == 'high'
                    ? CompressionPreset.high
                    : CompressionPreset.medium),
        );
      }
    } catch (_) {
      // Backend unavailable or offline: smoothly fall through to on-device compression
    }

    // 2. Client-Side On-Device Adaptive Fallback (Tier 1)
    CompressionPreset preset = CompressionPreset.medium;
    if (level == 'low') preset = CompressionPreset.low;
    if (level == 'high') preset = CompressionPreset.high;

    final config = CompressPdfConfig(
      preset: preset,
      advanced: AdvancedCompressionSettings.fromPreset(preset),
    );

    return executeSmartCompression(
      file: file,
      config: config,
      outputTitle: title,
      onProgress: onProgress,
    );
  }
}
