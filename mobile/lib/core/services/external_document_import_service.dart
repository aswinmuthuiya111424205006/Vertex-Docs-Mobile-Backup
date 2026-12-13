import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../features/auth/providers/auth_provider.dart';
import '../../features/documents/models/document_model.dart';
import '../../features/documents/providers/document_provider.dart';
import '../../features/documents/services/document_api_service.dart';
import '../constants/app_colors.dart';
import '../constants/app_constants.dart';
import '../constants/file_type_registry.dart';
import '../models/external_pdf_file.dart';
import '../storage/local_storage_service.dart';
import 'external_pdf_intent_service.dart';

enum ExternalImportStatus {
  saved,
  alreadyExists,
  authRequired,
  insufficientStorage,
  failed,
}

class ExternalImportResult {
  final ExternalImportStatus status;
  final DocumentModel? document;
  final String message;

  const ExternalImportResult({
    required this.status,
    this.document,
    required this.message,
  });
}

/// Handles saving externally opened or user-picked documents into Vertex Docs
/// managed storage with atomic staging, SHA-256 duplicate detection,
/// collision-safe filenames, and metadata registration in [DocumentProvider].
class ExternalDocumentImportService {
  ExternalDocumentImportService._();

  /// Resolves a collision-safe [File] path inside [vaultDir] for [rawFileName],
  /// preserving the original filename and extension when unused, or appending
  /// ` (1)`, ` (2)`, etc. when a file with the same name already exists.
  static File resolveUniqueVaultFile(Directory vaultDir, String rawFileName) {
    final sanitized = ExternalPdfFile.sanitizeFileName(rawFileName);
    return LocalStorageService.resolveUniqueVaultFile(vaultDir, sanitized);
  }

  /// Imports a user-selected local [file] into the managed vault.
  static Future<ExternalImportResult> importLocalFile({
    required File file,
    required String userId,
    required DocumentProvider docProvider,
    Directory? overrideVaultDir,
  }) async {
    final rawName = file.uri.pathSegments.isNotEmpty
        ? file.uri.pathSegments.last
        : 'Document.pdf';
    final ext = FileTypeRegistry.extractExtension(rawName);
    if (!ExternalPdfFile.supportedExtensions.contains(ext)) {
      return ExternalImportResult(
        status: ExternalImportStatus.failed,
        message: 'Unsupported document format: $rawName',
      );
    }

    final size = file.existsSync() ? file.lengthSync() : 0;
    final extFile = ExternalPdfFile(
      filePath: file.path,
      fileName: ExternalPdfFile.sanitizeFileName(rawName, fallbackExt: ext),
      mimeType: FileTypeRegistry.getMimeType(rawName),
      fileSizeBytes: size,
      sourceAction: 'local_import',
      sourceUri: file.path,
      eventId: 'import_${DateTime.now().microsecondsSinceEpoch}',
      receivedAt: DateTime.now(),
    );

    return importToLibrary(
      externalFile: extFile,
      userId: userId,
      docProvider: docProvider,
      hasCloudAccess: false,
      overrideVaultDir: overrideVaultDir,
    );
  }

