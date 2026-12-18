import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/services/external_pdf_intent_service.dart';
import '../../../core/storage/device_storage_service.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../../core/storage/preference_storage.dart';
import '../models/document_model.dart';
import '../services/document_api_service.dart';

enum DocumentFilter {
  all,
  favorites,
  recentlyImported,
  pdf,
  word,
  excel,
  powerpoint,
  text,
  images,
  cloudOnly,
  localOnly,
}

enum DocumentSort {
  newest,
  oldest,
  importDateDesc,
  nameAsc,
  nameDesc,
  sizeDesc,
  sizeAsc,
}

class DocumentProvider extends ChangeNotifier {
  List<DocumentModel> _documents = [];
  bool _isLoading = false;
  bool _isSyncing = false;
  String _searchQuery = '';
  DocumentFilter _activeFilter = DocumentFilter.all;
  DocumentSort _activeSort = DocumentSort.newest;
  bool _isGridView = false;
  String? _selectedFolder;
  CloudStorageUsage? _cloudUsage;
  bool _hasCloudAccess = false;
  String? _currentUserId;
  String? _errorMessage;
  Set<String> _favoriteDocumentIds = {};
  List<String> _recentlyOpenedDocumentIds = [];

  List<DocumentModel> get documents => _documents;
  String? get currentUserId => _currentUserId;
  bool get isLoading => _isLoading;
  bool get isSyncing => _isSyncing;
  String? get errorMessage => _errorMessage;
  Set<String> get favoriteDocumentIds => Set.unmodifiable(_favoriteDocumentIds);
  List<String> get recentlyOpenedDocumentIds =>
      List.unmodifiable(_recentlyOpenedDocumentIds);

  bool isFavorite(String docId) => _favoriteDocumentIds.contains(docId);
  String get searchQuery => _searchQuery;
  DocumentFilter get activeFilter => _activeFilter;
  DocumentSort get activeSort => _activeSort;
  bool get isGridView => _isGridView;
  String? get selectedFolder => _selectedFolder;
  CloudStorageUsage? get cloudUsage => _cloudUsage;
  bool get hasCloudAccess => _hasCloudAccess;
  bool get isFreePlan => !_hasCloudAccess;
  bool get isSubscriptionActive => _hasCloudAccess;

  // Cloud Storage Quota Metrics (dynamically determined by subscription plan)
  int get cloudVaultUsedBytes => _cloudUsage?.usedBytes ?? 0;
  int get cloudVaultQuotaBytes => _cloudUsage?.quotaBytes ?? 0;
  int get cloudVaultRemainingBytes =>
      _cloudUsage?.remainingBytes ??
      (cloudVaultQuotaBytes - cloudVaultUsedBytes);
  double get cloudVaultUsagePercent => _cloudUsage?.usagePercentage ?? 0.0;
  int get cloudDocumentCount =>
      _hasCloudAccess ? _documents.where((d) => d.isCloudAvailable).length : 0;
  bool get isCloudConnected => _hasCloudAccess && _cloudUsage != null;

  // Local Device & Hardware Storage Metrics
  DeviceStorageInfo? _deviceStorage;
  int _actualVaultUsageBytes = 0;

  // Local Vault Quota Metrics (100 MiB = 104,857,600 bytes)
  static const int defaultLocalVaultQuotaBytes =
      LocalStorageService.defaultLocalVaultQuotaBytes; // 100 MiB

  int get localVaultQuotaBytes => LocalStorageService.localVaultQuotaBytes;

  int get localVaultRemainingBytes =>
      (localVaultQuotaBytes - actualVaultUsageBytes).clamp(
        0,
        localVaultQuotaBytes,
      );

  double get localVaultUsagePercent {
    if (localVaultQuotaBytes <= 0) return 0.0;
    return ((actualVaultUsageBytes / localVaultQuotaBytes) * 100.0).clamp(
      0.0,
      100.0,
    );
  }

  bool get isLocalVaultApproachingLimit => localVaultUsagePercent >= 80.0;

  bool get isLocalVaultQuotaExceeded =>
      actualVaultUsageBytes >= localVaultQuotaBytes;

