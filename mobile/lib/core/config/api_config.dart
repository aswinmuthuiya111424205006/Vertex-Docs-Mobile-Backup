import 'package:flutter/foundation.dart';

/// Connection mode for development & production environments.
enum ConnectionMode { production, usb, wifi, emulator, custom }

extension ConnectionModeExtension on ConnectionMode {
  String get label {
    switch (this) {
      case ConnectionMode.production:
        return 'Render Cloud (Production)';
      case ConnectionMode.usb:
        return 'USB Cable (ADB Reverse)';
      case ConnectionMode.wifi:
        return 'Wi-Fi (Local Network)';
      case ConnectionMode.emulator:
        return 'Android Emulator';
      case ConnectionMode.custom:
        return 'Custom URL';
    }
  }

  String get shortLabel {
    switch (this) {
      case ConnectionMode.production:
        return 'Render Cloud';
      case ConnectionMode.usb:
        return 'USB (127.0.0.1)';
      case ConnectionMode.wifi:
        return 'Wi-Fi (LAN)';
      case ConnectionMode.emulator:
        return 'Emulator (10.0.2.2)';
      case ConnectionMode.custom:
        return 'Custom';
    }
  }

  String get instruction {
    switch (this) {
      case ConnectionMode.production:
        return 'Direct HTTPS connection to the deployed Render backend.';
      case ConnectionMode.usb:
        return 'Run "adb reverse tcp:5000 tcp:5000" on host PC.';
      case ConnectionMode.wifi:
        return 'Ensure phone and PC are connected to the same Wi-Fi router.';
      case ConnectionMode.emulator:
        return 'Uses Android virtual router gateway (10.0.2.2).';
      case ConnectionMode.custom:
        return 'Use full HTTP/HTTPS URL including /api path.';
    }
  }
}

/// Centralized API configuration for Vertex Docs Mobile.
///
/// Supports 3 local development modes:
/// 1. USB Reverse Mode: http://127.0.0.1:5000/api (requires adb reverse tcp:5000 tcp:5000)
/// 2. Wi-Fi LAN Mode:   `http://<PC_IP>:5000/api` (default: http://192.168.1.5:5000/api)
/// 3. Emulator Mode:    http://10.0.2.2:5000/api (Android Studio AVD)
class ApiConfig {
  /// Compile-time environment variable override
  static const String _envBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: '',
  );

  /// Compile-time target environment (`prod` / `production` / `dev`)
  static const String _appEnv = String.fromEnvironment(
    'APP_ENV',
    defaultValue: '',
  );

  /// True when a build-time API_BASE_URL override was supplied.
  static bool get hasEnvBaseUrl => _envBaseUrl.trim().isNotEmpty;

  /// True for release builds or explicit `--dart-define=APP_ENV=prod`.
  static bool get isProductionEnvironment {
    if (kReleaseMode) return true;
    final normalized = _appEnv.trim().toLowerCase();
    return normalized == 'prod' || normalized == 'production';
  }

  /// True for explicit `--dart-define=APP_ENV=staging`.
  static bool get isStagingEnvironment =>
      _appEnv.trim().toLowerCase() == 'staging';

  /// Compile-time Google Web OAuth Client ID override (passed via --dart-define=GOOGLE_WEB_CLIENT_ID=...)
  static const String googleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue: '',
  );

  /// Returns true if Google OAuth Web Client ID is configured at build time
  static bool get isGoogleSignInConfigured {
    final id = googleWebClientId.trim();
    return id.isNotEmpty &&
        id != 'YOUR_WEB_CLIENT_ID' &&
        !id.startsWith('YOUR_');
  }

  static const String usbDefaultUrl = 'http://127.0.0.1:5000/api';
  static const String wifiDefaultHostIp = '192.168.1.6';
  static const String wifiDefaultUrl = 'http://192.168.1.6:5000/api';
  static const String emulatorDefaultUrl = 'http://10.0.2.2:5000/api';
  static const String productionDefaultUrl =
      'https://vertex-docs-mobile-app-development.onrender.com/api';

  static const String defaultDevelopmentUrl = usbDefaultUrl;
  static const String defaultProductionUrl = productionDefaultUrl;

  /// Returns true if app is running in release mode
  static bool get isReleaseMode => kReleaseMode;

  /// Returns the centralized API base URL
  static String get baseUrl {
    if (_envBaseUrl.trim().isNotEmpty) {
      return normalizeUrl(_envBaseUrl);
    }

    if (isProductionEnvironment || isStagingEnvironment) {
      return defaultProductionUrl;
    }

    if (kIsWeb) {
      return 'http://localhost:5000/api';
    }

    // Default to host PC via USB reverse port forwarding (127.0.0.1:5000/api) during local development
    return defaultDevelopmentUrl;
  }

  /// Normalizes any input URL to have http/https, no trailing slashes, and /api suffix if omitted.
  static String normalizeUrl(String input) {
    var trimmed = input.trim();
    if (trimmed.isEmpty) return defaultDevelopmentUrl;

    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = kReleaseMode ? 'https://$trimmed' : 'http://$trimmed';
    }

    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }

    if (!trimmed.endsWith('/api') && !trimmed.endsWith('/api/v1')) {
      trimmed = '$trimmed/api';
    }

    return trimmed;
  }

  /// Builds a Wi-Fi URL from a given host IP address and optional port.
  static String buildWifiUrl(String hostIp, {int port = 5000}) {
    var ip = hostIp.trim();
    if (ip.startsWith('http://')) ip = ip.substring(7);
    if (ip.startsWith('https://')) ip = ip.substring(8);
    if (ip.contains('/')) ip = ip.split('/').first;
    if (ip.contains(':')) ip = ip.split(':').first;
    if (ip.isEmpty) ip = wifiDefaultHostIp;
    return 'http://$ip:$port/api';
  }

  /// Extracts host IP from a Wi-Fi URL.
  static String extractHostIp(String url) {
    try {
      final uri = Uri.parse(url);
      if (uri.host.isNotEmpty &&
          uri.host != '127.0.0.1' &&
          uri.host != 'localhost' &&
          uri.host != '10.0.2.2') {
        return uri.host;
      }
    } catch (_) {}
    return wifiDefaultHostIp;
  }

  /// Detects the connection mode from an endpoint URL
  static ConnectionMode detectMode(String url) {
    final lower = url.toLowerCase();
    if (lower.contains('onrender.com') ||
        lower.contains('vertexdocs.com') ||
        lower == productionDefaultUrl.toLowerCase()) {
      return ConnectionMode.production;
    }
    if (lower.contains('127.0.0.1') || lower.contains('localhost')) {
      return ConnectionMode.usb;
    }
    if (lower.contains('10.0.2.2')) {
      return ConnectionMode.emulator;
    }
    if (lower.contains('192.168.') ||
        lower.contains('10.') ||
        lower.contains('172.16.') ||
        lower.contains('172.17.') ||
        lower.contains('172.18.') ||
        lower.contains('172.19.') ||
        lower.contains('172.20.') ||
        lower.contains('172.21.') ||
        lower.contains('172.22.') ||
        lower.contains('172.23.') ||
        lower.contains('172.24.') ||
        lower.contains('172.25.') ||
        lower.contains('172.26.') ||
        lower.contains('172.27.') ||
        lower.contains('172.28.') ||
        lower.contains('172.29.') ||
        lower.contains('172.30.') ||
        lower.contains('172.31.')) {
      return ConnectionMode.wifi;
    }
    return ConnectionMode.custom;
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
