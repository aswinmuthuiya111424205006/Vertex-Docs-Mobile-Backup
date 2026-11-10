import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
import '../../auth/providers/auth_provider.dart';
import '../../documents/providers/document_provider.dart';
import '../../subscription/screens/compare_plans_screen.dart';
import '../../subscription/screens/manage_subscription_screen.dart';
import '../../subscription/screens/upgrade_to_pro_screen.dart';
import '../../payments/presentation/screens/payment_history_screen.dart';
import 'account_settings_screen.dart';
import 'edit_profile_screen.dart';
import 'server_config_dialog.dart';
import 'signatures_management_sheet.dart';
import 'team_management_sheet.dart';
import 'workflows_management_sheet.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  void _confirmLogout(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.logout_rounded, color: AppColors.error),
            SizedBox(width: 10),
            Text('Sign Out?'),
          ],
        ),
        content: const Text(
          'Are you sure you want to sign out of Vertex Docs? You will need to log in again to access encrypted files.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              await context.read<AuthProvider>().logout();
              if (context.mounted) {
                Navigator.of(context)
                    .pushNamedAndRemoveUntil('/login', (route) => false);
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            child: const Text('Sign Out'),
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
                  const Text(
                    'Local Vault Allocation',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppColors.text,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                '${FileUtils.formatBytes(vaultBytes)} used of ${FileUtils.formatBytes(quotaBytes, 0)} Local Vault quota',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.text,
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
              _buildDetailRow('Used by Vertex Docs', FileUtils.formatBytes(vaultBytes)),
              const SizedBox(height: 6),
              _buildDetailRow('Remaining Local Quota', FileUtils.formatBytes(remainingBytes)),
              const SizedBox(height: 6),
              _buildDetailRow('Local Vault Quota', '${FileUtils.formatBytes(quotaBytes, 0)} (100 MiB)'),
              const SizedBox(height: 6),
              _buildDetailRow('PDF Documents', '$pdfCount ${pdfCount == 1 ? "file" : "files"}'),
              const SizedBox(height: 6),
              _buildDetailRow('Word Documents & Drafts', '$wordCount ${wordCount == 1 ? "file" : "files"}'),
              const SizedBox(height: 6),
              _buildDetailRow('Storage Location', 'App Documents Directory (Isolated Sandbox)'),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: const Text('Close'),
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
                  const Text(
                    'Cryptographic Security Status',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppColors.text,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _buildDetailRow('Transport Security', 'Strict REST JSON protocol (TLS)'),
              const SizedBox(height: 6),
              _buildDetailRow('Authentication', 'JWT Access Token with 15-min expiry'),
              const SizedBox(height: 6),
              _buildDetailRow('Token Storage', 'SHA-256 hashed refresh token in PostgreSQL'),
              const SizedBox(height: 6),
              _buildDetailRow('Local Storage', 'Flutter Secure Storage / Keystore'),
              const SizedBox(height: 6),
              _buildDetailRow('Database Principle', 'Least-privilege role vertex_docs_app'),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 4,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 5,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.text,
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
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Profile & Settings'),
        actions: [
          IconButton(
            tooltip: 'Server Connectivity Settings',
            icon: const Icon(Icons.dns_rounded, size: 20),
            onPressed: () => ServerConfigDialog.show(context),
          ),
        ],
      ),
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
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x1F000000),
                              blurRadius: 12,
                              offset: Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Center(
                          child: Text(
                            user?.displayName.isNotEmpty == true
                                ? user!.displayName[0].toUpperCase()
                                : 'V',
                            style: const TextStyle(
                              color: AppColors.primary,
                              fontSize: 26,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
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
                                user?.displayName ?? 'Vertex Docs User',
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
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: isPro ? AppColors.goldAccent : Colors.white.withValues(alpha: 0.25),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                isPro ? 'PRO' : 'FREE',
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
                  const Icon(Icons.edit_rounded, color: Colors.white70, size: 20),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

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
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Vertex Docs Pro',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF92400E),
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Unlock 5 GB Cloud Vault & Multi-Device Sync',
                          style: TextStyle(fontSize: 12, color: Color(0xFFB45309)),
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
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      minimumSize: Size.zero,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: const Text('Upgrade', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 16),

          // Core Management Section (STEP 5: Account settings, Team, Signatures, Workflows)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.border),
              boxShadow: AppColors.subtleShadow,
            ),
            child: Column(
              children: [
                _buildListOption(
                  icon: Icons.manage_accounts_rounded,
                  color: AppColors.primary,
                  title: 'Account Settings',
                  subtitle: 'Update full name, email & security preferences',
                  onTap: () => AccountSettingsScreen.show(context),
                ),
                const Divider(height: 1, indent: 64),
                _buildListOption(
                  icon: Icons.people_alt_rounded,
                  color: const Color(0xFF0284C7),
                  title: 'Team & Workspace',
                  subtitle: 'Collaborate with team members on PDF documents',
                  onTap: () => TeamManagementSheet.show(context),
                ),
                const Divider(height: 1, indent: 64),
                _buildListOption(
                  icon: Icons.draw_rounded,
                  color: const Color(0xFF7C3AED),
                  title: 'Signatures & Stamps',
                  subtitle: 'Manage digital signatures & certificate stamps',
                  onTap: () => SignaturesManagementSheet.show(context),
                ),
                const Divider(height: 1, indent: 64),
                _buildListOption(
                  icon: Icons.alt_route_rounded,
                  color: const Color(0xFFD97706),
                  title: 'Automated Workflows',
                  subtitle: 'Configure automated PDF optimization rules',
                  onTap: () => WorkflowsManagementSheet.show(context),
                ),
                const Divider(height: 1, indent: 64),
                _buildListOption(
                  icon: Icons.credit_card_rounded,
                  color: isPro ? AppColors.goldAccent : AppColors.secondary,
                  title: isPro ? 'Manage Subscription' : 'Upgrade to Premium',
                  subtitle: isPro
                      ? 'View billing cycle, invoices & plan details'
                      : 'Compare plans & activate 5 GB cloud vault',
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
                const Divider(height: 1, indent: 64),
                _buildListOption(
                  icon: Icons.receipt_long_rounded,
                  color: const Color(0xFF0D9488),
                  title: 'Payment History & Receipts',
                  subtitle: 'View Razorpay transactions, status and receipts',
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
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.border),
              boxShadow: AppColors.subtleShadow,
            ),
            child: Column(
              children: [
                _buildListOption(
                  icon: Icons.inventory_2_rounded,
                  color: const Color(0xFF059669),
                  title: 'Local Vault Storage Allocation',
                  subtitle: '${FileUtils.formatBytes(docProvider.actualVaultUsageBytes)} used of 100 MiB device quota',
                  onTap: () => _showStorageAllocationDetails(context, docProvider),
                ),
                const Divider(height: 1, indent: 64),
                _buildListOption(
                  icon: Icons.security_rounded,
                  color: AppColors.text,
                  title: 'Cryptographic Security Posture',
                  subtitle: 'AES-256 encryption, TLS transport & role isolation',
                  onTap: () => _showSecurityStatusDetails(context),
                ),
                const Divider(height: 1, indent: 64),
                _buildListOption(
                  icon: Icons.dns_rounded,
                  color: const Color(0xFF475569),
                  title: 'Backend API Connection',
                  subtitle: 'Configure or test server gateway connectivity',
                  onTap: () => ServerConfigDialog.show(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Logout Action (STEP 5: Logout)
          Container(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.error.withValues(alpha: 0.2)),
            ),
            child: _buildListOption(
              icon: Icons.logout_rounded,
              color: AppColors.error,
              title: 'Sign Out',
              subtitle: 'Disconnect account and lock Local Vault session',
              isDestructive: true,
              onTap: () => _confirmLogout(context),
            ),
          ),
          const SizedBox(height: 28),
        ],
      ),
    );
  }

  Widget _buildListOption({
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
                      color: isDestructive ? AppColors.error : AppColors.text,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: isDestructive
                          ? AppColors.error.withValues(alpha: 0.7)
                          : AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.arrow_forward_ios_rounded,
              color: isDestructive ? AppColors.error : AppColors.textMuted,
              size: 16,
            ),
          ],
        ),
      ),
    );
  }
}
