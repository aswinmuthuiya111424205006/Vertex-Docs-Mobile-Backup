import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/jm_editor_theme.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/providers/document_provider.dart';
import '../../payments/presentation/screens/payment_screen.dart';
import '../models/subscription_plan_model.dart';
import '../providers/subscription_provider.dart';

/// Screen displayed when user reaches or approaches 100 MB local allowance,
/// or explicitly chooses to upgrade to cloud storage.
/// Fetches trusted pricing from backend and connects to the existing Razorpay flow.
class CloudStorageUpgradeScreen extends StatefulWidget {
  const CloudStorageUpgradeScreen({super.key});

  @override
  State<CloudStorageUpgradeScreen> createState() =>
      _CloudStorageUpgradeScreenState();
}

class _CloudStorageUpgradeScreenState extends State<CloudStorageUpgradeScreen> {
  String _selectedPlanId = 'PRO_YEARLY';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final subProvider = context.read<SubscriptionProvider>();
      if (subProvider.plans.isEmpty) {
        subProvider.loadPlans();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final docProvider = context.watch<DocumentProvider>();
    final subProvider = context.watch<SubscriptionProvider>();

    final localUsageBytes = docProvider.actualVaultUsageBytes;
    final localQuotaBytes = docProvider.localVaultQuotaBytes;
    final usagePercent = docProvider.localVaultUsagePercent;

    final plans = subProvider.plans.where((p) => !p.isFree).toList();

    final selectedPlan = plans.firstWhere(
      (p) => p.id == _selectedPlanId,
      orElse: () => plans.isNotEmpty
          ? plans.first
          : const SubscriptionPlanModel(
              id: 'PRO_YEARLY',
              name: 'Pro Yearly',
              description: 'Annual cloud storage',
              price: 499,
              pricePaise: 49900,
              currency: 'INR',
              billingCycle: 'YEARLY',
              durationDays: 365,
              storageQuotaBytes: 5368709120, // 5 GB
              storageQuotaLabel: '5 GB Cloud Vault',
            ),
    );

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(
        title: const Text('Cloud Storage Upgrade'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Current Storage Status Card
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: JmEditorTheme.surfaceMuted,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: JmEditorTheme.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: JmEditorTheme.forestGreen.withValues(
                              alpha: 0.1,
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.phone_android_rounded,
                            color: JmEditorTheme.forestGreen,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'Current Device Storage',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: JmEditorTheme.forestGreen,
                            ),
                          ),
                        ),
                        Text(
                          '${usagePercent.toStringAsFixed(0)}% Used',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: usagePercent >= 90
                                ? AppColors.error
                                : JmEditorTheme.emerald,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: (usagePercent / 100.0).clamp(0.0, 1.0),
                        minHeight: 8,
                        backgroundColor: Colors.grey.shade200,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          usagePercent >= 90
                              ? AppColors.error
                              : (usagePercent >= 80
                                    ? Colors.amber.shade700
                                    : JmEditorTheme.emerald),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Used: ${FileUtils.formatBytes(localUsageBytes)}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: JmEditorTheme.textMuted,
                          ),
                        ),
                        Text(
                          'Local Allowance: ${FileUtils.formatBytes(localQuotaBytes)}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // 2. Cloud Benefits Header & Banner
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [JmEditorTheme.forestGreen, JmEditorTheme.emerald],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.2),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.cloud_done_rounded,
                            color: Colors.white,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Text(
                            'Expand to 5 GB Cloud Vault',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Store over 50x more documents, sync automatically across all your devices, and secure your files with private cloud backup.',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // 3. Feature Bullet Points
              _buildFeatureRow(
                Icons.all_inclusive_rounded,
                '5 GB Secure Cloud Storage',
                'Expand from 100 MB device limit',
              ),
              _buildFeatureRow(
                Icons.devices_rounded,
                'Multi-Device Access',
                'Access your documents from phone, tablet, and web',
              ),
              _buildFeatureRow(
                Icons.shield_rounded,
                'Local Copy Preservation',
                'Your local files are never deleted on cloud sync',
              ),
              _buildFeatureRow(
                Icons.sync_rounded,
                'Optional Move-to-Cloud',
                'Full control: choose exactly which files to upload',
              ),
              const SizedBox(height: 24),

              // 4. Subscription Plan Selector (Fetched from backend)
              const Text(
                'Select Cloud Subscription Plan',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: JmEditorTheme.forestGreen,
                ),
              ),
              const SizedBox(height: 12),

              if (plans.isEmpty)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: CircularProgressIndicator(),
                  ),
                )
              else
                Column(
                  children: plans.map((plan) {
                    final isSelected = plan.id == _selectedPlanId;
                    return GestureDetector(
                      onTap: () {
                        setState(() => _selectedPlanId = plan.id);
                        subProvider.selectPlan(plan);
                      },
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? JmEditorTheme.emerald.withValues(alpha: 0.08)
                              : JmEditorTheme.surfaceMuted,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isSelected
                                ? JmEditorTheme.emerald
                                : JmEditorTheme.border,
                            width: isSelected ? 2 : 1,
                          ),
                        ),
                        child: Row(
                          children: [
                            Radio<String>(
                              value: plan.id,
                              // ignore: deprecated_member_use
                              groupValue: _selectedPlanId,
                              activeColor: JmEditorTheme.emerald,
                              // ignore: deprecated_member_use
                              onChanged: (val) {
                                if (val != null) {
                                  setState(() => _selectedPlanId = val);
                                  subProvider.selectPlan(plan);
                                }
                              },
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        plan.name,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 15,
                                        ),
                                      ),
                                      if (plan.isYearly) ...[
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: JmEditorTheme.forestGreen,
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                          ),
                                          child: const Text(
                                            'BEST VALUE',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 9,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    plan.storageQuotaLabel,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: JmEditorTheme.emerald,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  plan.formattedPrice,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                    color: JmEditorTheme.forestGreen,
                                  ),
                                ),
                                Text(
                                  plan.isYearly ? '/year' : '/month',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: JmEditorTheme.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),

              const SizedBox(height: 20),

              // 5. Upgrade Action Button
              ElevatedButton.icon(
                onPressed: () {
                  subProvider.selectPlan(selectedPlan);
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          RazorpayPaymentScreen(selectedPlan: selectedPlan),
                    ),
                  );
                },
                icon: const Icon(
                  Icons.payment_rounded,
                  size: 20,
                  color: Colors.white,
                ),
                label: Text(
                  'Upgrade Now • ${selectedPlan.formattedPrice}',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: Colors.white,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: JmEditorTheme.forestGreen,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
              ),
              const SizedBox(height: 12),
              const Center(
                child: Text(
                  'Secure payment verified via backend • Cancel anytime',
                  style: TextStyle(
                    fontSize: 11,
                    color: JmEditorTheme.textMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFeatureRow(IconData icon, String title, String subtitle) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: JmEditorTheme.emerald.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: JmEditorTheme.emerald, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 11,
                    color: JmEditorTheme.textMuted,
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
