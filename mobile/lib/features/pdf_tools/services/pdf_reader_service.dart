import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

/// Exception thrown when a PDF requires a password to open.
class PasswordProtectedException implements Exception {
  final String message;
  const PasswordProtectedException([
    this.message = 'Document is password-protected.',
  ]);

  @override
  String toString() => message;
}

/// Represents a search result occurrence within a document.
class PdfSearchOccurrence {
  final int pageNumber; // 1-based
  final int matchIndex;
  final String snippet;
  final String searchTerm;

  const PdfSearchOccurrence({
    required this.pageNumber,
    required this.matchIndex,
    required this.snippet,
    required this.searchTerm,
  });
}

/// Represents a document bookmark or outline entry.
class PdfBookmarkNode {
  final String title;
  final int destinationPage; // 1-based
  final List<PdfBookmarkNode> children;

  const PdfBookmarkNode({
    required this.title,
    required this.destinationPage,
    this.children = const [],
  });
}

/// Information about a recently opened PDF document.
class RecentDocumentRecord {
  final String path;
  final String title;
  final int pageCount;
  final int lastPageRead;
  final DateTime lastOpened;

  const RecentDocumentRecord({
    required this.path,
    required this.title,
    required this.pageCount,
    required this.lastPageRead,
    required this.lastOpened,
  });

  Map<String, dynamic> toJson() => {
    'path': path,
    'title': title,
    'pageCount': pageCount,
    'lastPageRead': lastPageRead,
    'lastOpened': lastOpened.toIso8601String(),
  };