  bool hasLocalVaultSpaceFor(int bytes) =>
      (actualVaultUsageBytes + bytes) <= localVaultQuotaBytes;

  StoragePreCheckResult checkCanFitOperation(int estimatedBytes) =>
      LocalStorageService.checkCanFitOperation(
        currentUsedBytes: actualVaultUsageBytes,
        estimatedBytes: estimatedBytes,
        quotaBytes: localVaultQuotaBytes,
      );

  StoragePostCheckResult verifyPostProcessingStorage() =>
      LocalStorageService.verifyPostProcessingStorage(
        actualUsedBytes: actualVaultUsageBytes,
        quotaBytes: localVaultQuotaBytes,
      );

  DeviceStorageInfo? get deviceStorage => _deviceStorage;
  int get actualVaultUsageBytes =>
      _actualVaultUsageBytes > 0 ? _actualVaultUsageBytes : localVaultSizeBytes;
  int get deviceTotalBytes => _deviceStorage?.totalBytes ?? 0;
  int get deviceAvailableBytes => _deviceStorage?.availableBytes ?? 0;
  double get deviceUsedPercentage => _deviceStorage?.usedPercentage ?? 0.0;

  int get localVaultSizeBytes => _documents
      .where((d) => d.isLocallyAvailable)
      .fold<int>(0, (sum, d) => sum + d.fileSizeBytes);

  int get localDocumentCount =>
      _documents.where((d) => d.isLocallyAvailable).length;

  int get totalDocumentCount => _documents.length;
  int get pdfDocumentCount => _documents.where((d) => d.isPdf).length;
  int get wordDocumentCount => _documents.where((d) => d.isWord).length;
  int get excelDocumentCount => _documents.where((d) => d.isExcel).length;
  int get powerpointDocumentCount =>
      _documents.where((d) => d.isPowerPoint).length;
  int get textDocumentCount => _documents.where((d) => d.isText).length;
  int get imageDocumentCount => _documents.where((d) => d.isImage).length;
  int get recentlyImportedCount {
    final cutoff = DateTime.now().subtract(const Duration(days: 7));
    return _documents
        .where((d) => (d.importedAt ?? d.createdAt).isAfter(cutoff))
        .length;
  }

  // Total storage for legacy backward compatibility
  int get totalStorageBytes => localVaultSizeBytes;

  DocumentProvider();

  void toggleViewMode() {
    _isGridView = !_isGridView;
    notifyListeners();
  }

  void setFilter(DocumentFilter filter) {
    _activeFilter = filter;
    notifyListeners();
  }

  void setSort(DocumentSort sort) {
    _activeSort = sort;
    notifyListeners();
  }

  void setSearchQuery(String query) {
    _searchQuery = query.trim().toLowerCase();
    notifyListeners();
  }

  void setSelectedFolder(String? folder) {
    _selectedFolder = folder;
    notifyListeners();
  }

  void setDocumentsForTesting(List<DocumentModel> d) {
    _documents = d;
    _isLoading = false;
    notifyListeners();
  }

