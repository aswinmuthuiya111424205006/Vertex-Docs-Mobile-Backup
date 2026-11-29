import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/theme/theme_provider.dart';
import '../../auth/models/user_model.dart';
import '../../auth/providers/auth_provider.dart';
import '../services/admin_api_service.dart';

class _AdminModule {
  final String id;
  final String title;
  final IconData icon;
  final String permission;
  const _AdminModule(this.id, this.title, this.icon, this.permission);
}

const List<_AdminModule> _allAdminModules = [
  _AdminModule('overview', 'Overview', Icons.dashboard_rounded, 'DASHBOARD_VIEW'),
  _AdminModule('users', 'User Management', Icons.people_rounded, 'USERS_VIEW'),
  _AdminModule('subscriptions', 'Subscriptions', Icons.repeat_rounded, 'SUBSCRIPTIONS_VIEW'),
  _AdminModule('payments', 'Payments', Icons.payments_rounded, 'PAYMENTS_VIEW'),
  _AdminModule('ai', 'AI Usage', Icons.smart_toy_rounded, 'AI_VIEW'),
  _AdminModule('documents', 'Document Analytics', Icons.analytics_rounded, 'DOCUMENTS_VIEW'),
  _AdminModule('storage', 'Storage', Icons.cloud_done_rounded, 'STORAGE_VIEW'),
  _AdminModule('notifications', 'Notifications', Icons.campaign_rounded, 'NOTIFICATIONS_VIEW'),
  _AdminModule('support', 'Support Tickets', Icons.support_agent_rounded, 'SUPPORT_VIEW'),
  _AdminModule('health', 'System Health', Icons.monitor_heart_rounded, 'SYSTEM_HEALTH_VIEW'),
  _AdminModule('audit', 'Audit Logs', Icons.policy_rounded, 'AUDIT_LOGS_VIEW'),
  _AdminModule('settings', 'Admin Settings', Icons.settings_rounded, 'SETTINGS_SELF_MANAGE'),
];

class AdminDashboardScreen extends StatefulWidget {
  final bool enableAutoRefresh;
  final AdminDashboardStats? initialOverview;

  const AdminDashboardScreen({
    super.key,
    this.enableAutoRefresh = true,
    this.initialOverview,
  });