  factory RecentDocumentRecord.fromJson(Map<String, dynamic> json) {
    return RecentDocumentRecord(
      path: json['path'] as String,
      title: json['title'] as String,
      pageCount: json['pageCount'] as int? ?? 1,
      lastPageRead: json['lastPageRead'] as int? ?? 1,
      lastOpened:
          DateTime.tryParse(json['lastOpened'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}

/// Centralized service powering the PDF Reader capability.
class PdfReaderService {
  static const String _recentDocsKey = 'vertex_pdf_reader_recent_docs';
  static const String _progressKeyPrefix = 'vertex_pdf_reader_progress_';

  /// Loads and verifies a PDF file, checking for passwords and corruption.
  static Future<sf.PdfDocument> loadDocument(
    File file, {
    String? password,
  }) async {
    if (!file.existsSync()) {
      throw ArgumentError('PDF file does not exist: ${file.path}');
    }

    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw FormatException('PDF file is empty (0 bytes).');
    }

    try {
      if (password != null && password.isNotEmpty) {
        return sf.PdfDocument(inputBytes: bytes, password: password);
      } else {
        return sf.PdfDocument(inputBytes: bytes);
      }
    } catch (e) {
      final errStr = e.toString().toLowerCase();
      if (errStr.contains('password') ||
          errStr.contains('encrypted') ||
          errStr.contains('security')) {
        throw const PasswordProtectedException();
      }
      throw FormatException('Failed to open PDF document: $e');
    }
  }

  /// Searches for a text term across all pages in the PDF document.
  static Future<List<PdfSearchOccurrence>> searchText({
    required File file,
    required String query,
    String? password,
    int maxResults = 100,
  }) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return const [];

    final doc = await loadDocument(file, password: password);
    final results = <PdfSearchOccurrence>[];

    try {
      final extractor = sf.PdfTextExtractor(doc);

      for (var pageIdx = 0; pageIdx < doc.pages.count; pageIdx++) {
        final pageNum = pageIdx + 1;
        final pageText = extractor.extractText(
          startPageIndex: pageIdx,
          endPageIndex: pageIdx,
        );
        if (pageText.isEmpty) continue;

        final lowerText = pageText.toLowerCase();
        final lowerQuery = cleanQuery.toLowerCase();
        var startIndex = 0;

        while (startIndex < lowerText.length) {
          final foundIdx = lowerText.indexOf(lowerQuery, startIndex);
          if (foundIdx == -1) break;

          final snippetStart = max(0, foundIdx - 30);
          final snippetEnd = min(
            pageText.length,
            foundIdx + cleanQuery.length + 30,
          );
          var snippet = pageText
              .substring(snippetStart, snippetEnd)
              .replaceAll('\n', ' ');

          if (snippetStart > 0) snippet = '...$snippet';
          if (snippetEnd < pageText.length) snippet = '$snippet...';

          results.add(
            PdfSearchOccurrence(
              pageNumber: pageNum,
              matchIndex: foundIdx,
              snippet: snippet,
              searchTerm: cleanQuery,
            ),
          );

          if (results.length >= maxResults) break;
          startIndex = foundIdx + cleanQuery.length;
        }

        if (results.length >= maxResults) break;
      }
    } finally {
      doc.dispose();
    }

    return results;
  }

  /// Extracts the outline / bookmarks from a PDF document.
  static Future<List<PdfBookmarkNode>> extractBookmarks(
    File file, {
    String? password,
  }) async {
    final doc = await loadDocument(file, password: password);
    final list = <PdfBookmarkNode>[];

    try {
      final bookmarks = doc.bookmarks;
      for (var i = 0; i < bookmarks.count; i++) {
        final bm = bookmarks[i];
        final node = _parseBookmark(bm, doc);
        if (node != null) list.add(node);
      }
    } catch (e) {
      debugPrint('Bookmarks extraction error: $e');
    } finally {
      doc.dispose();
    }

    return list;
  }

  static PdfBookmarkNode? _parseBookmark(
    sf.PdfBookmark bm,
    sf.PdfDocument doc,
  ) {
    var destPage = 1;
    if (bm.destination != null) {
      final pIdx = doc.pages.indexOf(bm.destination!.page);
      if (pIdx >= 0) destPage = pIdx + 1;
    }

    final children = <PdfBookmarkNode>[];
    for (var i = 0; i < bm.count; i++) {
      final childNode = _parseBookmark(bm[i], doc);
      if (childNode != null) children.add(childNode);
    }

    return PdfBookmarkNode(
      title: bm.title.trim().isNotEmpty ? bm.title : 'Section $destPage',
      destinationPage: destPage,
      children: children,
    );
  }

  /// Extracts plain text from a specific page for reading / copying.
  static Future<String> extractPageText(
    File file,
    int pageNumber, {
    String? password,
  }) async {
    final doc = await loadDocument(file, password: password);
    try {
      if (pageNumber < 1 || pageNumber > doc.pages.count) return '';
      final extractor = sf.PdfTextExtractor(doc);
      return extractor.extractText(
        startPageIndex: pageNumber - 1,
        endPageIndex: pageNumber - 1,
      );
    } finally {
      doc.dispose();
    }
  }

  /// Saves the last read page position for a document.
  static Future<void> saveReadingProgress(
    String filePath,
    int pageNumber,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = '$_progressKeyPrefix${filePath.hashCode}';
      await prefs.setInt(key, pageNumber);
    } catch (e) {
      debugPrint('Failed to save reading progress: $e');
    }
  }

  /// Restores the last read page position for a document.
  static Future<int> getReadingProgress(String filePath) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = '$_progressKeyPrefix${filePath.hashCode}';
      return prefs.getInt(key) ?? 1;
    } catch (_) {
      return 1;
    }
  }

  /// Adds a document to the recently read list.
  static Future<void> recordRecentDocument({
    required String filePath,
    required String title,
    required int pageCount,
    required int lastPageRead,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = prefs.getString(_recentDocsKey);
      List<RecentDocumentRecord> recents = [];

      if (jsonStr != null && jsonStr.isNotEmpty) {
        final decoded = jsonDecode(jsonStr) as List<dynamic>;
        recents = decoded
            .map(
              (e) => RecentDocumentRecord.fromJson(e as Map<String, dynamic>),
            )
            .toList();
      }

      recents.removeWhere((r) => r.path == filePath);
      recents.insert(
        0,
        RecentDocumentRecord(
          path: filePath,
          title: title,
          pageCount: pageCount,
          lastPageRead: lastPageRead,
          lastOpened: DateTime.now(),
        ),
      );

      // Keep top 15 recents
      if (recents.length > 15) {
        recents = recents.sublist(0, 15);
      }

      final encoded = jsonEncode(recents.map((r) => r.toJson()).toList());
      await prefs.setString(_recentDocsKey, encoded);
    } catch (e) {
      debugPrint('Failed to record recent doc: $e');
    }
  }

  /// Fetches recently opened documents.
  static Future<List<RecentDocumentRecord>> getRecentDocuments() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = prefs.getString(_recentDocsKey);
      if (jsonStr == null || jsonStr.isEmpty) return const [];

      final decoded = jsonDecode(jsonStr) as List<dynamic>;
      return decoded
          .map((e) => RecentDocumentRecord.fromJson(e as Map<String, dynamic>))
          .where((r) => File(r.path).existsSync())
          .toList();
    } catch (_) {
      return const [];
    }
  }
}