  List<DocumentModel> get filteredDocuments {
    final recentCutoff = DateTime.now().subtract(const Duration(days: 7));
    var list = _documents.where((doc) {
      // Type and Sync Filters
      switch (_activeFilter) {
        case DocumentFilter.all:
          break;
        case DocumentFilter.favorites:
          if (!_favoriteDocumentIds.contains(doc.id)) return false;
          break;
        case DocumentFilter.recentlyImported:
          if (!(doc.importedAt ?? doc.createdAt).isAfter(recentCutoff)) {
            return false;
          }
          break;
        case DocumentFilter.pdf:
          if (!doc.isPdf) return false;
          break;
        case DocumentFilter.word:
          if (!doc.isWord) return false;
          break;
        case DocumentFilter.excel:
          if (!doc.isExcel) return false;
          break;
        case DocumentFilter.powerpoint:
          if (!doc.isPowerPoint) return false;
          break;
        case DocumentFilter.text:
          if (!doc.isText) return false;
          break;
        case DocumentFilter.images:
          if (!doc.isImage) return false;
          break;
        case DocumentFilter.cloudOnly:
          if (doc.syncStatus != SyncStatus.cloudOnly) return false;
          break;
        case DocumentFilter.localOnly:
          if (!doc.isLocallyAvailable) return false;
          break;
      }

      // Folder filter
      if (_selectedFolder != null &&
          _selectedFolder!.isNotEmpty &&
          _selectedFolder != 'All') {
        if (doc.folder != _selectedFolder) return false;
      }

      // Search filter
      if (_searchQuery.isNotEmpty) {
        final titleMatches = doc.title.toLowerCase().contains(_searchQuery);
        final fileMatches = doc.fileName.toLowerCase().contains(_searchQuery);
        if (!titleMatches && !fileMatches) return false;
      }
      return true;
    }).toList();

    // Sort
    switch (_activeSort) {
      case DocumentSort.newest:
        list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        break;
      case DocumentSort.oldest:
        list.sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
        break;
      case DocumentSort.importDateDesc:
        list.sort(
          (a, b) => (b.importedAt ?? b.createdAt).compareTo(
            a.importedAt ?? a.createdAt,
          ),
        );
        break;
      case DocumentSort.nameAsc:
        list.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
        break;
      case DocumentSort.nameDesc:
        list.sort(
          (a, b) => b.title.toLowerCase().compareTo(a.title.toLowerCase()),
        );
        break;
      case DocumentSort.sizeDesc:
        list.sort((a, b) => b.fileSizeBytes.compareTo(a.fileSizeBytes));
        break;
      case DocumentSort.sizeAsc:
        list.sort((a, b) => a.fileSizeBytes.compareTo(b.fileSizeBytes));
        break;
    }

    return list;
  }

  List<DocumentModel> get recentDocuments {
    final sorted = List<DocumentModel>.from(_documents);
    sorted.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return sorted.take(5).toList();
  }

  /// Sets the active authenticated user ID and reloads user-scoped documents.
  Future<void> setUserId(String? userId) async {
    if (_currentUserId != userId) {
      _currentUserId = userId;
      LocalStorageService.setActiveUserId(userId);
      _documents = [];
      _cloudUsage = null;
      _actualVaultUsageBytes = 0;
      await loadDocuments(userId);
    }
  }

  /// Clears all in-memory document state and cached metrics on logout.
  /// Never deletes files on disk or stored user preferences.
  void clear() {
    _currentUserId = null;
    LocalStorageService.setActiveUserId(null);
    _documents = [];
    _favoriteDocumentIds = {};
    _recentlyOpenedDocumentIds = [];
    _cloudUsage = null;
    _actualVaultUsageBytes = 0;
    _searchQuery = '';
    _hasCloudAccess = false;
    notifyListeners();
  }

