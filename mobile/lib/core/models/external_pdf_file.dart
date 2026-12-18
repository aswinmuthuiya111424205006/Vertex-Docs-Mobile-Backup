import 'dart:io';

/// Represents a validated PDF document received from an external Android app
/// via `ACTION_VIEW` (Open With) or `ACTION_SEND` (Share Sheet).
class ExternalPdfFile {
  final String filePath;
  final String fileName;
  final String mimeType;
  final int fileSizeBytes;
  final String? sourceAction;
  final String? sourceUri;
  final String eventId;
  final DateTime receivedAt;

  const ExternalPdfFile({
    required this.filePath,
    required this.fileName,
    required this.mimeType,
    required this.fileSizeBytes,
    this.sourceAction,
    this.sourceUri,
    required this.eventId,
    required this.receivedAt,
  });

  File get file => File(filePath);

  bool get isPdf =>
      fileName.toLowerCase().endsWith('.pdf') ||
      mimeType.toLowerCase() == 'application/pdf';

  String get displayTitle {
    final dotIdx = fileName.lastIndexOf('.');
    if (dotIdx > 0) {
      return fileName.substring(0, dotIdx);
    }
    return fileName;
  }

  static const Set<String> supportedExtensions = {
    'pdf',
    'doc',
    'docx',
    'xls',
    'xlsx',
    'ppt',
    'pptx',
    'txt',
    'text',
    'log',
    'rtf',
    'md',
    'markdown',
    'dart',
    'java',
    'kt',
    'kts',
    'py',
    'js',
    'jsx',
    'ts',
    'tsx',
    'html',
    'css',
    'scss',
    'c',
    'cpp',
    'h',
    'cs',
    'php',
    'rb',
    'go',
    'rs',
    'swift',
    'sql',
    'sh',
    'bat',
    'ps1',
    'json',
    'xml',
    'yaml',
    'yml',
    'toml',
    'ini',
    'env',
    'properties',
    'config',
    'conf',
    'csv',
    'tsv',
    'jpg',
    'jpeg',
    'png',
    'webp',
  };

  /// Sanitizes an incoming filename to prevent path traversal (`..`, `/`, `\`)
  /// and control characters while preserving supported document extensions.
  static String sanitizeFileName(String rawName, {String fallbackExt = 'pdf'}) {
    final cleaned = rawName
        .replaceAll('\\', '_')
        .replaceAll('/', '_')
        .replaceAll('..', '_')
        .replaceAll(RegExp(r'[\x00-\x1F]'), '')
        .trim();
    final safe = cleaned.isEmpty
        ? 'External_Document_${DateTime.now().millisecondsSinceEpoch}.$fallbackExt'
        : cleaned;
    final dotIdx = safe.lastIndexOf('.');
    if (dotIdx > 0 && dotIdx < safe.length - 1) {
      final ext = safe.substring(dotIdx + 1).toLowerCase();
      if (supportedExtensions.contains(ext)) {
        return safe;
      }
    }
    return safe.toLowerCase().endsWith('.$fallbackExt')
        ? safe
        : '$safe.$fallbackExt';
  }

  factory ExternalPdfFile.fromMap(Map<dynamic, dynamic> map) {
    final rawPath = map['filePath']?.toString() ?? '';
    final rawName = map['fileName']?.toString() ?? 'Document.pdf';
    return ExternalPdfFile(
      filePath: rawPath,
      fileName: sanitizeFileName(rawName),
      mimeType: map['mimeType']?.toString() ?? 'application/pdf',
      fileSizeBytes: (map['fileSizeBytes'] as num?)?.toInt() ?? 0,
      sourceAction: map['sourceAction']?.toString(),
      sourceUri: map['sourceUri']?.toString(),
      eventId:
          map['eventId']?.toString() ??
          '${DateTime.now().microsecondsSinceEpoch}',
      receivedAt: DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() => {
    'filePath': filePath,
    'fileName': fileName,
    'mimeType': mimeType,
    'fileSizeBytes': fileSizeBytes,
    'sourceAction': sourceAction,
    'sourceUri': sourceUri,
    'eventId': eventId,
    'receivedAt': receivedAt.toIso8601String(),
  };
}
