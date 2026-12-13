import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../constants/api_endpoints.dart';
import '../constants/app_constants.dart';
import '../network/dio_client.dart';

class PreferenceStorage {
  static SharedPreferences? _prefs;
  static String? _cachedBaseUrl;

  static Future<SharedPreferences> get _instance async {
    _prefs ??= await SharedPreferences.getInstance();
    return _prefs!;
  }

  @visibleForTesting
  static void resetForTesting() {
    _prefs = null;
    _cachedBaseUrl = null;
  }

  // Base URL & Connection Configuration
  static Future<String> getBaseUrl() async {
    if (_cachedBaseUrl != null) {
      return _cachedBaseUrl!;
    }

    // In release builds, strictly enforce production Render HTTPS URL without reading SharedPreferences overrides.
    if (kReleaseMode) {
      _cachedBaseUrl = ApiEndpoints.getDefaultBaseUrl();
      return _cachedBaseUrl!;
    }

    final prefs = await _instance;
    final saved = prefs.getString(AppConstants.keyCustomBaseUrl);
    final savedMode = prefs.getString(AppConstants.keyConnectionMode);

    // In release mode, strictly enforce production HTTPS URL and forbid loopback/local URLs
    if (kReleaseMode) {
      if (saved != null && saved.trim().isNotEmpty) {
        final normalized = ApiConfig.normalizeUrl(saved);
        if (_isLocalUrl(normalized) ||
            normalized.contains('api.vertexdocs.com')) {
          return ApiConfig.productionDefaultUrl;
        }
        return normalized;
      }
      return ApiConfig.productionDefaultUrl;
    }

    // In debug mode:
    if (saved != null && saved.trim().isNotEmpty) {
      final normalized = ApiConfig.normalizeUrl(saved);

      // If savedMode is explicitly 'custom', respect the user's custom URL
      if (savedMode == ConnectionMode.custom.name) {
        return normalized;
      }

      // If savedMode is explicitly 'wifi', respect Wi-Fi URL
      if (savedMode == ConnectionMode.wifi.name) {
        return normalized.contains('192.168.') ||
                normalized.contains('10.') ||
                normalized.contains('172.')
            ? normalized
            : ApiConfig.wifiDefaultUrl;
      }

      // If savedMode is explicitly 'emulator', respect emulator gateway
      if (savedMode == ConnectionMode.emulator.name) {
        return ApiConfig.emulatorDefaultUrl;
      }

      // If savedMode is explicitly 'production', respect Render in debug
      if (savedMode == ConnectionMode.production.name) {
        return ApiConfig.productionDefaultUrl;
      }

      // If saved URL is a local loopback (127.0.0.1 or localhost), keep it as USB port forwarding URL
      if (_isLocalUrl(normalized)) {
        return ApiConfig.usbDefaultUrl;
      }

      // If saved URL is the stale Render URL or older LAN IP without explicit non-USB mode, default to USB port forwarding
      if (normalized.contains('onrender.com') ||
          normalized.contains('192.168.1.5') ||
          normalized.contains('192.168.1.6')) {
        _cachedBaseUrl = ApiConfig.usbDefaultUrl;
        return _cachedBaseUrl!;
      }

      _cachedBaseUrl = normalized;
      return normalized;
    }

    // Default for debug builds: USB ADB port forwarding (http://127.0.0.1:5000/api)
    _cachedBaseUrl = ApiConfig.usbDefaultUrl;
    return _cachedBaseUrl!;
  }

  static bool _isLocalUrl(String url) {
    final lower = url.toLowerCase();
    return lower.contains('127.0.0.1') ||
        lower.contains('localhost') ||
        lower.contains('10.0.2.2');
  }

  static Future<ConnectionMode> getConnectionMode() async {
    final prefs = await _instance;
    final modeStr = prefs.getString(AppConstants.keyConnectionMode);
    if (modeStr != null) {
      for (final m in ConnectionMode.values) {
        if (m.name == modeStr) return m;
      }
    }
    final currentUrl = await getBaseUrl();
    return ApiConfig.detectMode(currentUrl);
  }

  static Future<String> getHostWifiIp() async {
    final prefs = await _instance;
    return prefs.getString(AppConstants.keyHostWifiIp) ??
        ApiConfig.wifiDefaultHostIp;
  }

  static Future<void> setHostWifiIp(String ip) async {
    final prefs = await _instance;
    await prefs.setString(AppConstants.keyHostWifiIp, ip.trim());
  }

