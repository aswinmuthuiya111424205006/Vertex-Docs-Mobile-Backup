import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/utils/file_utils.dart';
import '../../auth/providers/auth_provider.dart';
import '../../documents/providers/document_provider.dart';
import 'account_security_screen.dart';
import 'active_sessions_screen.dart';
import 'edit_profile_screen.dart';

class AccountSettingsScreen extends StatefulWidget {
  const AccountSettingsScreen({super.key});

  static Future<void> show(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const AccountSettingsScreen()),
    );
  }

  @override
  State<AccountSettingsScreen> createState() => _AccountSettingsScreenState();
}

class _AccountSettingsScreenState extends State<AccountSettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final docProvider = context.watch<DocumentProvider>();
    final user = authProvider.currentUser;

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(
        title: Text(context.l10n.accountSettings),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        children: [
          // Profile Details Card
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.surfaceCardColor(context),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.borderColor(context)),
              boxShadow: AppColors.subtleShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      context.l10n.profileInformation,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textColor(context),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        await EditProfileScreen.show(context);
                        setState(() {});
                      },
                      icon: const Icon(Icons.edit_rounded, size: 16),
                      label: Text(context.l10n.edit, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    radius: 24,
                    backgroundColor: AppColors.primary.withValues(alpha: 0.12),
                    child: Text(
                      user?.displayName.isNotEmpty == true ? user!.displayName[0].toUpperCase() : 'V',
                      style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.primary, fontSize: 18),
                    ),
                  ),
                  title: Text(
                    (user?.displayName != null && user!.displayName.trim().isNotEmpty)
                        ? user.displayName
                        : context.l10n.valuedUser,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textColor(context)),
                  ),
                  subtitle: Text(
                    user?.email ?? '',
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondaryColor(context)),
                  ),
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: user?.hasCloudAccess == true
                          ? AppColors.goldLight
                          : AppColors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      user?.storagePlan ?? 'FREE',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: user?.hasCloudAccess == true
                            ? const Color(0xFFB45309)
                            : AppColors.primary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Security & Device Management Card
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.surfaceCardColor(context),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.borderColor(context)),
              boxShadow: AppColors.subtleShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.l10n.securityAndPrivacy,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textColor(context),
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.lock_reset_rounded, color: AppColors.primary),
                  ),
                  title: Text(context.l10n.changePassword, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textColor(context))),
                  subtitle: Text(context.l10n.changePasswordDesc, style: TextStyle(fontSize: 12, color: AppColors.textSecondaryColor(context))),
                  trailing: Icon(Icons.arrow_forward_ios_rounded, size: 16, color: AppColors.textSecondaryColor(context)),
                  onTap: () => AccountSecurityScreen.show(context),
                ),
                Divider(color: AppColors.borderColor(context)),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0284C7).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.devices_rounded, color: Color(0xFF0284C7)),
                  ),
                  title: Text(context.l10n.activeDevicesAndSessions, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textColor(context))),
                  subtitle: Text(context.l10n.activeDevicesDesc, style: TextStyle(fontSize: 12, color: AppColors.textSecondaryColor(context))),
                  trailing: Icon(Icons.arrow_forward_ios_rounded, size: 16, color: AppColors.textSecondaryColor(context)),
                  onTap: () => ActiveSessionsScreen.show(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Storage & Cache
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.surfaceCardColor(context),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.borderColor(context)),
              boxShadow: AppColors.subtleShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.l10n.localStorageAndCache,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textColor(context),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(context.l10n.localVaultUsed, style: TextStyle(fontSize: 14, color: AppColors.textSecondaryColor(context))),
                    Text(
                      FileUtils.formatBytes(docProvider.actualVaultUsageBytes),
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textColor(context)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(context.l10n.totalDocuments, style: TextStyle(fontSize: 14, color: AppColors.textSecondaryColor(context))),
                    Text(
                      context.l10n.filesCount(docProvider.documents.length),
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textColor(context)),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: () {
                    docProvider.refreshStorageMetrics();
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(context.l10n.metricsRefreshed),
                        backgroundColor: AppColors.success,
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(context.l10n.refreshStorageMetrics),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
