import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

/// Permissions coordinator using `permission_handler`.
class PermissionUtils {
  /// Requests camera permission for document scanning and QR recognition
  static Future<bool> requestCameraPermission() async {
    try {
      final status = await Permission.camera.request();
      return status.isGranted;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[PermissionUtils] Camera request error: $e');
      }
      return false;
    }
  }

  /// Requests notification permission (Android 13+ and iOS)
  static Future<bool> requestNotificationPermission() async {
    try {
      final status = await Permission.notification.request();
      return status.isGranted;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[PermissionUtils] Notification request error: $e');
      }
      return false;
    }
  }

  /// Requests photo/storage permission
  static Future<bool> requestPhotoPermission() async {
    try {
      final photosStatus = await Permission.photos.request();
      if (photosStatus.isGranted || photosStatus.isLimited) {
        return true;
      }
      final storageStatus = await Permission.storage.request();
      return storageStatus.isGranted;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[PermissionUtils] Photo request error: $e');
      }
      return false;
    }
  }

  /// Opens the device settings page for Vertex Docs Mobile
  static Future<bool> openSettings() async {
    return await openAppSettings();
  }
}