  static Future<void> setBaseUrl(String url) async {
    final prefs = await _instance;
    final normalized = ApiConfig.normalizeUrl(url);
    await prefs.setString(AppConstants.keyCustomBaseUrl, normalized);
    final mode = ApiConfig.detectMode(normalized);
    await prefs.setString(AppConstants.keyConnectionMode, mode.name);
    if (mode == ConnectionMode.wifi) {
      final ip = ApiConfig.extractHostIp(normalized);
      await prefs.setString(AppConstants.keyHostWifiIp, ip);
    }
    _cachedBaseUrl = null;
    await DioClient.updateBaseUrl(normalized);
  }

  static Future<void> setConnectionConfig({
    required String url,
    ConnectionMode? mode,
  }) async {
    final prefs = await _instance;
    final normalized = ApiConfig.normalizeUrl(url);
    await prefs.setString(AppConstants.keyCustomBaseUrl, normalized);
    final detectedMode = mode ?? ApiConfig.detectMode(normalized);
    await prefs.setString(AppConstants.keyConnectionMode, detectedMode.name);
    if (detectedMode == ConnectionMode.wifi) {
      final ip = ApiConfig.extractHostIp(normalized);
      await prefs.setString(AppConstants.keyHostWifiIp, ip);
    }
    _cachedBaseUrl = null;
    await DioClient.updateBaseUrl(normalized);
  }

  static Future<void> resetBaseUrl() async {
    final prefs = await _instance;
    await prefs.remove(AppConstants.keyCustomBaseUrl);
    await prefs.remove(AppConstants.keyConnectionMode);
    _cachedBaseUrl = null;
    await DioClient.updateBaseUrl(ApiEndpoints.getDefaultBaseUrl());
  }

  // User Profile Cache
  static Future<void> saveUserCache(Map<String, dynamic> userJson) async {
    final prefs = await _instance;
    await prefs.setString(AppConstants.keyUserCache, jsonEncode(userJson));
  }