  /// Loads both local vault documents and syncs with cloud vault metrics.
  /// Strictly partitioned per user ID to guarantee new accounts start with 0 documents.
  Future<void> loadDocuments([String? userId]) async {
    if (userId != null && userId.isNotEmpty) {
      _currentUserId = userId;
      LocalStorageService.setActiveUserId(userId);
    } else {
      _currentUserId ??= await PreferenceStorage.getCachedUserId();
      if (_currentUserId != null) {
        LocalStorageService.setActiveUserId(_currentUserId);
      }
    }
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    unawaited(_loadUserPreferencesMetadata());

    try {
      final savedDrafts = await PreferenceStorage.getLocalDrafts(
        _currentUserId,
      );
      final savedUploads = await PreferenceStorage.getLocalUploadedDocs(
        _currentUserId,
      );

      final combined = <DocumentModel>[];

      for (final json in savedDrafts) {
        combined.add(DocumentModel.fromJson(json));
      }
      for (final json in savedUploads) {
        combined.add(DocumentModel.fromJson(json));
      }

      // Check physical file existence asynchronously without blocking UI isolate
      await Future.wait(
        List<Future<void>>.generate(combined.length, (i) async {
          final doc = combined[i];
          if (doc.storagePath == null) return;
          try {
            final exists = await File(doc.storagePath!).exists();
            if (!exists && doc.storageKey != null) {
              combined[i] = doc.copyWith(
                storagePath: null,
                syncStatus: SyncStatus.cloudOnly,
              );
            }
          } catch (_) {
            if (doc.storageKey != null) {
              combined[i] = doc.copyWith(
                storagePath: null,
                syncStatus: SyncStatus.cloudOnly,
              );
            }
          }
        }),
      );

      // Multi-Tenant Isolation & Durability: Reconcile with physical files on disk
      // so zero documents on disk are ever lost even if preferences were refreshed.
      final reconciled = await LocalStorageService.syncVaultWithDisk(
        userId: _currentUserId,
        knownDocs: combined,
      );

      _documents = reconciled;
      if (reconciled.length > combined.length) {
        await _persistAll(_documents);
      }
      await refreshStorageMetrics();

      // Local vault documents are ready for immediate interactive display
      _isLoading = false;
      notifyListeners();

      // Sync with cloud server in the background without blocking local vault readiness
      unawaited(_syncWithCloudServer());
    } catch (e) {
      _errorMessage = 'Failed to load documents: $e';
      await refreshStorageMetrics();
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Updates local subscription access status from AuthProvider or user model
  void updateSubscriptionStatus(bool hasCloudAccess, String? plan) {
    _hasCloudAccess = hasCloudAccess;
    if (!hasCloudAccess) {
      _cloudUsage = CloudStorageUsage.freeTier();
      _documents.removeWhere((d) => d.syncStatus == SyncStatus.cloudOnly);
    }
    notifyListeners();
  }

  /// Synchronizes metadata and storage metrics with the cloud backend
  Future<void> _syncWithCloudServer() async {
    try {
      _isSyncing = true;
      final cloudUsage = await DocumentApiService.getStorageUsage();
      _cloudUsage = cloudUsage;
      _hasCloudAccess = cloudUsage.hasCloudAccess;

      // For FREE accounts: do not fetch cloud documents, ensure only local files are visible
      if (!_hasCloudAccess) {
        _documents.removeWhere((d) => d.syncStatus == SyncStatus.cloudOnly);
        notifyListeners();
        return;
      }

      final cloudDocs = await DocumentApiService.fetchUserDocuments();

      for (final cloudDoc in cloudDocs) {
        final existingIndex = _documents.indexWhere(
          (d) =>
              d.id == cloudDoc.id ||
              (d.storageKey != null && d.storageKey == cloudDoc.storageKey),
        );

        if (existingIndex != -1) {
          final local = _documents[existingIndex];
          var localExists = false;
          if (local.storagePath != null) {
            try {
              localExists = await File(local.storagePath!).exists();
            } catch (_) {
              localExists = false;
            }
          }
          _documents[existingIndex] = cloudDoc.copyWith(
            storagePath: localExists ? local.storagePath : null,
            syncStatus: localExists ? SyncStatus.synced : SyncStatus.cloudOnly,
          );
        } else {
          // Remote cloud document not yet downloaded locally
          _documents.add(cloudDoc.copyWith(syncStatus: SyncStatus.cloudOnly));
        }
      }

      await _persistAll(_documents);
    } catch (e) {
      if (kDebugMode) {
        debugPrint(
          '[DocumentProvider] Sync with backend skipped (offline): $e',
        );
      }
    } finally {
      _isSyncing = false;
    }
  }

  /// Refreshes live local vault usage on disk and device storage capacity
  Future<void> refreshStorageMetrics() async {
    try {
      final storage = await DeviceStorageService.getDeviceStorageInfo();
      final vaultBytes =
          await DeviceStorageService.calculateLocalVaultUsageBytes(
            documents: _documents,
            userId: _currentUserId,
          );
      _deviceStorage = storage;
      _actualVaultUsageBytes = vaultBytes;
      notifyListeners();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[DocumentProvider] Error refreshing storage metrics: $e');
      }
    }
  }

  /// Refreshes live cloud quota usage
  Future<void> refreshCloudUsage() async {
    try {
      final usage = await DocumentApiService.getStorageUsage();
      _cloudUsage = usage;
      _hasCloudAccess = usage.hasCloudAccess;
      notifyListeners();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[DocumentProvider] Failed to refresh cloud quota: $e');
      }
    }
  }

