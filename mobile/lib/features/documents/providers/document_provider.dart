import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/storage/device_storage_service.dart';
import '../../../core/storage/preference_storage.dart';
import '../models/document_model.dart';
import '../services/document_api_service.dart';

enum DocumentFilter { all, pdf, word, cloudOnly, localOnly }

enum DocumentSort { newest, oldest, nameAsc, nameDesc }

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

  List<DocumentModel> get documents => _documents;
  bool get isLoading => _isLoading;
  bool get isSyncing => _isSyncing;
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
      _cloudUsage?.remainingBytes ?? (cloudVaultQuotaBytes - cloudVaultUsedBytes);
  double get cloudVaultUsagePercent => _cloudUsage?.usagePercentage ?? 0.0;
  int get cloudDocumentCount =>
      _hasCloudAccess ? _documents.where((d) => d.isCloudAvailable).length : 0;
  bool get isCloudConnected => _hasCloudAccess && _cloudUsage != null;

  // Local Device & Hardware Storage Metrics
  DeviceStorageInfo? _deviceStorage;
  int _actualVaultUsageBytes = 0;

  // Local Vault Quota Metrics (100 MiB = 104,857,600 bytes)
  static const int defaultLocalVaultQuotaBytes = 104857600; // 100 MiB

  int get localVaultQuotaBytes => defaultLocalVaultQuotaBytes;

  int get localVaultRemainingBytes =>
      (localVaultQuotaBytes - actualVaultUsageBytes).clamp(0, localVaultQuotaBytes);

  double get localVaultUsagePercent {
    if (localVaultQuotaBytes <= 0) return 0.0;
    return ((actualVaultUsageBytes / localVaultQuotaBytes) * 100.0).clamp(0.0, 100.0);
  }

  bool get isLocalVaultQuotaExceeded => actualVaultUsageBytes >= localVaultQuotaBytes;

  bool hasLocalVaultSpaceFor(int bytes) =>
      (actualVaultUsageBytes + bytes) <= localVaultQuotaBytes;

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

  // Total storage for legacy backward compatibility
  int get totalStorageBytes => localVaultSizeBytes;

  DocumentProvider() {
    loadDocuments();
  }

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

  List<DocumentModel> get filteredDocuments {
    var list = _documents.where((doc) {
      // Type and Sync Filters
      if (_activeFilter == DocumentFilter.pdf && !doc.isPdf) return false;
      if (_activeFilter == DocumentFilter.word && !doc.isWord) return false;
      if (_activeFilter == DocumentFilter.cloudOnly && doc.syncStatus != SyncStatus.cloudOnly) {
        return false;
      }
      if (_activeFilter == DocumentFilter.localOnly && !doc.isLocallyAvailable) {
        return false;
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
    }

    return list;
  }

  List<DocumentModel> get recentDocuments {
    final sorted = List<DocumentModel>.from(_documents);
    sorted.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return sorted.take(5).toList();
  }

  /// Loads both local vault documents and syncs with cloud vault metrics
  Future<void> loadDocuments() async {
    _isLoading = true;
    notifyListeners();

    try {
      final savedDrafts = await PreferenceStorage.getLocalDrafts();
      final savedUploads = await PreferenceStorage.getLocalUploadedDocs();

      final combined = <DocumentModel>[];

      for (final json in savedDrafts) {
        combined.add(DocumentModel.fromJson(json));
      }
      for (final json in savedUploads) {
        combined.add(DocumentModel.fromJson(json));
      }

      // Check physical file existence for local documents
      for (int i = 0; i < combined.length; i++) {
        final doc = combined[i];
        if (doc.storagePath != null) {
          final file = File(doc.storagePath!);
          if (!file.existsSync() && doc.storageKey != null) {
            combined[i] = doc.copyWith(
              storagePath: null,
              syncStatus: SyncStatus.cloudOnly,
            );
          }
        }
      }

      // If empty on first launch, load starter guide
      if (combined.isEmpty) {
        combined.addAll(_getStarterDocuments());
        await _persistAll(combined);
      }

      _documents = combined;
      await refreshStorageMetrics();

      // Local vault documents are ready for immediate interactive display
      _isLoading = false;
      notifyListeners();

      // Sync with cloud server in the background without blocking local vault readiness
      unawaited(_syncWithCloudServer());
    } catch (_) {
      _documents = _getStarterDocuments();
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
          final localExists =
              local.storagePath != null && File(local.storagePath!).existsSync();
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
        debugPrint('[DocumentProvider] Sync with backend skipped (offline): $e');
      }
    } finally {
      _isSyncing = false;
    }
  }

  /// Refreshes live local vault usage on disk and device storage capacity
  Future<void> refreshStorageMetrics() async {
    try {
      final storage = await DeviceStorageService.getDeviceStorageInfo();
      final vaultBytes = await DeviceStorageService.calculateLocalVaultUsageBytes(
        documents: _documents,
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

    if (doc.storagePath == null || !File(doc.storagePath!).existsSync()) {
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
        storagePath: null,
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
        storageKey: null,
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
    await refreshCloudUsage();
    await refreshStorageMetrics();
    notifyListeners();
  }

  Future<void> addDocument(DocumentModel document) async {
    _documents.removeWhere((d) => d.id == document.id);
    _documents.insert(0, document);
    await _persistAll(_documents);
    await refreshStorageMetrics();
    notifyListeners();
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

  Future<void> renameDocument(String id, String newTitle) async {
    final index = _documents.indexWhere((d) => d.id == id);
    if (index != -1) {
      final old = _documents[index];
      _documents[index] = old.copyWith(
        title: newTitle.trim(),
        updatedAt: DateTime.now(),
      );
      await _persistAll(_documents);
      await refreshStorageMetrics();
      notifyListeners();
    }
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

  Future<void> _persistAll(List<DocumentModel> docs) async {
    final drafts = docs
        .where((d) => d.isLocalDraft)
        .map((d) => d.toJson())
        .toList();
    final uploads = docs
        .where((d) => !d.isLocalDraft)
        .map((d) => d.toJson())
        .toList();

    await PreferenceStorage.saveLocalDrafts(drafts);
    await PreferenceStorage.saveLocalUploadedDocs(uploads);
  }

  List<DocumentModel> _getStarterDocuments() {
    final now = DateTime.now();
    return [
      DocumentModel(
        id: 'doc-welcome-001',
        title: 'Vertex Docs User Manual & Security Guide',
        fileName: 'Vertex_Docs_User_Manual.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 2450000,
        description:
            'Comprehensive overview of secure document storage and cryptographic encryption.',
        createdAt: now.subtract(const Duration(days: 2)),
        updatedAt: now.subtract(const Duration(hours: 3)),
        isLocalDraft: false,
        syncStatus: SyncStatus.localOnly,
        content:
            'Welcome to Vertex Docs Mobile.\n\nVertex Docs provides military-grade personal and enterprise document storage, Microsoft Word compatible mobile document drafting, and complete PDF tooling.\n\nKey Highlights:\n- Confidential Cloud Vault with PostgreSQL 18\n- On-device Word-style Document Canvas\n- Full PDF manipulation suite',
      ),
      DocumentModel(
        id: 'doc-sample-word-002',
        title: 'Project Proposal & Executive Briefing',
        fileName: 'Project_Proposal_Q4.docx',
        mimeType:
            'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        fileSizeBytes: 1120000,
        description: 'Business proposal draft created in the Word-style editor.',
        createdAt: now.subtract(const Duration(days: 5)),
        updatedAt: now.subtract(const Duration(days: 1)),
        isLocalDraft: true,
        syncStatus: SyncStatus.localOnly,
        content:
            'PROJECT PROPOSAL: ENTERPRISE MOBILE DOCUMENT ARCHITECTURE\n\nExecutive Summary\nThe Vertex Docs Mobile project delivers a high-security document management platform combining modern Flutter client architecture with an Express/TypeScript backend.\n\nCore Deliverables:\n1. Mobile Word-Style Editor with rich formatting\n2. Real-time PDF preview and generation\n3. Client-side cryptographic token rotation\n4. Dedicated non-admin database role integration',
      ),
      DocumentModel(
        id: 'doc-sample-pdf-003',
        title: 'Quarterly Financial Audit Report',
        fileName: 'Financial_Audit_2026.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 4800000,
        description:
            'Certified financial statements and compliance verification.',
        createdAt: now.subtract(const Duration(days: 12)),
        updatedAt: now.subtract(const Duration(days: 4)),
        isLocalDraft: false,
        syncStatus: SyncStatus.localOnly,
        content:
            'CONFIDENTIAL FINANCIAL AUDIT REPORT\n\nFiscal Period: 2026 Q1-Q3\nStatus: Certified\nCompliance Verification: Complete',
      ),
    ];
  }
}