  static Future<void> show(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const AdminDashboardScreen()),
    );
  }

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  final AdminApiService _service = AdminApiService();
  String _activeModule = 'overview';
  Timer? _refreshTimer;

  bool _loading = false;
  String? _error;

  AdminDashboardStats? _overview;
  List<AdminUserItem> _users = [];
  Map<String, dynamic>? _subscriptions;
  Map<String, dynamic>? _payments;
  Map<String, dynamic>? _aiData;
  Map<String, dynamic>? _docAnalytics;
  Map<String, dynamic>? _storageData;
  List<Map<String, dynamic>> _notifications = [];
  List<Map<String, dynamic>> _tickets = [];
  Map<String, dynamic>? _healthData;
  List<AdminAuditLogItem> _auditLogs = [];

  final TextEditingController _userSearchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _overview = widget.initialOverview;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final user = context.read<AuthProvider>().currentUser;
      if (user != null && user.isAdmin && widget.initialOverview == null) {
        _loadActiveModule();
        if (widget.enableAutoRefresh) {
          _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
            if (mounted && (_activeModule == 'overview' || _activeModule == 'health')) {
              _loadActiveModule(silent: true);
            }
          });
        }
      }
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _userSearchController.dispose();
    super.dispose();
  }

  Future<void> _loadActiveModule({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      switch (_activeModule) {
        case 'overview':
          _overview = await _service.getDashboardStats();
          break;
        case 'users':
          _users = await _service.listUsers(search: _userSearchController.text);
          break;
        case 'subscriptions':
          _subscriptions = await _service.getSubscriptions();
          break;
        case 'payments':
          _payments = await _service.getPayments();
          break;
        case 'ai':
          _aiData = await _service.getAiManagement();
          break;
        case 'documents':
          _docAnalytics = await _service.getDocumentAnalytics();
          break;
        case 'storage':
          _storageData = await _service.getStorageOverview();
          break;
        case 'notifications':
          _notifications = await _service.getNotifications();
          break;
        case 'support':
          _tickets = await _service.getSupportTickets();
          break;
        case 'health':
          _healthData = await _service.getSystemHealth();
          break;
        case 'audit':
          _auditLogs = await _service.getAuditLogs();
          break;
        case 'settings':
          break;
      }
      if (mounted) {
        setState(() => _loading = false);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.currentUser;

    // Hard UI guard: never expose Admin Control Center to non-admin users
    if (user == null || !user.isAdmin) {
      return Scaffold(
        backgroundColor: AppColors.backgroundColor(context),
        appBar: AppBar(title: const Text('Access Restricted')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline_rounded, size: 56, color: AppColors.error),
                const SizedBox(height: 16),
                Text(
                  'Administrator privileges required',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textColor(context),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Your account does not have permission to access the Admin Control Center.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textSecondaryColor(context)),
                ),
                const SizedBox(height: 20),
                ElevatedButton(
                  onPressed: () => Navigator.of(context).pushReplacementNamed('/dashboard'),
                  child: const Text('Return to Dashboard'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final permittedModules = _allAdminModules
        .where((m) => user.hasAdminPermission(m.permission))
        .toList();
    final currentModule = permittedModules.any((m) => m.id == _activeModule)
        ? permittedModules.firstWhere((m) => m.id == _activeModule)
        : (permittedModules.isNotEmpty ? permittedModules.first : _allAdminModules.first);

    final themeProvider = context.watch<ThemeProvider>();
    final isDark = AppColors.isDarkMode(context);

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(
        title: Text(currentModule.title),
        actions: [
          IconButton(
            tooltip: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
            icon: Icon(isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded),
            onPressed: () => themeProvider.setThemeMode(isDark ? ThemeMode.light : ThemeMode.dark),
          ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => _loadActiveModule(),
          ),
        ],
      ),
      drawer: Drawer(
        backgroundColor: AppColors.surfaceColor(context),
        child: SafeArea(
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: AppColors.borderColor(context))),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'JM Vertex Docs',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primaryColor(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(user.email, style: TextStyle(fontSize: 12, color: AppColors.textColor(context))),
                    Text(
                      user.role,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: permittedModules.length,
                  itemBuilder: (ctx, i) {
                    final mod = permittedModules[i];
                    final selected = mod.id == currentModule.id;
                    return ListTile(
                      leading: Icon(
                        mod.icon,
                        color: selected ? AppColors.primaryColor(context) : AppColors.textSecondaryColor(context),
                      ),
                      title: Text(
                        mod.title,
                        style: TextStyle(
                          fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                          color: selected ? AppColors.primaryColor(context) : AppColors.textColor(context),
                        ),
                      ),
                      selected: selected,
                      onTap: () {
                        Navigator.of(context).pop();
                        setState(() => _activeModule = mod.id);
                        _loadActiveModule();
                      },
                    );
                  },
                ),
              ),
              ListTile(
                leading: Icon(Icons.logout_rounded, color: AppColors.error),
                title: Text('Logout', style: TextStyle(color: AppColors.error)),
                onTap: () async {
                  final nav = Navigator.of(context);
                  await auth.logout();
                  if (mounted) {
                    nav.pushNamedAndRemoveUntil('/login', (_) => false);
                  }
                },
              ),
            ],
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _buildErrorView(context)
              : RefreshIndicator(
                  onRefresh: () => _loadActiveModule(),
                  child: _buildModuleBody(context, currentModule.id, user),
                ),
    );
  }

  Widget _buildErrorView(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, size: 48, color: AppColors.error),
            const SizedBox(height: 12),
            Text(_error ?? 'Request failed', textAlign: TextAlign.center, style: TextStyle(color: AppColors.textColor(context))),
            const SizedBox(height: 12),
            ElevatedButton(onPressed: () => _loadActiveModule(), child: const Text('Retry')),
          ],
        ),
      ),
    );
  }

  Widget _buildModuleBody(BuildContext context, String id, UserModel user) {
    switch (id) {
      case 'overview':
        return _buildOverview(context);
      case 'users':
        return _buildUsers(context, user);
      case 'subscriptions':
        return _buildSubscriptions(context);
      case 'payments':
        return _buildPayments(context, user);
      case 'ai':
        return _buildAiUsage(context);
      case 'documents':
        return _buildDocuments(context);
      case 'storage':
        return _buildStorage(context);
      case 'notifications':
        return _buildNotifications(context, user);
      case 'support':
        return _buildSupport(context, user);
      case 'health':
        return _buildSystemHealth(context);
      case 'audit':
        return _buildAuditLogs(context);
      case 'settings':
        return _buildSettings(context, user);
      default:
        return _buildOverview(context);
    }
  }

  Widget _kpiCard(BuildContext context, String label, String value, String sub) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: AppColors.textSecondaryColor(context))),
          const SizedBox(height: 6),
          Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.textColor(context))),
          const SizedBox(height: 4),
          Text(sub, style: TextStyle(fontSize: 11, color: AppColors.textSecondaryColor(context))),
        ],
      ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Widget _buildOverview(BuildContext context) {
    final s = _overview;
    if (s == null) return const Center(child: Text('Data unavailable'));
    final inr = (s.verifiedRevenuePaise / 100).toStringAsFixed(2);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 1.45,
          children: [
            _kpiCard(context, 'Total Users', '${s.totalUsers}', '${s.activeUsers} active • ${s.suspendedUsers} suspended'),
            _kpiCard(context, 'Verified Revenue', '₹$inr', '${s.successfulPayments} captured • ${s.failedPayments} failed'),
            _kpiCard(context, 'Subscriptions', '${s.premiumUsers} Pro', '${s.freeUsers} Free • ${s.newRegistrations} new'),
            _kpiCard(context, 'Storage Used', _formatBytes(s.totalStorageBytes), '${s.totalDocuments} docs • ${s.completedDocumentOps} ops'),
            _kpiCard(context, 'AI Requests', '${s.aiRequests}', 'Ollama: ${s.aiStatus}'),
            _kpiCard(context, 'Database & S3', s.databaseStatus, 'Storage: ${s.storageStatus}'),
          ],
        ),
        const SizedBox(height: 16),
        Text('Recent Admin Activity', style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.textColor(context))),
        const SizedBox(height: 8),
        if (s.recentActivity.isEmpty)
          Text('No recent activity recorded.', style: TextStyle(color: AppColors.textSecondaryColor(context)))
        else
          ...s.recentActivity.map((a) => Card(
                color: AppColors.surfaceCardColor(context),
                child: ListTile(
                  title: Text(a['action']?.toString() ?? '', style: TextStyle(color: AppColors.textColor(context), fontSize: 13)),
                  subtitle: Text(a['actorEmail']?.toString() ?? '', style: TextStyle(color: AppColors.textSecondaryColor(context), fontSize: 12)),
                  trailing: Text(a['result']?.toString() ?? '', style: TextStyle(color: AppColors.primaryColor(context), fontSize: 11)),
                ),
              )),
      ],
    );
  }

  Widget _buildUsers(BuildContext context, UserModel currentUser) {
    final canManage = currentUser.hasAdminPermission('USERS_MANAGE');
    final canRole = currentUser.hasAdminPermission('ROLES_MANAGE');
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _userSearchController,
                  decoration: const InputDecoration(hintText: 'Search name, email, or ID...'),
                  onSubmitted: (_) => _loadActiveModule(),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(onPressed: () => _loadActiveModule(), child: const Text('Search')),
            ],
          ),
        ),
        Expanded(
          child: _users.isEmpty
              ? const Center(child: Text('No users found'))
              : ListView.builder(
                  itemCount: _users.length,
                  itemBuilder: (ctx, i) {
                    final u = _users[i];
                    return Card(
                      color: AppColors.surfaceCardColor(context),
                      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      child: ListTile(
                        title: Text(u.fullName ?? u.email, style: TextStyle(color: AppColors.textColor(context))),
                        subtitle: Text('${u.email} • ${u.role} • ${u.isActive ? "ACTIVE" : "SUSPENDED"}',
                            style: TextStyle(fontSize: 12, color: AppColors.textSecondaryColor(context))),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (canManage)
                              IconButton(
                                icon: Icon(u.isActive ? Icons.block_rounded : Icons.check_circle_rounded,
                                    color: u.isActive ? AppColors.error : AppColors.primaryColor(context)),
                                onPressed: () async {
                                  final ok = await _confirm(
                                    context,
                                    u.isActive ? 'Suspend User' : 'Reactivate User',
                                    '${u.isActive ? "Suspend" : "Reactivate"} ${u.email}?',
                                  );
                                  if (ok) {
                                    await _service.updateUserStatus(u.id, !u.isActive);
                                    _loadActiveModule();
                                  }
                                },
                              ),
                            if (canRole)
                              PopupMenuButton<String>(
                                onSelected: (role) async {
                                  final ok = await _confirm(context, 'Change Role', 'Assign $role to ${u.email}?');
                                  if (ok) {
                                    await _service.updateUserRole(u.id, role);
                                    _loadActiveModule();
                                  }
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(value: 'USER', child: Text('USER')),
                                  PopupMenuItem(value: 'SUPPORT_ADMIN', child: Text('SUPPORT_ADMIN')),
                                  PopupMenuItem(value: 'FINANCE_ADMIN', child: Text('FINANCE_ADMIN')),
                                  PopupMenuItem(value: 'OPERATIONS_ADMIN', child: Text('OPERATIONS_ADMIN')),
                                  PopupMenuItem(value: 'SUPER_ADMIN', child: Text('SUPER_ADMIN')),
                                ],
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildSubscriptions(BuildContext context) {
    final s = _subscriptions?['summary'] as Map<String, dynamic>? ?? {};
    final txs = _subscriptions?['transactions'] as List<dynamic>? ?? [];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _kpiCard(context, 'Active / Free', '${s['activeCount'] ?? 0} / ${s['freeCount'] ?? 0}',
            'Expired: ${s['expiredCount'] ?? 0} • Cancelled: ${s['cancelledCount'] ?? 0}'),
        const SizedBox(height: 16),
        ...txs.map((t) => Card(
              color: AppColors.surfaceCardColor(context),
              child: ListTile(
                title: Text('${t['planName']} (${t['status']})', style: TextStyle(color: AppColors.textColor(context))),
                subtitle: Text('₹${((t['amount'] as num? ?? 0) / 100).toStringAsFixed(2)}',
                    style: TextStyle(color: AppColors.textSecondaryColor(context))),
              ),
            )),
      ],
    );
  }

  Widget _buildPayments(BuildContext context, UserModel user) {
    final s = _payments?['summary'] as Map<String, dynamic>? ?? {};
    final items = _payments?['items'] as List<dynamic>? ?? [];
    final canRefund = user.hasAdminPermission('PAYMENTS_REFUND');
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _kpiCard(
          context,
          'Verified Revenue',
          '₹${((s['totalCapturedPaise'] as num? ?? 0) / 100).toStringAsFixed(2)}',
          'Captured: ${s['capturedCount'] ?? 0} • Failed: ${s['failedCount'] ?? 0} • Refunded: ${s['refundedCount'] ?? 0}',
        ),
        const SizedBox(height: 12),
        if (items.isEmpty)
          const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No Razorpay transactions found')))
        else
          ...items.map((p) => Card(
                color: AppColors.surfaceCardColor(context),
                child: ListTile(
                  title: Text('${p['orderId']} (${p['status']})', style: TextStyle(color: AppColors.textColor(context), fontSize: 13)),
                  subtitle: Text('₹${((p['amount'] as num? ?? 0) / 100).toStringAsFixed(2)}',
                      style: TextStyle(color: AppColors.textSecondaryColor(context))),
                  trailing: canRefund && p['status'] == 'CAPTURED' && p['paymentId'] != null
                      ? TextButton(
                          onPressed: () async {
                            final ok = await _confirm(context, 'Confirm Refund', 'Refund ${p['orderId']} via Razorpay?');
                            if (ok) {
                              await _service.refundPayment(p['id'].toString(), 'Admin refund');
                              _loadActiveModule();
                            }
                          },
                          child: const Text('Refund', style: TextStyle(color: Colors.redAccent)),
                        )
                      : null,
                ),
              )),
      ],
    );
  }

  Widget _buildAiUsage(BuildContext context) {
    final ol = _aiData?['ollama'] as Map<String, dynamic>? ?? {};
    final m = _aiData?['metrics'] as Map<String, dynamic>? ?? {};
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _kpiCard(context, 'Ollama / Qwen', ol['isOnline'] == true ? 'ONLINE' : 'OFFLINE',
            'Model: ${_aiData?['configuredModel'] ?? 'N/A'} • Latency: ${ol['latencyMs'] ?? 'N/A'}ms'),
        const SizedBox(height: 12),
        _kpiCard(context, 'Requests', '${m['totalRequests'] ?? 0}',
            'Daily: ${m['dailyRequests'] ?? 0} • Monthly: ${m['monthlyRequests'] ?? 0} • Failed: ${m['failedRequests'] ?? 0}'),
        const SizedBox(height: 12),
        _kpiCard(context, 'Cloud AI Consent', '${m['consentedUsers'] ?? 0} granted',
            '${m['nonConsentedUsers'] ?? 0} not consented'),
      ],
    );
  }

  Widget _buildDocuments(BuildContext context) {
    final ops = _docAnalytics?['operationsByTool'] as List<dynamic>? ?? [];
    if (ops.isEmpty) return const Center(child: Text('No document operations logged yet'));
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: ops.length,
      itemBuilder: (ctx, i) {
        final o = ops[i];
        return Card(
          color: AppColors.surfaceCardColor(context),
          child: ListTile(
            title: Text(o['tool'].toString(), style: TextStyle(color: AppColors.textColor(context))),
            subtitle: Text('Success: ${o['success']} • Failed: ${o['failed']} • Avg: ${o['avgDurationMs'] ?? 'N/A'}ms',
                style: TextStyle(color: AppColors.textSecondaryColor(context))),
          ),
        );
      },
    );
  }

  Widget _buildStorage(BuildContext context) {
    final t = _storageData?['totals'] as Map<String, dynamic>? ?? {};
    final svc = _storageData?['service'] as Map<String, dynamic>? ?? {};
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _kpiCard(context, 'Total Storage Used', _formatBytes((t['totalDocumentBytes'] as num?)?.toInt() ?? 0),
            '${t['totalDocuments'] ?? 0} documents'),
        const SizedBox(height: 12),
        _kpiCard(context, 'Storage Driver', svc['driver']?.toString().toUpperCase() ?? 'UNKNOWN',
            'Region: ${svc['region'] ?? 'N/A'} • S3 Reachable: ${svc['reachable'] ?? 'N/A'}'),
      ],
    );
  }

  Widget _buildNotifications(BuildContext context, UserModel user) {
    final canManage = user.hasAdminPermission('NOTIFICATIONS_MANAGE');
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_notifications.isEmpty)
          const Center(child: Text('No announcements yet'))
        else
          ..._notifications.map((n) => Card(
                color: AppColors.surfaceCardColor(context),
                child: ListTile(
                  title: Text('${n['title']} (${n['status']})', style: TextStyle(color: AppColors.textColor(context))),
                  subtitle: Text(n['message']?.toString() ?? '', style: TextStyle(color: AppColors.textSecondaryColor(context))),
                  trailing: canManage && n['status'] != 'PUBLISHED'
                      ? TextButton(
                          onPressed: () async {
                            final ok = await _confirm(context, 'Publish', 'Publish announcement to all active users?');
                            if (ok) {
                              await _service.publishAnnouncement(n['id'].toString());
                              _loadActiveModule();
                            }
                          },
                          child: const Text('Publish'),
                        )
                      : null,
                ),
              )),
      ],
    );
  }

  Widget _buildSupport(BuildContext context, UserModel user) {
    if (_tickets.isEmpty) return const Center(child: Text('No support tickets found'));
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _tickets.length,
      itemBuilder: (ctx, i) {
        final t = _tickets[i];
        return Card(
          color: AppColors.surfaceCardColor(context),
          child: ListTile(
            title: Text(t['subject']?.toString() ?? '', style: TextStyle(color: AppColors.textColor(context))),
            subtitle: Text('${t['userEmail']} • ${t['status']} • ${t['priority']}',
                style: TextStyle(color: AppColors.textSecondaryColor(context))),
          ),
        );
      },
    );
  }

  Widget _buildSystemHealth(BuildContext context) {
    final services = _healthData?['services'] as List<dynamic>? ?? [];
    if (services.isEmpty) return const Center(child: Text('Health telemetry unavailable'));
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: services.length,
      itemBuilder: (ctx, i) {
        final svc = services[i];
        return Card(
          color: AppColors.surfaceCardColor(context),
          child: ListTile(
            title: Text(svc['name']?.toString() ?? '', style: TextStyle(color: AppColors.textColor(context))),
            subtitle: Text(svc['details']?.toString() ?? '', style: TextStyle(color: AppColors.textSecondaryColor(context))),
            trailing: Text(svc['status']?.toString() ?? 'UNKNOWN',
                style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.primaryColor(context))),
          ),
        );
      },
    );
  }

  Widget _buildAuditLogs(BuildContext context) {
    if (_auditLogs.isEmpty) return const Center(child: Text('No audit logs recorded'));
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _auditLogs.length,
      itemBuilder: (ctx, i) {
        final l = _auditLogs[i];
        return Card(
          color: AppColors.surfaceCardColor(context),
          child: ListTile(
            title: Text(l.action, style: TextStyle(color: AppColors.textColor(context), fontSize: 13)),
            subtitle: Text('${l.actorEmail} (${l.actorRole})', style: TextStyle(color: AppColors.textSecondaryColor(context), fontSize: 12)),
            trailing: Text(l.result, style: TextStyle(color: AppColors.primaryColor(context), fontSize: 11)),
          ),
        );
      },
    );
  }

  Widget _buildSettings(BuildContext context, UserModel user) {
    final emailCtrl = TextEditingController();
    final emailPassCtrl = TextEditingController();
    final curPassCtrl = TextEditingController();
    final newPassCtrl = TextEditingController();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _kpiCard(context, 'Administrator Profile', user.email, 'Role: ${user.role}'),
        const SizedBox(height: 16),
        Text('Change Login Email', style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.textColor(context))),
        const SizedBox(height: 8),
        TextField(controller: emailCtrl, decoration: const InputDecoration(hintText: 'New email')),
        const SizedBox(height: 8),
        TextField(controller: emailPassCtrl, obscureText: true, decoration: const InputDecoration(hintText: 'Current password')),
        const SizedBox(height: 8),
        ElevatedButton(
          onPressed: () async {
            final messenger = ScaffoldMessenger.of(context);
            await _service.updateOwnEmail(emailCtrl.text.trim(), emailPassCtrl.text);
            if (mounted) {
              messenger.showSnackBar(const SnackBar(content: Text('Email updated')));
            }
          },
          child: const Text('Update Email'),
        ),
        const SizedBox(height: 20),
        Text('Change Password', style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.textColor(context))),
        const SizedBox(height: 8),
        TextField(controller: curPassCtrl, obscureText: true, decoration: const InputDecoration(hintText: 'Current password')),
        const SizedBox(height: 8),
        TextField(controller: newPassCtrl, obscureText: true, decoration: const InputDecoration(hintText: 'New password (min 8 chars)')),
        const SizedBox(height: 8),
        ElevatedButton(
          onPressed: () async {
            final messenger = ScaffoldMessenger.of(context);
            await _service.updateOwnPassword(curPassCtrl.text, newPassCtrl.text);
            if (mounted) {
              messenger.showSnackBar(const SnackBar(content: Text('Password updated')));
            }
          },
          child: const Text('Update Password'),
        ),
      ],
    );
  }

  Future<bool> _confirm(BuildContext context, String title, String message) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Confirm')),
        ],
      ),
    );
    return result == true;
  }
}