  /// Uploads a local document to the cloud vault (subscription required)
  Future<void> uploadDocumentToCloud(DocumentModel doc) async {
    if (!_hasCloudAccess) {
      throw Exception(
        'Cloud Vault is available with a subscription. Upgrade your plan to access cloud storage.',
      );
    }

    if (doc.storagePath == null) {
      throw Exception('Local file does not exist on device.');
    }
    var localExists = false;
    try {
      localExists = await File(doc.storagePath!).exists();
    } catch (_) {
      localExists = false;
    }
    if (!localExists) {
      throw Exception('Local file does not exist on device.');
    }

    final index = _documents.indexWhere((d) => d.id == doc.id);
    if (index != -1) {
      _documents[index] = doc.copyWith(syncStatus: SyncStatus.uploading);
      notifyListeners();
    }

    try {
      final file = File(doc.storagePath!);
      final uploadedDoc = await DocumentApiService.uploadDocument(
        file: file,
        title: doc.title,
        description: doc.description,
      );

      final updatedDoc = uploadedDoc.copyWith(
        storagePath: doc.storagePath,
        syncStatus: SyncStatus.synced,
      );

      if (index != -1) {
        _documents[index] = updatedDoc;
      } else {
        _documents.insert(0, updatedDoc);
      }

      await _persistAll(_documents);
      await refreshCloudUsage();
      notifyListeners();
    } catch (e) {
      if (index != -1) {
        _documents[index] = doc.copyWith(syncStatus: SyncStatus.failed);
        notifyListeners();
      }
      rethrow;
    }
  }

  /// Downloads a cloud document to the local app-private vault (subscription required)
  Future<void> downloadDocumentToLocal(DocumentModel doc) async {
    if (!_hasCloudAccess) {
      throw Exception(
        'Cloud Vault is available with a subscription. Upgrade your plan to access cloud storage.',
      );
    }

    final index = _documents.indexWhere((d) => d.id == doc.id);
    if (index != -1) {
      _documents[index] = doc.copyWith(syncStatus: SyncStatus.downloading);
      notifyListeners();
    }

    try {
      final appDir = await getApplicationDocumentsDirectory();
      final localTargetDir = Directory('${appDir.path}/vault_documents');
      if (!await localTargetDir.exists()) {
        await localTargetDir.create(recursive: true);
      }

      final localFilePath = '${localTargetDir.path}/${doc.fileName}';
      await DocumentApiService.downloadDocumentToFile(
        documentId: doc.id,
        targetFilePath: localFilePath,
      );

      final updated = doc.copyWith(
        storagePath: localFilePath,
        syncStatus: SyncStatus.synced,
      );

      if (index != -1) {
        _documents[index] = updated;
      }

      await _persistAll(_documents);
      await refreshStorageMetrics();
      notifyListeners();
    } catch (e) {
      if (index != -1) {
        _documents[index] = doc.copyWith(syncStatus: SyncStatus.failed);
        notifyListeners();
      }
      rethrow;
    }
  }

  /// Deletes only the local file from this device (keeps document in cloud vault)
  Future<void> deleteLocalCopy(String docId) async {
    final index = _documents.indexWhere((d) => d.id == docId);
    if (index == -1) return;

    final doc = _documents[index];

    // Close open tab safely before removing local file from storage
    ExternalPdfIntentService.instance.closeTabForPath(doc.storagePath);

    // Remove local file from storage
    if (doc.storagePath != null) {
      try {
        final f = File(doc.storagePath!);
        if (f.existsSync()) {
          await f.delete();
        }
      } catch (e) {
        debugPrint('[DocumentProvider] Error deleting local file: $e');
      }
    }

    if (doc.isCloudAvailable) {
      // Document remains in cloud vault
      _documents[index] = doc.copyWith(
        clearStoragePath: true,
        syncStatus: SyncStatus.cloudOnly,
      );
    } else {
      // Document was local-only, remove entirely
      _documents.removeAt(index);
    }

    await _persistAll(_documents);
    await refreshStorageMetrics();
    notifyListeners();
  }

