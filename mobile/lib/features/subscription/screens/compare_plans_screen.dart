import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import 'upgrade_to_pro_screen.dart';

class ComparePlansScreen extends StatelessWidget {
  const ComparePlansScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(title: const Text('Compare Plans')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Header Card
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        gradient: AppColors.heroGradient,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Vertex Docs Tiers',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          SizedBox(height: 6),
                          Text(
                            'Compare features between Free and Vertex Docs Pro plans to find the right setup for your document needs.',
                            style: TextStyle(
                              color: Color(0xFFBAE6FD),
                              fontSize: 13,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Comparison Table Container
                    Container(
                      decoration: BoxDecoration(
                        color: AppColors.surfaceCardColor(context),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppColors.borderColor(context),
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x0610264B),
                            blurRadius: 10,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          // Table Header
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? AppColors.darkSecondaryCard
                                  : const Color(0xFFF8FAFC),
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(16),
                              ),
                              border: Border(
                                bottom: BorderSide(
                                  color: AppColors.borderColor(context),
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  flex: 4,
                                  child: Text(
                                    'Feature',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textColor(context),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  flex: 3,
                                  child: Text(
                                    'Free (₹0)',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textSecondaryColor(
                                        context,
                                      ),
                                    ),
                                  ),
                                ),
                                const Expanded(
                                  flex: 3,
                                  child: Text(
                                    'Pro (₹49/mo)',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.accentViolet,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // Table Rows
                          _buildTableRow(
                            context,
                            'Local Vault Storage',
                            'Yes',
                            'Yes',
                          ),
                          _buildTableRow(
                            context,
                            'Cloud Vault Storage',
                            'No',
                            '5 GB',
                            proHighlight: true,
                          ),
                          _buildTableRow(
                            context,
                            'Cloud Backup',
                            'No',
                            'Yes',
                            proHighlight: true,
                          ),
                          _buildTableRow(
                            context,
                            'Multi-Device Sync',
                            'No',
                            'Yes',
                            proHighlight: true,
                          ),
                          _buildTableRow(
                            context,
                            'Multiple Devices Access',
                            'No',
                            'Yes',
                            proHighlight: true,
                          ),
                          _buildTableRow(
                            context,
                            'Word Document Editor',
                            'Yes',
                            'Yes',
                          ),
                          _buildTableRow(
                            context,
                            'PDF Merging & Tools',
                            'Yes',
                            'Yes',
                          ),
                          _buildTableRow(
                            context,
                            'Private File Encryption',
                            'Yes',
                            'Yes',
                          ),
                          _buildTableRow(
                            context,
                            'Preserve Files On Expiry',
                            'Yes',
                            'Yes',
                          ),
                          _buildTableRow(
                            context,
                            'Priority Customer Support',
                            'No',
                            'Yes',
                            isLast: true,
                            proHighlight: true,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Storage Policy Guarantee Card
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppColors.darkSecondaryCard
                            : const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isDark
                              ? const Color(0xFF2B3A6C)
                              : const Color(0xFFBFDBFE),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.verified_user_rounded,
                            color: AppColors.accentViolet,
                            size: 22,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Vertex Docs Storage Guarantee',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primaryColor(context),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Your local documents never consume cloud quota. If your Pro subscription expires, all your uploaded cloud files are safely preserved and remain accessible for viewing and downloading.',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isDark
                                        ? const Color(0xFFBAE6FD)
                                        : const Color(0xFF1E3A8A),
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Upgrade Footer
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: BoxDecoration(
                color: AppColors.surfaceCardColor(context),
                border: Border(
                  top: BorderSide(color: AppColors.borderColor(context)),
                ),
              ),
              child: ElevatedButton(
                onPressed: () {
                  Navigator.of(context).pushReplacement(
                    MaterialPageRoute(
                      builder: (_) => const UpgradeToProScreen(),
                    ),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryColor(context),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.workspace_premium_rounded,
                      color: Color(0xFFF59E0B),
                      size: 20,
                    ),
                    SizedBox(width: 8),
                    Text(
                      'Upgrade to Vertex Pro',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _buildTableRow(
    BuildContext context,
    String feature,
    String freeValue,
    String proValue, {
    bool isLast = false,
    bool proHighlight = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      decoration: BoxDecoration(
        border: isLast
            ? null
            : Border(bottom: BorderSide(color: AppColors.borderColor(context))),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Text(
              feature,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppColors.textColor(context),
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Center(
              child: _buildValueIndicator(context, freeValue, isPro: false),
            ),
          ),
          Expanded(
            flex: 3,
            child: Center(
              child: _buildValueIndicator(
                context,
                proValue,
                isPro: true,
                highlight: proHighlight,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Widget _buildValueIndicator(
    BuildContext context,
    String val, {
    required bool isPro,
    bool highlight = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (val == 'Yes') {
      return Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color:
              (isPro
                      ? AppColors.accentViolet
                      : (isDark
                            ? const Color(0xFF8E87A5)
                            : const Color(0xFF64748B)))
                  .withValues(alpha: 0.15),
          shape: BoxShape.circle,
        ),
        child: Icon(
          Icons.check_rounded,
          size: 14,
          color: isPro
              ? AppColors.accentViolet
              : (isDark ? const Color(0xFFB9B3CB) : const Color(0xFF64748B)),
        ),
      );
    }
    if (val == 'No') {
      return Text(
        '—',
        style: TextStyle(
          color: AppColors.textSecondaryColor(context),
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: highlight
            ? (isDark ? AppColors.forestGreen : AppColors.primarySoft)
            : (isDark ? AppColors.darkSurfaceMuted : const Color(0xFFF1F5F9)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        val,
        style: TextStyle(
          color: highlight
              ? (isDark ? AppColors.neonGreen : AppColors.primary)
              : AppColors.textSecondaryColor(context),
          fontSize: 11,
          fontWeight: highlight ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    );
  }
}
