import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../shared/widgets/vertex_logo.dart';
import '../../auth/models/user_model.dart';

/// Dark forest-green branded header for the JM Vertex Docs Admin Dashboard.
class AdminDashboardHeader extends StatelessWidget {
  final UserModel user;
  final String moduleTitle;
  final bool isDark;
  final VoidCallback onMenuTap;
  final VoidCallback? onNotificationsTap;
  final VoidCallback onToggleTheme;
  final VoidCallback onRefresh;
  final VoidCallback onLogout;

  const AdminDashboardHeader({
    super.key,
    required this.user,
    required this.moduleTitle,
    required this.isDark,
    required this.onMenuTap,
    this.onNotificationsTap,
    required this.onToggleTheme,
    required this.onRefresh,
    required this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    final initials = _initialsFor(user);
    final roleLabel = user.isSuperAdmin
        ? 'SUPER ADMIN'
        : user.role.replaceAll('_', ' ');

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.forestGreen, Color(0xFF004D2A)],
        ),
        boxShadow: [
          BoxShadow(
            color: Color(0x26000000),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 10, 12),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Open navigation menu',
                icon: const Icon(Icons.menu_rounded, color: Colors.white),
                onPressed: onMenuTap,
              ),
              const VertexLogo(size: 36),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'JM Vertex Docs',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            moduleTitle == 'Overview'
                                ? 'Admin Dashboard'
                                : 'Admin • $moduleTitle',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.82),
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.emeraldGreen.withValues(
                              alpha: 0.28,
                            ),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: AppColors.emeraldGreen.withValues(
                                alpha: 0.7,
                              ),
                            ),
                          ),
                          child: Text(
                            roleLabel,
                            style: const TextStyle(
                              color: Color(0xFFB9F6CA),
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (onNotificationsTap != null)
                IconButton(
                  tooltip: 'Notifications',
                  icon: const Icon(
                    Icons.notifications_none_rounded,
                    color: Colors.white,
                  ),
                  onPressed: onNotificationsTap,
                ),
              IconButton(
                tooltip: isDark
                    ? 'Switch to Light Mode'
                    : 'Switch to Dark Mode',
                icon: Icon(
                  isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                  color: Colors.white,
                ),
                onPressed: onToggleTheme,
              ),
              IconButton(
                tooltip: 'Refresh',
                icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                onPressed: onRefresh,
              ),
              PopupMenuButton<String>(
                tooltip: 'Administrator Profile',
                offset: const Offset(0, 44),
                onSelected: (value) {
                  if (value == 'logout') onLogout();
                },
                itemBuilder: (ctx) => [
                  PopupMenuItem<String>(
                    enabled: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user.fullName?.isNotEmpty == true
                              ? user.fullName!
                              : 'Administrator',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: AppColors.textColor(ctx),
                          ),
                        ),
                        Text(
                          user.email,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondaryColor(ctx),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const PopupMenuDivider(),
                  PopupMenuItem<String>(
                    value: 'logout',
                    child: Row(
                      children: [
                        Icon(
                          Icons.logout_rounded,
                          size: 18,
                          color: AppColors.error,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Logout',
                          style: TextStyle(color: AppColors.error),
                        ),
                      ],
                    ),
                  ),
                ],
                child: CircleAvatar(
                  radius: 16,
                  backgroundColor: AppColors.emeraldGreen,
                  child: Text(
                    initials,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _initialsFor(UserModel user) {
    final name = user.fullName?.trim();
    if (name != null && name.isNotEmpty) {
      final parts = name.split(RegExp(r'\s+'));
      if (parts.length >= 2) {
        return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
      }
      return name[0].toUpperCase();
    }
    return user.email.isNotEmpty ? user.email[0].toUpperCase() : 'A';
  }
}

/// Green branded Welcome Card on the Admin Overview.
class AdminWelcomeCard extends StatelessWidget {
  final UserModel user;

  const AdminWelcomeCard({super.key, required this.user});

  @override
  Widget build(BuildContext context) {
    final title = user.isSuperAdmin
        ? 'Welcome, Super Admin!'
        : 'Welcome, ${user.role.replaceAll('_', ' ')}!';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.emeraldGreen, AppColors.forestGreen],
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: AppColors.emeraldGreen.withValues(alpha: 0.25),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
            ),
            child: const Icon(
              Icons.verified_user_rounded,
              color: Colors.white,
              size: 28,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Manage your platform efficiently.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.88),
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Modern statistic card for the Admin Overview 2x2 grid.
class AdminStatCard extends StatelessWidget {
  final String label;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color accentColor;
  final VoidCallback? onTap;

  const AdminStatCard({
    super.key,
    required this.label,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.accentColor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDarkMode(context);
    return Material(
      color: AppColors.surfaceCardColor(context),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.borderColor(context)),
            boxShadow: isDark
                ? null
                : const [
                    BoxShadow(
                      color: Color(0x0A003B20),
                      blurRadius: 10,
                      offset: Offset(0, 4),
                    ),
                  ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(icon, size: 17, color: accentColor),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textColor(context),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondaryColor(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Quick action card for the Admin Overview.
class AdminQuickActionCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback? onTap;

  const AdminQuickActionCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final primary = AppColors.primaryColor(context);
    final isDark = AppColors.isDarkMode(context);

    return Material(
      color: AppColors.surfaceCardColor(context),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.borderColor(context)),
            boxShadow: isDark
                ? null
                : const [
                    BoxShadow(
                      color: Color(0x08003B20),
                      blurRadius: 8,
                      offset: Offset(0, 3),
                    ),
                  ],
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color:
                      (enabled
                              ? primary
                              : AppColors.textSecondaryColor(context))
                          .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  icon,
                  size: 20,
                  color: enabled
                      ? primary
                      : AppColors.textSecondaryColor(context),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: enabled
                            ? AppColors.textColor(context)
                            : AppColors.textSecondaryColor(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Activity tile for both Overview Recent Admin Activity and Audit Logs.
class AdminActivityTile extends StatelessWidget {
  final String action;
  final String actorEmail;
  final String? actorRole;
  final String result;
  final DateTime? timestamp;

  const AdminActivityTile({
    super.key,
    required this.action,
    required this.actorEmail,
    this.actorRole,
    required this.result,
    this.timestamp,
  });

  @override
  Widget build(BuildContext context) {
    final upperResult = result.toUpperCase();
    final isFailure =
        upperResult.contains('FAIL') ||
        upperResult.contains('ERROR') ||
        upperResult.contains('DENIED');
    final statusColor = isFailure ? AppColors.error : AppColors.emeraldGreen;
    final timeStr = _formatTimestamp(timestamp);
    final subtitleParts = <String>[
      actorEmail,
      if (actorRole != null && actorRole!.isNotEmpty) actorRole!,
      if (timeStr.isNotEmpty) timeStr,
    ];

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      color: AppColors.surfaceCardColor(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: AppColors.borderColor(context)),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: statusColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(_iconForAction(action), size: 20, color: statusColor),
        ),
        title: Text(
          action,
          style: TextStyle(
            color: AppColors.textColor(context),
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          subtitleParts.join(' • '),
          style: TextStyle(
            color: AppColors.textSecondaryColor(context),
            fontSize: 11.5,
          ),
        ),
        trailing: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: statusColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            upperResult,
            style: TextStyle(
              color: statusColor,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  static IconData _iconForAction(String action) {
    final a = action.toUpperCase();
    if (a.contains('LOGIN') || a.contains('AUTH')) return Icons.login_rounded;
    if (a.contains('LOGOUT')) return Icons.logout_rounded;
    if (a.contains('ADMIN') || a.contains('ROLE') || a.contains('PERMISSION')) {
      return Icons.admin_panel_settings_rounded;
    }
    if (a.contains('USER')) return Icons.person_rounded;
    if (a.contains('PAYMENT') || a.contains('REFUND')) {
      return Icons.payments_rounded;
    }
    if (a.contains('SUBSCRIPTION')) return Icons.repeat_rounded;
    if (a.contains('NOTIFICATION')) return Icons.campaign_rounded;
    if (a.contains('SUPPORT')) return Icons.support_agent_rounded;
    return Icons.policy_rounded;
  }

  static String _formatTimestamp(DateTime? dt) {
    if (dt == null) return '';
    final local = dt.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }
}
