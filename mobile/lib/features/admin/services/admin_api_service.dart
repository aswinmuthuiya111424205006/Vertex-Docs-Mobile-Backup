import 'package:flutter/foundation.dart';

import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';

class AdminDashboardStats {
  final int totalUsers;
  final int activeUsers;
  final int suspendedUsers;
  final int newRegistrations;
  final int freeUsers;
  final int premiumUsers;
  final int proUsers;
  final int enterpriseUsers;
  final int verifiedRevenuePaise;
  final int successfulPayments;
  final int failedPayments;
  final int totalDocuments;
  final int totalStorageBytes;
  final int completedDocumentOps;
  final int failedDocumentOps;
  final int aiRequests;
  final String databaseStatus;
  final String aiStatus;
  final String storageStatus;
  final int uptimeSeconds;
  final String nodeVersion;
  final String? generatedAt;
  final List<AdminUserItem> recentUsers;
  final List<Map<String, dynamic>> recentActivity;

  AdminDashboardStats({
    required this.totalUsers,
    required this.activeUsers,
    required this.suspendedUsers,
    required this.newRegistrations,
    required this.freeUsers,
    required this.premiumUsers,
    this.proUsers = 0,
    this.enterpriseUsers = 0,
    required this.verifiedRevenuePaise,
    required this.successfulPayments,
    required this.failedPayments,
    required this.totalDocuments,
    required this.totalStorageBytes,
    required this.completedDocumentOps,
    required this.failedDocumentOps,
    required this.aiRequests,
    required this.databaseStatus,
    required this.aiStatus,
    required this.storageStatus,
    required this.uptimeSeconds,
    required this.nodeVersion,
    this.generatedAt,
    this.recentUsers = const [],
    required this.recentActivity,
  });