  /// Deletes document from cloud vault (frees 100 MiB quota)
  Future<void> deleteCloudCopy(String docId) async {
    final index = _documents.indexWhere((d) => d.id == docId);
    if (index == -1) return;

    final doc = _documents[index];

    await DocumentApiService.deleteDocument(doc.id);

    if (doc.isLocallyAvailable) {
      // Local copy remains on device
      _documents[index] = doc.copyWith(
        clearStorageKey: true,
        syncStatus: SyncStatus.localOnly,
      );
    } else {
      _documents.removeAt(index);
    }

    await _persistAll(_documents);
    await refreshCloudUsage();
    await refreshStorageMetrics();
    notifyListeners();
  }

  /// Deletes document from both local storage and cloud vault
  Future<void> deleteEverywhere(String docId) async {
    final index = _documents.indexWhere((d) => d.id == docId);
    if (index == -1) return;

    final doc = _documents[index];

    // Close open tab safely before deleting local file
    ExternalPdfIntentService.instance.closeTabForPath(doc.storagePath);

    // Delete from cloud if present
    if (doc.isCloudAvailable) {
      try {
        await DocumentApiService.deleteDocument(doc.id);
      } catch (_) {}
    }

    // Delete local file if present
    if (doc.storagePath != null) {
      try {
        final f = File(doc.storagePath!);
        if (f.existsSync()) {
          await f.delete();
        }
      } catch (_) {}
    }

    _documents.removeAt(index);
    await _persistAll(_documents);
    if (_hasCloudAccess) {
      await refreshCloudUsage();
    }
    await refreshStorageMetrics();
    notifyListeners();
  }

  Future<void> addDocument(DocumentModel document) async {
    final effectiveDoc = document.userId != null
        ? document
        : document.copyWith(userId: _currentUserId);
    _documents.removeWhere((d) => d.id == effectiveDoc.id);
    _documents.insert(0, effectiveDoc);
    await _persistAll(_documents);
    await refreshStorageMetrics();
    notifyListeners();
  }

  /// Batch deletes multiple documents from local storage (and cloud if present).
  /// Strictly manual, triggered only by explicit user confirmation.
  Future<void> deleteDocumentsBatch(List<String> docIds) async {
    if (docIds.isEmpty) return;
    for (final id in docIds) {
      final index = _documents.indexWhere((d) => d.id == id);
      if (index != -1) {
        final doc = _documents[index];
        if (doc.isCloudAvailable) {
          try {
            await DocumentApiService.deleteDocument(doc.id);
          } catch (_) {}
        }
        if (doc.storagePath != null) {
          ExternalPdfIntentService.instance.closeTabForPath(doc.storagePath);
          await LocalStorageService.deleteVaultFile(doc.storagePath);
        }
      }
    }
    _documents.removeWhere((d) => docIds.contains(d.id));
    await _persistAll(_documents);
    if (_hasCloudAccess) {
      await refreshCloudUsage();
    }
    await refreshStorageMetrics();
    notifyListeners();
  }

  /// Batch uploads multiple documents to cloud vault.
  /// Strictly preserves the local original copy on disk.
  Future<List<DocumentModel>> uploadDocumentsBatch(
    List<DocumentModel> docsToUpload, {
    void Function(int completed, int total, double percent)? onProgress,
  }) async {
    if (!_hasCloudAccess) {
      throw Exception(
        'Cloud Vault requires an active subscription. Upgrade to access cloud backup.',
      );
    }

    final results = <DocumentModel>[];
    int completed = 0;

    for (final doc in docsToUpload) {
      if (doc.isLocallyAvailable && doc.storagePath != null) {
        try {
          await uploadDocumentToCloud(doc);
          final updated = _documents.firstWhere(
            (d) => d.id == doc.id,
            orElse: () => doc,
          );
          results.add(updated);
        } catch (e) {
          debugPrint('[DocumentProvider] Error uploading ${doc.title}: $e');
        }
      }
      completed++;
      onProgress?.call(
        completed,
        docsToUpload.length,
        completed / docsToUpload.length,
      );
    }

    return results;
  }

