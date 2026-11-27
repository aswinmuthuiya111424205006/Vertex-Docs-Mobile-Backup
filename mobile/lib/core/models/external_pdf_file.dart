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

  String get displayTitle {
    if (fileName.toLowerCase().endsWith('.pdf') && fileName.length > 4) {
      return fileName.substring(0, fileName.length - 4);
    }
    return fileName;
  }

  /// Sanitizes an incoming filename to prevent path traversal (`..`, `/`, `\`).
  static String sanitizeFileName(String rawName) {
    final cleaned = rawName
        .replaceAll('\\', '_')
        .replaceAll('/', '_')
        .replaceAll('..', '_')
        .trim();
    final safe = cleaned.isEmpty
        ? 'External_Document_${DateTime.now().millisecondsSinceEpoch}.pdf'
        : cleaned;
    return safe.toLowerCase().endsWith('.pdf') ? safe : '$safe.pdf';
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
