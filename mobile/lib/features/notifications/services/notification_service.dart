import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Centralized local notification manager for Vertex Docs Mobile.
///
/// Handles document upload/download progress, security alerts, and system notifications.
class NotificationService {
  static final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();
  static bool _isInitialized = false;

  static const String _channelId = 'vertex_docs_channel';
  static const String _channelName = 'Vertex Docs Notifications';
  static const String _channelDesc =
      'Notifications for document uploads, downloads, and security events';

  static String get channelId => _channelId;
  static String get channelName => _channelName;

  /// Initializes the local notification plugin with platform-specific settings.
  static Future<void> initialize({
    void Function(String? payload)? onNotificationTapped,
  }) async {
    if (_isInitialized) return;

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
    );

    await _notifications.initialize(
      initSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        if (onNotificationTapped != null) {
          onNotificationTapped(response.payload);
        }
      },
    );

    // Create high-importance Android notification channel
    final androidImplementation =
        _notifications.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();

    if (androidImplementation != null) {
      const channel = AndroidNotificationChannel(
        _channelId,
        _channelName,
        description: _channelDesc,
        importance: Importance.high,
      );
      await androidImplementation.createNotificationChannel(channel);
    }

    _isInitialized = true;
  }

  /// Displays an immediate notification
  static Future<void> showNotification({
    int id = 0,
    required String title,
    required String body,
    String? payload,
  }) async {
    try {
      const androidDetails = AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDesc,
        importance: Importance.high,
        priority: Priority.high,
      );

      const darwinDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );

      const details = NotificationDetails(
        android: androidDetails,
        iOS: darwinDetails,
      );

      await _notifications.show(id, title, body, details, payload: payload);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[NotificationService] Error displaying notification: $e');
      }
    }
  }

  /// Displays download completion with action payload
  static Future<void> showDownloadComplete({
    required String fileName,
    required String filePath,
  }) async {
    await showNotification(
      id: fileName.hashCode.abs() % 100000,
      title: 'Download Complete',
      body: '$fileName is ready to open.',
      payload: filePath,
    );
  }

  /// Displays upload completion
  static Future<void> showUploadComplete({
    required String fileName,
  }) async {
    await showNotification(
      id: fileName.hashCode.abs() % 100000,
      title: 'Document Uploaded',
      body: '$fileName has been securely synced to your cloud vault.',
    );
  }

  /// Displays security alert notification
  static Future<void> showSecurityAlert({
    required String title,
    required String message,
  }) async {
    await showNotification(
      id: 99999,
      title: title,
      body: message,
    );
  }

  /// Cancels an active notification by id
  static Future<void> cancel(int id) async {
    await _notifications.cancel(id);
  }

  /// Cancels all active notifications
  static Future<void> cancelAll() async {
    await _notifications.cancelAll();
  }
}