  /// Imports [externalFile] into managed `vault_documents` storage for [userId]
  /// using atomic `.tmp` staging and SHA-256 duplicate detection, and registers
  /// its metadata in [docProvider].
  static Future<ExternalImportResult> importToLibrary({
    required ExternalPdfFile externalFile,
    required String userId,
    required DocumentProvider docProvider,
    required bool hasCloudAccess,
    bool allowCloudUpload = false,
    Directory? overrideVaultDir,
  }) async {
    final sourceFile = externalFile.file;
    if (!await sourceFile.exists()) {
      return const ExternalImportResult(
        status: ExternalImportStatus.failed,
        message: 'Source document is no longer available.',
      );
    }

    final fileSize = await sourceFile.length();
    if (fileSize <= 0) {
      return const ExternalImportResult(
        status: ExternalImportStatus.failed,
        message: 'Cannot save an empty document (0 bytes).',
      );
    }

    if (fileSize > AppConstants.maxFileSizeBytes) {
      return const ExternalImportResult(
        status: ExternalImportStatus.failed,
        message: 'File exceeds maximum allowed size of 25 MB.',
      );
    }

    final isValid = await ExternalPdfIntentService.validateDocumentFile(
      sourceFile,
      externalFile.fileName,
    );
    if (!isValid) {
      return ExternalImportResult(
        status: ExternalImportStatus.failed,
        message: 'Unsupported or corrupted document: ${externalFile.fileName}',
      );
    }

    // Check local vault storage quota before copying
    final quotaCheck = docProvider.checkCanFitOperation(fileSize);
    if (!quotaCheck.canFit) {
      return ExternalImportResult(
        status: ExternalImportStatus.insufficientStorage,
        message:
            'Insufficient local vault storage (${quotaCheck.formattedRemaining} remaining, need ${quotaCheck.formattedEstimated}).',
      );
    }

    // Compute SHA-256 hash for content-based duplicate detection
    final sha256Hash = await LocalStorageService.calculateSha256(sourceFile);

    final alreadyImported = docProvider.documents.any((d) {
      if (d.userId != null && d.userId != userId) return false;
      if (sha256Hash.isNotEmpty &&
          d.checksumSha256 != null &&
          d.checksumSha256!.isNotEmpty) {
        return d.checksumSha256 == sha256Hash;
      }
      return d.fileName == externalFile.fileName && d.fileSizeBytes == fileSize;
    });
    if (alreadyImported) {
      return const ExternalImportResult(
        status: ExternalImportStatus.alreadyExists,
        message: 'This document is already saved in your Vertex Docs library.',
      );
    }

    File? tmpFile;
    try {
      final Directory vaultDir =
          overrideVaultDir ??
          await LocalStorageService.getLocalVaultDirectory(userId);
      if (!await vaultDir.exists()) {
        await vaultDir.create(recursive: true);
      }

      final targetFile = resolveUniqueVaultFile(
        vaultDir,
        externalFile.fileName,
      );
      tmpFile = File('${targetFile.path}.tmp');
      if (await tmpFile.exists()) {
        await tmpFile.delete();
      }

      // Atomic staged copy: write to .tmp, verify byte length, then rename
      await sourceFile.copy(tmpFile.path);
      if (!await tmpFile.exists() || await tmpFile.length() != fileSize) {
        throw Exception('Interrupted file copy while saving to vault.');
      }
      final savedFile = await tmpFile.rename(targetFile.path);
      tmpFile = null;

      final storedName = savedFile.uri.pathSegments.isNotEmpty
          ? savedFile.uri.pathSegments.last
          : externalFile.fileName;
      final title = externalFile.displayTitle;
      final ext = FileTypeRegistry.extractExtension(externalFile.fileName);
      final mime = FileTypeRegistry.getMimeType(externalFile.fileName);
      final now = DateTime.now();

      if (allowCloudUpload && hasCloudAccess) {
        if (fileSize > docProvider.cloudVaultRemainingBytes &&
            docProvider.cloudVaultQuotaBytes > 0) {
          return const ExternalImportResult(
            status: ExternalImportStatus.insufficientStorage,
            message: 'Insufficient cloud storage quota for this document.',
          );
        }

        final uploadedDoc = await DocumentApiService.uploadDocument(
          file: savedFile,
          title: title,
          description: 'Imported into Vertex Docs managed storage.',
        );
        final persisted = uploadedDoc.copyWith(
          storagePath: savedFile.path,
          userId: userId,
          checksumSha256: sha256Hash,
          originalFileName: externalFile.fileName,
          storedFileName: storedName,
          importedAt: now,
        );
        await docProvider.addDocument(persisted);
        return ExternalImportResult(
          status: ExternalImportStatus.saved,
          document: persisted,
          message: 'Saved "$title" to your Vertex Docs Cloud & Local Vault.',
        );
      }

      final localDoc = DocumentModel(
        id: 'local_ext_${now.microsecondsSinceEpoch}',
        userId: userId,
        title: title,
        fileName: externalFile.fileName,
        originalFileName: externalFile.fileName,
        storedFileName: storedName,
        fileExtension: ext.isNotEmpty ? ext : 'pdf',
        mimeType: mime,
        fileSizeBytes: fileSize,
        checksumSha256: sha256Hash,
        storagePath: savedFile.path,
        description: 'Imported into Vertex Docs managed storage.',
        createdAt: now,
        updatedAt: now,
        importedAt: now,
      );
      await docProvider.addDocument(localDoc);
      return ExternalImportResult(
        status: ExternalImportStatus.saved,
        document: localDoc,
        message: 'Saved "$title" to your Vertex Docs Local Vault.',
      );
    } catch (e) {
      return ExternalImportResult(
        status: ExternalImportStatus.failed,
        message: 'Could not save document: $e',
      );
    } finally {
      if (tmpFile != null && await tmpFile.exists()) {
        try {
          await tmpFile.delete();
        } catch (_) {}
      }
    }
  }

  /// UI helper for saving an external document with auth gating and snackbar feedback.
  static Future<ExternalImportResult> saveExternalDocumentWithUi(
    BuildContext context,
    ExternalPdfFile externalFile,
  ) async {
    final authProvider = context.read<AuthProvider>();
    if (!authProvider.isAuthenticated || authProvider.currentUser == null) {
      ExternalPdfIntentService.instance.setPendingSaveAfterLogin(externalFile);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'Sign in required to save this document to your Vertex Docs account.',
            ),
            backgroundColor: AppColors.primaryColor(context),
            behavior: SnackBarBehavior.floating,
          ),
        );
        Navigator.of(context).pushNamed('/login');
      }
      return const ExternalImportResult(
        status: ExternalImportStatus.authRequired,
        message: 'Authentication required.',
      );
    }

    final docProvider = context.read<DocumentProvider>();
    final user = authProvider.currentUser!;
    final result = await importToLibrary(
      externalFile: externalFile,
      userId: user.id,
      docProvider: docProvider,
      hasCloudAccess: docProvider.hasCloudAccess || user.hasCloudAccess,
    );

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.message),
          backgroundColor:
              result.status == ExternalImportStatus.failed ||
                  result.status == ExternalImportStatus.insufficientStorage
              ? AppColors.error
              : AppColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
    return result;
  }
}
