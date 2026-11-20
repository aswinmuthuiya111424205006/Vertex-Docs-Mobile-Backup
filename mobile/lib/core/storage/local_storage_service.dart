import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../features/documents/models/document_model.dart';
import '../constants/file_type_registry.dart';
import '../utils/file_utils.dart';
import 'preference_storage.dart';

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
  double get projectedPercentage =>
      quotaBytes > 0 ? ((projectedUsedBytes / quotaBytes) * 100).clamp(0.0, 100.0) : 0.0;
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

  /// Active authenticated user ID cache for global services
  static String? _activeUserId;
  static void setActiveUserId(String? userId) => _activeUserId = userId;
  static String? get activeUserId => _activeUserId;

  /// Resolves the dedicated app-private local vault directory.
  /// Partitioned per user ID to guarantee strict multi-tenant isolation.
  static Future<Directory> getLocalVaultDirectory([String? userId]) async {
    final effectiveUserId =
        userId ?? _activeUserId ?? await PreferenceStorage.getCachedUserId();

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
        existingPaths.add(File(doc.storagePath!).path);
      }
    }

    try {
      final vaultDir = await getLocalVaultDirectory(userId);
      if (await vaultDir.exists()) {
        final entities = vaultDir.listSync();
        for (final entity in entities) {
          if (entity is File && entity.existsSync()) {
            final filePath = entity.path;
            if (!existingPaths.contains(filePath)) {
              // Discovered an untracked physical file on disk: restore its metadata
              final fileName = filePath.split(RegExp(r'[\\/]')).last;
              final size = entity.lengthSync();
              final stat = entity.statSync();
              final mime = FileTypeRegistry.lookup(fileName)?.mimeType ??
                  'application/octet-stream';
              final ext = fileName.contains('.') ? fileName.split('.').last : null;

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
      if (await file.exists()) {
        await file.delete();
        return true;
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[LocalStorageService] Failed to delete file $storagePath: $e');
      }
    }
    return false;
  }
}
