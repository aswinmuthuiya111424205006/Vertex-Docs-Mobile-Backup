import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/file_utils.dart';

enum SyncStatus {
  localOnly,
  uploading,
  synced,
  downloading,
  failed,
  cloudOnly,
}

extension SyncStatusX on SyncStatus {
  String get label {
    switch (this) {
      case SyncStatus.localOnly:
        return 'Local only';
      case SyncStatus.uploading:
        return 'Uploading...';
      case SyncStatus.synced:
        return 'Synced';
      case SyncStatus.downloading:
        return 'Downloading...';
      case SyncStatus.failed:
        return 'Sync failed';
      case SyncStatus.cloudOnly:
        return 'Cloud only';
    }
  }

  IconData get icon {
    switch (this) {
      case SyncStatus.localOnly:
        return Icons.phone_android_rounded;
      case SyncStatus.uploading:
        return Icons.cloud_upload_outlined;
      case SyncStatus.synced:
        return Icons.cloud_done_rounded;
      case SyncStatus.downloading:
        return Icons.cloud_download_outlined;
      case SyncStatus.failed:
        return Icons.sync_problem_rounded;
      case SyncStatus.cloudOnly:
        return Icons.cloud_queue_rounded;
    }
  }

  Color get color {
    switch (this) {
      case SyncStatus.localOnly:
        return AppColors.textSecondary;
      case SyncStatus.uploading:
        return AppColors.accentViolet;
      case SyncStatus.synced:
        return AppColors.success;
      case SyncStatus.downloading:
        return AppColors.accentViolet;
      case SyncStatus.failed:
        return AppColors.error;
      case SyncStatus.cloudOnly:
        return AppColors.accentViolet;
    }
  }

  Color get backgroundColor {
    switch (this) {
      case SyncStatus.localOnly:
        return AppColors.surfaceMuted;
      case SyncStatus.uploading:
        return AppColors.royalBlueSoft;
      case SyncStatus.synced:
        return AppColors.successSoft;
      case SyncStatus.downloading:
        return AppColors.royalBlueSoft;
      case SyncStatus.failed:
        return AppColors.errorSoft;
      case SyncStatus.cloudOnly:
        return AppColors.royalBlueSoft;
    }
  }
}

class DocumentModel {
  final String id;
  final String title;
  final String fileName;
  final String mimeType;
  final int fileSizeBytes;
  final String? storagePath;
  final String? storageKey;
  final String? checksumSha256;
  final String? fileExtension;
  final String? description;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isLocalDraft;
  final String? content;
  final SyncStatus syncStatus;
  final String? folder;
  final String? userId;

  DocumentModel({
    required this.id,
    required this.title,
    required this.fileName,
    required this.mimeType,
    required this.fileSizeBytes,
    this.storagePath,
    this.storageKey,
    this.checksumSha256,
    this.fileExtension,
    this.description,
    required this.createdAt,
    required this.updatedAt,
    this.isLocalDraft = false,
    this.content,
    this.syncStatus = SyncStatus.localOnly,
    this.folder,
    this.userId,
  });

  bool get isPdf => FileUtils.isPdf(fileName) || mimeType.contains('pdf');
  bool get isWord =>
      FileUtils.isWord(fileName) ||
      mimeType.contains('word') ||
      mimeType.contains('document');
  bool get isImage =>
      FileUtils.isImage(fileName) ||
      mimeType.startsWith('image/');

  bool get isLocallyAvailable =>
      (storagePath != null && storagePath!.isNotEmpty) ||
      syncStatus == SyncStatus.localOnly;

  bool get isCloudAvailable =>
      syncStatus == SyncStatus.synced || syncStatus == SyncStatus.cloudOnly;

  String get formattedSize => FileUtils.formatBytes(fileSizeBytes);
  String get formattedDate => DateFormatter.getRelativeTime(updatedAt);

  factory DocumentModel.fromJson(Map<String, dynamic> json) {
    SyncStatus resolvedSyncStatus = SyncStatus.localOnly;
    if (json['syncStatus'] != null) {
      resolvedSyncStatus = SyncStatus.values.firstWhere(
        (e) => e.name == json['syncStatus'].toString(),
        orElse: () => SyncStatus.localOnly,
      );
    } else if (json['isCloudOnly'] == true || json['storagePath'] == null) {
      resolvedSyncStatus = SyncStatus.cloudOnly;
    } else if (json['storageKey'] != null) {
      resolvedSyncStatus = SyncStatus.synced;
    }

    return DocumentModel(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? 'Untitled Document',
      fileName:
          json['fileName']?.toString() ??
          json['file_name']?.toString() ??
          'document.pdf',
      mimeType:
          json['mimeType']?.toString() ??
          json['mime_type']?.toString() ??
          'application/pdf',
      fileSizeBytes:
          int.tryParse(
            json['fileSizeBytes']?.toString() ??
                json['file_size_bytes']?.toString() ??
                '0',
          ) ??
          0,
      storagePath:
          json['storagePath']?.toString() ?? json['storage_path']?.toString(),
      storageKey:
          json['storageKey']?.toString() ?? json['storage_key']?.toString(),
      checksumSha256:
          json['checksumSha256']?.toString() ??
          json['checksum_sha256']?.toString(),
      fileExtension:
          json['fileExtension']?.toString() ??
          json['file_extension']?.toString(),
      description: json['description']?.toString(),
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
      isLocalDraft: json['isLocalDraft'] == true,
      content: json['content']?.toString(),
      syncStatus: resolvedSyncStatus,
      folder: json['folder']?.toString(),
      userId: json['userId']?.toString() ?? json['user_id']?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'fileName': fileName,
      'mimeType': mimeType,
      'fileSizeBytes': fileSizeBytes,
      'storagePath': storagePath,
      'storageKey': storageKey,
      'checksumSha256': checksumSha256,
      'fileExtension': fileExtension,
      'description': description,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'isLocalDraft': isLocalDraft,
      'content': content,
      'syncStatus': syncStatus.name,
      if (folder != null) 'folder': folder,
      if (userId != null) 'userId': userId,
    };
  }

  DocumentModel copyWith({
    String? id,
    String? title,
    String? fileName,
    String? mimeType,
    int? fileSizeBytes,
    String? storagePath,
    bool clearStoragePath = false,
    String? storageKey,
    bool clearStorageKey = false,
    String? checksumSha256,
    String? fileExtension,
    String? description,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? isLocalDraft,
    String? content,
    SyncStatus? syncStatus,
    String? folder,
    String? userId,
  }) {
    return DocumentModel(
      id: id ?? this.id,
      title: title ?? this.title,
      fileName: fileName ?? this.fileName,
      mimeType: mimeType ?? this.mimeType,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      storagePath: clearStoragePath ? null : (storagePath ?? this.storagePath),
      storageKey: clearStorageKey ? null : (storageKey ?? this.storageKey),
      checksumSha256: checksumSha256 ?? this.checksumSha256,
      fileExtension: fileExtension ?? this.fileExtension,
      description: description ?? this.description,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isLocalDraft: isLocalDraft ?? this.isLocalDraft,
      content: content ?? this.content,
      syncStatus: syncStatus ?? this.syncStatus,
      folder: folder ?? this.folder,
      userId: userId ?? this.userId,
    );
  }
}
