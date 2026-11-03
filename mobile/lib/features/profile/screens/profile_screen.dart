import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/utils/file_utils.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/screens/reset_password_screen.dart';
import '../../documents/providers/document_provider.dart';
import '../../subscription/screens/compare_plans_screen.dart';
import '../../subscription/screens/manage_subscription_screen.dart';
import '../../subscription/screens/upgrade_to_pro_screen.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  void _showEditProfile(BuildContext context) {
    final authProvider = context.read<AuthProvider>();
    final controller = TextEditingController(
      text: authProvider.currentUser?.fullName ?? '',
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Edit Profile'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Full Name',
            hintText: 'Enter your name',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final newName = controller.text.trim();
              if (newName.isNotEmpty) {
                await authProvider.updateLocalProfileName(newName);
              }
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Profile name updated.'),
                    backgroundColor: AppColors.success,
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.navyPrimary,
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _showChangePassword(BuildContext context) {
    final authProvider = context.read<AuthProvider>();
    final email = authProvider.currentUser?.email ?? '';

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.lock_reset_rounded, color: AppColors.royalBlue),
            SizedBox(width: 8),
            Text('Reset Password'),
          ],
        ),
        content: Text(
          'A single-use verification code can be dispatched to your account email ($email). Would you like to proceed with resetting your password?',
          style: const TextStyle(fontSize: 14, color: AppColors.textSecondary, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              if (email.isNotEmpty) {
                final res = await authProvider.forgotPassword(email: email);
                if (context.mounted) {
                  final devCode = res?['devCode']?.toString();
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (c) => ResetPasswordScreen(
                        email: email,
                        initialCode: devCode,
                      ),
                    ),
                  );
                }
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.navyPrimary,
            ),
            child: const Text('Send Verification Code'),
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
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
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
                    color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.inventory_2_rounded,
                    color: Color(0xFF0D9488),
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                const Text(
                  'Local Vault Allocation',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: AppColors.navyPrimary,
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
                color: AppColors.navyPrimary,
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
                  Color(0xFF0D9488),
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
                backgroundColor: AppColors.navyPrimary,
              ),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

  void _showSecurityStatusDetails(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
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
                    borderRadius: BorderRadius.circular(10),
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
                    color: AppColors.navyPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _buildDetailRow('Transport Security', 'Strict REST JSON protocol'),
            const SizedBox(height: 6),
            _buildDetailRow('Authentication', 'JWT Access Token with 15-min expiry'),
            const SizedBox(height: 6),
            _buildDetailRow('Token Storage', 'SHA-256 hashed refresh token in PostgreSQL'),
            const SizedBox(height: 6),
            _buildDetailRow('Local Storage', 'Flutter Secure Storage / Encrypted SharedPreferences'),
            const SizedBox(height: 6),
            _buildDetailRow('Database Principle', 'Least-privilege role vertex_docs_app'),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.navyPrimary,
              ),
              child: const Text('Dismiss'),
            ),
          ],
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
                color: AppColors.navyPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _confirmLogout(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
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

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final docProvider = context.watch<DocumentProvider>();
    final user = authProvider.currentUser;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Profile & Settings')),
      body: ListView(
        padding: const EdgeInsets.all(20.0),
        children: [
          // Profile Header Card
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppColors.navyPrimary, AppColors.royalBlue],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Center(
                    child: Text(
                      user?.displayName.isNotEmpty == true
                          ? user!.displayName[0].toUpperCase()
                          : 'V',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user?.displayName ?? 'Vertex Docs User',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navyPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        user?.email ?? 'user@example.com',
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.royalBlueSoft,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          user?.role ?? 'AUTHENTICATED USER',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: AppColors.royalBlue,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Edit Profile',
                  icon: const Icon(
                    Icons.edit_outlined,
                    color: AppColors.royalBlue,
                    size: 20,
                  ),
                  onPressed: () => _showEditProfile(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Subscription & Cloud Vault Section
          const Text(
            'Subscription & Cloud Vault',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          _buildSettingsGroup([
            _buildTile(
              icon: Icons.workspace_premium_rounded,
              color: const Color(0xFFF59E0B),
              title: user?.hasCloudAccess == true
                  ? 'Manage Pro Subscription'
                  : 'Upgrade to Vertex Pro',
              subtitle: user?.hasCloudAccess == true
                  ? '${user?.storagePlan ?? "PRO"} • 5 GB Cloud Vault Active'
                  : 'Free Tier (Local only) • Unlock 5 GB Cloud Vault',
              onTap: () {
                if (user?.hasCloudAccess == true) {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const ManageSubscriptionScreen(),
                    ),
                  );
                } else {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const UpgradeToProScreen(),
                    ),
                  );
                }
              },
            ),
            _buildTile(
              icon: Icons.compare_arrows_rounded,
              color: AppColors.royalBlue,
              title: 'Compare Subscription Plans',
              subtitle: 'Free vs. Pro feature and quota comparison',
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const ComparePlansScreen(),
                  ),
                );
              },
            ),
          ]),
          const SizedBox(height: 20),

          // Security & Vault Settings Section
          const Text(
            'Security & Vault',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          _buildSettingsGroup([
            _buildTile(
              icon: Icons.lock_reset_rounded,
              color: AppColors.royalBlue,
              title: 'Change Password',
              subtitle: 'Update your account secret credentials',
              onTap: () => _showChangePassword(context),
            ),
            _buildTile(
              icon: Icons.storage_rounded,
              color: const Color(0xFF0D9488),
              title: 'Storage Allocation',
              subtitle:
                  '${FileUtils.formatBytes(docProvider.totalStorageBytes)} used across ${docProvider.totalDocumentCount} files',
              onTap: () => _showStorageAllocationDetails(context, docProvider),
            ),
            _buildTile(
              icon: Icons.shield_rounded,
              color: AppColors.success,
              title: 'Security Status',
              subtitle: 'SHA-256 token hashing & JWT access token active',
              onTap: () => _showSecurityStatusDetails(context),
            ),
          ]),
          const SizedBox(height: 20),

          // Storage & Cache Maintenance
          const Text(
            'Storage & Maintenance',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          _buildSettingsGroup([
            _buildTile(
              icon: Icons.cached_rounded,
              color: AppColors.textSecondary,
              title: 'Clear Local Cache',
              subtitle: 'Purge transient preview cache and reload drafts',
              onTap: () async {
                await docProvider.loadDocuments();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Document cache refreshed.'),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              },
            ),
          ]),
          const SizedBox(height: 20),

          // About App
          const Text(
            'Application Information',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          _buildSettingsGroup([
            _buildTile(
              icon: Icons.info_outline_rounded,
              color: AppColors.navyPrimary,
              title: 'About Vertex Docs',
              subtitle:
                  'Version ${AppConstants.appVersion} • Built with Flutter & PostgreSQL 18',
              onTap: () {
                showAboutDialog(
                  context: context,
                  applicationName: 'Vertex Docs Mobile',
                  applicationVersion: AppConstants.appVersion,
                  applicationLegalese:
                      '© 2026 Vertex Docs. All rights reserved.',
                  children: const [
                    SizedBox(height: 12),
                    Text(
                      'Enterprise-grade mobile document management combining Microsoft Word style editing and iLovePDF document tools.',
                    ),
                  ],
                );
              },
            ),
          ]),
          const SizedBox(height: 24),

          // Logout Button
          OutlinedButton.icon(
            onPressed: () => _confirmLogout(context),
            icon: const Icon(Icons.logout_rounded, color: AppColors.error),
            label: const Text(
              'Sign Out of Account',
              style: TextStyle(
                color: AppColors.error,
                fontWeight: FontWeight.bold,
              ),
            ),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              side: const BorderSide(color: AppColors.error, width: 1.5),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildSettingsGroup(List<Widget> tiles) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x04081B3A),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(children: tiles),
    );
  }

  Widget _buildTile({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, color: color, size: 20),
      ),
      title: Text(
        title,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
      ),
      trailing: const Icon(
        Icons.arrow_forward_ios_rounded,
        size: 14,
        color: AppColors.textMuted,
      ),
      onTap: onTap,
    );
  }
}
