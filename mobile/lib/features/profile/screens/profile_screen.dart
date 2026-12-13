import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/utils/file_utils.dart';
import '../../auth/providers/auth_provider.dart';
import '../../documents/providers/document_provider.dart';
import '../../ai_assistant/providers/ai_assistant_provider.dart';
import '../../payments/providers/payment_provider.dart';
import '../../subscription/providers/subscription_provider.dart';
import '../../subscription/screens/compare_plans_screen.dart';
import '../../subscription/screens/manage_subscription_screen.dart';
import '../../subscription/screens/upgrade_to_pro_screen.dart';
import '../../payments/presentation/screens/payment_history_screen.dart';
import 'account_settings_screen.dart';
import 'edit_profile_screen.dart';
import 'signatures_management_sheet.dart';
import 'team_management_sheet.dart';
import 'workflows_management_sheet.dart';
import '../../admin/screens/admin_dashboard_screen.dart';
import '../widgets/profile_avatar_widget.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  void _confirmLogout(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.logout_rounded, color: AppColors.error),
            const SizedBox(width: 10),
            Text(context.l10n.signOutConfirmTitle),
          ],
        ),
        content: Text(context.l10n.signOutConfirmMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(context.l10n.cancel),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              final docProvider = context.read<DocumentProvider>();
              final subProvider = context.read<SubscriptionProvider>();
              final aiProvider = context.read<AiAssistantProvider>();
              final paymentProvider = context.read<PaymentProvider>();

              await context.read<AuthProvider>().logout();

              docProvider.clear();
              subProvider.clear();
              aiProvider.clear();
              paymentProvider.clear();

              if (context.mounted) {
                Navigator.of(context)
                    .pushNamedAndRemoveUntil('/login', (route) => false);
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            child: Text(context.l10n.signOut),
          ),
        ],
      ),
    );
  }

  void _showStorageAllocationDetails(
    BuildContext context,
    DocumentProvider docProvider,
  ) {
    final vaultBytes = docProvider.actualVaultUsageBytes;
    final quotaBytes = docProvider.localVaultQuotaBytes;
    final remainingBytes = docProvider.localVaultRemainingBytes;
    final progress = quotaBytes > 0
        ? (vaultBytes / quotaBytes).clamp(0.005, 1.0)
        : 0.005;
    final pdfCount = docProvider.pdfDocumentCount;
    final wordCount = docProvider.wordDocumentCount;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.inventory_2_rounded,
                      color: AppColors.primary,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    context.l10n.localVaultAllocation,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textColor(context),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                '${FileUtils.formatBytes(vaultBytes)} ${context.l10n.ofQuotaText(FileUtils.formatBytes(vaultBytes), FileUtils.formatBytes(quotaBytes, 0))} ${context.l10n.localVaultQuota}',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textColor(context),
                ),
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 8,
                  backgroundColor: AppColors.borderSubtle,
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    AppColors.primary,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _buildDetailRow(
                context,
                context.l10n.usedByVertexDocs,
                FileUtils.formatBytes(vaultBytes),
              ),
              const SizedBox(height: 6),
              _buildDetailRow(
                context,
                context.l10n.remainingLocalQuota,
                FileUtils.formatBytes(remainingBytes),
              ),
              const SizedBox(height: 6),
              _buildDetailRow(
                context,
                context.l10n.localVaultQuota,
                '${FileUtils.formatBytes(quotaBytes, 0)} (100 MiB)',
              ),
              const SizedBox(height: 6),
              _buildDetailRow(
                context,
                context.l10n.pdfDocuments,
                context.l10n.pdfCountLabel(pdfCount),
              ),
              const SizedBox(height: 6),
              _buildDetailRow(
                context,
                context.l10n.wordDocumentsAndDrafts,
                context.l10n.wordCountLabel(wordCount),
              ),
              const SizedBox(height: 6),
              _buildDetailRow(
                context,
                context.l10n.storageLocation,
                context.l10n.storageLocationSandbox,
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: Text(context.l10n.close),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSecurityStatusDetails(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.success.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.shield_rounded,
                      color: AppColors.success,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    context.l10n.cryptographicSecurityStatus,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textColor(context),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _buildDetailRow(
                context,
                context.l10n.transportSecurity,
                context.l10n.transportSecurityVal,
              ),
              const SizedBox(height: 6),
              _buildDetailRow(
                context,
                context.l10n.authenticationLabel,
                context.l10n.authenticationVal,
              ),
              const SizedBox(height: 6),
              _buildDetailRow(
                context,
                context.l10n.tokenStorage,
                context.l10n.tokenStorageVal,
              ),
              const SizedBox(height: 6),
              _buildDetailRow(
                context,
                context.l10n.localStorageLabel,
                context.l10n.localStorageVal,
              ),
              const SizedBox(height: 6),
              _buildDetailRow(
                context,
                context.l10n.databasePrinciple,
                context.l10n.databasePrincipleVal,
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: Text(context.l10n.close),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _buildDetailRow(
    BuildContext context,
    String label,
    String value,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 4,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 5,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textColor(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final docProvider = context.watch<DocumentProvider>();
    final user = authProvider.currentUser;
    final isPro = user?.hasCloudAccess == true;

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(title: Text(context.l10n.profileSettings)),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
        children: [
          // Profile Header Card (STEP 5: Profile picture, User name and email)
          GestureDetector(
            onTap: () => EditProfileScreen.show(context),
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: AppColors.primaryGradient,
                borderRadius: BorderRadius.circular(24),
                boxShadow: AppColors.primaryGlow,
              ),
              child: Row(
                children: [
                  Stack(
                    children: [
                      ProfileAvatarWidget(
                        avatarUrl: user?.avatarUrl,
                        displayName:
                            (user?.displayName != null &&
                                user!.displayName.trim().isNotEmpty)
                            ? user.displayName
                            : context.l10n.valuedUser,
                        email: user?.email ?? '',
                        size: 64,
                        showBorder: true,
                      ),
                      Positioned(
                        bottom: 0,
                        right: 0,
                        child: Container(
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            color: AppColors.success,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2.5),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                (user?.displayName != null &&
                                        user!.displayName.trim().isNotEmpty)
                                    ? user.displayName
                                    : context.l10n.valuedUser,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                  letterSpacing: -0.3,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: isPro
                                    ? AppColors.goldAccent
                                    : Colors.white.withValues(alpha: 0.25),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                isPro
                                    ? context.l10n.proBadge
                                    : context.l10n.freeBadge,
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          user?.email ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.white.withValues(alpha: 0.85),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.edit_rounded,
                    color: Colors.white70,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Admin Console Card (Exclusive to MAIN_ADMIN & TEAM_ADMIN)
          if (user?.isAdmin == true) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.symmetric(vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.forestGreen.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.emeraldGreen, width: 1.5),
              ),
              child: _buildListOption(
                context,
                icon: Icons.admin_panel_settings_rounded,
                color: AppColors.emeraldGreen,
                title: 'Admin Console',
                subtitle:
                    'Manage users, system metrics & audit logs (${user?.role})',
                onTap: () => AdminDashboardScreen.show(context),
              ),
            ),
          ],

          // Upgrade to Pro Promo Card
          if (!isPro)
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFFFFBEB), Color(0xFFFEF3C7)],
                ),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFFDE68A)),
                boxShadow: AppColors.subtleShadow,
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.goldAccent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.workspace_premium_rounded,
                      color: Colors.white,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.l10n.vertexDocsProPromo,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF92400E),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          context.l10n.unlockCloudVaultPromo,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFFB45309),
                          ),
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const UpgradeToProScreen(),
                        ),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFD97706),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      minimumSize: Size.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Text(
                      context.l10n.upgrade,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 16),

          // Core Management Section (STEP 5: Account settings, Team, Signatures, Workflows)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.surfaceCardColor(context),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.borderColor(context)),
              boxShadow: AppColors.subtleShadow,
            ),
            child: Column(
              children: [
                _buildListOption(
                  context,
                  icon: Icons.manage_accounts_rounded,
                  color: AppColors.primary,
                  title: context.l10n.accountSettings,
                  subtitle: context.l10n.accountSettingsDesc,
                  onTap: () => AccountSettingsScreen.show(context),
                ),
                Divider(
                  height: 1,
                  indent: 64,
                  color: AppColors.borderColor(context),
                ),
                _buildListOption(
                  context,
                  icon: Icons.people_alt_rounded,
                  color: const Color(0xFF0284C7),
                  title: context.l10n.teamWorkspace,
                  subtitle: context.l10n.teamWorkspaceDesc,
                  onTap: () => TeamManagementSheet.show(context),
                ),
                Divider(
                  height: 1,
                  indent: 64,
                  color: AppColors.borderColor(context),
                ),
                _buildListOption(
                  context,
                  icon: Icons.draw_rounded,
                  color: AppColors.primary,
                  title: context.l10n.signaturesStamps,
                  subtitle: context.l10n.signaturesStampsDesc,
                  onTap: () => SignaturesManagementSheet.show(context),
                ),
                Divider(
                  height: 1,
                  indent: 64,
                  color: AppColors.borderColor(context),
                ),
                _buildListOption(
                  context,
                  icon: Icons.alt_route_rounded,
                  color: const Color(0xFFD97706),
                  title: context.l10n.automatedWorkflows,
                  subtitle: context.l10n.automatedWorkflowsDesc,
                  onTap: () => WorkflowsManagementSheet.show(context),
                ),
                Divider(
                  height: 1,
                  indent: 64,
                  color: AppColors.borderColor(context),
                ),
                _buildListOption(
                  context,
                  icon: Icons.credit_card_rounded,
                  color: isPro ? AppColors.goldAccent : AppColors.secondary,
                  title: isPro
                      ? context.l10n.manageSubscription
                      : context.l10n.upgradeToPremium,
                  subtitle: isPro
                      ? context.l10n.billingCycleDesc
                      : context.l10n.comparePlansDesc,
                  onTap: () {
                    if (isPro) {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const ManageSubscriptionScreen(),
                        ),
                      );
                    } else {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const ComparePlansScreen(),
                        ),
                      );
                    }
                  },
                ),
                Divider(
                  height: 1,
                  indent: 64,
                  color: AppColors.borderColor(context),
                ),
                _buildListOption(
                  context,
                  icon: Icons.receipt_long_rounded,
                  color: const Color(0xFF0D9488),
                  title: context.l10n.paymentHistoryReceipts,
                  subtitle: context.l10n.paymentHistoryDesc,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const PaymentHistoryScreen(),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // System Diagnostics & Vault Status
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.surfaceCardColor(context),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.borderColor(context)),
              boxShadow: AppColors.subtleShadow,
            ),
            child: Column(
              children: [
                _buildListOption(
                  context,
                  icon: Icons.inventory_2_rounded,
                  color: const Color(0xFF059669),
                  title: context.l10n.localVaultStorageAllocation,
                  subtitle: context.l10n.usedOfDeviceQuota(
                    FileUtils.formatBytes(docProvider.actualVaultUsageBytes),
                  ),
                  onTap: () =>
                      _showStorageAllocationDetails(context, docProvider),
                ),
                Divider(
                  height: 1,
                  indent: 64,
                  color: AppColors.borderColor(context),
                ),
                _buildListOption(
                  context,
                  icon: Icons.security_rounded,
                  color: AppColors.primaryColor(context),
                  title: context.l10n.cryptographicSecurityPosture,
                  subtitle: context.l10n.securityPostureDesc,
                  onTap: () => _showSecurityStatusDetails(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Logout Action (STEP 5: Logout)
          Container(
            decoration: BoxDecoration(
              color: AppColors.surfaceCardColor(context),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.error.withValues(alpha: 0.2)),
            ),
            child: _buildListOption(
              context,
              icon: Icons.logout_rounded,
              color: AppColors.error,
              title: context.l10n.signOut,
              subtitle: context.l10n.signOutDesc,
              isDestructive: true,
              onTap: () => _confirmLogout(context),
            ),
          ),
          const SizedBox(height: 28),
        ],
      ),
    );
  }

  Widget _buildListOption(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool isDestructive = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: isDestructive
                          ? AppColors.error
                          : AppColors.textColor(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: isDestructive
                          ? AppColors.error.withValues(alpha: 0.7)
                          : AppColors.textSecondaryColor(context),
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.arrow_forward_ios_rounded,
              color: isDestructive
                  ? AppColors.error
                  : AppColors.textSecondaryColor(context),
              size: 16,
            ),
          ],
        ),
      ),
    );
  }
}
