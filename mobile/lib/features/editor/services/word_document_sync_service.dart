import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../models/docx_document_model.dart';
import 'docx_export_service.dart';
import 'docx_import_service.dart';

enum CloudSyncState {
  localOnly,
  savedLocal,
  pendingSync,
  syncing,
  synced,
  conflict,
  failed,
}

class WordDocumentSyncService {
  static const String _pendingQueueKey = 'word_editor_pending_sync_paths';
  static final Set<String> _activeUploads = <String>{};

  static Future<Directory> _getRecoveryDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}word_recovery');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static String _recoveryKey(String targetPath) {
    final safe = base64Url.encode(utf8.encode(targetPath)).replaceAll('=', '');
    return safe.length > 64 ? safe.substring(0, 64) : safe;
  }

  /// Writes a crash-recovery snapshot of the current editing buffer without
  /// touching the original file.
  static Future<void> saveRecoveryDraft({
    required String targetKey,
    required DocxDocument document,
  }) async {
    try {
      final dir = await _getRecoveryDir();
      final key = _recoveryKey(targetKey);
      final docxBytes = DocxExportService.serializeRichDocx(document);
      final draftFile = File('${dir.path}${Platform.pathSeparator}$key.docx');
      await draftFile.writeAsBytes(docxBytes, flush: true);

      final metaFile = File('${dir.path}${Platform.pathSeparator}$key.json');
      await metaFile.writeAsString(
        jsonEncode({
          'targetKey': targetKey,
          'title': document.title,
          'updatedAt': DateTime.now().toIso8601String(),
        }),
        flush: true,
      );
    } catch (_) {}
  }

  /// Checks whether a newer unsaved recovery draft exists for [targetKey].
  static Future<DocxDocument?> loadRecoveryDraft({
    required String targetKey,
    DateTime? originalModifiedAt,
  }) async {
    try {
      final dir = await _getRecoveryDir();
      final key = _recoveryKey(targetKey);
      final draftFile = File('${dir.path}${Platform.pathSeparator}$key.docx');
      final metaFile = File('${dir.path}${Platform.pathSeparator}$key.json');
      if (!await draftFile.exists() || !await metaFile.exists()) return null;

      final meta =
          jsonDecode(await metaFile.readAsString()) as Map<String, dynamic>;
      final draftTime = DateTime.tryParse(meta['updatedAt']?.toString() ?? '');
      if (originalModifiedAt != null &&
          draftTime != null &&
          !draftTime.isAfter(originalModifiedAt)) {
        return null;
      }
      return await DocxImportService.importRichDocxFile(draftFile);
    } catch (_) {
      return null;
    }
  }

  static Future<void> clearRecoveryDraft(String targetKey) async {
    try {
      final dir = await _getRecoveryDir();
      final key = _recoveryKey(targetKey);
      final draftFile = File('${dir.path}${Platform.pathSeparator}$key.docx');
      final metaFile = File('${dir.path}${Platform.pathSeparator}$key.json');
      if (await draftFile.exists()) await draftFile.delete();
      if (await metaFile.exists()) await metaFile.delete();
    } catch (_) {}
  }

  /// Marks a local file path as having pending offline edits to sync when online.
  static Future<void> markPendingSync(String filePath) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_pendingQueueKey) ?? <String>[];
    if (!list.contains(filePath)) {
      list.add(filePath);
      await prefs.setStringList(_pendingQueueKey, list);
    }
  }

  static Future<void> clearPendingSync(String filePath) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_pendingQueueKey) ?? <String>[];
    if (list.remove(filePath)) {
      await prefs.setStringList(_pendingQueueKey, list);
    }
  }

  static Future<bool> isPendingSync(String filePath) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_pendingQueueKey) ?? <String>[];
    return list.contains(filePath);
  }

  /// Checks if the cloud copy in [provider] was updated more recently than
  /// [localKnownSyncedAt], indicating a potential sync conflict.
  static bool hasCloudConflict({
    required DocumentModel? docModel,
    required DocumentProvider provider,
    DateTime? localKnownSyncedAt,
  }) {
    if (docModel == null || localKnownSyncedAt == null) return false;
    final latest = provider.documents
        .where((d) => d.id == docModel.id)
        .firstOrNull;
    if (latest == null) return false;
    return latest.updatedAt.isAfter(
      localKnownSyncedAt.add(const Duration(seconds: 3)),
    );
  }

  /// Safely syncs [docModel] to cloud without duplicate concurrent uploads.
  static Future<DocumentModel?> syncDocumentToCloud({
    required DocumentModel docModel,
    required DocumentProvider provider,
  }) async {
    final key = docModel.storagePath ?? docModel.id;
    if (_activeUploads.contains(key)) {
      return null;
    }
    _activeUploads.add(key);
    try {
      await provider.uploadDocumentToCloud(docModel);
      if (docModel.storagePath != null) {
        await clearPendingSync(docModel.storagePath!);
      }
      return provider.documents.where((d) => d.id == docModel.id).firstOrNull ??
          docModel.copyWith(syncStatus: SyncStatus.synced);
    } finally {
      _activeUploads.remove(key);
    }
  }
}
