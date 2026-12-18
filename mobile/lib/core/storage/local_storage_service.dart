import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../features/documents/models/document_model.dart';
import '../constants/file_type_registry.dart';
import '../utils/file_utils.dart';
import 'preference_storage.dart';

/// Exception thrown when an operation would exceed the user's local vault quota.
class StorageQuotaExceededException implements Exception {
  final int requiredBytes;
  final int remainingBytes;
  final int quotaBytes;
  final String message;

  const StorageQuotaExceededException({
    required this.requiredBytes,
    required this.remainingBytes,
    required this.quotaBytes,
    required this.message,
  });

  @override
  String toString() => message;
}

/// Result returned after atomically persisting a file into managed storage.
class ManagedVaultWriteResult {
  final File file;
  final String fileName;
  final String storedFileName;
  final int fileSizeBytes;
  final String checksumSha256;
  final String? userId;

  const ManagedVaultWriteResult({
    required this.file,
    required this.fileName,
    required this.storedFileName,
    required this.fileSizeBytes,
    required this.checksumSha256,
    this.userId,
  });

  /// Convenience builder for a registered local [DocumentModel].
  DocumentModel toDocumentModel({
    required String id,
    required String title,
    required String mimeType,
    String? fileExtension,
    String? originalFileName,
    String? description,
    String? content,
    String? folder,
    SyncStatus syncStatus = SyncStatus.localOnly,
    String? storageKey,
  }) {
    final now = DateTime.now();
    final ext =
        fileExtension ??
        (fileName.contains('.')
            ? fileName.split('.').last.toLowerCase()
            : null);
    return DocumentModel(
      id: id,
      title: title,
      fileName: storedFileName,
      originalFileName: originalFileName ?? fileName,
      storedFileName: storedFileName,
      fileExtension: ext,
      mimeType: mimeType,
      fileSizeBytes: fileSizeBytes,
      checksumSha256: checksumSha256,
      storagePath: file.path,
      storageKey: storageKey,
      description: description,
      content: content,
      createdAt: now,
      updatedAt: now,
      importedAt: now,
      isLocalDraft: false,
      syncStatus: syncStatus,
      folder: folder,
      userId: userId,
    );
  }
}

/// Pre-processing storage space estimation and allowance check result
class StoragePreCheckResult {
  final bool canFit;
  final int currentUsedBytes;
  final int estimatedBytes;
  final int projectedUsedBytes;
  final int quotaBytes;
  final int remainingBytes;
  final int deficitBytes;

  const StoragePreCheckResult({
    required this.canFit,
    required this.currentUsedBytes,
    required this.estimatedBytes,
    required this.projectedUsedBytes,
    required this.quotaBytes,
    required this.remainingBytes,
    required this.deficitBytes,
  });

  String get formattedCurrentUsed => FileUtils.formatBytes(currentUsedBytes);
  String get formattedEstimated => FileUtils.formatBytes(estimatedBytes);
  String get formattedProjected => FileUtils.formatBytes(projectedUsedBytes);
  String get formattedQuota => FileUtils.formatBytes(quotaBytes);
  String get formattedRemaining => FileUtils.formatBytes(remainingBytes);
  String get formattedDeficit => FileUtils.formatBytes(deficitBytes);
  double get projectedPercentage => quotaBytes > 0
      ? ((projectedUsedBytes / quotaBytes) * 100).clamp(0.0, 100.0)
      : 0.0;
}

/// Post-processing storage measurement and quota verification result
class StoragePostCheckResult {
  final bool isExceeded;
  final int actualUsedBytes;
  final int quotaBytes;
  final int remainingBytes;
  final int excessBytes;
  final double usagePercentage;

  const StoragePostCheckResult({
    required this.isExceeded,
    required this.actualUsedBytes,
    required this.quotaBytes,
    required this.remainingBytes,
    required this.excessBytes,
    required this.usagePercentage,
  });

