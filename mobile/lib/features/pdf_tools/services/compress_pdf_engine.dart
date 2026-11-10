import 'dart:io';
import 'local_pdf_service.dart';

/// Dedicated engine for PDF compression, size optimization, and telemetry calculation.
class CompressPdfEngine {
  /// Executes on-device compression with telemetry metrics
  static Future<CompressPdfResult> process({
    required File file,
    required String level,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    onProgress?.call(0.1, 'Analyzing document assets and fonts...');
    final result = await LocalPdfService.compressPdfWithTelemetry(
      file,
      level: level,
      outputTitle: outputTitle,
    );
    onProgress?.call(1.0, 'Optimization completed.');
    return result;
  }
}
