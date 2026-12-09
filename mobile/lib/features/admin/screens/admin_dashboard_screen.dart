import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/theme_provider.dart';
import '../../auth/models/user_model.dart';
import '../../auth/providers/auth_provider.dart';
import '../services/admin_api_service.dart';
import '../widgets/admin_dashboard_cards.dart';

class _AdminModule {
  final String id;
  final String title;
  final IconData icon;
  final String permission;
  const _AdminModule(this.id, this.title, this.icon, this.permission);
}

const List<_AdminModule> _allAdminModules = [
  _AdminModule(
    'overview',
    'Overview',
    Icons.dashboard_rounded,
    'DASHBOARD_VIEW',
  ),
  _AdminModule('users', 'User Management', Icons.people_rounded, 'USERS_VIEW'),
  _AdminModule(
    'subscriptions',
    'Subscriptions',
    Icons.repeat_rounded,
    'SUBSCRIPTIONS_VIEW',
  ),
  _AdminModule('payments', 'Payments', Icons.payments_rounded, 'PAYMENTS_VIEW'),
  _AdminModule('ai', 'AI Usage', Icons.smart_toy_rounded, 'AI_VIEW'),
  _AdminModule(
    'documents',
    'Document Analytics',
    Icons.analytics_rounded,
    'DOCUMENTS_VIEW',
  ),
  _AdminModule('storage', 'Storage', Icons.cloud_done_rounded, 'STORAGE_VIEW'),
  _AdminModule(
    'notifications',
    'Notifications',
    Icons.campaign_rounded,
    'NOTIFICATIONS_VIEW',
  ),
  _AdminModule(
    'support',
    'Support Tickets',
    Icons.support_agent_rounded,
    'SUPPORT_VIEW',
  ),
  _AdminModule(
    'health',
    'System Health',
    Icons.monitor_heart_rounded,
    'SYSTEM_HEALTH_VIEW',
  ),
  _AdminModule(
    'roles',
    'Roles & Permissions',
    Icons.admin_panel_settings_rounded,
    'ROLES_VIEW',
  ),
  _AdminModule('audit', 'Audit Logs', Icons.policy_rounded, 'AUDIT_LOGS_VIEW'),
  _AdminModule(
    'login_history',
    'Login History',
    Icons.history_rounded,
    'AUDIT_LOGS_VIEW',
  ),
  _AdminModule(
    'settings',
    'Admin Settings',
    Icons.settings_rounded,
    'SETTINGS_SELF_MANAGE',
  ),
];

class AdminDashboardScreen extends StatefulWidget {
  final bool enableAutoRefresh;
  final AdminDashboardStats? initialOverview;
  final AdminApiService? apiService;

  const AdminDashboardScreen({
    super.key,
    this.enableAutoRefresh = true,
    this.initialOverview,
    this.apiService,
  });

