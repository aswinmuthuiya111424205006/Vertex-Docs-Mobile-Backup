import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';

/// Centralized API configuration for Vertex Docs Mobile.
///
/// Supports build-time compilation flags:
/// - `API_BASE_URL`: Overrides backend URL at compile-time (e.g. `--dart-define=API_BASE_URL=https://api.vertexdocs.com/api`)
///
/// Default Development Behavior:
/// - Android Physical Device (USB) / Emulator: `http://127.0.0.1:5000/api` (via `adb reverse tcp:5000 tcp:5000`)
/// - Desktop / Web: `http://localhost:5000/api`
///
/// In Production builds (`kReleaseMode`), requiring a deployed HTTPS endpoint.
class ApiConfig {
  /// Compile-time environment variable override
  static const String _envBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: '',
  );

  /// Default local development URL
  static const String defaultDevelopmentUrl = 'http://127.0.0.1:5000/api';

  /// Production fallback URL (when deployed)
  static const String defaultProductionUrl = 'https://api.vertexdocs.com/api';

  /// Returns true if app is running in release mode
  static bool get isReleaseMode => kReleaseMode;

  /// Returns the centralized API base URL
  static String get baseUrl {
    if (_envBaseUrl.isNotEmpty) {
      final trimmed = _envBaseUrl.trim();
      return trimmed.endsWith('/')
          ? trimmed.substring(0, trimmed.length - 1)
          : trimmed;
    }

    if (kReleaseMode) {
      // In production release builds without --dart-define, use production URL
      return defaultProductionUrl;
    }

    // Local development defaults:
    if (kIsWeb) {
      return 'http://localhost:5000/api';
    }
    if (Platform.isAndroid) {
      // 127.0.0.1:5000 enables USB cable debugging via adb reverse tcp:5000 tcp:5000
      return defaultDevelopmentUrl;
    }
    return 'http://localhost:5000/api';
  }

  /// Validates whether the configured URL is safe for production use
  static bool get isProductionReady {
    final url = baseUrl.toLowerCase();
    return url.startsWith('https://') &&
        !url.contains('localhost') &&
        !url.contains('127.0.0.1') &&
        !url.contains('10.0.2.2');
  }
}
