import 'dart:io';

import '../services/local_pdf_service.dart';

/// Compression preset levels
enum CompressionPreset {
  low(
    'Low – Quality Priority',
    'Top Quality',
    'Light compression. Preserves maximum visual quality, layout fidelity, and document clarity.',
  ),
  medium(
    'Recommended – Balanced',
    'Recommended',
    'Balances file size and document quality. Moderate downsampling and safe metadata cleanup.',
  ),
  high(
    'High – Max Compression',
    'Max Space Saved',
    'Prioritizes smaller file size. Stronger downsampling and recompression. Image clarity may decrease.',
  );

  final String title;
  final String tag;
  final String description;

  const CompressionPreset(this.title, this.tag, this.description);
}

/// Units for target output size
enum TargetSizeUnit {
  kb('KB', 1024),
  mb('MB', 1024 * 1024);

  final String label;
  final int byteMultiplier;

  const TargetSizeUnit(this.label, this.byteMultiplier);
}

/// Content profile detected from document analysis
enum DocumentContentType {
  textOnly(
    'Text-Only Document',
    'Fast lossless compression and syntax stream optimization.',
  ),
  scanned(
    'Scanned Document',
    'Optimizes scanned page images while preserving searchable OCR text.',
  ),
  photoHeavy(
    'Photo-Heavy Document',
    'Adaptive image downsampling and multi-stream JPEG re-encoding.',
  ),
  mixed(
    'Mixed Document',
    'Balanced optimization of vector text and embedded visual resources.',
  );

  final String displayName;
  final String description;

  const DocumentContentType(this.displayName, this.description);
}

/// Advanced manual configuration options for PDF and file compression
class AdvancedCompressionSettings {
  final bool enableDownsampling;
  final int targetDpi; // 72, 96, 120, 150, 200, 300
  final int jpegQuality; // 30 - 95
  final bool optimizeImages;
  final bool removeUnusedResources;
  final bool removeMetadata;
  final bool convertToGrayscale;
  final bool losslessOptimization;
  final bool preserveDocumentQuality;
  final bool preserveText;
  final bool preserveLinks;
  final bool preserveBookmarks;
  final bool preserveAnnotations;
  final bool preserveForms;
  final bool preservePageDimensions;

  const AdvancedCompressionSettings({
    this.enableDownsampling = true,
    this.targetDpi = 150,
    this.jpegQuality = 75,
    this.optimizeImages = true,
    this.removeUnusedResources = true,
    this.removeMetadata = true,
    this.convertToGrayscale = false,
    this.losslessOptimization = false,
    this.preserveDocumentQuality = true,
    this.preserveText = true,
    this.preserveLinks = true,
    this.preserveBookmarks = true,
    this.preserveAnnotations = true,
    this.preserveForms = true,
    this.preservePageDimensions = true,
  });

  /// Factory preset configurations
  factory AdvancedCompressionSettings.fromPreset(CompressionPreset preset) {
    switch (preset) {
      case CompressionPreset.low:
        return const AdvancedCompressionSettings(
          enableDownsampling: true,
          targetDpi: 220,
          jpegQuality: 88,
          optimizeImages: true,
          removeUnusedResources: true,
          removeMetadata: false,
          convertToGrayscale: false,
          losslessOptimization: false,
          preserveDocumentQuality: true,
        );
      case CompressionPreset.medium:
        return const AdvancedCompressionSettings(
          enableDownsampling: true,
          targetDpi: 150,
          jpegQuality: 75,
          optimizeImages: true,
          removeUnusedResources: true,
          removeMetadata: true,
          convertToGrayscale: false,
          losslessOptimization: false,
          preserveDocumentQuality: true,
        );
      case CompressionPreset.high:
        return const AdvancedCompressionSettings(
          enableDownsampling: true,
          targetDpi: 96,
          jpegQuality: 52,
          optimizeImages: true,
          removeUnusedResources: true,
          removeMetadata: true,
          convertToGrayscale: false,
          losslessOptimization: false,
          preserveDocumentQuality: true,
        );
    }
  }

  AdvancedCompressionSettings copyWith({
    bool? enableDownsampling,
    int? targetDpi,
    int? jpegQuality,
    bool? optimizeImages,
    bool? removeUnusedResources,
    bool? removeMetadata,
    bool? convertToGrayscale,
    bool? losslessOptimization,
    bool? preserveDocumentQuality,
    bool? preserveText,
    bool? preserveLinks,
    bool? preserveBookmarks,
    bool? preserveAnnotations,
    bool? preserveForms,
    bool? preservePageDimensions,
  }) {
    return AdvancedCompressionSettings(
      enableDownsampling: enableDownsampling ?? this.enableDownsampling,
      targetDpi: targetDpi ?? this.targetDpi,
      jpegQuality: jpegQuality ?? this.jpegQuality,
      optimizeImages: optimizeImages ?? this.optimizeImages,
      removeUnusedResources:
          removeUnusedResources ?? this.removeUnusedResources,
      removeMetadata: removeMetadata ?? this.removeMetadata,
      convertToGrayscale: convertToGrayscale ?? this.convertToGrayscale,
      losslessOptimization: losslessOptimization ?? this.losslessOptimization,
      preserveDocumentQuality:
          preserveDocumentQuality ?? this.preserveDocumentQuality,
      preserveText: preserveText ?? this.preserveText,
      preserveLinks: preserveLinks ?? this.preserveLinks,
      preserveBookmarks: preserveBookmarks ?? this.preserveBookmarks,
      preserveAnnotations: preserveAnnotations ?? this.preserveAnnotations,
      preserveForms: preserveForms ?? this.preserveForms,
      preservePageDimensions:
          preservePageDimensions ?? this.preservePageDimensions,
    );
  }
}

/// Complete configuration passed into CompressPdfEngine
class CompressPdfConfig {
  final CompressionPreset preset;
  final int? targetSizeBytes;
  final AdvancedCompressionSettings advanced;

  const CompressPdfConfig({
    this.preset = CompressionPreset.medium,
    this.targetSizeBytes,
    this.advanced = const AdvancedCompressionSettings(),
  });
}

/// Comprehensive compression outcome with full telemetry and validation proof
class CompressPdfExecutionResult extends CompressPdfResult {
  final File outputFile;
  final int spaceSavedBytes;
  final bool targetMet;
  final int? targetSizeBytes;
  final Duration duration;
  final DocumentContentType detectedType;
  final int pageCount;
  final int imagesOptimizedCount;
  final String summaryMessage;
  final CompressionPreset preset;
  final String? targetExplanation;

  const CompressPdfExecutionResult({
    required super.document,
    required super.originalSizeBytes,
    required super.compressedSizeBytes,
    required super.reductionPercentage,
    required super.isReduced,
    required this.outputFile,
    required this.spaceSavedBytes,
    required this.targetMet,
    this.targetSizeBytes,
    required this.duration,
    required this.detectedType,
    required this.pageCount,
    required this.imagesOptimizedCount,
    required this.summaryMessage,
    this.preset = CompressionPreset.medium,
    this.targetExplanation,
  });

  bool get isLarger => compressedSizeBytes > originalSizeBytes;
  String get outputFileName => outputFile.path.split(RegExp(r'[\\/]')).last;
}