  String get formattedUsed => FileUtils.formatBytes(actualUsedBytes);
  String get formattedQuota => FileUtils.formatBytes(quotaBytes);
  String get formattedRemaining => FileUtils.formatBytes(remainingBytes);
  String get formattedExcess => FileUtils.formatBytes(excessBytes);
}

/// Centralized Local-First Document Storage Service
///
/// Guarantees:
/// 1. 100% on-device permanent persistence in the app-private Local Vault.
/// 2. User-isolated storage paths (`/vault_documents/{userId}`).
/// 3. Zero data deletion on logout, account switch, app update, or token refresh.
/// 4. 100 MB default local allowance per user with pre/post checks.
/// 5. Bi-directional file integrity verification (SHA-256 & byte lengths).
class LocalStorageService {
  /// Default local storage allowance per user: 100 MB (104,857,600 bytes)
  static const int defaultLocalVaultQuotaBytes = 104857600; // 100 MiB

  static int _customLocalVaultQuotaBytes = defaultLocalVaultQuotaBytes;

  /// Allows runtime configuration of local vault storage quota (e.g. for testing)
  static int get localVaultQuotaBytes => _customLocalVaultQuotaBytes;
  static set localVaultQuotaBytes(int bytes) {
    if (bytes > 0) _customLocalVaultQuotaBytes = bytes;
  }

  static void resetQuotaToDefault() {
    _customLocalVaultQuotaBytes = defaultLocalVaultQuotaBytes;
  }

  /// Optional staging directory parent override for deterministic tests.
  @visibleForTesting
  static Directory? stagingParentDirectoryOverride;

  static Directory get stagingParentDirectory =>
      stagingParentDirectoryOverride ?? Directory.systemTemp;

  static Future<String?> _resolveEffectiveUserId(String? userId) async {
    if (userId != null && userId.isNotEmpty) return userId;
    if (_activeUserId != null && _activeUserId!.isNotEmpty) {
      return _activeUserId;
    }
    try {
      return await PreferenceStorage.getCachedUserId();
    } catch (_) {
      return null;
    }
  }