  factory AdminDashboardStats.fromJson(Map<String, dynamic> json) {
    final kpis = json['kpis'] as Map<String, dynamic>? ?? json;
    final plan = json['planBreakdown'] as Map<String, dynamic>? ?? {};
    final sys = json['system'] as Map<String, dynamic>? ?? {};
    final recentUsersList = (json['recentUsers'] as List<dynamic>? ?? [])
        .map((u) => AdminUserItem.fromJson(Map<String, dynamic>.from(u as Map)))
        .toList();
    final recent = (json['recentActivity'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    final premium = (kpis['premiumSubscriptions'] as num?)?.toInt() ?? 0;
    final pro = (plan['pro'] as num?)?.toInt() ?? premium;

    return AdminDashboardStats(
      totalUsers: (kpis['totalUsers'] as num?)?.toInt() ?? 0,
      activeUsers: (kpis['activeUsers'] as num?)?.toInt() ?? 0,
      suspendedUsers: (kpis['suspendedUsers'] as num?)?.toInt() ?? 0,
      newRegistrations: (kpis['newRegistrations'] as num?)?.toInt() ?? 0,
      freeUsers:
          (kpis['freeSubscriptions'] as num?)?.toInt() ??
          (plan['free'] as num?)?.toInt() ??
          0,
      premiumUsers: premium,
      proUsers: pro,
      enterpriseUsers: (plan['enterprise'] as num?)?.toInt() ?? 0,
      verifiedRevenuePaise:
          (kpis['verifiedRevenuePaise'] as num?)?.toInt() ?? 0,
      successfulPayments: (kpis['successfulPayments'] as num?)?.toInt() ?? 0,
      failedPayments: (kpis['failedPayments'] as num?)?.toInt() ?? 0,
      totalDocuments: (kpis['totalDocuments'] as num?)?.toInt() ?? 0,
      totalStorageBytes:
          int.tryParse((kpis['totalStorageBytes'] ?? '0').toString()) ?? 0,
      completedDocumentOps:
          (kpis['completedDocumentOps'] as num?)?.toInt() ?? 0,
      failedDocumentOps: (kpis['failedDocumentOps'] as num?)?.toInt() ?? 0,
      aiRequests: (kpis['aiRequests'] as num?)?.toInt() ?? 0,
      databaseStatus: sys['databaseStatus']?.toString() ?? 'UNKNOWN',
      aiStatus: sys['aiStatus']?.toString() ?? 'UNKNOWN',
      storageStatus: sys['storageStatus']?.toString() ?? 'UNKNOWN',
      uptimeSeconds: (sys['uptimeSeconds'] as num?)?.toInt() ?? 0,
      nodeVersion: sys['nodeVersion']?.toString() ?? 'N/A',
      generatedAt: json['generatedAt']?.toString(),
      recentUsers: recentUsersList,
      recentActivity: recent,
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
  final String subscriptionStatus;
  final String storageUsedBytes;
  final int documentsCount;
  final DateTime? createdAt;
  final bool useCustomPermissions;
  final List<String> customPermissions;

  AdminUserItem({
    required this.id,
    required this.email,
    this.fullName,
    required this.role,
    required this.isActive,
    required this.storagePlan,
    required this.subscriptionStatus,
    required this.storageUsedBytes,
    this.documentsCount = 0,
    this.createdAt,
    this.useCustomPermissions = false,
    this.customPermissions = const [],
  });

  factory AdminUserItem.fromJson(Map<String, dynamic> json) {
    return AdminUserItem(
      id: json['id']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      fullName: json['fullName']?.toString() ?? json['full_name']?.toString(),
      role: json['role']?.toString() ?? 'USER',
      isActive: json['isActive'] ?? json['is_active'] ?? true,
      storagePlan: json['storagePlan']?.toString() ?? 'FREE',
      subscriptionStatus: json['subscriptionStatus']?.toString() ?? 'FREE',
      storageUsedBytes: json['storageUsedBytes']?.toString() ?? '0',
      documentsCount: (json['documentsCount'] as num?)?.toInt() ?? 0,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString())
          : null,
      useCustomPermissions: json['useCustomPermissions'] == true,
      customPermissions:
          (json['customPermissions'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
    );
  }
}

class AdminAuditLogItem {
  final String id;
  final String action;
  final String actorEmail;
  final String actorRole;
  final String result;
  final String? targetType;
  final String? targetId;
  final DateTime? createdAt;

  AdminAuditLogItem({
    required this.id,
    required this.action,
    required this.actorEmail,
    required this.actorRole,
    required this.result,
    this.targetType,
    this.targetId,
    this.createdAt,
  });

  factory AdminAuditLogItem.fromJson(Map<String, dynamic> json) {
    return AdminAuditLogItem(
      id: json['id']?.toString() ?? '',
      action: json['action']?.toString() ?? '',
      actorEmail: json['actorEmail']?.toString() ?? '',
      actorRole: json['actorRole']?.toString() ?? '',
      result: json['result']?.toString() ?? 'SUCCESS',
      targetType: json['targetType']?.toString(),
      targetId: json['targetId']?.toString(),
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString())
          : null,
    );
  }
}

class AdminLoginHistoryItem {
  final String id;
  final String email;
  final String? role;
  final bool success;
  final String? failureReason;
  final String? ipAddress;
  final DateTime? createdAt;

  AdminLoginHistoryItem({
    required this.id,
    required this.email,
    this.role,
    required this.success,
    this.failureReason,
    this.ipAddress,
    this.createdAt,
  });

  String get eventLabel {
    if (failureReason == 'LOGOUT') return 'LOGOUT';
    return success ? 'LOGIN' : 'LOGIN_FAILED';
  }

  factory AdminLoginHistoryItem.fromJson(Map<String, dynamic> json) {
    return AdminLoginHistoryItem(
      id: json['id']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      role: json['role']?.toString(),
      success: json['success'] == true,
      failureReason: json['failureReason']?.toString(),
      ipAddress: json['ipAddress']?.toString(),
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString())
          : null,
    );
  }
}

class AdminApiService {
  static final AdminApiService _instance = AdminApiService._internal();
  factory AdminApiService() => _instance;
  AdminApiService._internal();

  Future<Map<String, dynamic>> _getDataMap(String endpoint) async {
    try {
      final res = await ApiClient.get(endpoint);
      if (res is Map && res['data'] is Map) {
        return Map<String, dynamic>.from(res['data']);
      }
      throw Exception('Unexpected response format');
    } catch (e) {
      debugPrint('[AdminApiService] GET $endpoint error: $e');
      rethrow;
    }
  }

  Future<AdminDashboardStats> getDashboardStats({int days = 30}) async {
    final data = await _getDataMap('${ApiEndpoints.adminDashboard}?days=$days');
    return AdminDashboardStats.fromJson(data);
  }

  Future<Map<String, dynamic>> getPresence() =>
      _getDataMap(ApiEndpoints.adminPresence);

  Future<List<AdminUserItem>> listUsers({
    int page = 1,
    int limit = 20,
    String? search,
    String? role,
    String? status,
  }) async {
    var query = 'page=$page&limit=$limit';
    if (search != null && search.trim().isNotEmpty) {
      query += '&search=${Uri.encodeComponent(search.trim())}';
    }
    if (role != null && role.trim().isNotEmpty && role != 'ALL') {
      query += '&role=${Uri.encodeComponent(role.trim())}';
    }
    if (status != null && status.trim().isNotEmpty && status != 'ALL') {
      query += '&status=${Uri.encodeComponent(status.trim())}';
    }
    final data = await _getDataMap('${ApiEndpoints.adminUsers}?$query');
    final items = data['items'] as List<dynamic>? ?? [];
    return items
        .map((u) => AdminUserItem.fromJson(Map<String, dynamic>.from(u as Map)))
        .toList();
  }

  Future<void> updateUserStatus(
    String userId,
    bool isActive, {
    String? reason,
  }) async {
    await ApiClient.patch(
      ApiEndpoints.adminUserStatus(userId),
      body: {'isActive': isActive, 'reason': ?reason},
    );
  }

  Future<void> updateUserRole(String userId, String role) async {
    await ApiClient.patch(
      ApiEndpoints.adminUserRole(userId),
      body: {'role': role},
    );
  }

  Future<Map<String, dynamic>> getSubscriptions() =>
      _getDataMap(ApiEndpoints.adminSubscriptions);

  Future<Map<String, dynamic>> getPayments({String status = 'ALL'}) =>
      _getDataMap('${ApiEndpoints.adminPayments}?status=$status');

  Future<void> refundPayment(String paymentId, String reason) async {
    await ApiClient.post(
      ApiEndpoints.adminPaymentRefund(paymentId),
      body: {'reason': reason},
    );
  }

  Future<Map<String, dynamic>> getAiManagement() =>
      _getDataMap(ApiEndpoints.adminAi);

  Future<Map<String, dynamic>> getDocumentAnalytics({int days = 30}) =>
      _getDataMap('${ApiEndpoints.adminDocumentsAnalytics}?days=$days');

  Future<Map<String, dynamic>> getStorageOverview() =>
      _getDataMap(ApiEndpoints.adminStorage);

  Future<List<Map<String, dynamic>>> getNotifications() async {
    final data = await _getDataMap(ApiEndpoints.adminNotifications);
    return (data['items'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<void> createAnnouncement({
    required String title,
    required String message,
    String category = 'GENERAL',
    String severity = 'INFO',
  }) async {
    await ApiClient.post(
      ApiEndpoints.adminNotifications,
      body: {
        'title': title,
        'message': message,
        'category': category,
        'severity': severity,
        'status': 'DRAFT',
      },
    );
  }

  Future<void> publishAnnouncement(String id) async {
    await ApiClient.post(ApiEndpoints.adminNotificationPublish(id), body: {});
  }

  Future<List<Map<String, dynamic>>> getSupportTickets() async {
    final data = await _getDataMap(ApiEndpoints.adminSupport);
    return (data['items'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<void> replySupportTicket(String id, String message) async {
    await ApiClient.post(
      ApiEndpoints.adminSupportReply(id),
      body: {'message': message},
    );
  }

  Future<Map<String, dynamic>> getSystemHealth() =>
      _getDataMap(ApiEndpoints.adminSystemHealth);

  Future<List<AdminAuditLogItem>> getAuditLogs({int limit = 50}) async {
    final data = await _getDataMap(
      '${ApiEndpoints.adminAuditLogs}?limit=$limit',
    );
    final items = data['items'] as List<dynamic>? ?? [];
    return items
        .map(
          (item) => AdminAuditLogItem.fromJson(
            Map<String, dynamic>.from(item as Map),
          ),
        )
        .toList();
  }

  Future<List<AdminLoginHistoryItem>> getLoginHistory({
    int limit = 50,
    String? success,
  }) async {
    var query = 'limit=$limit';
    if (success != null && success.isNotEmpty) {
      query += '&success=${Uri.encodeComponent(success)}';
    }
    final data = await _getDataMap('${ApiEndpoints.adminLoginHistory}?$query');
    final items = data['items'] as List<dynamic>? ?? [];
    return items
        .map(
          (item) => AdminLoginHistoryItem.fromJson(
            Map<String, dynamic>.from(item as Map),
          ),
        )
        .toList();
  }

  Future<Map<String, dynamic>> getRolesMatrix() =>
      _getDataMap(ApiEndpoints.adminRoles);

  Future<Map<String, dynamic>> createAdmin({
    required String fullName,
    required String email,
    required String password,
    required String role,
    List<String>? permissions,
  }) async {
    final res = await ApiClient.post(
      ApiEndpoints.adminAdmins,
      body: {
        'fullName': fullName.trim(),
        'email': email.trim(),
        'password': password,
        'role': role,
        if (permissions != null) 'permissions': permissions,
      },
    );
    if (res is Map && res['data'] is Map) {
      return Map<String, dynamic>.from(res['data']);
    }
    return {};
  }

  Future<Map<String, dynamic>> updateAdminPermissions(
    String userId, {
    required List<String> permissions,
    bool useCustomPermissions = true,
  }) async {
    final res = await ApiClient.patch(
      ApiEndpoints.adminPermissions(userId),
      body: {
        'permissions': permissions,
        'useCustomPermissions': useCustomPermissions,
      },
    );
    if (res is Map && res['data'] is Map) {
      return Map<String, dynamic>.from(res['data']);
    }
    return {};
  }

  Future<void> updateOwnEmail(String newEmail, String currentPassword) async {
    await ApiClient.patch(
      ApiEndpoints.adminSettingsEmail,
      body: {'newEmail': newEmail, 'currentPassword': currentPassword},
    );
  }

  Future<void> updateOwnPassword(
    String currentPassword,
    String newPassword,
  ) async {
    await ApiClient.patch(
      ApiEndpoints.adminSettingsPassword,
      body: {'currentPassword': currentPassword, 'newPassword': newPassword},
    );
  }
}