  Future<void> updateDocument(DocumentModel document) async {
    final index = _documents.indexWhere((d) => d.id == document.id);
    if (index != -1) {
      _documents[index] = document;
      await _persistAll(_documents);
      await refreshStorageMetrics();
      notifyListeners();
    }
  }

  Future<void> deleteDocument(String id) async {
    await deleteEverywhere(id);
  }

  /// Verifies metadata consistency against physical files on disk without
  /// silently discarding user metadata records. Returns IDs of missing/empty files.
  Future<List<String>> verifyMetadataConsistency() async {
    final inconsistentIds = <String>[];
    for (final doc in _documents) {
      if (doc.storagePath != null && doc.storagePath!.isNotEmpty) {
        final f = File(doc.storagePath!);
        if (!f.existsSync() || f.lengthSync() <= 0) {
          inconsistentIds.add(doc.id);
        }
      }
    }
    return inconsistentIds;
  }

  Future<bool> renameDocument(String id, String newTitle) async {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty) return false;
    final index = _documents.indexWhere((d) => d.id == id);
    if (index != -1) {
      final old = _documents[index];
      _documents[index] = old.copyWith(
        title: trimmed,
        updatedAt: DateTime.now(),
      );
      await _persistAll(_documents);
      await refreshStorageMetrics();
      notifyListeners();
      return true;
    }
    return false;
  }

  Future<void> updateDocumentFolder(String id, String folder) async {
    final index = _documents.indexWhere((d) => d.id == id);
    if (index != -1) {
      final old = _documents[index];
      _documents[index] = old.copyWith(
        folder: folder.trim(),
        updatedAt: DateTime.now(),
      );
      await _persistAll(_documents);
      notifyListeners();
    }
  }

  Future<void> _loadUserPreferencesMetadata() async {
    try {
      final results = await Future.wait([
        PreferenceStorage.getFavoriteDocumentIds(_currentUserId),
        PreferenceStorage.getRecentlyOpenedDocumentIds(_currentUserId),
      ]);
      _favoriteDocumentIds = Set<String>.from(results[0] as Set<String>);
      _recentlyOpenedDocumentIds = List<String>.from(
        results[1] as List<String>,
      );
      notifyListeners();
    } catch (_) {}
  }

  Future<void> toggleFavorite(String docId) async {
    if (docId.trim().isEmpty) return;
    if (_favoriteDocumentIds.contains(docId)) {
      _favoriteDocumentIds.remove(docId);
    } else {
      _favoriteDocumentIds.add(docId);
    }
    notifyListeners();
    await PreferenceStorage.saveFavoriteDocumentIds(
      _favoriteDocumentIds,
      _currentUserId,
    );
  }

  Future<void> markDocumentOpened(String docId) async {
    if (docId.trim().isEmpty) return;
    _recentlyOpenedDocumentIds.remove(docId);
    _recentlyOpenedDocumentIds.insert(0, docId);
    if (_recentlyOpenedDocumentIds.length > 30) {
      _recentlyOpenedDocumentIds = _recentlyOpenedDocumentIds.sublist(0, 30);
    }
    notifyListeners();
    await PreferenceStorage.recordRecentlyOpenedDocumentId(
      docId,
      _currentUserId,
    );
  }

  Future<void> _persistAll(List<DocumentModel> docs) async {
    final drafts = docs
        .where((d) => d.isLocalDraft)
        .map((d) => d.toJson())
        .toList();
    final uploads = docs
        .where((d) => !d.isLocalDraft)
        .map((d) => d.toJson())
        .toList();

    await PreferenceStorage.saveLocalDrafts(drafts, _currentUserId);
    await PreferenceStorage.saveLocalUploadedDocs(uploads, _currentUserId);
  }
}