  /// Sanitizes a filename so path traversal and reserved OS characters are removed.
  static String sanitizeFileName(String rawName) {
    final base = rawName.split(RegExp(r'[\\/]')).last.trim();
    final cleaned = base
        .replaceAll('..', '_')
        .replaceAll(RegExp(r'[:*?"<>|]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceFirst(RegExp(r'^\.+'), '')
        .trim();
    if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') {
      return 'document_${DateTime.now().millisecondsSinceEpoch}';
    }
    return cleaned;
  }

  /// Sanitizes an optional user-supplied output title with a deterministic fallback.
  static String sanitizeTitle(String? rawTitle, {required String fallback}) {
    final trimmed = rawTitle?.trim() ?? '';
    return sanitizeFileName(trimmed.isEmpty ? fallback : trimmed);
  }

  /// Resolves a collision-safe [File] path inside [vaultDir] for [rawFileName],
  /// appending ` (1)`, ` (2)`, etc. when a file with the same name already exists.
  static File resolveUniqueVaultFile(Directory vaultDir, String rawFileName) {
    final safeName = sanitizeFileName(rawFileName);
    final candidate = File(
      '${vaultDir.path}${Platform.pathSeparator}$safeName',
    );
    if (!candidate.existsSync()) {
      return candidate;
    }

    final dotIndex = safeName.lastIndexOf('.');
    final baseName = dotIndex > 0 ? safeName.substring(0, dotIndex) : safeName;
    final ext = dotIndex > 0 ? safeName.substring(dotIndex) : '';

    for (int counter = 1; counter <= 9999; counter++) {
      final next = File(
        '${vaultDir.path}${Platform.pathSeparator}$baseName ($counter)$ext',
      );
      if (!next.existsSync()) {
        return next;
      }
    }

    return File(
      '${vaultDir.path}${Platform.pathSeparator}${DateTime.now().millisecondsSinceEpoch}_$safeName',
    );
  }

  /// Validates that [estimatedBytes] fits inside the user's managed vault quota.
  /// Throws [StorageQuotaExceededException] if insufficient quota remains.
  static Future<StoragePreCheckResult> ensureQuotaForOperation({
    required int estimatedBytes,
    String? userId,
    int? currentUsedBytes,
    int? quotaBytes,
  }) async {
    final effectiveUserId = await _resolveEffectiveUserId(userId);
    final used =
        currentUsedBytes ?? await calculateUserVaultUsageBytes(effectiveUserId);
    final check = checkCanFitOperation(
      currentUsedBytes: used,
      estimatedBytes: max(0, estimatedBytes),
      quotaBytes: quotaBytes,
    );
    if (!check.canFit) {
      throw StorageQuotaExceededException(
        requiredBytes: max(0, estimatedBytes),
        remainingBytes: check.remainingBytes,
        quotaBytes: check.quotaBytes,
        message:
            'Local vault storage limit exceeded (${check.formattedCurrentUsed} used of '
            '${check.formattedQuota}; need ${check.formattedEstimated}). '
            'Free up space and try again.',
      );
    }
    return check;
  }

  /// Atomically writes [bytes] into [userId]'s managed vault using a temporary
  /// staging file, enforces quota and collision safety, computes SHA-256, and
  /// guarantees temporary-file cleanup on both success and failure.
  ///
  /// When [overwriteExistingFile] is provided, the quota check accounts for the
  /// replaced file's existing size and swaps the verified staged bytes onto
  /// [overwriteExistingFile] only after staging succeeds.
  static Future<ManagedVaultWriteResult> writeBytesToManagedVault({
    required String targetFileName,
    required List<int> bytes,
    String? userId,
    int? currentUsedBytes,
    int? quotaBytes,
    File? sourceFileToPreserveCheck,
    File? overwriteExistingFile,
  }) async {
    final effectiveUserId =
        (userId != null && userId.isNotEmpty) ||
            (_activeUserId != null && _activeUserId!.isNotEmpty)
        ? (userId != null && userId.isNotEmpty ? userId : _activeUserId)
        : (currentUsedBytes != null && overwriteExistingFile != null
              ? null
              : await _resolveEffectiveUserId(userId));
    final int existingTargetBytes =
        overwriteExistingFile != null && overwriteExistingFile.existsSync()
        ? overwriteExistingFile.lengthSync()
        : 0;
    final int baseUsed =
        currentUsedBytes ?? await calculateUserVaultUsageBytes(effectiveUserId);
    final int effectiveCurrentUsed = overwriteExistingFile != null
        ? max(0, baseUsed - existingTargetBytes)
        : baseUsed;

    final quotaCheck = checkCanFitOperation(
      currentUsedBytes: effectiveCurrentUsed,
      estimatedBytes: max(0, bytes.length),
      quotaBytes: quotaBytes,
    );
    if (!quotaCheck.canFit) {
      throw StorageQuotaExceededException(
        requiredBytes: max(0, bytes.length),
        remainingBytes: quotaCheck.remainingBytes,
        quotaBytes: quotaCheck.quotaBytes,
        message:
            'Local vault storage limit exceeded (${quotaCheck.formattedCurrentUsed} used of '
            '${quotaCheck.formattedQuota}; need ${quotaCheck.formattedEstimated}). '
            'Free up space and try again.',
      );
    }

    late File targetFile;
    if (overwriteExistingFile != null) {
      targetFile = overwriteExistingFile;
      if (!targetFile.parent.existsSync()) {
        targetFile.parent.createSync(recursive: true);
      }
    } else {
      final vaultDir = await getLocalVaultDirectory(effectiveUserId);
      targetFile = resolveUniqueVaultFile(vaultDir, targetFileName);
      if (sourceFileToPreserveCheck != null &&
          targetFile.path == sourceFileToPreserveCheck.path) {
        final safeName = sanitizeFileName(targetFileName);
        final dotIdx = safeName.lastIndexOf('.');
        final stem = dotIdx > 0 ? safeName.substring(0, dotIdx) : safeName;
        final ext = dotIdx > 0 ? safeName.substring(dotIdx) : '';
        targetFile = resolveUniqueVaultFile(vaultDir, '$stem (converted)$ext');
      }
    }

    Directory? stagingDir;
    File? tmpFile;
    File? swapPartFile;
    try {
      stagingDir = stagingParentDirectory.createTempSync('vertex_vault_stage_');
      final stagedName = targetFile.uri.pathSegments.isNotEmpty
          ? targetFile.uri.pathSegments.last
          : sanitizeFileName(targetFileName);
      final staged = File(
        '${stagingDir.path}${Platform.pathSeparator}$stagedName.tmp',
      );
      tmpFile = staged;
      staged.writeAsBytesSync(bytes, flush: true);

      if (!staged.existsSync() || staged.lengthSync() != bytes.length) {
        throw const FileSystemException(
          'Interrupted staging write during conversion.',
        );
      }

      File savedFile;
      try {
        savedFile = staged.renameSync(targetFile.path);
        tmpFile = null;
      } catch (_) {
        final part = File('${targetFile.path}.part');
        swapPartFile = part;
        staged.copySync(part.path);
        if (!part.existsSync() || part.lengthSync() != bytes.length) {
          throw const FileSystemException(
            'Interrupted cross-device staging copy.',
          );
        }
        try {
          savedFile = part.renameSync(targetFile.path);
          swapPartFile = null;
        } catch (_) {
          part.copySync(targetFile.path);
          savedFile = targetFile;
        }
      }

      if (!savedFile.existsSync() || savedFile.lengthSync() != bytes.length) {
        throw const FileSystemException(
          'Failed to commit converted file to managed storage.',
        );
      }

      final storedFileName = savedFile.uri.pathSegments.isNotEmpty
          ? savedFile.uri.pathSegments.last
          : stagedName;
      final checksum = sha256.convert(bytes).toString();

      return ManagedVaultWriteResult(
        file: savedFile,
        fileName: storedFileName,
        storedFileName: storedFileName,
        fileSizeBytes: bytes.length,
        checksumSha256: checksum,
        userId: effectiveUserId,
      );
    } finally {
      if (swapPartFile != null && swapPartFile.existsSync()) {
        try {
          swapPartFile.deleteSync();
        } catch (_) {}
      }
      if (tmpFile != null && tmpFile.existsSync()) {
        try {
          tmpFile.deleteSync();
        } catch (_) {}
      }
      if (stagingDir != null && stagingDir.existsSync()) {
        try {
          stagingDir.deleteSync(recursive: true);
        } catch (_) {}
      }
    }
  }

  /// Active authenticated user ID cache for global services
  static String? _activeUserId;
  static void setActiveUserId(String? userId) => _activeUserId = userId;
  static String? get activeUserId => _activeUserId;

  /// Resolves the dedicated app-private local vault directory.
  /// Partitioned per user ID to guarantee strict multi-tenant isolation.
  static Future<Directory> getLocalVaultDirectory([String? userId]) async {
    final effectiveUserId = await _resolveEffectiveUserId(userId);

    Directory baseDir;
    try {
      baseDir = await getApplicationDocumentsDirectory();
    } catch (_) {
      baseDir = Directory.systemTemp;
    }

    final vaultPath = effectiveUserId != null && effectiveUserId.isNotEmpty
        ? '${baseDir.path}/vault_documents/$effectiveUserId'
        : '${baseDir.path}/vault_documents';

    final vaultDir = Directory(vaultPath);
    if (!await vaultDir.exists()) {
      await vaultDir.create(recursive: true);
    }
    return vaultDir;
  }

  /// Estimates output file size before executing a tool operation.
  /// Used for proactive pre-execution storage capacity checks.
  static int estimateOutputSizeBytes(
    File inputFile, {
    double expansionFactor = 1.5,
    int minimumBytes = 512 * 1024, // 512 KB minimum buffer
  }) {
    if (!inputFile.existsSync()) return minimumBytes;
    try {
      final inputSize = inputFile.lengthSync();
      final estimated = (inputSize * expansionFactor).round();
      return max(estimated, minimumBytes);
    } catch (_) {
      return minimumBytes;
    }
  }

  /// Performs pre-execution storage check to prevent exceeding the local 100 MB limit.
  static StoragePreCheckResult checkCanFitOperation({
    required int currentUsedBytes,
    required int estimatedBytes,
    int? quotaBytes,
  }) {
    final quota = quotaBytes ?? _customLocalVaultQuotaBytes;
    final projected = currentUsedBytes + estimatedBytes;
    final isExceeded = projected > quota;

    return StoragePreCheckResult(
      canFit: !isExceeded,
      currentUsedBytes: currentUsedBytes,
      estimatedBytes: estimatedBytes,
      projectedUsedBytes: projected,
      quotaBytes: quota,
      remainingBytes: max(0, quota - currentUsedBytes),
      deficitBytes: isExceeded ? projected - quota : 0,
    );
  }

  /// Performs post-execution storage measurement.
  static StoragePostCheckResult verifyPostProcessingStorage({
    required int actualUsedBytes,
    int? quotaBytes,
  }) {
    final quota = quotaBytes ?? _customLocalVaultQuotaBytes;
    final isExceeded = actualUsedBytes > quota;
    final excess = isExceeded ? actualUsedBytes - quota : 0;
    final remaining = max(0, quota - actualUsedBytes);
    final percentage = quota > 0 ? (actualUsedBytes / quota) * 100.0 : 0.0;

    return StoragePostCheckResult(
      isExceeded: isExceeded,
      actualUsedBytes: actualUsedBytes,
      quotaBytes: quota,
      remainingBytes: remaining,
      excessBytes: excess,
      usagePercentage: percentage,
    );
  }

  /// Calculates actual physical bytes occupied by a specific user's vault on disk.
  static Future<int> calculateUserVaultUsageBytes(String? userId) async {
    int totalBytes = 0;
    try {
      final vaultDir = await getLocalVaultDirectory(userId);
      if (await vaultDir.exists()) {
        final entities = vaultDir.listSync(recursive: true);
        for (final entity in entities) {
          if (entity is File && entity.existsSync()) {
            totalBytes += entity.lengthSync();
          }
        }
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[LocalStorageService] Error calculating vault usage: $e');
      }
    }
    return totalBytes;
  }

  /// Reconciles physical files on disk with the user's stored metadata.
  /// If a physical file exists on disk in the user's vault that is not in [knownDocs],
  /// automatically creates and restores a DocumentModel for it so no document is ever lost.
  static Future<List<DocumentModel>> syncVaultWithDisk({
    required String? userId,
    required List<DocumentModel> knownDocs,
  }) async {
    final reconciled = List<DocumentModel>.from(knownDocs);
    final existingPaths = <String>{};

    for (final doc in knownDocs) {
      if (doc.storagePath != null) {
        existingPaths.add(File(doc.storagePath!).path.replaceAll('\\', '/'));
      }
    }

    try {
      final vaultDir = await getLocalVaultDirectory(userId);
      if (await vaultDir.exists()) {
        final entities = vaultDir.listSync();
        for (final entity in entities) {
          if (entity is File && entity.existsSync()) {
            final filePath = entity.path;
            final normalizedPath = filePath.replaceAll('\\', '/');
            if (!existingPaths.contains(normalizedPath)) {
              // Discovered an untracked physical file on disk: restore its metadata
              final fileName = filePath.split(RegExp(r'[\\/]')).last;
              final size = entity.lengthSync();
              final stat = entity.statSync();
              final mime =
                  FileTypeRegistry.lookup(fileName)?.mimeType ??
                  'application/octet-stream';
              final ext = fileName.contains('.')
                  ? fileName.split('.').last
                  : null;

              final restoredDoc = DocumentModel(
                id: 'disk_${stat.modified.millisecondsSinceEpoch}_${fileName.hashCode.abs()}',
                title: fileName.replaceAll(RegExp(r'\.[a-zA-Z0-9]+$'), ''),
                fileName: fileName,
                mimeType: mime,
                fileSizeBytes: size,
                storagePath: filePath,
                fileExtension: ext,
                createdAt: stat.changed,
                updatedAt: stat.modified,
                isLocalDraft: false,
                syncStatus: SyncStatus.localOnly,
                userId: userId,
              );
              reconciled.add(restoredDoc);
              existingPaths.add(filePath);
            }
          }
        }
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[LocalStorageService] Disk reconciliation error: $e');
      }
    }

    return reconciled;
  }

  /// Calculates SHA-256 checksum for end-to-end file integrity verification.
  static Future<String> calculateSha256(File file) async {
    if (!await file.exists()) return '';
    try {
      final bytes = await file.readAsBytes();
      final digest = sha256.convert(bytes);
      return digest.toString();
    } catch (e) {
      return '';
    }
  }

  /// Safely deletes a file from the user's local vault.
  static Future<bool> deleteVaultFile(String? storagePath) async {
    if (storagePath == null || storagePath.isEmpty) return false;
    try {
      final file = File(storagePath);
      if (file.existsSync()) {
        file.deleteSync();
        return true;
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint(
          '[LocalStorageService] Failed to delete file $storagePath: $e',
        );
      }
    }
    return false;
  }

  /// Calculates temporary cache bytes without touching Local Vault documents.
  static Future<int> calculateTempCacheBytes() async {
    int totalBytes = 0;
    try {
      final tempDir = await getTemporaryDirectory();
      if (!await tempDir.exists()) return 0;
      for (final entity in tempDir.listSync(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is File && entity.existsSync()) {
          totalBytes += entity.lengthSync();
        }
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[LocalStorageService] Cache size read failed: $e');
      }
    }
    return totalBytes;
  }

  /// Clears temporary conversion/preview files safely while preserving Local Vault documents.
  static Future<({int filesRemoved, int bytesFreed})> clearTempCache() async {
    int filesRemoved = 0;
    int bytesFreed = 0;
    try {
      final tempDir = await getTemporaryDirectory();
      if (!await tempDir.exists()) {
        return (filesRemoved: 0, bytesFreed: 0);
      }
      final docsDir = await getApplicationDocumentsDirectory();
      final vaultPrefix = '${docsDir.path}/vault_documents'.replaceAll(
        '\\',
        '/',
      );

      final children = tempDir.listSync(followLinks: false);
      for (final entity in children) {
        final normalized = entity.path.replaceAll('\\', '/');
        if (normalized.startsWith(vaultPrefix)) {
          continue;
        }
        try {
          if (entity is File) {
            final len = entity.lengthSync();
            entity.deleteSync();
            filesRemoved++;
            bytesFreed += len;
          } else if (entity is Directory) {
            for (final nested in entity.listSync(
              recursive: true,
              followLinks: false,
            )) {
              if (nested is File) {
                bytesFreed += nested.lengthSync();
                filesRemoved++;
              }
            }
            entity.deleteSync(recursive: true);
          }
        } catch (_) {}
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[LocalStorageService] Temp cache cleanup failed: $e');
      }
    }
    return (filesRemoved: filesRemoved, bytesFreed: bytesFreed);
  }
}
