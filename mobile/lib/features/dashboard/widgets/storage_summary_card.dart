import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/theme/app_radius.dart';
import '../../../core/utils/file_utils.dart';
import '../../auth/providers/auth_provider.dart';
import '../../documents/providers/document_provider.dart';
import '../../subscription/screens/subscription_expired_screen.dart';
import '../../subscription/screens/upgrade_to_pro_screen.dart';

class StorageSummaryCard extends StatelessWidget {
  const StorageSummaryCard({super.key});

  @override
  Widget build(BuildContext context) {
    final docProvider = context.watch<DocumentProvider>();
    final authProvider = context.watch<AuthProvider>();

    final user = authProvider.currentUser;
    final hasCloudAccess =
        docProvider.hasCloudAccess || (user != null && user.hasCloudAccess);
    final isExpired =
        user?.isSubscriptionExpired == true ||
        docProvider.cloudUsage?.subscriptionStatus == 'EXPIRED';

    // EXPIRED Member: Show Local Vault + Expired Renewal Banner
    if (isExpired) {
      return Column(
        children: [
          _buildLocalVaultCard(context, docProvider),
          const SizedBox(height: 14),
          _buildSubscriptionExpiredNoticeCard(context, docProvider),
        ],
      );
    }

    // FREE Member: Display Local Vault Storage + Upgrade to Pro Promotional Card (NO cloud usage card)
    if (!hasCloudAccess) {
      return Column(
        children: [
          _buildLocalVaultCard(context, docProvider),
          const SizedBox(height: 14),
          _buildUpgradeToProPromoCard(context),
        ],
      );
    }

    // PRO Member: Display BOTH Local Vault Storage and Cloud Vault Storage cards
    return Column(
      children: [
        // Card 1: Local Vault Storage
        _buildLocalVaultCard(context, docProvider),
        const SizedBox(height: 14),

        // Card 2: Cloud Vault Storage
        _buildCloudVaultCard(context, docProvider, user?.storagePlan),
      ],
    );
  }

