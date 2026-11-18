import 'dart:io';
import '../services/local_pdf_service.dart';

/// Compression preset levels
enum CompressionPreset {
  low('Low Compression', 'Top Quality', 'Safe structural optimization, preserves original image fidelity and layout.'),
  medium('Medium Compression', 'Recommended', 'Balanced reduction, downsamples large photos to 150 DPI with 75% quality.'),
  high('High Compression', 'Max Space Saved', 'Aggressive reduction, re-encodes photos to 96 DPI with 55% quality.');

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
  textOnly('Text-Only Document', 'Fast lossless compression and syntax stream optimization.'),
  scanned('Scanned Document', 'Optimizes scanned page images while preserving searchable OCR text.'),
  photoHeavy('Photo-Heavy Document', 'Adaptive image downsampling and multi-stream JPEG re-encoding.'),
  mixed('Mixed Document', 'Balanced optimization of vector text and embedded visual resources.');

  final String displayName;
  final String description;

  const DocumentContentType(this.displayName, this.description);
}

/// Advanced manual configuration options for PDF compression
class AdvancedCompressionSettings {
  final bool enableDownsampling;
  final int targetDpi; // 72, 96, 120, 150, 200, 300
  final int jpegQuality; // 30 - 95
  final bool optimizeImages;
  final bool removeUnusedResources;
  final bool removeMetadata;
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
          enableDownsampling: false,
          targetDpi: 220,
          jpegQuality: 88,
          optimizeImages: false,
          removeUnusedResources: true,
          removeMetadata: false,
        );
      case CompressionPreset.medium:
        return const AdvancedCompressionSettings(
          enableDownsampling: true,
          targetDpi: 150,
          jpegQuality: 75,
          optimizeImages: true,
          removeUnusedResources: true,
          removeMetadata: true,
        );
      case CompressionPreset.high:
        return const AdvancedCompressionSettings(
          enableDownsampling: true,
          targetDpi: 96,
          jpegQuality: 55,
          optimizeImages: true,
          removeUnusedResources: true,
          removeMetadata: true,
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
      removeUnusedResources: removeUnusedResources ?? this.removeUnusedResources,
      removeMetadata: removeMetadata ?? this.removeMetadata,
      preserveText: preserveText ?? this.preserveText,
      preserveLinks: preserveLinks ?? this.preserveLinks,
      preserveBookmarks: preserveBookmarks ?? this.preserveBookmarks,
      preserveAnnotations: preserveAnnotations ?? this.preserveAnnotations,
      preserveForms: preserveForms ?? this.preserveForms,
      preservePageDimensions: preservePageDimensions ?? this.preservePageDimensions,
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
  });
}
