import 'package:flutter/material.dart';

enum NotificationType { info, success, warning, storage, security }

class AppNotificationModel {
  final String id;
  final String title;
  final String message;
  final DateTime timestamp;
  final NotificationType type;
  bool isRead;

  AppNotificationModel({
    required this.id,
    required this.title,
    required this.message,
    required this.timestamp,
    required this.type,
    this.isRead = false,
  });

  IconData get icon {
    switch (type) {
      case NotificationType.success:
        return Icons.check_circle_rounded;
      case NotificationType.warning:
        return Icons.warning_amber_rounded;
      case NotificationType.storage:
        return Icons.inventory_2_rounded;
      case NotificationType.security:
        return Icons.shield_rounded;
      case NotificationType.info:
        return Icons.notifications_active_rounded;
    }
  }

  Color get color {
    switch (type) {
      case NotificationType.success:
        return const Color(0xFF16A36A);
      case NotificationType.warning:
        return const Color(0xFFF59E0B);
      case NotificationType.storage:
        return const Color(0xFF5425E8);
      case NotificationType.security:
        return const Color(0xFF101638);
      case NotificationType.info:
        return const Color(0xFF7855FF);
    }
  }
}