  static Future<void> show(BuildContext context) {
    return Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const AdminDashboardScreen()));
  }

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  late final AdminApiService _service = widget.apiService ?? AdminApiService();
  String _activeModule = 'overview';
  Timer? _refreshTimer;

  bool _loading = false;
  String? _error;

  AdminDashboardStats? _overview;
  Map<String, dynamic>? _presence;
  List<AdminUserItem> _users = [];
  Map<String, dynamic>? _subscriptions;
  Map<String, dynamic>? _payments;
  Map<String, dynamic>? _aiData;
  Map<String, dynamic>? _docAnalytics;
  Map<String, dynamic>? _storageData;
  List<Map<String, dynamic>> _notifications = [];
  List<Map<String, dynamic>> _tickets = [];
  Map<String, dynamic>? _healthData;
  Map<String, dynamic>? _rolesData;
  List<AdminUserItem> _adminUsers = [];
  List<AdminAuditLogItem> _auditLogs = [];
  List<AdminLoginHistoryItem> _loginHistory = [];

  final TextEditingController _userSearchController = TextEditingController();
  final TextEditingController _settingsEmailCtrl = TextEditingController();
  final TextEditingController _settingsEmailPassCtrl = TextEditingController();
  final TextEditingController _settingsCurPassCtrl = TextEditingController();
  final TextEditingController _settingsNewPassCtrl = TextEditingController();

  String _analyticsSubTab = 'documents';
  bool _loginHistoryOnly = false;
  bool _isFetching = false;

  @override
  void initState() {
    super.initState();
    _overview = widget.initialOverview;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final user = context.read<AuthProvider>().currentUser;
      if (user != null && user.isAdmin && widget.initialOverview == null) {
        _loadActiveModule();
        if (widget.enableAutoRefresh) {
          _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
            if (mounted &&
                (_activeModule == 'overview' || _activeModule == 'health')) {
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
    _settingsEmailCtrl.dispose();
    _settingsEmailPassCtrl.dispose();
    _settingsCurPassCtrl.dispose();
    _settingsNewPassCtrl.dispose();
    super.dispose();
  }

  void _selectModule(String moduleId, {String? analyticsTab}) {
    if (!mounted) return;
    setState(() {
      _activeModule = moduleId;
      if (moduleId == 'login_history') {
        _loginHistoryOnly = true;
      } else if (moduleId == 'audit') {
        _loginHistoryOnly = false;
      }
      if (analyticsTab != null) {
        _analyticsSubTab = analyticsTab;
      }
    });
    _loadActiveModule();
  }

  String _resolveEffectiveModule(UserModel? user) {
    if (_activeModule == 'analytics') {
      if (user == null) return _analyticsSubTab;
      final allowedTabs = <String>[
        if (user.hasAdminPermission('DOCUMENTS_VIEW')) 'documents',
        if (user.hasAdminPermission('AI_VIEW')) 'ai',
        if (user.hasAdminPermission('STORAGE_VIEW')) 'storage',
        if (user.hasAdminPermission('SYSTEM_HEALTH_VIEW')) 'health',
      ];
      if (allowedTabs.isNotEmpty && !allowedTabs.contains(_analyticsSubTab)) {
        _analyticsSubTab = allowedTabs.first;
      }
      return _analyticsSubTab;
    }
    return _activeModule;
  }

  Future<void> _loadActiveModule({bool silent = false}) async {
    if (silent && _isFetching) return;
    _isFetching = true;
    final user = mounted ? context.read<AuthProvider>().currentUser : null;
    final targetModule = _resolveEffectiveModule(user);

    if (!silent && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      switch (targetModule) {
        case 'overview':
          _overview = await _service.getDashboardStats();
          if (user != null && user.hasAdminPermission('USERS_VIEW')) {
            try {
              _presence = await _service.getPresence();
            } catch (_) {}
          }
          break;
        case 'users':
          _users = await _service.listUsers(search: _userSearchController.text);
          try {
            _presence = await _service.getPresence();
          } catch (_) {}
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
        case 'roles':
          final results = await Future.wait([
            _service.getRolesMatrix(),
            _service.listUsers(limit: 50),
          ]);
          _rolesData = results[0] as Map<String, dynamic>;
          _adminUsers = (results[1] as List<AdminUserItem>)
              .where((u) => u.role.toUpperCase() != 'USER')
              .toList();
          break;
        case 'audit':
        case 'login_history':
          if (targetModule == 'login_history' || _loginHistoryOnly) {
            _loginHistory = await _service.getLoginHistory();
          } else {
            _auditLogs = await _service.getAuditLogs();
          }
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
    } finally {
      _isFetching = false;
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
                Icon(
                  Icons.lock_outline_rounded,
                  size: 56,
                  color: AppColors.error,
                ),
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
                  style: TextStyle(
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
                const SizedBox(height: 20),
                ElevatedButton(
                  onPressed: () =>
                      Navigator.of(context).pushReplacementNamed('/dashboard'),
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
    final hasAnalyticsAccess =
        user.hasAdminPermission('DOCUMENTS_VIEW') ||
        user.hasAdminPermission('AI_VIEW') ||
        user.hasAdminPermission('STORAGE_VIEW') ||
        user.hasAdminPermission('SYSTEM_HEALTH_VIEW');

    final isAnalyticsActive = _activeModule == 'analytics';
    final currentModule = permittedModules.any((m) => m.id == _activeModule)
        ? permittedModules.firstWhere((m) => m.id == _activeModule)
        : (permittedModules.isNotEmpty
              ? permittedModules.first
              : _allAdminModules.first);
    final effectiveModuleId = (isAnalyticsActive && hasAnalyticsAccess)
        ? 'analytics'
        : currentModule.id;
    final currentTitle = effectiveModuleId == 'analytics'
        ? 'Analytics'
        : currentModule.title;

    final bottomNavItems = <_AdminModule>[
      if (user.hasAdminPermission('DASHBOARD_VIEW'))
        const _AdminModule(
          'overview',
          'Overview',
          Icons.dashboard_rounded,
          'DASHBOARD_VIEW',
        ),
      if (user.hasAdminPermission('USERS_VIEW'))
        const _AdminModule(
          'users',
          'Users',
          Icons.people_rounded,
          'USERS_VIEW',
        ),
      if (hasAnalyticsAccess)
        const _AdminModule(
          'analytics',
          'Analytics',
          Icons.analytics_rounded,
          'DOCUMENTS_VIEW',
        ),
      if (user.hasAdminPermission('AUDIT_LOGS_VIEW'))
        const _AdminModule(
          'audit',
          'Logs',
          Icons.policy_rounded,
          'AUDIT_LOGS_VIEW',
        ),
      if (user.hasAdminPermission('SETTINGS_SELF_MANAGE'))
        const _AdminModule(
          'settings',
          'Settings',
          Icons.settings_rounded,
          'SETTINGS_SELF_MANAGE',
        ),
    ];

    String navTargetId = effectiveModuleId;
    if (navTargetId == 'documents' ||
        navTargetId == 'ai' ||
        navTargetId == 'storage' ||
        navTargetId == 'health') {
      navTargetId = 'analytics';
    } else if (navTargetId == 'login_history') {
      navTargetId = 'audit';
    }
    final navIdx = bottomNavItems.indexWhere((m) => m.id == navTargetId);
    final selectedNavIndex = navIdx >= 0 ? navIdx : 0;

    final themeProvider = context.watch<ThemeProvider>();
    final isDark = AppColors.isDarkMode(context);

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      drawer: Drawer(
        backgroundColor: AppColors.surfaceColor(context),
        child: SafeArea(
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [AppColors.forestGreen, Color(0xFF004D2A)],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'JM Vertex Docs',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      user.email,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.white.withValues(alpha: 0.9),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      user.role,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFB9F6CA),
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
                    final selected = mod.id == effectiveModuleId;
                    return ListTile(
                      leading: Icon(
                        mod.icon,
                        color: selected
                            ? AppColors.primaryColor(context)
                            : AppColors.textSecondaryColor(context),
                      ),
                      title: Text(
                        mod.title,
                        style: TextStyle(
                          fontWeight: selected
                              ? FontWeight.bold
                              : FontWeight.normal,
                          color: selected
                              ? AppColors.primaryColor(context)
                              : AppColors.textColor(context),
                        ),
                      ),
                      selected: selected,
                      onTap: () {
                        Navigator.of(context).pop();
                        _selectModule(mod.id);
                      },
                    );
                  },
                ),
              ),
              ListTile(
                leading: Icon(Icons.logout_rounded, color: AppColors.error),
                title: Text('Logout', style: TextStyle(color: AppColors.error)),
                onTap: () => _handleLogout(auth),
              ),
            ],
          ),
        ),
      ),
      body: Builder(
        builder: (scaffoldCtx) => Column(
          children: [
            AdminDashboardHeader(
              user: user,
              moduleTitle: currentTitle,
              isDark: isDark,
              onMenuTap: () => Scaffold.of(scaffoldCtx).openDrawer(),
              onNotificationsTap: user.hasAdminPermission('NOTIFICATIONS_VIEW')
                  ? () => _selectModule('notifications')
                  : null,
              onToggleTheme: () => themeProvider.setThemeMode(
                isDark ? ThemeMode.light : ThemeMode.dark,
              ),
              onRefresh: () => _loadActiveModule(),
              onLogout: () => _handleLogout(auth),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? _buildErrorView(context)
                  : RefreshIndicator(
                      onRefresh: () => _loadActiveModule(),
                      child: _buildModuleBody(context, effectiveModuleId, user),
                    ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: bottomNavItems.length >= 2
          ? NavigationBar(
              backgroundColor: AppColors.surfaceColor(context),
              indicatorColor: AppColors.emeraldGreen.withValues(alpha: 0.16),
              selectedIndex: selectedNavIndex,
              onDestinationSelected: (idx) {
                if (idx >= 0 && idx < bottomNavItems.length) {
                  _selectModule(bottomNavItems[idx].id);
                }
              },
              destinations: bottomNavItems
                  .map(
                    (m) => NavigationDestination(
                      icon: Icon(
                        m.icon,
                        color: AppColors.textSecondaryColor(context),
                      ),
                      selectedIcon: Icon(
                        m.icon,
                        color: AppColors.primaryColor(context),
                      ),
                      label: m.title,
                    ),
                  )
                  .toList(),
            )
          : null,
    );
  }

  Future<void> _handleLogout(AuthProvider auth) async {
    final nav = Navigator.of(context);
    await auth.logout();
    if (mounted) {
      nav.pushNamedAndRemoveUntil('/login', (_) => false);
    }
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
            Text(
              _error ?? 'Request failed',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textColor(context)),
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: () => _loadActiveModule(),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModuleBody(BuildContext context, String id, UserModel user) {
    switch (id) {
      case 'overview':
        return _buildOverview(context, user);
      case 'users':
        return _buildUsers(context, user);
      case 'analytics':
        return _buildAnalyticsHub(context, user);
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
      case 'roles':
        return _buildRoles(context, user);
      case 'audit':
      case 'login_history':
        return _buildAuditLogs(context);
      case 'settings':
        return _buildSettings(context, user);
      default:
        return _buildOverview(context, user);
    }
  }

  Widget _buildAnalyticsHub(BuildContext context, UserModel user) {
    final tabs = <_AdminModule>[
      if (user.hasAdminPermission('DOCUMENTS_VIEW'))
        const _AdminModule(
          'documents',
          'Documents',
          Icons.description_rounded,
          'DOCUMENTS_VIEW',
        ),
      if (user.hasAdminPermission('AI_VIEW'))
        const _AdminModule(
          'ai',
          'AI Monitoring',
          Icons.smart_toy_rounded,
          'AI_VIEW',
        ),
      if (user.hasAdminPermission('STORAGE_VIEW'))
        const _AdminModule(
          'storage',
          'Storage',
          Icons.cloud_done_rounded,
          'STORAGE_VIEW',
        ),
      if (user.hasAdminPermission('SYSTEM_HEALTH_VIEW'))
        const _AdminModule(
          'health',
          'System Health',
          Icons.monitor_heart_rounded,
          'SYSTEM_HEALTH_VIEW',
        ),
    ];
    if (tabs.isEmpty) {
      return const Center(child: Text('No analytics modules available'));
    }
    final activeTab = tabs.any((t) => t.id == _analyticsSubTab)
        ? _analyticsSubTab
        : tabs.first.id;

    Widget content;
    switch (activeTab) {
      case 'ai':
        content = _buildAiUsage(context);
        break;
      case 'storage':
        content = _buildStorage(context);
        break;
      case 'health':
        content = _buildSystemHealth(context);
        break;
      case 'documents':
      default:
        content = _buildDocuments(context);
        break;
    }

    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: tabs.map((t) {
              final selected = t.id == activeTab;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(t.title),
                  selected: selected,
                  selectedColor: AppColors.emeraldGreen.withValues(alpha: 0.18),
                  onSelected: (_) {
                    if (!selected) {
                      _selectModule('analytics', analyticsTab: t.id);
                    }
                  },
                ),
              );
            }).toList(),
          ),
        ),
        Expanded(child: content),
      ],
    );
  }

  Widget _kpiCard(
    BuildContext context,
    String label,
    String value,
    String sub,
  ) {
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
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondaryColor(context),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            sub,
            style: TextStyle(
              fontSize: 11,
              color: AppColors.textSecondaryColor(context),
            ),
          ),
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

  Widget _buildOverview(BuildContext context, UserModel user) {
    final s = _overview;
    if (s == null) return const Center(child: Text('Data unavailable'));
    final inr = (s.verifiedRevenuePaise / 100).toStringAsFixed(2);
    final canUsers = user.hasAdminPermission('USERS_VIEW');
    final canDocs = user.hasAdminPermission('DOCUMENTS_VIEW');
    final canAnalytics =
        canDocs ||
        user.hasAdminPermission('AI_VIEW') ||
        user.hasAdminPermission('STORAGE_VIEW') ||
        user.hasAdminPermission('SYSTEM_HEALTH_VIEW');
    final canSettings = user.hasAdminPermission('SETTINGS_SELF_MANAGE');
    final canAudit = user.hasAdminPermission('AUDIT_LOGS_VIEW');

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        AdminWelcomeCard(user: user),
        const SizedBox(height: 16),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 1.42,
          children: [
            AdminStatCard(
              label: 'Total Users',
              value: '${s.totalUsers}',
              subtitle:
                  '${s.activeUsers} active • ${s.suspendedUsers} suspended',
              icon: Icons.people_rounded,
              accentColor: AppColors.emeraldGreen,
              onTap: canUsers ? () => _selectModule('users') : null,
            ),
            AdminStatCard(
              label: 'Verified Revenue',
              value: '₹$inr',
              subtitle:
                  '${s.successfulPayments} captured • ${s.failedPayments} failed',
              icon: Icons.currency_rupee_rounded,
              accentColor: AppColors.forestGreen,
              onTap: user.hasAdminPermission('PAYMENTS_VIEW')
                  ? () => _selectModule('payments')
                  : null,
            ),
            AdminStatCard(
              label: 'Subscriptions',
              value: '${s.premiumUsers} Pro',
              subtitle: '${s.freeUsers} Free • ${s.newRegistrations} new',
              icon: Icons.workspace_premium_rounded,
              accentColor: AppColors.emeraldGreen,
              onTap: user.hasAdminPermission('SUBSCRIPTIONS_VIEW')
                  ? () => _selectModule('subscriptions')
                  : null,
            ),
            AdminStatCard(
              label: 'Storage Used',
              value: _formatBytes(s.totalStorageBytes),
              subtitle:
                  '${s.totalDocuments} docs • ${s.completedDocumentOps} ops',
              icon: Icons.cloud_done_rounded,
              accentColor: const Color(0xFF0284C7),
              onTap: user.hasAdminPermission('STORAGE_VIEW')
                  ? () => _selectModule('storage')
                  : null,
            ),
          ],
        ),
        if (_presence != null && canUsers) ...[
          const SizedBox(height: 16),
          _buildPresenceSummaryCard(context, _presence!),
        ],
        const SizedBox(height: 18),
        Text(
          'Quick Actions',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: AppColors.textColor(context),
          ),
        ),
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: 2.35,
          children: [
            AdminQuickActionCard(
              title: 'Manage Users',
              subtitle: 'Accounts & roles',
              icon: Icons.manage_accounts_rounded,
              onTap: canUsers ? () => _selectModule('users') : null,
            ),
            AdminQuickActionCard(
              title: 'View Documents',
              subtitle: 'Document activity',
              icon: Icons.description_rounded,
              onTap: canDocs ? () => _selectModule('documents') : null,
            ),
            AdminQuickActionCard(
              title: 'View Analytics',
              subtitle: 'AI, storage & health',
              icon: Icons.analytics_rounded,
              onTap: canAnalytics ? () => _selectModule('analytics') : null,
            ),
            AdminQuickActionCard(
              title: 'Settings',
              subtitle: 'Email & security',
              icon: Icons.settings_rounded,
              onTap: canSettings ? () => _selectModule('settings') : null,
            ),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Recent Admin Activity',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: AppColors.textColor(context),
              ),
            ),
            if (canAudit)
              TextButton(
                onPressed: () => _selectModule('audit'),
                child: Text(
                  'View All',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryColor(context),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (s.recentActivity.isEmpty)
          Card(
            elevation: 0,
            color: AppColors.surfaceCardColor(context),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: AppColors.borderColor(context)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'No recent activity recorded.',
                style: TextStyle(color: AppColors.textSecondaryColor(context)),
              ),
            ),
          )
        else
          ...s.recentActivity.map((a) {
            final ts = DateTime.tryParse(a['createdAt']?.toString() ?? '');
            return AdminActivityTile(
              action: a['action']?.toString() ?? '',
              actorEmail: a['actorEmail']?.toString() ?? '',
              actorRole: a['actorRole']?.toString(),
              result: a['result']?.toString() ?? 'SUCCESS',
              timestamp: ts,
            );
          }),
        if (_presence != null && canUsers) ...[
          const SizedBox(height: 18),
          _buildRecentAuthEventsSection(context, _presence!),
        ],
      ],
    );
  }

  Widget _buildPresenceSummaryCard(
    BuildContext context,
    Map<String, dynamic> presence,
  ) {
    final onlineCount = presence['onlineCount'] ?? 0;
    final offlineCount = presence['offlineCount'] ?? 0;
    final activeSessions = presence['activeSessionsCount'] ?? 0;
    final onlineUsers =
        (presence['onlineUsers'] as List<dynamic>? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();

    return Card(
      elevation: 0,
      color: AppColors.surfaceCardColor(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: AppColors.borderColor(context)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.sensors_rounded,
                  size: 18,
                  color: AppColors.emeraldGreen,
                ),
                const SizedBox(width: 8),
                Text(
                  'Live Presence & Sessions',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textColor(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _presencePill(
                  context,
                  'Online: $onlineCount',
                  AppColors.emeraldGreen,
                ),
                _presencePill(
                  context,
                  'Offline: $offlineCount',
                  AppColors.textSecondaryColor(context),
                ),
                _presencePill(
                  context,
                  'Active Sessions: $activeSessions',
                  const Color(0xFF0284C7),
                ),
              ],
            ),
            if (onlineUsers.isNotEmpty) ...[
              const SizedBox(height: 10),
              ...onlineUsers.take(5).map((u) {
                final name = (u['fullName'] ?? u['email'] ?? '').toString();
                final email = (u['email'] ?? '').toString();
                final sessions = u['activeSessionCount'] ?? 0;
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          color: AppColors.emeraldGreen,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '$name ($email)',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textColor(context),
                          ),
                        ),
                      ),
                      Text(
                        '${u['role'] ?? 'USER'} • $sessions sess',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondaryColor(context),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ],
        ),
      ),
    );
  }

  Widget _presencePill(BuildContext context, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Widget _buildRecentAuthEventsSection(
    BuildContext context,
    Map<String, dynamic> presence,
  ) {
    final events =
        (presence['recentAuthEvents'] as List<dynamic>? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Recent Login / Logout Events',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: AppColors.textColor(context),
          ),
        ),
        const SizedBox(height: 8),
        if (events.isEmpty)
          Card(
            elevation: 0,
            color: AppColors.surfaceCardColor(context),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: AppColors.borderColor(context)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                'No recent login or logout events.',
                style: TextStyle(color: AppColors.textSecondaryColor(context)),
              ),
            ),
          )
        else
          ...events.take(8).map((ev) {
            final eventType = (ev['eventType'] ?? 'LOGIN').toString();
            final email = (ev['email'] ?? '').toString();
            final role = (ev['role'] ?? '').toString();
            final createdAt = (ev['createdAt'] ?? '').toString();
            final color = eventType == 'LOGOUT'
                ? const Color(0xFF0284C7)
                : eventType == 'LOGIN_FAILED'
                    ? AppColors.error
                    : AppColors.emeraldGreen;
            return Card(
              elevation: 0,
              color: AppColors.surfaceCardColor(context),
              margin: const EdgeInsets.only(bottom: 6),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: AppColors.borderColor(context)),
              ),
              child: ListTile(
                dense: true,
                leading: _presencePill(context, eventType, color),
                title: Text(
                  email,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textColor(context),
                  ),
                ),
                subtitle: Text(
                  '$role • $createdAt',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildUsers(BuildContext context, UserModel currentUser) {
    final canManage = currentUser.hasAdminPermission('USERS_MANAGE');
    final canRole = currentUser.hasAdminPermission('ROLES_MANAGE');
    final onlineIds = <String>{
      for (final item in (_presence?['onlineUsers'] as List<dynamic>? ?? []))
        if (item is Map && item['id'] != null) item['id'].toString(),
    };
    return Column(
      children: [
        if (_presence != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _presencePill(
                  context,
                  'Online: ${_presence!['onlineCount'] ?? 0}',
                  AppColors.emeraldGreen,
                ),
                _presencePill(
                  context,
                  'Offline: ${_presence!['offlineCount'] ?? 0}',
                  AppColors.textSecondaryColor(context),
                ),
                _presencePill(
                  context,
                  'Active Sessions: ${_presence!['activeSessionsCount'] ?? 0}',
                  const Color(0xFF0284C7),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _userSearchController,
                  decoration: const InputDecoration(
                    hintText: 'Search name, email, or ID...',
                  ),
                  onSubmitted: (_) => _loadActiveModule(),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: () => _loadActiveModule(),
                child: const Text('Search'),
              ),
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
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: ListTile(
                        title: Text(
                          u.fullName ?? u.email,
                          style: TextStyle(color: AppColors.textColor(context)),
                        ),
                        subtitle: Text(
                          '${u.email} • ${u.role} • ${u.isActive ? "ACTIVE" : "SUSPENDED"}${_presence != null ? (onlineIds.contains(u.id) ? " • ONLINE" : " • OFFLINE") : ""}',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondaryColor(context),
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (canManage)
                              IconButton(
                                icon: Icon(
                                  u.isActive
                                      ? Icons.block_rounded
                                      : Icons.check_circle_rounded,
                                  color: u.isActive
                                      ? AppColors.error
                                      : AppColors.primaryColor(context),
                                ),
                                onPressed: () async {
                                  final ok = await _confirm(
                                    context,
                                    u.isActive
                                        ? 'Suspend User'
                                        : 'Reactivate User',
                                    '${u.isActive ? "Suspend" : "Reactivate"} ${u.email}?',
                                  );
                                  if (ok) {
                                    await _service.updateUserStatus(
                                      u.id,
                                      !u.isActive,
                                    );
                                    _loadActiveModule();
                                  }
                                },
                              ),
                            if (canRole)
                              PopupMenuButton<String>(
                                onSelected: (role) async {
                                  final ok = await _confirm(
                                    context,
                                    'Change Role',
                                    'Assign $role to ${u.email}?',
                                  );
                                  if (ok) {
                                    await _service.updateUserRole(u.id, role);
                                    _loadActiveModule();
                                  }
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'USER',
                                    child: Text('USER'),
                                  ),
                                  PopupMenuItem(
                                    value: 'SUPPORT_ADMIN',
                                    child: Text('SUPPORT_ADMIN'),
                                  ),
                                  PopupMenuItem(
                                    value: 'FINANCE_ADMIN',
                                    child: Text('FINANCE_ADMIN'),
                                  ),
                                  PopupMenuItem(
                                    value: 'OPERATIONS_ADMIN',
                                    child: Text('OPERATIONS_ADMIN'),
                                  ),
                                  PopupMenuItem(
                                    value: 'SUPER_ADMIN',
                                    child: Text('SUPER_ADMIN'),
                                  ),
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
        _kpiCard(
          context,
          'Active / Free',
          '${s['activeCount'] ?? 0} / ${s['freeCount'] ?? 0}',
          'Expired: ${s['expiredCount'] ?? 0} • Cancelled: ${s['cancelledCount'] ?? 0}',
        ),
        const SizedBox(height: 16),
        ...txs.map(
          (t) => Card(
            color: AppColors.surfaceCardColor(context),
            child: ListTile(
              title: Text(
                '${t['planName']} (${t['status']})',
                style: TextStyle(color: AppColors.textColor(context)),
              ),
              subtitle: Text(
                '₹${((t['amount'] as num? ?? 0) / 100).toStringAsFixed(2)}',
                style: TextStyle(color: AppColors.textSecondaryColor(context)),
              ),
            ),
          ),
        ),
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
          const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('No Razorpay transactions found'),
            ),
          )
        else
          ...items.map(
            (p) => Card(
              color: AppColors.surfaceCardColor(context),
              child: ListTile(
                title: Text(
                  '${p['orderId']} (${p['status']})',
                  style: TextStyle(
                    color: AppColors.textColor(context),
                    fontSize: 13,
                  ),
                ),
                subtitle: Text(
                  '₹${((p['amount'] as num? ?? 0) / 100).toStringAsFixed(2)}',
                  style: TextStyle(
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
                trailing:
                    canRefund &&
                        p['status'] == 'CAPTURED' &&
                        p['paymentId'] != null
                    ? TextButton(
                        onPressed: () async {
                          final ok = await _confirm(
                            context,
                            'Confirm Refund',
                            'Refund ${p['orderId']} via Razorpay?',
                          );
                          if (ok) {
                            await _service.refundPayment(
                              p['id'].toString(),
                              'Admin refund',
                            );
                            _loadActiveModule();
                          }
                        },
                        child: const Text(
                          'Refund',
                          style: TextStyle(color: Colors.redAccent),
                        ),
                      )
                    : null,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildAiUsage(BuildContext context) {
    final ol = _aiData?['ollama'] as Map<String, dynamic>? ?? {};
    final m = _aiData?['metrics'] as Map<String, dynamic>? ?? {};
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _kpiCard(
          context,
          'Ollama / Qwen',
          ol['isOnline'] == true ? 'ONLINE' : 'OFFLINE',
          'Model: ${_aiData?['configuredModel'] ?? 'N/A'} • Latency: ${ol['latencyMs'] ?? 'N/A'}ms',
        ),
        const SizedBox(height: 12),
        _kpiCard(
          context,
          'Requests',
          '${m['totalRequests'] ?? 0}',
          'Daily: ${m['dailyRequests'] ?? 0} • Monthly: ${m['monthlyRequests'] ?? 0} • Failed: ${m['failedRequests'] ?? 0}',
        ),
        const SizedBox(height: 12),
        _kpiCard(
          context,
          'Cloud AI Consent',
          '${m['consentedUsers'] ?? 0} granted',
          '${m['nonConsentedUsers'] ?? 0} not consented',
        ),
      ],
    );
  }

  Widget _buildDocuments(BuildContext context) {
    final ops = _docAnalytics?['operationsByTool'] as List<dynamic>? ?? [];
    if (ops.isEmpty)
      return const Center(child: Text('No document operations logged yet'));
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: ops.length,
      itemBuilder: (ctx, i) {
        final o = ops[i];
        return Card(
          color: AppColors.surfaceCardColor(context),
          child: ListTile(
            title: Text(
              o['tool'].toString(),
              style: TextStyle(color: AppColors.textColor(context)),
            ),
            subtitle: Text(
              'Success: ${o['success']} • Failed: ${o['failed']} • Avg: ${o['avgDurationMs'] ?? 'N/A'}ms',
              style: TextStyle(color: AppColors.textSecondaryColor(context)),
            ),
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
        _kpiCard(
          context,
          'Total Storage Used',
          _formatBytes((t['totalDocumentBytes'] as num?)?.toInt() ?? 0),
          '${t['totalDocuments'] ?? 0} documents',
        ),
        const SizedBox(height: 12),
        _kpiCard(
          context,
          'Storage Driver',
          svc['driver']?.toString().toUpperCase() ?? 'UNKNOWN',
          'Region: ${svc['region'] ?? 'N/A'} • S3 Reachable: ${svc['reachable'] ?? 'N/A'}',
        ),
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
          ..._notifications.map(
            (n) => Card(
              color: AppColors.surfaceCardColor(context),
              child: ListTile(
                title: Text(
                  '${n['title']} (${n['status']})',
                  style: TextStyle(color: AppColors.textColor(context)),
                ),
                subtitle: Text(
                  n['message']?.toString() ?? '',
                  style: TextStyle(
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
                trailing: canManage && n['status'] != 'PUBLISHED'
                    ? TextButton(
                        onPressed: () async {
                          final ok = await _confirm(
                            context,
                            'Publish',
                            'Publish announcement to all active users?',
                          );
                          if (ok) {
                            await _service.publishAnnouncement(
                              n['id'].toString(),
                            );
                            _loadActiveModule();
                          }
                        },
                        child: const Text('Publish'),
                      )
                    : null,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSupport(BuildContext context, UserModel user) {
    if (_tickets.isEmpty)
      return const Center(child: Text('No support tickets found'));
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _tickets.length,
      itemBuilder: (ctx, i) {
        final t = _tickets[i];
        return Card(
          color: AppColors.surfaceCardColor(context),
          child: ListTile(
            title: Text(
              t['subject']?.toString() ?? '',
              style: TextStyle(color: AppColors.textColor(context)),
            ),
            subtitle: Text(
              '${t['userEmail']} • ${t['status']} • ${t['priority']}',
              style: TextStyle(color: AppColors.textSecondaryColor(context)),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSystemHealth(BuildContext context) {
    final services = _healthData?['services'] as List<dynamic>? ?? [];
    if (services.isEmpty)
      return const Center(child: Text('Health telemetry unavailable'));
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: services.length,
      itemBuilder: (ctx, i) {
        final svc = services[i];
        return Card(
          color: AppColors.surfaceCardColor(context),
          child: ListTile(
            title: Text(
              svc['name']?.toString() ?? '',
              style: TextStyle(color: AppColors.textColor(context)),
            ),
            subtitle: Text(
              svc['details']?.toString() ?? '',
              style: TextStyle(color: AppColors.textSecondaryColor(context)),
            ),
            trailing: Text(
              svc['status']?.toString() ?? 'UNKNOWN',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: AppColors.primaryColor(context),
              ),
            ),
          ),
        );
      },
    );
  }

  List<String> _baselinePermissionsForRole(String role) {
    final rolesList = _rolesData?['roles'] as List<dynamic>? ?? [];
    for (final entry in rolesList) {
      if (entry is Map &&
          entry['role']?.toString().toUpperCase() == role.toUpperCase()) {
        return (entry['permissions'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList();
      }
    }
    switch (role.toUpperCase()) {
      case 'OPERATIONS_ADMIN':
        return const [
          'DASHBOARD_VIEW',
          'USERS_VIEW',
          'USERS_MANAGE',
          'AI_VIEW',
          'AI_MANAGE',
          'DOCUMENTS_VIEW',
          'STORAGE_VIEW',
          'NOTIFICATIONS_VIEW',
          'NOTIFICATIONS_MANAGE',
          'SYSTEM_HEALTH_VIEW',
          'AUDIT_LOGS_VIEW',
          'SETTINGS_SELF_MANAGE',
        ];
      case 'FINANCE_ADMIN':
        return const [
          'DASHBOARD_VIEW',
          'SUBSCRIPTIONS_VIEW',
          'SUBSCRIPTIONS_MANAGE',
          'PAYMENTS_VIEW',
          'PAYMENTS_REFUND',
          'AUDIT_LOGS_VIEW',
          'SETTINGS_SELF_MANAGE',
        ];
      case 'SUPPORT_ADMIN':
        return const [
          'DASHBOARD_VIEW',
          'USERS_VIEW',
          'SUPPORT_VIEW',
          'SUPPORT_MANAGE',
          'NOTIFICATIONS_VIEW',
          'SYSTEM_HEALTH_VIEW',
          'SETTINGS_SELF_MANAGE',
        ];
      default:
        return const [];
    }
  }

  Widget _buildRoles(BuildContext context, UserModel user) {
    final rolesList = _rolesData?['roles'] as List<dynamic>? ?? [];
    final canManageRoles =
        user.isSuperAdmin && user.hasAdminPermission('ROLES_MANAGE');

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (canManageRoles)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: ElevatedButton.icon(
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('Create Administrator'),
              onPressed: () => _showCreateAdminDialog(context),
            ),
          ),
        Text(
          'Administrators',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.bold,
            color: AppColors.textColor(context),
          ),
        ),
        const SizedBox(height: 8),
        if (_adminUsers.isEmpty)
          Card(
            color: AppColors.surfaceCardColor(context),
            child: const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No administrator accounts loaded.'),
            ),
          )
        else
          ..._adminUsers.map((admin) {
            final isSuper =
                admin.role.toUpperCase() == 'SUPER_ADMIN' ||
                admin.role.toUpperCase() == 'MAIN_ADMIN';
            return Card(
              color: AppColors.surfaceCardColor(context),
              child: ListTile(
                title: Text(
                  admin.fullName?.isNotEmpty == true
                      ? admin.fullName!
                      : admin.email,
                  style: TextStyle(
                    color: AppColors.textColor(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  '${admin.email} • ${admin.role}${admin.useCustomPermissions ? " (Restricted)" : ""}',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
                trailing: (canManageRoles && !isSuper)
                    ? TextButton(
                        onPressed: () =>
                            _showEditPermissionsDialog(context, admin),
                        child: const Text('Permissions'),
                      )
                    : null,
              ),
            );
          }),
        const SizedBox(height: 16),
        Text(
          'Role Permission Matrix',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.bold,
            color: AppColors.textColor(context),
          ),
        ),
        const SizedBox(height: 8),
        if (rolesList.isEmpty)
          Card(
            color: AppColors.surfaceCardColor(context),
            child: const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No role matrix data available.'),
            ),
          )
        else
          ...rolesList.map((r) {
            final roleMap = r as Map<String, dynamic>;
            final perms = (roleMap['permissions'] as List<dynamic>? ?? [])
                .map((e) => e.toString())
                .toList();
            return Card(
              color: AppColors.surfaceCardColor(context),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${roleMap['label'] ?? roleMap['role']} (${roleMap['role']})',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: AppColors.primaryColor(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      roleMap['description']?.toString() ?? '',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: perms
                          .map(
                            (p) => Chip(
                              label: Text(
                                p,
                                style: const TextStyle(fontSize: 10),
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Future<void> _showCreateAdminDialog(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    String selectedRole = 'OPERATIONS_ADMIN';
    var selectedPerms = Set<String>.from(
      _baselinePermissionsForRole(selectedRole),
    );
    bool submitting = false;
    String? formError;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final roleBaseline = _baselinePermissionsForRole(selectedRole);
          return AlertDialog(
            title: const Text('Create Administrator'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Full Name'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email Address',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: passwordCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Initial Password (min 8 chars)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: selectedRole,
                    decoration: const InputDecoration(labelText: 'Admin Role'),
                    items: const [
                      DropdownMenuItem(
                        value: 'OPERATIONS_ADMIN',
                        child: Text('OPERATIONS_ADMIN'),
                      ),
                      DropdownMenuItem(
                        value: 'FINANCE_ADMIN',
                        child: Text('FINANCE_ADMIN'),
                      ),
                      DropdownMenuItem(
                        value: 'SUPPORT_ADMIN',
                        child: Text('SUPPORT_ADMIN'),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        setDialogState(() {
                          selectedRole = val;
                          selectedPerms = Set<String>.from(
                            _baselinePermissionsForRole(val),
                          );
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Restricted Permissions (within role baseline)',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  ...roleBaseline.map(
                    (perm) => CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(perm, style: const TextStyle(fontSize: 12)),
                      value: selectedPerms.contains(perm),
                      onChanged: (checked) {
                        setDialogState(() {
                          if (checked == true) {
                            selectedPerms.add(perm);
                          } else {
                            selectedPerms.remove(perm);
                          }
                        });
                      },
                    ),
                  ),
                  if (formError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      formError!,
                      style: TextStyle(color: AppColors.error, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: submitting ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: submitting
                    ? null
                    : () async {
                        final name = nameCtrl.text.trim();
                        final email = emailCtrl.text.trim();
                        final pass = passwordCtrl.text;
                        if (name.length < 2 ||
                            !email.contains('@') ||
                            pass.length < 8) {
                          setDialogState(() {
                            formError = 'Enter valid name, email, and password (8+ chars).';
                          });
                          return;
                        }
                        setDialogState(() {
                          submitting = true;
                          formError = null;
                        });
                        try {
                          await _service.createAdmin(
                            fullName: name,
                            email: email,
                            password: pass,
                            role: selectedRole,
                            permissions: selectedPerms.toList(),
                          );
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Created $selectedRole for $email',
                              ),
                            ),
                          );
                          _loadActiveModule();
                        } catch (e) {
                          if (!ctx.mounted) return;
                          setDialogState(() {
                            submitting = false;
                            formError = e.toString();
                          });
                        }
                      },
                child: Text(submitting ? 'Creating...' : 'Create Admin'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showEditPermissionsDialog(
    BuildContext context,
    AdminUserItem admin,
  ) async {
    final baseline = _baselinePermissionsForRole(admin.role);
    final selectedPerms = Set<String>.from(
      admin.useCustomPermissions ? admin.customPermissions : baseline,
    );
    bool submitting = false;
    String? formError;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Permissions: ${admin.email}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Role: ${admin.role}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                ...baseline.map(
                  (perm) => CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(perm, style: const TextStyle(fontSize: 12)),
                    value: selectedPerms.contains(perm),
                    onChanged: (checked) {
                      setDialogState(() {
                        if (checked == true) {
                          selectedPerms.add(perm);
                        } else {
                          selectedPerms.remove(perm);
                        }
                      });
                    },
                  ),
                ),
                if (formError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    formError!,
                    style: TextStyle(color: AppColors.error, fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: submitting
                  ? null
                  : () async {
                      setDialogState(() {
                        submitting = true;
                        formError = null;
                      });
                      try {
                        await _service.updateAdminPermissions(
                          admin.id,
                          permissions: selectedPerms.toList(),
                          useCustomPermissions: true,
                        );
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Updated permissions for ${admin.email}',
                            ),
                          ),
                        );
                        _loadActiveModule();
                      } catch (e) {
                        if (!ctx.mounted) return;
                        setDialogState(() {
                          submitting = false;
                          formError = e.toString();
                        });
                      }
                    },
              child: Text(submitting ? 'Saving...' : 'Save Permissions'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAuditLogs(BuildContext context) {
    final bool isEmptyList = _loginHistoryOnly
        ? _loginHistory.isEmpty
        : _auditLogs.isEmpty;
    final int itemCount = _loginHistoryOnly
        ? _loginHistory.length
        : _auditLogs.length;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              ChoiceChip(
                label: const Text('All Audit Logs'),
                selected: !_loginHistoryOnly,
                selectedColor: AppColors.emeraldGreen.withValues(alpha: 0.18),
                onSelected: (_) {
                  if (_loginHistoryOnly) {
                    setState(() {
                      _loginHistoryOnly = false;
                      if (_activeModule == 'login_history') {
                        _activeModule = 'audit';
                      }
                    });
                    _loadActiveModule();
                  }
                },
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('Login History'),
                selected: _loginHistoryOnly,
                selectedColor: AppColors.emeraldGreen.withValues(alpha: 0.18),
                onSelected: (_) {
                  if (!_loginHistoryOnly) {
                    setState(() => _loginHistoryOnly = true);
                    _loadActiveModule();
                  }
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: isEmptyList
              ? Center(
                  child: Text(
                    _loginHistoryOnly
                        ? 'No login history recorded'
                        : 'No audit logs recorded',
                    style: TextStyle(
                      color: AppColors.textSecondaryColor(context),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: itemCount,
                  itemBuilder: (ctx, i) {
                    if (_loginHistoryOnly) {
                      final h = _loginHistory[i];
                      final resultLabel = h.failureReason == 'LOGOUT'
                          ? 'LOGOUT'
                          : (h.success ? 'SUCCESS' : (h.failureReason ?? 'FAILED'));
                      return AdminActivityTile(
                        action: h.eventLabel,
                        actorEmail: h.email,
                        actorRole: h.role,
                        result: resultLabel,
                        timestamp: h.createdAt,
                      );
                    }
                    final l = _auditLogs[i];
                    return AdminActivityTile(
                      action: l.action,
                      actorEmail: l.actorEmail,
                      actorRole: l.actorRole,
                      result: l.result,
                      timestamp: l.createdAt,
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildSettings(BuildContext context, UserModel user) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _kpiCard(
          context,
          'Administrator Profile',
          user.email,
          'Role: ${user.role}',
        ),
        const SizedBox(height: 16),
        Text(
          'Change Login Email',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: AppColors.textColor(context),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _settingsEmailCtrl,
          decoration: const InputDecoration(hintText: 'New email'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _settingsEmailPassCtrl,
          obscureText: true,
          decoration: const InputDecoration(hintText: 'Current password'),
        ),
        const SizedBox(height: 8),
        ElevatedButton(
          onPressed: () async {
            final messenger = ScaffoldMessenger.of(context);
            try {
              await _service.updateOwnEmail(
                _settingsEmailCtrl.text.trim(),
                _settingsEmailPassCtrl.text,
              );
              if (mounted) {
                messenger.showSnackBar(
                  const SnackBar(content: Text('Email updated')),
                );
              }
            } catch (e) {
              if (mounted) {
                messenger.showSnackBar(SnackBar(content: Text(e.toString())));
              }
            }
          },
          child: const Text('Update Email'),
        ),
        const SizedBox(height: 20),
        Text(
          'Change Password',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: AppColors.textColor(context),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _settingsCurPassCtrl,
          obscureText: true,
          decoration: const InputDecoration(hintText: 'Current password'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _settingsNewPassCtrl,
          obscureText: true,
          decoration: const InputDecoration(
            hintText: 'New password (min 8 chars)',
          ),
        ),
        const SizedBox(height: 8),
        ElevatedButton(
          onPressed: () async {
            final messenger = ScaffoldMessenger.of(context);
            try {
              await _service.updateOwnPassword(
                _settingsCurPassCtrl.text,
                _settingsNewPassCtrl.text,
              );
              if (mounted) {
                messenger.showSnackBar(
                  const SnackBar(content: Text('Password updated')),
                );
              }
            } catch (e) {
              if (mounted) {
                messenger.showSnackBar(SnackBar(content: Text(e.toString())));
              }
            }
          },
          child: const Text('Update Password'),
        ),
      ],
    );
  }

  Future<bool> _confirm(
    BuildContext context,
    String title,
    String message,
  ) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    return result == true;
  }
}
