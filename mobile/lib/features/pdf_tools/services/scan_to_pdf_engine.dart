import 'dart:io';

import 'local_pdf_service.dart';

/// Dedicated engine for scanning/converting images to a multi-page PDF document.
class ScanToPdfEngine {
  /// Converts a collection of image files into a clean multi-page PDF document.
  static Future<LocalPdfResult> process({
    required List<File> imageFiles,
    String? outputTitle,
    bool fitToA4 = true,
    int? currentUsedBytes,
    void Function(double progress, String step)? onProgress,
  }) async {
    if (imageFiles.isEmpty) {
      throw Exception('Please capture or select at least 1 image to convert.');
    }

    onProgress?.call(0.1, 'Validating ${imageFiles.length} images...');
    for (int i = 0; i < imageFiles.length; i++) {
      if (!await imageFiles[i].exists()) {
        throw Exception('Image at index $i does not exist on storage.');
      }
    }

    onProgress?.call(
      0.4,
      'Rendering images into PDF pages (fitToA4: $fitToA4)...',
    );
    final result = await LocalPdfService.scanToPdf(
      imageFiles: imageFiles,
      outputTitle: outputTitle,
      fitToA4: fitToA4,
      currentUsedBytes: currentUsedBytes,
    );

    onProgress?.call(1.0, 'Multi-page PDF generated successfully.');
    return result;
  }
}
