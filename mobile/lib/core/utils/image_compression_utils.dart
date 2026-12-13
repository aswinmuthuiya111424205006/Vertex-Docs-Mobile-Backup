import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path_provider/path_provider.dart';

/// Image optimization and compression utilities to reduce payload size
/// prior to upload, preventing out-of-memory errors on mobile devices.
class ImageCompressionUtils {
  /// Compresses a file on disk and returns the optimized file.
  static Future<File> compressImage(
    File sourceFile, {
    int quality = 80,
    int minWidth = 1920,
    int minHeight = 1080,
  }) async {
    try {
      final originalSize = await sourceFile.length();
      // If smaller than 500 KB, compression is unnecessary
      if (originalSize < 500 * 1024) {
        return sourceFile;
      }

      final tempDir = await getTemporaryDirectory();
      final targetPath =
          '${tempDir.path}/compressed_${DateTime.now().millisecondsSinceEpoch}.jpg';

      final XFile? result = await FlutterImageCompress.compressAndGetFile(
        sourceFile.absolute.path,
        targetPath,
        quality: quality,
        minWidth: minWidth,
        minHeight: minHeight,
        format: CompressFormat.jpeg,
      );

      if (result != null) {
        final compressedFile = File(result.path);
        if (kDebugMode) {
          final newSize = await compressedFile.length();
          final savedPct = ((originalSize - newSize) / originalSize * 100)
              .toStringAsFixed(1);
          debugPrint(
            '[ImageCompressionUtils] Compressed ${originalSize ~/ 1024}KB -> ${newSize ~/ 1024}KB ($savedPct% saved)',
          );
        }
        return compressedFile;
      }
      return sourceFile;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[ImageCompressionUtils] Compression fallback: $e');
      }
      return sourceFile;
    }
  }

  /// Compresses an in-memory byte list.
  static Future<Uint8List> compressBytes(
    Uint8List sourceBytes, {
    int quality = 80,
    int minWidth = 1920,
    int minHeight = 1080,
  }) async {
    try {
      if (sourceBytes.lengthInBytes < 500 * 1024) {
        return sourceBytes;
      }

      final Uint8List result = await FlutterImageCompress.compressWithList(
        sourceBytes,
        quality: quality,
        minWidth: minWidth,
        minHeight: minHeight,
        format: CompressFormat.jpeg,
      );
      return result;
    } catch (_) {
      return sourceBytes;
    }
  }
}
