import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
import '../../auth/providers/auth_provider.dart';
import '../../documents/providers/document_provider.dart';
import '../providers/subscription_provider.dart';
import 'compare_plans_screen.dart';
import 'upgrade_to_pro_screen.dart';

class ManageSubscriptionScreen extends StatefulWidget {
  const ManageSubscriptionScreen({super.key});

  @override
  State<ManageSubscriptionScreen> createState() =>
      _ManageSubscriptionScreenState();
}

class _ManageSubscriptionScreenState extends State<ManageSubscriptionScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final subProvider = context.read<SubscriptionProvider>();
      subProvider.loadSubscription();
      subProvider.loadHistory();
    });
  }

  void _confirmCancelSubscription() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(
              Icons.warning_amber_rounded,
              color: Color(0xFFD97706),
              size: 24,
            ),
            SizedBox(width: 8),
            Text('Cancel Auto-Renewal'),
          ],
        ),
        content: const Text(
          'Are you sure you want to cancel subscription auto-renewal?\n\n'
          'Your existing cloud files and remaining paid days will be safely preserved. '
          'You can continue using Cloud Vault until the end of your billing period.',
          style: TextStyle(
            fontSize: 13,
            color: AppColors.textSecondary,
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Keep Subscription'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              final subProvider = context.read<SubscriptionProvider>();
              final success = await subProvider.cancelSubscription(
                reason: 'User requested cancellation in app',
              );
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      success
                          ? 'Auto-renewal cancelled. Cloud access remains active until the end of your billing cycle.'
                          : (subProvider.errorMessage ??
                                'Failed to cancel subscription.'),
                    ),
                    backgroundColor: success
                        ? AppColors.success
                        : AppColors.error,
                  ),
                );
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            child: const Text('Cancel Renewal'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final subProvider = context.watch<SubscriptionProvider>();
    final authProvider = context.watch<AuthProvider>();
    final docProvider = context.watch<DocumentProvider>();

    final subInfo = subProvider.subscriptionInfo;
    final user = authProvider.currentUser;

    final plan = subInfo?.subscriptionPlan ?? user?.storagePlan ?? 'FREE';
    final status =
        subInfo?.subscriptionStatus ?? user?.subscriptionStatus ?? 'FREE';
    final isFree = plan.toUpperCase() == 'FREE';
    final isActive = status.toUpperCase() == 'ACTIVE';
    final isCancelled = status.toUpperCase() == 'CANCELLED';
    final isExpired = subInfo?.isExpired ?? false;

    final quotaBytes =
        subInfo?.storageQuotaBytes ??
        user?.storageQuotaBytes ??
        docProvider.cloudVaultQuotaBytes;
    final usedBytes =
        subInfo?.storageUsedBytes ??
        user?.storageUsedBytes ??
        docProvider.cloudVaultUsedBytes;
    final remainingBytes =
        subInfo?.storageRemainingBytes ?? (quotaBytes - usedBytes);
    final usagePercent =
        subInfo?.storageUsagePercentage ??
        (quotaBytes > 0 ? (usedBytes / quotaBytes) * 100 : 0.0);

    final transactions = subProvider.transactions;

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(title: const Text('Manage Subscription')),
      body: subProvider.isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: () async {
                await subProvider.loadSubscription();
                await subProvider.loadHistory();
                await authProvider.refreshProfile();
              },
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  // Plan Overview Card
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: isFree
                            ? [AppColors.primary, const Color(0xFF1E3A8A)]
                            : [
                                const Color(0xFF0F172A),
                                const Color(0xFF1E3A8A),
                              ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x1410264B),
                          blurRadius: 12,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: isFree
                                        ? Colors.white.withValues(alpha: 0.15)
                                        : const Color(0xFFF59E0B)
                                              .withValues(alpha: 0.2),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    isFree
                                        ? Icons.storage_rounded
                                        : Icons.workspace_premium_rounded,
                                    color: isFree
                                        ? Colors.white
                                        : const Color(0xFFF59E0B),
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      isFree
                                          ? 'Free Plan'
                                          : (plan == 'PRO_YEARLY'
                                                ? 'Pro Yearly'
                                                : 'Pro Monthly'),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      isFree
                                          ? 'Local Device Storage'
                                          : '5 GB Cloud Vault Storage',
                                      style: const TextStyle(
                                        color: Color(0xFFBAE6FD),
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            _buildStatusBadge(status, isExpired),
                          ],
                        ),
                        const SizedBox(height: 18),

                        // Expiry / Renewal date details
                        if (!isFree) ...[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Renewal / Expiry Date',
                                    style: TextStyle(
                                      color: Color(0xFF94A3B8),
                                      fontSize: 11,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    subInfo?.subscriptionEndDate != null
                                        ? subInfo!.subscriptionEndDate!
                                              .split('T')
                                              .first
                                        : 'Active',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                              if (subInfo?.daysRemaining != null &&
                                  subInfo!.daysRemaining > 0)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    '${subInfo.daysRemaining} days left',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 14),
                        ],

                        // CTA Buttons inside card
                        if (isFree || isExpired) ...[
                          ElevatedButton.icon(
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => const UpgradeToProScreen(),
                                ),
                              );
                            },
                            icon: const Icon(
                              Icons.bolt_rounded,
                              color: Color(0xFF08142F),
                              size: 18,
                            ),
                            label: Text(
                              isExpired ? 'Renew Pro Now' : 'Upgrade to Pro',
                              style: const TextStyle(
                                color: Color(0xFF08142F),
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFF59E0B),
                              minimumSize: const Size.fromHeight(40),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ] else if (isActive) ...[
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            const UpgradeToProScreen(),
                                      ),
                                    );
                                  },
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    side: const BorderSide(
                                      color: Colors.white38,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  child: const Text('Change Plan'),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: _confirmCancelSubscription,
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFFFCA5A5),
                                    side: const BorderSide(
                                      color: Color(0xFFFCA5A5),
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  child: const Text('Cancel Renewal'),
                                ),
                              ),
                            ],
                          ),
                        ] else if (isCancelled) ...[
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Text(
                              'Auto-renewal cancelled. You can continue using Cloud Vault until the expiration date above.',
                              style: TextStyle(
                                color: Color(0xFFE2E8F0),
                                fontSize: 11,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Cloud Vault Usage Gauge (if Pro)
                  if (!isFree) ...[
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceCardColor(context),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppColors.borderColor(context),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Cloud Vault Usage',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textColor(context),
                                ),
                              ),
                              Text(
                                '${usagePercent.toStringAsFixed(1)}%',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.accentViolet,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: quotaBytes > 0
                                  ? (usedBytes / quotaBytes).clamp(0.01, 1.0)
                                  : 0.0,
                              minHeight: 8,
                              backgroundColor: AppColors.borderSubtle,
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                AppColors.accentViolet,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${FileUtils.formatBytes(usedBytes)} of ${FileUtils.formatBytes(quotaBytes)} used',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textSecondaryColor(context),
                                ),
                              ),
                              Text(
                                '${FileUtils.formatBytes(remainingBytes)} free',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textSecondaryColor(context),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],

                  // Quick Action Links
                  Container(
                    decoration: BoxDecoration(
                      color: AppColors.surfaceCardColor(context),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.borderColor(context)),
                    ),
                    child: Column(
                      children: [
                        ListTile(
                          leading: const Icon(
                            Icons.compare_arrows_rounded,
                            color: AppColors.accentViolet,
                          ),
                          title: Text(
                            'Compare All Plans',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textColor(context),
                            ),
                          ),
                          subtitle: Text(
                            'Review differences between Free and Pro tiers',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondaryColor(context),
                            ),
                          ),
                          trailing: Icon(
                            Icons.chevron_right_rounded,
                            color: AppColors.textSecondaryColor(context),
                          ),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const ComparePlansScreen(),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Billing & Payment History
                  Text(
                    'Billing & Transaction History',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primaryColor(context),
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (transactions.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceCardColor(context),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppColors.borderColor(context),
                        ),
                      ),
                      child: Center(
                        child: Text(
                          'No billing transactions recorded yet.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondaryColor(context),
                          ),
                        ),
                      ),
                    )
                  else
                    ...transactions.map((tx) {
                      final dateStr = tx.createdAt.isNotEmpty
                          ? tx.createdAt.split('T').first
                          : 'Recent';
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceCardColor(context),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: AppColors.borderColor(context),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: tx.isSuccess
                                    ? AppColors.successSoft
                                    : AppColors.errorSoft,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                tx.isSuccess
                                    ? Icons.check_rounded
                                    : Icons.close_rounded,
                                size: 16,
                                color: tx.isSuccess
                                    ? AppColors.success
                                    : AppColors.error,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tx.planName,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textColor(context),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Order: ${tx.orderId} • $dateStr',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: AppColors.textSecondaryColor(
                                        context,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  '₹${tx.amount}',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.primaryColor(context),
                                  ),
                                ),
                                Text(
                                  tx.status,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: tx.isSuccess
                                        ? AppColors.success
                                        : AppColors.error,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    }),
                ],
              ),
            ),
    );
  }

  static Widget _buildStatusBadge(String status, bool isExpired) {
    Color bg = AppColors.borderSubtle;
    Color fg = AppColors.textSecondary;
    String label = status;

    if (isExpired || status == 'EXPIRED') {
      bg = AppColors.errorSoft;
      fg = AppColors.error;
      label = 'EXPIRED';
    } else if (status == 'ACTIVE') {
      bg = AppColors.successSoft;
      fg = AppColors.success;
      label = 'ACTIVE';
    } else if (status == 'CANCELLED') {
      bg = const Color(0xFFFEF3C7);
      fg = const Color(0xFFB45309);
      label = 'CANCELLED';
    } else if (status == 'FREE') {
      bg = Colors.white.withValues(alpha: 0.15);
      fg = Colors.white;
      label = 'FREE';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}
