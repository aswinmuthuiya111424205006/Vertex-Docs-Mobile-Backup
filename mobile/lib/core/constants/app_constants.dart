class AppConstants {
  static const String appName = 'VERTEX DOCS';
  static const String appSubtitle = 'Your Documents. One Secure Place.';
  static const String appVersion = '1.0.0';

  // Storage Keys
  static const String keyAccessToken = 'vertex_access_token';
  static const String keyRefreshToken = 'vertex_refresh_token';
  static const String keyUserCache = 'vertex_user_cache';
  static const String keyCustomBaseUrl = 'vertex_custom_base_url';
  static const String keyConnectionMode = 'vertex_connection_mode';
  static const String keyHostWifiIp = 'vertex_host_wifi_ip';
  static const String keyLocalDrafts = 'vertex_local_drafts';
  static const String keyLocalUploadedDocs = 'vertex_local_uploaded_docs';
  static const String keyFavoriteDocuments = 'vertex_favorite_documents';
  static const String keyRecentlyOpenedDocuments =
      'vertex_recently_opened_documents';
  static const String keyThemeMode = 'vertex_theme_mode';
  static const String keyLanguageCode = 'vertex_language_code';

  // File Constraints
  static const int maxFileSizeBytes = 25 * 1024 * 1024; // 25 MB
  static const List<String> supportedDocumentExtensions = [
    'pdf',
    'doc',
    'docx',
    'txt',
    'md',
    'rtf',
  ];
}