  static Future<Map<String, dynamic>?> getUserCache() async {
    final prefs = await _instance;
    final raw = prefs.getString(AppConstants.keyUserCache);
    if (raw == null) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  static Future<String?> getCachedUserId() async {
    final user = await getUserCache();
    return user?['id']?.toString();
  }

  static Future<void> clearUserCache() async {
    final prefs = await _instance;
    await prefs.remove(AppConstants.keyUserCache);
  }

  // User ID scoped storage keys for strict multi-tenant isolation
  static String _draftsKey(String? userId) =>
      userId != null && userId.isNotEmpty
      ? '${AppConstants.keyLocalDrafts}_$userId'
      : AppConstants.keyLocalDrafts;

  static String _uploadsKey(String? userId) =>
      userId != null && userId.isNotEmpty
      ? '${AppConstants.keyLocalUploadedDocs}_$userId'
      : AppConstants.keyLocalUploadedDocs;

  // Local Drafts (Scoped per user to guarantee tenant isolation)
  static Future<List<Map<String, dynamic>>> getLocalDrafts([
    String? userId,
  ]) async {
    final prefs = await _instance;
    final key = _draftsKey(userId);
    final rawList = prefs.getStringList(key) ?? [];
    return rawList
        .map((item) {
          try {
            return jsonDecode(item) as Map<String, dynamic>;
          } catch (_) {
            return <String, dynamic>{};
          }
        })
        .where((m) => m.isNotEmpty)
        .toList();
  }

  static Future<void> saveLocalDrafts(
    List<Map<String, dynamic>> drafts, [
    String? userId,
  ]) async {
    final prefs = await _instance;
    final key = _draftsKey(userId);
    final list = drafts.map((d) => jsonEncode(d)).toList();
    await prefs.setStringList(key, list);
  }

  // Local Uploaded Docs (Scoped per user to guarantee tenant isolation)
  static Future<List<Map<String, dynamic>>> getLocalUploadedDocs([
    String? userId,
  ]) async {
    final prefs = await _instance;
    final key = _uploadsKey(userId);
    final rawList = prefs.getStringList(key) ?? [];
    return rawList
        .map((item) {
          try {
            return jsonDecode(item) as Map<String, dynamic>;
          } catch (_) {
            return <String, dynamic>{};
          }
        })
        .where((m) => m.isNotEmpty)
        .toList();
  }

  static Future<void> saveLocalUploadedDocs(
    List<Map<String, dynamic>> docs, [
    String? userId,
  ]) async {
    final prefs = await _instance;
    final key = _uploadsKey(userId);
    final list = docs.map((d) => jsonEncode(d)).toList();
    await prefs.setStringList(key, list);
  }

  /// Clears all local document references and drafts for a specific user ID
  static Future<void> clearUserData(String userId) async {
    final prefs = await _instance;
    await prefs.remove('${AppConstants.keyLocalDrafts}_$userId');
    await prefs.remove('${AppConstants.keyLocalUploadedDocs}_$userId');
    await prefs.remove('${AppConstants.keyFavoriteDocuments}_$userId');
    await prefs.remove('${AppConstants.keyRecentlyOpenedDocuments}_$userId');
  }

  static String _favoritesKey(String? userId) =>
      userId != null && userId.isNotEmpty
      ? '${AppConstants.keyFavoriteDocuments}_$userId'
      : AppConstants.keyFavoriteDocuments;

  static String _recentOpenedKey(String? userId) =>
      userId != null && userId.isNotEmpty
      ? '${AppConstants.keyRecentlyOpenedDocuments}_$userId'
      : AppConstants.keyRecentlyOpenedDocuments;

  static Future<Set<String>> getFavoriteDocumentIds([String? userId]) async {
    final prefs = await _instance;
    return (prefs.getStringList(_favoritesKey(userId)) ?? const <String>[])
        .toSet();
  }

  static Future<void> saveFavoriteDocumentIds(
    Set<String> ids, [
    String? userId,
  ]) async {
    final prefs = await _instance;
    await prefs.setStringList(_favoritesKey(userId), ids.toList());
  }

  static Future<List<String>> getRecentlyOpenedDocumentIds([
    String? userId,
  ]) async {
    final prefs = await _instance;
    return List<String>.from(
      prefs.getStringList(_recentOpenedKey(userId)) ?? const <String>[],
    );
  }

  static Future<List<String>> recordRecentlyOpenedDocumentId(
    String docId, [
    String? userId,
  ]) async {
    if (docId.trim().isEmpty) {
      return getRecentlyOpenedDocumentIds(userId);
    }
    final prefs = await _instance;
    final key = _recentOpenedKey(userId);
    final current = List<String>.from(prefs.getStringList(key) ?? const []);
    current.remove(docId);
    current.insert(0, docId);
    final trimmed = current.take(30).toList();
    await prefs.setStringList(key, trimmed);
    return trimmed;
  }

  // Theme Mode Migration: Vertex Docs is permanently Light Mode only.
  // Automatically clears any legacy 'dark' or 'system' saved preference so
  // historical settings never override the Light Theme.
  static Future<void> enforceLightModeMigration() async {
    final prefs = await _instance;
    if (prefs.containsKey(AppConstants.keyThemeMode)) {
      await prefs.remove(AppConstants.keyThemeMode);
    }
  }

  static Future<ThemeMode> getThemeMode() async {
    await enforceLightModeMigration();
    return ThemeMode.light;
  }

  // Document & Account Preferences (Non-theme)
  static Future<String> getDefaultDocumentOpenMode() async {
    final prefs = await _instance;
    return prefs.getString('vertex_default_doc_open_mode') ?? 'in_app_viewer';
  }

  static Future<void> setDefaultDocumentOpenMode(String mode) async {
    final prefs = await _instance;
    await prefs.setString('vertex_default_doc_open_mode', mode);
  }

  static Future<String> getDefaultStorageMode() async {
    final prefs = await _instance;
    return prefs.getString('vertex_default_storage_mode') ?? 'local_vault';
  }

  static Future<void> setDefaultStorageMode(String mode) async {
    final prefs = await _instance;
    await prefs.setString('vertex_default_storage_mode', mode);
  }

  static Future<bool> getAutoSyncEnabled() async {
    final prefs = await _instance;
    return prefs.getBool('vertex_auto_sync_enabled') ?? true;
  }

  static Future<void> setAutoSyncEnabled(bool enabled) async {
    final prefs = await _instance;
    await prefs.setBool('vertex_auto_sync_enabled', enabled);
  }

  static Future<bool> getPushNotificationsEnabled() async {
    final prefs = await _instance;
    return prefs.getBool('vertex_push_notifications_enabled') ?? true;
  }

  static Future<void> setPushNotificationsEnabled(bool enabled) async {
    final prefs = await _instance;
    await prefs.setBool('vertex_push_notifications_enabled', enabled);
  }

  static Future<bool> getEmailUpdatesEnabled() async {
    final prefs = await _instance;
    return prefs.getBool('vertex_email_updates_enabled') ?? false;
  }

  static Future<void> setEmailUpdatesEnabled(bool enabled) async {
    final prefs = await _instance;
    await prefs.setBool('vertex_email_updates_enabled', enabled);
  }

  // Language Code Persistence ('en', 'ta', 'hi')
  static Future<String> getLanguageCode() async {
    final prefs = await _instance;
    return prefs.getString(AppConstants.keyLanguageCode) ?? 'en';
  }

  static Future<void> setLanguageCode(String code) async {
    final prefs = await _instance;
    await prefs.setString(
      AppConstants.keyLanguageCode,
      code.trim().toLowerCase(),
    );
  }
}
