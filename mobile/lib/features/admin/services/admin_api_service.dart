import 'package:flutter/foundation.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';

class AdminDashboardStats {
  final int totalUsers;
  final int activeUsers;
  final int deactivatedUsers;
  final int freeUsers;
  final int proUsers;
  final int enterpriseUsers;
  final int totalDocuments;
  final String totalStorageBytes;
  final int totalAuditLogs;
  final String nodeVersion;
  final int uptimeSeconds;
  final String databaseStatus;
  final List<AdminUserItem> recentUsers;

  AdminDashboardStats({
    required this.totalUsers,
    required this.activeUsers,
    required this.deactivatedUsers,
    required this.freeUsers,
    required this.proUsers,
    required this.enterpriseUsers,
    required this.totalDocuments,
    required this.totalStorageBytes,
    required this.totalAuditLogs,
    required this.nodeVersion,
    required this.uptimeSeconds,
    required this.databaseStatus,
    required this.recentUsers,
  });

  factory AdminDashboardStats.fromJson(Map<String, dynamic> json) {
    final plan = json['planBreakdown'] as Map<String, dynamic>? ?? {};
    final system = json['system'] as Map<String, dynamic>? ?? {};
    final recent = (json['recentUsers'] as List<dynamic>? ?? [])
        .map((u) => AdminUserItem.fromJson(u as Map<String, dynamic>))
        .toList();

    return AdminDashboardStats(
      totalUsers: (json['totalUsers'] as num?)?.toInt() ?? 0,
      activeUsers: (json['activeUsers'] as num?)?.toInt() ?? 0,
      deactivatedUsers: (json['deactivatedUsers'] as num?)?.toInt() ?? 0,
      freeUsers: (plan['free'] as num?)?.toInt() ?? 0,
      proUsers: (plan['pro'] as num?)?.toInt() ?? 0,
      enterpriseUsers: (plan['enterprise'] as num?)?.toInt() ?? 0,
      totalDocuments: (json['totalDocuments'] as num?)?.toInt() ?? 0,
      totalStorageBytes: json['totalStorageBytes']?.toString() ?? '0',
      totalAuditLogs: (json['totalAuditLogs'] as num?)?.toInt() ?? 0,
      nodeVersion: system['nodeVersion']?.toString() ?? 'N/A',
      uptimeSeconds: (system['uptimeSeconds'] as num?)?.toInt() ?? 0,
      databaseStatus: system['databaseStatus']?.toString() ?? 'ONLINE',
      recentUsers: recent,
    );
  }
}

class AdminUserItem {
  final String id;
  final String email;
  final String? fullName;
  final String role;
  final bool isActive;
  final String storagePlan;
  final String storageUsedBytes;
  final int documentsCount;
  final DateTime? createdAt;

  AdminUserItem({
    required this.id,
    required this.email,
    this.fullName,
    required this.role,
    required this.isActive,
    required this.storagePlan,
    required this.storageUsedBytes,
    this.documentsCount = 0,
    this.createdAt,
  });

  factory AdminUserItem.fromJson(Map<String, dynamic> json) {
    return AdminUserItem(
      id: json['id']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      fullName: json['fullName']?.toString() ?? json['full_name']?.toString(),
      role: json['role']?.toString() ?? 'USER',
      isActive: json['isActive'] ?? json['is_active'] ?? true,
      storagePlan: json['storagePlan']?.toString() ?? 'FREE',
      storageUsedBytes: json['storageUsedBytes']?.toString() ?? '0',
      documentsCount: (json['documentsCount'] as num?)?.toInt() ?? 0,
      createdAt: json['createdAt'] != null ? DateTime.tryParse(json['createdAt'].toString()) : null,
    );
  }
}

class AdminAuditLogItem {
  final String id;
  final String requestId;
  final String action;
  final String actorEmail;
  final String? actorName;
  final String? details;
  final String? ipAddress;
  final DateTime? timestamp;

  AdminAuditLogItem({
    required this.id,
    required this.requestId,
    required this.action,
    required this.actorEmail,
    this.actorName,
    this.details,
    this.ipAddress,
    this.timestamp,
  });

  factory AdminAuditLogItem.fromJson(Map<String, dynamic> json) {
    return AdminAuditLogItem(
      id: json['id']?.toString() ?? '',
      requestId: json['requestId']?.toString() ?? '',
      action: json['action']?.toString() ?? '',
      actorEmail: json['actorEmail']?.toString() ?? '',
      actorName: json['actorName']?.toString(),
      details: json['details']?.toString(),
      ipAddress: json['ipAddress']?.toString(),
      timestamp: json['timestamp'] != null ? DateTime.tryParse(json['timestamp'].toString()) : null,
    );
  }
}

class AdminApiService {
  static final AdminApiService _instance = AdminApiService._internal();
  factory AdminApiService() => _instance;
  AdminApiService._internal();

  Future<AdminDashboardStats> getDashboardStats() async {
    try {
      final res = await ApiClient.get(ApiEndpoints.adminDashboard);
      if (res is Map && res['data'] is Map) {
        return AdminDashboardStats.fromJson(Map<String, dynamic>.from(res['data']));
      }
      throw Exception('Unexpected dashboard response format');
    } catch (e) {
      debugPrint('[AdminApiService] getDashboardStats error: $e');
      rethrow;
    }
  }

  Future<List<AdminUserItem>> listUsers({
    int page = 1,
    int limit = 20,
    String? search,
    String? role,
  }) async {
    try {
      var query = 'page=$page&limit=$limit';
      if (search != null && search.trim().isNotEmpty) {
        query += '&search=${Uri.encodeComponent(search.trim())}';
      }
      if (role != null && role.trim().isNotEmpty) {
        query += '&role=${Uri.encodeComponent(role.trim())}';
      }

      final res = await ApiClient.get('${ApiEndpoints.adminUsers}?$query');
      if (res is Map && res['data'] is List) {
        return (res['data'] as List)
            .map((u) => AdminUserItem.fromJson(u as Map<String, dynamic>))
            .toList();
      }
      return [];
    } catch (e) {
      debugPrint('[AdminApiService] listUsers error: $e');
      rethrow;
    }
  }

  Future<void> updateUserStatus(String userId, bool isActive) async {
    try {
      await ApiClient.patch(
        ApiEndpoints.adminUserStatus(userId),
        body: {'isActive': isActive},
      );
    } catch (e) {
      debugPrint('[AdminApiService] updateUserStatus error: $e');
      rethrow;
    }
  }

  Future<void> updateUserRole(String userId, String role) async {
    try {
      await ApiClient.patch(
        ApiEndpoints.adminUserRole(userId),
        body: {'role': role},
      );
    } catch (e) {
      debugPrint('[AdminApiService] updateUserRole error: $e');
      rethrow;
    }
  }

  Future<List<AdminAuditLogItem>> getAuditLogs({int limit = 50}) async {
    try {
      final res = await ApiClient.get('${ApiEndpoints.adminAuditLogs}?limit=$limit');
      if (res is Map && res['data'] is List) {
        return (res['data'] as List)
            .map((item) => AdminAuditLogItem.fromJson(item as Map<String, dynamic>))
            .toList();
      }
      return [];
    } catch (e) {
      debugPrint('[AdminApiService] getAuditLogs error: $e');
      rethrow;
    }
  }
}