  Widget _buildLocalVaultCard(
    BuildContext context,
    DocumentProvider docProvider,
  ) {
    final vaultBytes = docProvider.actualVaultUsageBytes;
    final localCount = docProvider.localDocumentCount;
    final pdfCount = docProvider.pdfDocumentCount;
    final wordCount = docProvider.wordDocumentCount;
    final quotaBytes = docProvider.localVaultQuotaBytes;
    final remainingBytes = docProvider.localVaultRemainingBytes;
    final usagePercent = docProvider.localVaultUsagePercent;
    final progress = quotaBytes > 0
        ? (vaultBytes / quotaBytes).clamp(0.005, 1.0)
        : 0.005;
    final isQuotaExceeded = docProvider.isLocalVaultQuotaExceeded;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.15),
          width: 1.0,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1817152D),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header Row
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.phone_android_rounded,
                  color: Colors.white,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.localVaultStorage,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                    Text(
                      context.l10n.appPrivateDeviceMemory,
                      style: const TextStyle(
                        color: Color(0xFFC7CDDE),
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
                child: Text(
                  context.l10n.filesCount(localCount),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                icon: const Icon(
                  Icons.refresh_rounded,
                  color: Colors.white70,
                  size: 18,
                ),
                tooltip: context.l10n.refreshStorageInfo,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () => docProvider.refreshStorageMetrics(),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Total Local Vault Storage Used & Percentage
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                context.l10n.usedText(FileUtils.formatBytes(vaultBytes)),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
              Text(
                context.l10n.percentUsedText(usagePercent.toStringAsFixed(1)),
                style: const TextStyle(
                  color: Color(0xFFC7CDDE),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Storage Progress Bar
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              backgroundColor: Colors.white.withValues(alpha: 0.22),
              valueColor: AlwaysStoppedAnimation<Color>(
                isQuotaExceeded
                    ? AppColors.error
                    : usagePercent > 80
                    ? AppColors.warning
                    : const Color(0xFF4ADE80),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Remaining Quota & Local Vault Limit (Wrap prevents truncation)
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 4,
              children: [
                Text(
                  context.l10n.remainingQuotaText(
                    FileUtils.formatBytes(remainingBytes),
                  ),
                  style: const TextStyle(
                    color: Color(0xFFE2F0E8),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  context.l10n.localVaultQuotaLabel(
                    FileUtils.formatBytes(quotaBytes, 0),
                  ),
                  style: const TextStyle(
                    color: Color(0xFFD1E7DA),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Local Breakdown & Zero Cloud Quota Impact Notice
          Wrap(
            spacing: 12,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(
                      color: AppColors.pdfRed,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    context.l10n.pdfCountLabel(pdfCount),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.88),
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(
                      color: AppColors.cloudAccent,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    context.l10n.wordCountLabel(wordCount),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.88),
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.offline_pin_outlined,
                      color: Color(0xFF86EFAC),
                      size: 12,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      context.l10n.zeroCloudQuotaImpact,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  context.l10n.usedByVertexDocs,
                  style: const TextStyle(
                    color: Color(0xFFE0E7FF),
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),

          // Graceful quota exceeded warning banner
          if (isQuotaExceeded) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0x33EF4444),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0x66EF4444)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: Color(0xFFFCA5A5),
                    size: 16,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      context.l10n.localVaultQuotaExceeded,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCloudVaultCard(
    BuildContext context,
    DocumentProvider docProvider,
    String? userPlan,
  ) {
    final usedBytes = docProvider.cloudVaultUsedBytes;
    final quotaBytes = docProvider.cloudVaultQuotaBytes;
    final remainingBytes = docProvider.cloudVaultRemainingBytes;
    final percent = docProvider.cloudVaultUsagePercent;
    final progress = quotaBytes > 0
        ? (usedBytes / quotaBytes).clamp(0.01, 1.0)
        : 0.01;
    final cloudCount = docProvider.cloudDocumentCount;
    final plan = userPlan ?? docProvider.cloudUsage?.plan ?? 'SUBSCRIPTION';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0A241A), Color(0xFF123A29)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(
          color: AppColors.darkPrimary.withValues(alpha: 0.45),
          width: 1.0,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x18071B14),
            blurRadius: 14,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header Row
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.darkPrimary.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.cloud_done_rounded,
                  color: Color(0xFF4ADE80),
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.cloudVaultStorage,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                    Text(
                      context.l10n.cloudVaultQuotaSubtitle(
                        plan,
                        FileUtils.formatBytes(quotaBytes),
                      ),
                      style: const TextStyle(
                        color: Color(0xFFB8C9BF),
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(
                  Icons.refresh_rounded,
                  color: Colors.white70,
                  size: 18,
                ),
                tooltip: context.l10n.refreshCloudUsage,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () => docProvider.refreshCloudUsage(),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Usage & Percentage
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                context.l10n.ofQuotaText(
                  FileUtils.formatBytes(usedBytes),
                  FileUtils.formatBytes(quotaBytes),
                ),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
              Text(
                '${percent.toStringAsFixed(1)}%',
                style: const TextStyle(
                  color: Color(0xFF4ADE80),
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Progress Bar
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress,
              backgroundColor: Colors.white.withValues(alpha: 0.18),
              valueColor: AlwaysStoppedAnimation<Color>(
                percent > 90 ? AppColors.error : const Color(0xFF4ADE80),
              ),
              minHeight: 7,
            ),
          ),
          const SizedBox(height: 12),

          // Details Row
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Text(
                  context.l10n.remainingQuotaText(
                    FileUtils.formatBytes(remainingBytes),
                  ),
                  style: const TextStyle(
                    color: Color(0xFFB8C9BF),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.darkPrimary.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    context.l10n.cloudDocsCount(cloudCount),
                    style: const TextStyle(
                      color: Color(0xFFD1FAE5),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUpgradeToProPromoCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0D281D), Color(0xFF123A29)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.darkBorder, width: 1.2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x18071B14),
            blurRadius: 16,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFF59E0B), Color(0xFFD97706)],
                  ),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.workspace_premium_rounded,
                  color: Colors.white,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.getCloudVault5Gb,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                      ),
                    ),
                    Text(
                      context.l10n.multiDeviceAccessCloudBackup,
                      style: const TextStyle(
                        color: Color(0xFFB8C9BF),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.45),
                  ),
                ),
                child: const Text(
                  '₹49/mo',
                  style: TextStyle(
                    color: Color(0xFFFDE68A),
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            context.l10n.cloudVaultPromoDesc,
            style: const TextStyle(
              color: Color(0xFFB8C9BF),
              fontSize: 12,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const UpgradeToProScreen(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.bolt_rounded, size: 16),
                  label: Text(
                    context.l10n.upgradeToPro,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.darkPrimary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.button),
                    ),
                    elevation: 0,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSubscriptionExpiredNoticeCard(
    BuildContext context,
    DocumentProvider docProvider,
  ) {
    final isDark = AppColors.isDarkMode(context);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF241A08) : const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(
          color: isDark ? const Color(0xFF78350F) : const Color(0xFFFDE68A),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.history_toggle_off_rounded,
                color: Color(0xFFF59E0B),
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  context.l10n.proSubscriptionExpired,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? const Color(0xFFFDE68A)
                        : const Color(0xFF92400E),
                  ),
                ),
              ),
              TextButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const SubscriptionExpiredScreen(),
                    ),
                  );
                },
                child: Text(
                  context.l10n.details,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            context.l10n.proSubscriptionExpiredDesc,
            style: TextStyle(
              fontSize: 11,
              color: isDark ? const Color(0xFFFCD34D) : const Color(0xFF78350F),
              height: 1.35,
            ),
          ),
          const SizedBox(height: 10),
          ElevatedButton(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const UpgradeToProScreen()),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD97706),
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(38),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.button),
              ),
            ),
            child: Text(
              context.l10n.renewSubscription,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
