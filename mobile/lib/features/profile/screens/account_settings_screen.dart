import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../core/utils/file_utils.dart';
import '../../auth/providers/auth_provider.dart';
import '../../documents/providers/document_provider.dart';
import 'account_security_screen.dart';
import 'active_sessions_screen.dart';
import 'edit_profile_screen.dart';
import '../../legal/widgets/cloud_ai_consent_dialog.dart';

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
    final themeProvider = context.watch<ThemeProvider>();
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

          // Appearance & Theme Selection Card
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
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        Icons.palette_rounded,
                        color: AppColors.primaryColor(context),
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      context.l10n.themeMode,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textColor(context),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _buildThemeOptionTile(
                  context: context,
                  mode: ThemeMode.system,
                  title: context.l10n.themeSystem,
                  icon: Icons.brightness_auto_rounded,
                  currentMode: themeProvider.themeMode,
                  onSelect: () => themeProvider.setThemeMode(ThemeMode.system),
                ),
                Divider(color: AppColors.borderColor(context), height: 1),
                _buildThemeOptionTile(
                  context: context,
                  mode: ThemeMode.light,
                  title: context.l10n.themeLight,
                  icon: Icons.light_mode_rounded,
                  currentMode: themeProvider.themeMode,
                  onSelect: () => themeProvider.setThemeMode(ThemeMode.light),
                ),
                Divider(color: AppColors.borderColor(context), height: 1),
                _buildThemeOptionTile(
                  context: context,
                  mode: ThemeMode.dark,
                  title: context.l10n.themeDark,
                  icon: Icons.dark_mode_rounded,
                  currentMode: themeProvider.themeMode,
                  onSelect: () => themeProvider.setThemeMode(ThemeMode.dark),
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
            child: Material(
              color: Colors.transparent,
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
                  Divider(color: AppColors.borderColor(context)),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.cloud_sync_rounded, color: AppColors.primary),
                    ),
                    title: Text(
                      'Cloud AI Processing',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textColor(context),
                      ),
                    ),
                    subtitle: Text(
                      user?.cloudAiConsent == true
                          ? 'Enabled (Google Gemini & OpenAI)'
                          : 'Disabled (Tap to enable Cloud AI processing)',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                    value: user?.cloudAiConsent == true,
                    onChanged: (bool enable) async {
                      if (enable) {
                        final consented = await CloudAiConsentDialog.show(context);
                        if (consented && context.mounted) {
                          final success = await authProvider.updateCloudAiConsent(true);
                          if (context.mounted) {
                            if (success) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Cloud AI processing enabled.'),
                                  backgroundColor: AppColors.success,
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(authProvider.errorMessage ?? 'Failed to enable Cloud AI consent. Network error.'),
                                  backgroundColor: AppColors.error,
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                          }
                        }
                      } else {
                        final confirmed = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            title: const Row(
                              children: [
                                Icon(Icons.warning_amber_rounded, color: AppColors.warning),
                                SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'Withdraw Cloud AI Consent',
                                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ],
                            ),
                            content: const Text(
                              'Withdrawing Cloud AI consent stops all future transmission of document excerpts and prompts to external cloud providers (Google Gemini / OpenAI).\n\nPreviously processed document data cannot be retroactively recalled from external services.\n\nAre you sure you want to disable Cloud AI?',
                              style: TextStyle(fontSize: 13, height: 1.4),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.of(ctx).pop(false),
                                child: const Text('Keep Enabled'),
                              ),
                              ElevatedButton(
                                onPressed: () => Navigator.of(ctx).pop(true),
                                style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
                                child: const Text('Disable Cloud AI', style: TextStyle(color: Colors.white)),
                              ),
                            ],
                          ),
                        );

                        if (confirmed == true && context.mounted) {
                          final success = await authProvider.updateCloudAiConsent(false);
                          if (context.mounted) {
                            if (success) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Cloud AI processing disabled. Future requests will not send data to cloud AI.'),
                                  backgroundColor: AppColors.warning,
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(authProvider.errorMessage ?? 'Failed to withdraw Cloud AI consent. Network error.'),
                                  backgroundColor: AppColors.error,
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                          }
                        }
                      }
                    },
                  ),
                ],
              ),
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

  Widget _buildThemeOptionTile({
    required BuildContext context,
    required ThemeMode mode,
    required String title,
    required IconData icon,
    required ThemeMode currentMode,
    required VoidCallback onSelect,
  }) {
    final isSelected = currentMode == mode;
    return InkWell(
      onTap: onSelect,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isSelected
                    ? AppColors.primary.withValues(alpha: 0.15)
                    : AppColors.borderColor(context).withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                icon,
                color: isSelected
                    ? AppColors.primaryColor(context)
                    : AppColors.textSecondaryColor(context),
                size: 20,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                  color: isSelected
                      ? AppColors.primaryColor(context)
                      : AppColors.textColor(context),
                ),
              ),
            ),
            if (isSelected)
              Icon(
                Icons.check_circle_rounded,
                color: AppColors.primaryColor(context),
                size: 22,
              )
            else
              Icon(
                Icons.radio_button_unchecked_rounded,
                color: AppColors.textSecondaryColor(context).withValues(alpha: 0.6),
                size: 22,
              ),
          ],
        ),
      ),
    );
  }
}
