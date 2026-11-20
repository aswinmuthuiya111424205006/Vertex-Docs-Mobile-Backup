import 'dart:convert';

class FileUtils {
  static String formatBytes(int bytes, [int decimals = 1]) {
    if (bytes <= 0) return '0 B';
    const suffixes = ['B', 'KB', 'MB', 'GB', 'TB'];
    var i = (bytes.bitLength - 1) ~/ 10;
    if (i >= suffixes.length) i = suffixes.length - 1;
    final value = bytes / (1 << (i * 10));
    return '${value.toStringAsFixed(decimals)} ${suffixes[i]}';
  }

  static bool isPdf(String fileName) {
    return fileName.trim().toLowerCase().endsWith('.pdf');
  }

  static bool isWord(String fileName) {
    final lower = fileName.trim().toLowerCase();
    return lower.endsWith('.doc') ||
        lower.endsWith('.docx') ||
        lower.endsWith('.rtf') ||
        lower.endsWith('.txt');
  }

  static bool isImage(String fileName) {
    final lower = fileName.trim().toLowerCase();
    return lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.bmp') ||
        lower.endsWith('.gif');
  }

  static String getFileExtension(String fileName) {
    final parts = fileName.split('.');
    if (parts.length > 1) {
      return parts.last.toUpperCase();
    }
    return 'FILE';
  }

  /// Estimates the number of pages in a PDF byte array using fast binary inspection
  static int? estimatePdfPageCount(List<int> bytes) {
    try {
      final content = latin1.decode(bytes, allowInvalid: true);
      final countRegex = RegExp(r'/Type\s*/Pages\b[^>]*?/Count\s+(\d+)', dotAll: true);
      final countMatch = countRegex.firstMatch(content);
      if (countMatch != null) {
        final count = int.tryParse(countMatch.group(1)!);
        if (count != null && count > 0) return count;
      }

      final pageRegex = RegExp(r'/Type\s*/Page\b(?!s)');
      final count = pageRegex.allMatches(content).length;
      if (count > 0) return count;
    } catch (_) {}
    return null;
  }
}
