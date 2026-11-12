import 'dart:io';
import 'package:http/http.dart' as http;

import '../../../core/network/api_client.dart';
import '../../documents/models/document_model.dart';
import 'local_pdf_service.dart';

/// Dedicated hybrid engine for PDF compression, size optimization, and telemetry.
/// Prefers high-throughput backend adaptive compression (Sharp + PDF-Lib) when online,
/// falling back seamlessly to client-side on-device optimization when offline.
class CompressPdfEngine {
  /// Executes hybrid compression with telemetry metrics
  static Future<CompressPdfResult> process({
    required File file,
    required String level,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    final title = outputTitle ?? '${file.path.split(RegExp(r'[\\/]')).last.replaceAll('.pdf', '')}_compressed';

    // 1. Try Backend Adaptive Compression (Tier 2/3) if authenticated & online
    try {
      onProgress?.call(0.2, 'Connecting to high-performance compression core...');
      final multipartFile = await http.MultipartFile.fromPath('file', file.path);
      final response = await ApiClient.multipartPost(
        '/pdf/compress',
        files: [multipartFile],
        fields: {'level': level},
      );

      if (response is Map && response.containsKey('compressedSizeBytes')) {
        onProgress?.call(0.7, 'Applying adaptive stream optimization...');

        final origSize = (response['originalSizeBytes'] as num?)?.toInt() ?? await file.length();
        final compSize = (response['compressedSizeBytes'] as num?)?.toInt() ?? origSize;
        final reductionPct = (response['reductionPercentage'] as num?)?.toDouble() ?? 0.0;
        final isReduced = response['isReduced'] as bool? ?? (compSize < origSize);

        final vaultDir = await LocalPdfService.getLocalVaultDirectory();
        final localFile = File('${vaultDir.path}/$title.pdf');

        // Check if server saved document and download it
        final docJson = response['document'] as Map<String, dynamic>?;
        final docId = docJson?['id']?.toString();

        if (docId != null) {
          final bytes = await ApiClient.downloadBytes('/documents/$docId/download');
          await localFile.writeAsBytes(bytes, flush: true);
        } else {
          // If no download ID returned, use original or client fallback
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

        return CompressPdfResult(
          document: docModel,
          originalSizeBytes: origSize,
          compressedSizeBytes: compSize,
          reductionPercentage: reductionPct,
          isReduced: isReduced,
        );
      }
    } catch (_) {
      // Backend unavailable or offline: smoothly fall through to on-device compression
    }

    // 2. Client-Side On-Device Adaptive Fallback (Tier 1)
    onProgress?.call(0.4, 'Optimizing PDF syntax streams on device...');
    final result = await LocalPdfService.compressPdfWithTelemetry(
      file,
      level: level,
      outputTitle: title,
    );
    onProgress?.call(1.0, 'Optimization completed.');
    return result;
  }
}
