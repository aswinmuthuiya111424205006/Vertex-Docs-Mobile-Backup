import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import 'local_pdf_service.dart';

class PdfRecoveryDraft {
  final String filePath;
  final List<PdfEditElement> elements;
  final Map<int, int> pageRotations;
  final List<int> insertedBlankPages;
  final List<int> deletedPages;
  final DateTime savedAt;

  const PdfRecoveryDraft({
    required this.filePath,
    required this.elements,
    required this.pageRotations,
    required this.insertedBlankPages,
    required this.deletedPages,
    required this.savedAt,
  });
}

/// Manages PDF crash-recovery drafts, user page bookmarks, offline sync queue,
/// conflict checks, and deduplicated Cloud Vault uploads.
class PdfSyncRecoveryService {
  static const String _pendingSyncKey = 'pdf_editor_pending_sync_paths';
  static const String _bookmarksPrefix = 'pdf_reader_bookmarks_';
  static final Set<String> _activeUploads = <String>{};

  static String _keyForPath(String path) =>
      base64Url.encode(utf8.encode(path)).replaceAll('=', '');

  static Future<Directory> _getRecoveryDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}pdf_recovery');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// User page bookmarks stored per file path.
  static Future<Set<int>> getPinnedPages(String filePath) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList('$_bookmarksPrefix${filePath.hashCode}');
      if (raw == null) return <int>{};
      return raw.map((e) => int.tryParse(e)).whereType<int>().toSet();
    } catch (_) {
      return <int>{};
    }
  }

  static Future<Set<int>> togglePinnedPage(
    String filePath,
    int pageNumber,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final key = '$_bookmarksPrefix${filePath.hashCode}';
    final current = await getPinnedPages(filePath);
    if (current.contains(pageNumber)) {
      current.remove(pageNumber);
    } else {
      current.add(pageNumber);
    }
    final sorted = current.toList()..sort();
    await prefs.setStringList(key, sorted.map((e) => e.toString()).toList());
    return current;
  }

  /// Saves pending un-committed PDF overlays & page operations to recovery storage.
  static Future<void> saveRecoveryDraft({
    required String filePath,
    required List<PdfEditElement> elements,
    required Map<int, int> pageRotations,
    required List<int> insertedBlankPages,
    required List<int> deletedPages,
  }) async {
    try {
      final dir = await _getRecoveryDir();
      final key = _keyForPath(filePath);
      final safeKey = key.length > 64 ? key.substring(0, 64) : key;
      final file = File('${dir.path}${Platform.pathSeparator}$safeKey.json');

      final serializedElements = elements
          .where(
            (e) => e.imageFile == null,
          ) // avoid unserializable File handles
          .map(
            (e) => {
              'id': e.id,
              'type': e.type.name,
              'pageNumber': e.pageNumber,
              'x': e.x,
              'y': e.y,
              'width': e.width,
              'height': e.height,
              'text': e.text,
              'fontSize': e.fontSize,
              'color': e.color.toARGB32(),
              'fillColor': e.fillColor?.toARGB32(),
              'opacity': e.opacity,
              'strokeWidth': e.strokeWidth,
              'isBold': e.isBold,
              'isItalic': e.isItalic,
              'url': e.url,
              'fieldName': e.fieldName,
              'isChecked': e.isChecked,
              'signerName': e.signerName,
              'isCertificate': e.isCertificate,
              'points': e.points?.map((p) => {'dx': p.dx, 'dy': p.dy}).toList(),
            },
          )
          .toList();

      await file.writeAsString(
        jsonEncode({
          'filePath': filePath,
          'savedAt': DateTime.now().toIso8601String(),
          'pageRotations': pageRotations.map(
            (k, v) => MapEntry(k.toString(), v),
          ),
          'insertedBlankPages': insertedBlankPages,
          'deletedPages': deletedPages,
          'elements': serializedElements,
        }),
        flush: true,
      );
    } catch (_) {}
  }

  static Future<PdfRecoveryDraft?> loadRecoveryDraft({
    required String filePath,
    DateTime? fileModifiedAt,
  }) async {
    try {
      final dir = await _getRecoveryDir();
      final key = _keyForPath(filePath);
      final safeKey = key.length > 64 ? key.substring(0, 64) : key;
      final file = File('${dir.path}${Platform.pathSeparator}$safeKey.json');
      if (!await file.exists()) return null;

      final decoded =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final savedAt =
          DateTime.tryParse(decoded['savedAt']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0);
      if (fileModifiedAt != null && !savedAt.isAfter(fileModifiedAt)) {
        return null;
      }

      final rotationsRaw =
          (decoded['pageRotations'] as Map<String, dynamic>?) ?? {};
      final rotations = <int, int>{};
      for (final e in rotationsRaw.entries) {
        final p = int.tryParse(e.key);
        if (p != null && e.value is int) rotations[p] = e.value as int;
      }

      final elementsRaw = (decoded['elements'] as List<dynamic>?) ?? const [];
      final elements = <PdfEditElement>[];
      for (final raw in elementsRaw) {
        if (raw is! Map<String, dynamic>) continue;
        final typeName = raw['type']?.toString() ?? 'text';
        final type = PdfEditElementType.values.firstWhere(
          (t) => t.name == typeName,
          orElse: () => PdfEditElementType.text,
        );
        final pts = (raw['points'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .map(
              (m) => Offset(
                (m['dx'] as num?)?.toDouble() ?? 0,
                (m['dy'] as num?)?.toDouble() ?? 0,
              ),
            )
            .toList();
        elements.add(
          PdfEditElement(
            id: raw['id']?.toString() ?? 'rec_${elements.length}',
            type: type,
            pageNumber: (raw['pageNumber'] as num?)?.toInt() ?? 1,
            x: (raw['x'] as num?)?.toDouble() ?? 20,
            y: (raw['y'] as num?)?.toDouble() ?? 20,
            width: (raw['width'] as num?)?.toDouble(),
            height: (raw['height'] as num?)?.toDouble(),
            text: raw['text']?.toString(),
            fontSize: (raw['fontSize'] as num?)?.toDouble(),
            color: Color((raw['color'] as num?)?.toInt() ?? 0xFF000000),
            fillColor: raw['fillColor'] != null
                ? Color((raw['fillColor'] as num).toInt())
                : null,
            opacity: (raw['opacity'] as num?)?.toDouble() ?? 1.0,
            strokeWidth: (raw['strokeWidth'] as num?)?.toDouble() ?? 2.0,
            isBold: raw['isBold'] == true,
            isItalic: raw['isItalic'] == true,
            url: raw['url']?.toString(),
            fieldName: raw['fieldName']?.toString(),
            isChecked: raw['isChecked'] == true,
            signerName: raw['signerName']?.toString(),
            isCertificate: raw['isCertificate'] == true,
            points: pts,
          ),
        );
      }

      if (elements.isEmpty &&
          rotations.isEmpty &&
          (decoded['insertedBlankPages'] as List?)?.isEmpty != false &&
          (decoded['deletedPages'] as List?)?.isEmpty != false) {
        return null;
      }

      return PdfRecoveryDraft(
        filePath: filePath,
        elements: elements,
        pageRotations: rotations,
        insertedBlankPages:
            ((decoded['insertedBlankPages'] as List?) ?? const [])
                .map((e) => (e as num).toInt())
                .toList(),
        deletedPages: ((decoded['deletedPages'] as List?) ?? const [])
            .map((e) => (e as num).toInt())
            .toList(),
        savedAt: savedAt,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> clearRecoveryDraft(String filePath) async {
    try {
      final dir = await _getRecoveryDir();
      final key = _keyForPath(filePath);
      final safeKey = key.length > 64 ? key.substring(0, 64) : key;
      final file = File('${dir.path}${Platform.pathSeparator}$safeKey.json');
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  /// Offline pending sync tracking.
  static Future<void> markPendingSync(String filePath) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_pendingSyncKey) ?? <String>[];
    if (!list.contains(filePath)) {
      list.add(filePath);
      await prefs.setStringList(_pendingSyncKey, list);
    }
  }

  static Future<void> clearPendingSync(String filePath) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_pendingSyncKey) ?? <String>[];
    if (list.remove(filePath)) {
      await prefs.setStringList(_pendingSyncKey, list);
    }
  }

  static Future<bool> isPendingSync(String filePath) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_pendingSyncKey) ?? <String>[];
    return list.contains(filePath);
  }

  static bool hasCloudConflict({
    required DocumentModel? document,
    required DocumentProvider provider,
    DateTime? localKnownSyncedAt,
  }) {
    if (document == null || localKnownSyncedAt == null) return false;
    final latest = provider.documents
        .where((d) => d.id == document.id)
        .firstOrNull;
    if (latest == null) return false;
    return latest.updatedAt.isAfter(
      localKnownSyncedAt.add(const Duration(seconds: 3)),
    );
  }

  static Future<DocumentModel?> syncToCloud({
    required DocumentModel document,
    required DocumentProvider provider,
  }) async {
    final key = document.storagePath ?? document.id;
    if (_activeUploads.contains(key)) return null;
    _activeUploads.add(key);
    try {
      await provider.uploadDocumentToCloud(document);
      if (document.storagePath != null) {
        await clearPendingSync(document.storagePath!);
      }
      return provider.documents.where((d) => d.id == document.id).firstOrNull ??
          document.copyWith(syncStatus: SyncStatus.synced);
    } finally {
      _activeUploads.remove(key);
    }
  }

  /// Duplicates [sourceFile] cleanly into Local Vault with atomic write verification.
  static Future<DocumentModel> saveAsCopy({
    required File sourceFile,
    required String newTitle,
    String? userId,
  }) async {
    final vaultDir = await LocalPdfService.getLocalVaultDirectory(userId);
    final sanitized = newTitle
        .replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '')
        .replaceAll(RegExp(r'[^\w\s\.-]'), '_');
    final safeBase = sanitized.trim().isEmpty
        ? 'Document_Copy'
        : sanitized.trim();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final destFile = File('${vaultDir.path}/${safeBase}_$ts.pdf');
    final tmp = File('${destFile.path}.tmp');
    final bytes = await sourceFile.readAsBytes();
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(destFile.path);

    return DocumentModel(
      id: 'pdf_copy_$ts',
      userId: userId,
      title: safeBase,
      fileName: '$safeBase.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: bytes.length,
      storagePath: destFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );
  }
}
