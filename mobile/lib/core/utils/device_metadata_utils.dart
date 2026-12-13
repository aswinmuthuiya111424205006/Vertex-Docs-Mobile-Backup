import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Hardware metadata and application package telemetry.
class DeviceMetadataUtils {
  static final DeviceInfoPlugin _deviceInfo = DeviceInfoPlugin();

  /// Returns friendly device description (e.g., "Google Pixel 8 (Android 14)")
  static Future<String> getDeviceDescription() async {
    try {
      if (kIsWeb) return 'Web Browser';
      if (Platform.isAndroid) {
        final info = await _deviceInfo.androidInfo;
        return '${info.manufacturer} ${info.model} (Android ${info.version.release})';
      } else if (Platform.isIOS) {
        final info = await _deviceInfo.iosInfo;
        return '${info.name} ${info.model} (iOS ${info.systemVersion})';
      } else if (Platform.isWindows) {
        final info = await _deviceInfo.windowsInfo;
        return 'Windows ${info.computerName}';
      }
      return Platform.operatingSystem;
    } catch (_) {
      return 'Mobile Device';
    }
  }

  /// Returns application version (e.g. "1.0.0+1")
  static Future<String> getAppVersionString() async {
    try {
      final info = await PackageInfo.fromPlatform();
      return '${info.version}+${info.buildNumber}';
    } catch (_) {
      return '1.0.0';
    }
  }
}
