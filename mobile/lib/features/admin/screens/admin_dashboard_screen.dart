import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/date_formatter.dart';
import '../../auth/providers/auth_provider.dart';
import '../services/admin_api_service.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  static Future<void> show(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const AdminDashboardScreen()),
    );
  }

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final AdminApiService _adminService = AdminApiService();

  AdminDashboardStats? _stats;
  List<AdminUserItem> _users = [];
  List<AdminAuditLogItem> _auditLogs = [];

  bool _isLoadingOverview = true;
  bool _isLoadingUsers = false;
  bool _isLoadingLogs = false;
  String? _overviewError;
  String? _usersError;
  String? _logsError;

  final TextEditingController _searchController = TextEditingController();
  String _selectedRoleFilter = 'ALL';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(() {
      if (_tabController.indexIsChanging) {
        if (_tabController.index == 1 && _users.isEmpty) {
          _fetchUsers();
        } else if (_tabController.index == 2 && _auditLogs.isEmpty) {
          _fetchAuditLogs();
        }
      }
    });
    _fetchOverview();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _fetchOverview() async {
    setState(() {
      _isLoadingOverview = true;
      _overviewError = null;
    });
    try {
      final stats = await _adminService.getDashboardStats();
      if (mounted) {
        setState(() {
          _stats = stats;
          _isLoadingOverview = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _overviewError = e.toString();
          _isLoadingOverview = false;
        });
      }
    }
  }

  Future<void> _fetchUsers() async {
    setState(() {
      _isLoadingUsers = true;
      _usersError = null;
    });
    try {
      final role = _selectedRoleFilter == 'ALL' ? null : _selectedRoleFilter;
      final users = await _adminService.listUsers(
        search: _searchController.text,
        role: role,
      );
      if (mounted) {
        setState(() {
          _users = users;
          _isLoadingUsers = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _usersError = e.toString();
          _isLoadingUsers = false;
        });
      }
    }
  }

  Future<void> _fetchAuditLogs() async {
    setState(() {
      _isLoadingLogs = true;
      _logsError = null;
    });
    try {
      final logs = await _adminService.getAuditLogs();
      if (mounted) {
        setState(() {
          _auditLogs = logs;
          _isLoadingLogs = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _logsError = e.toString();
          _isLoadingLogs = false;
        });
      }
    }
  }

  Future<void> _toggleUserStatus(AdminUserItem user) async {
    final nextStatus = !user.isActive;
    try {
      await _adminService.updateUserStatus(user.id, nextStatus);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('User ${nextStatus ? "activated" : "deactivated"}'),
          backgroundColor: nextStatus ? AppColors.emeraldGreen : AppColors.error,
        ),
      );
      _fetchUsers();
      _fetchOverview();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e'), backgroundColor: AppColors.error),
      );
    }
  }

  void _showRoleChangeSheet(AdminUserItem user) {
    final roles = ['USER', 'TEAM_ADMIN', 'MAIN_ADMIN'];
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surfaceColor(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Change Role: ${user.fullName ?? user.email}',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const SizedBox(height: 12),
              ...roles.map((r) => ListTile(
                    title: Text(r, style: TextStyle(
                      fontWeight: r == user.role ? FontWeight.bold : FontWeight.normal,
                      color: r == user.role ? AppColors.emeraldGreen : AppColors.textColor(context),
                    )),
                    trailing: r == user.role
                        ? const Icon(Icons.check_circle, color: AppColors.emeraldGreen)
                        : null,
                    onTap: () async {
                      Navigator.pop(ctx);
                      if (r != user.role) {
                        try {
                          await _adminService.updateUserRole(user.id, r);
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Role updated to $r'),
                              backgroundColor: AppColors.emeraldGreen,
                            ),
                          );
                          _fetchUsers();
                        } catch (e) {
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Error: $e'), backgroundColor: AppColors.error),
                          );
                        }
                      }
                    },
                  )),
            ],
          ),
        ),
      ),
    );
  }

  String _formatBytes(String bytesStr) {
    final bytes = int.tryParse(bytesStr) ?? 0;
    if (bytes <= 0) return '0 B';
    const suffixes = ['B', 'KB', 'MB', 'GB', 'TB'];
    var i = 0;
    double count = bytes.toDouble();
    while (count >= 1024 && i < suffixes.length - 1) {
      count /= 1024;
      i++;
    }
    return '${count.toStringAsFixed(1)} ${suffixes[i]}';
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final isMainAdmin = authProvider.currentUser?.isMainAdmin == true;

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(
        title: const Text('JM Doxs Admin Console'),
        backgroundColor: AppColors.forestGreen,
        foregroundColor: Colors.white,
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: AppColors.neonGreen,
          labelColor: AppColors.neonGreen,
          unselectedLabelColor: Colors.white70,
          tabs: const [
            Tab(icon: Icon(Icons.dashboard_rounded), text: 'Overview'),
            Tab(icon: Icon(Icons.people_alt_rounded), text: 'Users'),
            Tab(icon: Icon(Icons.security_rounded), text: 'Audit Logs'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildOverviewTab(),
          _buildUsersTab(isMainAdmin),
          _buildAuditLogsTab(),
        ],
      ),
    );
  }

  Widget _buildOverviewTab() {
    if (_isLoadingOverview) {
      return const Center(child: CircularProgressIndicator(color: AppColors.emeraldGreen));
    }
    if (_overviewError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48, color: AppColors.error),
              const SizedBox(height: 12),
              Text('Failed to load dashboard: $_overviewError', textAlign: TextAlign.center),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _fetchOverview,
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.emeraldGreen),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    final stats = _stats;
    if (stats == null) return const SizedBox.shrink();

    return RefreshIndicator(
      onRefresh: _fetchOverview,
      color: AppColors.emeraldGreen,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // System Banner
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.forestGreen.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.emeraldGreen.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                const Icon(Icons.health_and_safety_rounded, color: AppColors.emeraldGreen, size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Backend System Healthy',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      Text(
                        'Node ${stats.nodeVersion} • Uptime ${stats.uptimeSeconds}s • DB ${stats.databaseStatus}',
                        style: TextStyle(fontSize: 11, color: AppColors.textSecondaryColor(context)),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.emeraldGreen.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'ONLINE',
                    style: TextStyle(color: AppColors.emeraldGreen, fontWeight: FontWeight.bold, fontSize: 10),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 2x2 Metric Cards Grid
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: 1.4,
            children: [
              _buildMetricCard(
                icon: Icons.people_rounded,
                title: 'Total Users',
                value: '${stats.totalUsers}',
                subtitle: '${stats.activeUsers} Active',
                color: AppColors.emeraldGreen,
              ),
              _buildMetricCard(
                icon: Icons.description_rounded,
                title: 'Vault Documents',
                value: '${stats.totalDocuments}',
                subtitle: 'Processed & Saved',
                color: const Color(0xFF0284C7),
              ),
              _buildMetricCard(
                icon: Icons.cloud_done_rounded,
                title: 'Total Storage',
                value: _formatBytes(stats.totalStorageBytes),
                subtitle: 'Active Vault Footprint',
                color: const Color(0xFFD97706),
              ),
              _buildMetricCard(
                icon: Icons.verified_user_rounded,
                title: 'Audit Logs',
                value: '${stats.totalAuditLogs}',
                subtitle: 'Security Events',
                color: const Color(0xFF7C3AED),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Plan Distribution Card
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            elevation: 1,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Subscription Breakdown', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                  const SizedBox(height: 14),
                  _buildPlanRow('Free Plan', stats.freeUsers, stats.totalUsers, AppColors.textSecondaryColor(context)),
                  const SizedBox(height: 8),
                  _buildPlanRow('Pro Plan', stats.proUsers, stats.totalUsers, AppColors.emeraldGreen),
                  const SizedBox(height: 8),
                  _buildPlanRow('Enterprise', stats.enterpriseUsers, stats.totalUsers, AppColors.neonGreen),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),

          // Recent Registrations
          const Text('Recent User Registrations', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          const SizedBox(height: 8),
          ...stats.recentUsers.map((u) => Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                margin: const EdgeInsets.symmetric(vertical: 4),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: AppColors.forestGreen.withValues(alpha: 0.15),
                    child: Text(
                      (u.fullName ?? u.email).substring(0, 1).toUpperCase(),
                      style: const TextStyle(color: AppColors.emeraldGreen, fontWeight: FontWeight.bold),
                    ),
                  ),
                  title: Text(u.fullName ?? u.email, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  subtitle: Text(u.email, style: const TextStyle(fontSize: 11)),
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: u.role == 'MAIN_ADMIN'
                          ? AppColors.neonGreen.withValues(alpha: 0.2)
                          : (u.role == 'TEAM_ADMIN'
                              ? AppColors.emeraldGreen.withValues(alpha: 0.2)
                              : Colors.grey.withValues(alpha: 0.15)),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      u.role,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: u.role == 'MAIN_ADMIN' ? AppColors.forestGreen : AppColors.textColor(context),
                      ),
                    ),
                  ),
                ),
              )),
        ],
      ),
    );
  }

  Widget _buildMetricCard({
    required IconData icon,
    required String title,
    required String value,
    required String subtitle,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceColor(context),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(title, style: TextStyle(fontSize: 12, color: AppColors.textSecondaryColor(context))),
              Icon(icon, size: 20, color: color),
            ],
          ),
          Text(
            value,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          Text(subtitle, style: TextStyle(fontSize: 10, color: color)),
        ],
      ),
    );
  }

  Widget _buildPlanRow(String planName, int count, int total, Color barColor) {
    final ratio = total > 0 ? (count / total).clamp(0.0, 1.0) : 0.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(planName, style: const TextStyle(fontSize: 12)),
            Text('$count (${(ratio * 100).toStringAsFixed(0)}%)', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: ratio,
            backgroundColor: Colors.grey.withValues(alpha: 0.15),
            color: barColor,
            minHeight: 6,
          ),
        ),
      ],
    );
  }

  Widget _buildUsersTab(bool isMainAdmin) {
    return Column(
      children: [
        // Search & Filter Bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          color: AppColors.surfaceColor(context),
          child: Column(
            children: [
              TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  hintText: 'Search user by email or name...',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.clear, size: 18),
                    onPressed: () {
                      _searchController.clear();
                      _fetchUsers();
                    },
                  ),
                  filled: true,
                  fillColor: AppColors.backgroundColor(context),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
                onSubmitted: (_) => _fetchUsers(),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: ['ALL', 'USER', 'TEAM_ADMIN', 'MAIN_ADMIN'].map((role) {
                    final isSelected = _selectedRoleFilter == role;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilterChip(
                        label: Text(role, style: TextStyle(fontSize: 11, color: isSelected ? Colors.white : null)),
                        selected: isSelected,
                        selectedColor: AppColors.emeraldGreen,
                        onSelected: (val) {
                          setState(() => _selectedRoleFilter = role);
                          _fetchUsers();
                        },
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),

        // User List
        Expanded(
          child: _isLoadingUsers
              ? const Center(child: CircularProgressIndicator(color: AppColors.emeraldGreen))
              : _usersError != null
                  ? Center(child: Text('Error: $_usersError'))
                  : _users.isEmpty
                      ? const Center(child: Text('No users found.'))
                      : RefreshIndicator(
                          onRefresh: _fetchUsers,
                          color: AppColors.emeraldGreen,
                          child: ListView.separated(
                            padding: const EdgeInsets.all(12),
                            itemCount: _users.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 8),
                            itemBuilder: (ctx, i) {
                              final u = _users[i];
                              return Card(
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        backgroundColor: u.isActive
                                            ? AppColors.emeraldGreen.withValues(alpha: 0.15)
                                            : AppColors.error.withValues(alpha: 0.15),
                                        child: Icon(
                                          u.isActive ? Icons.person : Icons.person_off,
                                          color: u.isActive ? AppColors.emeraldGreen : AppColors.error,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              u.fullName ?? u.email,
                                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                            ),
                                            Text(
                                              u.email,
                                              style: TextStyle(fontSize: 11, color: AppColors.textSecondaryColor(context)),
                                            ),
                                            const SizedBox(height: 4),
                                            Row(
                                              children: [
                                                GestureDetector(
                                                  onTap: isMainAdmin ? () => _showRoleChangeSheet(u) : null,
                                                  child: Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: AppColors.forestGreen.withValues(alpha: 0.12),
                                                      borderRadius: BorderRadius.circular(6),
                                                    ),
                                                    child: Row(
                                                      mainAxisSize: MainAxisSize.min,
                                                      children: [
                                                        Text(
                                                          u.role,
                                                          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.forestGreen),
                                                        ),
                                                        if (isMainAdmin) ...[
                                                          const SizedBox(width: 2),
                                                          const Icon(Icons.arrow_drop_down, size: 14, color: AppColors.forestGreen),
                                                        ],
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                Text(
                                                  '${u.documentsCount} docs • ${_formatBytes(u.storageUsedBytes)}',
                                                  style: TextStyle(fontSize: 10, color: AppColors.textSecondaryColor(context)),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                      Switch(
                                        value: u.isActive,
                                        activeThumbColor: AppColors.emeraldGreen,
                                        onChanged: (_) => _toggleUserStatus(u),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
        ),
      ],
    );
  }

  Widget _buildAuditLogsTab() {
    if (_isLoadingLogs) {
      return const Center(child: CircularProgressIndicator(color: AppColors.emeraldGreen));
    }
    if (_logsError != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Error: $_logsError'),
            ElevatedButton(onPressed: _fetchAuditLogs, child: const Text('Retry')),
          ],
        ),
      );
    }
    if (_auditLogs.isEmpty) {
      return const Center(child: Text('No audit log entries recorded yet.'));
    }

    return RefreshIndicator(
      onRefresh: _fetchAuditLogs,
      color: AppColors.emeraldGreen,
      child: ListView.separated(
        padding: const EdgeInsets.all(12),
        itemCount: _auditLogs.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (ctx, i) {
          final log = _auditLogs[i];
          return Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: Color(0xFFF1F5F9),
                child: Icon(Icons.history_rounded, color: Color(0xFF475569), size: 20),
              ),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.emeraldGreen.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      log.action,
                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.emeraldGreen),
                    ),
                  ),
                  const Spacer(),
                  if (log.timestamp != null)
                    Text(
                      DateFormatter.formatFullDateTime(log.timestamp!),
                      style: TextStyle(fontSize: 10, color: AppColors.textSecondaryColor(context)),
                    ),
                ],
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Actor: ${log.actorName ?? log.actorEmail}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    if (log.details != null && log.details!.isNotEmpty)
                      Text(log.details!, style: const TextStyle(fontSize: 11)),
                    if (log.ipAddress != null)
                      Text('IP: ${log.ipAddress}', style: TextStyle(fontSize: 10, color: AppColors.textSecondaryColor(context))),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
