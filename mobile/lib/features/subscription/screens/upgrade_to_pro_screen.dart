import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../models/subscription_plan_model.dart';
import '../providers/subscription_provider.dart';
import 'compare_plans_screen.dart';
import '../services/in_app_purchase_service.dart';
import '../../payments/presentation/screens/payment_screen.dart';
import '../../profile/screens/server_config_dialog.dart';

class UpgradeToProScreen extends StatefulWidget {
  const UpgradeToProScreen({super.key});

  @override
  State<UpgradeToProScreen> createState() => _UpgradeToProScreenState();
}

class _UpgradeToProScreenState extends State<UpgradeToProScreen> {
  String _selectedPlanId = 'PRO_YEARLY';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final subProvider = context.read<SubscriptionProvider>();
      subProvider.loadPlans();
      if (subProvider.selectedPlan != null) {
        setState(() {
          _selectedPlanId = subProvider.selectedPlan!.id;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final subProvider = context.watch<SubscriptionProvider>();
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
              storageQuotaBytes: 5368709120,
              storageQuotaLabel: '5 GB Cloud Vault',
            ),
    );

    return Scaffold(
      backgroundColor: AppColors.darkBackground,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          IconButton(
            icon: const Icon(
              Icons.dns_rounded,
              color: Colors.white70,
              size: 20,
            ),
            tooltip: 'Server Connectivity Settings',
            onPressed: () async {
              final sub = context.read<SubscriptionProvider>();
              await ServerConfigDialog.show(context);
              if (mounted) {
                sub.loadPlans();
              }
            },
          ),
          TextButton(
            onPressed: () async {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Checking Google Play / App Store for active purchases...',
                  ),
                  behavior: SnackBarBehavior.floating,
                ),
              );
              await InAppPurchaseService.restorePurchases();
            },
            child: const Text(
              'Restore',
              style: TextStyle(
                color: Color(0xFFCBD5E1),
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          TextButton.icon(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const ComparePlansScreen()),
              );
            },
            icon: const Icon(
              Icons.compare_arrows_rounded,
              color: Color(0xFF93C5FD),
              size: 18,
            ),
            label: const Text(
              'Compare Plans',
              style: TextStyle(
                color: Color(0xFF93C5FD),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                child: Column(
                  children: [
                    // Glowing Crown Badge
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFFF59E0B), Color(0xFFD97706)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFFF59E0B)
                                .withValues(alpha: 0.4),
                            blurRadius: 20,
                            spreadRadius: 4,
                          ),
                        ],
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.workspace_premium_rounded,
                          color: Colors.white,
                          size: 40,
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),

                    // Title & Subtitle
                    const Text(
                      'Upgrade to Vertex Pro',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Unlock 5 GB Cloud Vault, seamless multi-device synchronization, and secure document backups.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 14,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Plan Selection Cards (Monthly vs Yearly)
                    if (plans.isNotEmpty)
                      Row(
                        children: plans.map((plan) {
                          final isSelected = plan.id == _selectedPlanId;
                          final isYearly = plan.isYearly;

                          return Expanded(
                            child: GestureDetector(
                              onTap: () {
                                setState(() {
                                  _selectedPlanId = plan.id;
                                });
                                subProvider.selectPlan(plan);
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                margin: EdgeInsets.only(
                                  right: isYearly ? 0 : 8,
                                  left: isYearly ? 8 : 0,
                                ),
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? const Color(0xFF281C56)
                                      : const Color(0xFF1E1B38),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: isSelected
                                        ? AppColors.primary
                                        : const Color(0xFF322E58),
                                    width: isSelected ? 2 : 1,
                                  ),
                                  boxShadow: isSelected
                                      ? [
                                          BoxShadow(
                                            color: AppColors.primary.withValues(
                                              alpha: 0.35,
                                            ),
                                            blurRadius: 12,
                                            offset: const Offset(0, 4),
                                          ),
                                        ]
                                      : null,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (plan.savingsBadge != null)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        margin: const EdgeInsets.only(
                                          bottom: 8,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF59E0B),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: Text(
                                          plan.savingsBadge!,
                                          style: const TextStyle(
                                            color: Color(0xFF08142F),
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      )
                                    else
                                      const SizedBox(height: 21),
                                    Text(
                                      plan.billingCycle == 'YEARLY'
                                          ? 'Annual Billing'
                                          : 'Monthly Billing',
                                      style: TextStyle(
                                        color: isSelected
                                            ? const Color(0xFFBAE6FD)
                                            : const Color(0xFF94A3B8),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.baseline,
                                      textBaseline: TextBaseline.alphabetic,
                                      children: [
                                        Text(
                                          '₹${plan.price}',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 24,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        Text(
                                          plan.billingCycle == 'YEARLY'
                                              ? '/yr'
                                              : '/mo',
                                          style: const TextStyle(
                                            color: Color(0xFF94A3B8),
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      plan.billingCycle == 'YEARLY'
                                          ? 'Just ₹41.5/month'
                                          : 'Billed monthly',
                                      style: const TextStyle(
                                        color: Color(0xFF64748B),
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    const SizedBox(height: 28),

                    // Feature List
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F2148),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFF1E293B)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(
                                Icons.check_circle_rounded,
                                color: Color(0xFF38BDF8),
                                size: 20,
                              ),
                              SizedBox(width: 10),
                              Text(
                                'Pro Plan Features',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          _buildFeatureItem(
                            '5 GB Cloud Vault Storage',
                            'Store thousands of documents safely in the cloud with private encryption.',
                          ),
                          _buildFeatureItem(
                            'Automatic Cloud Backup & Sync',
                            'Changes to your documents back up seamlessly to prevent data loss.',
                          ),
                          _buildFeatureItem(
                            'Multi-Device Access',
                            'Log in and access your documents across phones, tablets and PCs.',
                          ),
                          _buildFeatureItem(
                            'Dual-Storage Flexibility',
                            'Store files in device Local Vault or Cloud Vault as needed.',
                          ),
                          _buildFeatureItem(
                            'No Document Modification Limits',
                            'Merge, create, and edit PDFs and Word files with zero restrictions.',
                          ),
                          _buildFeatureItem(
                            'Safe Expiry File Guarantee',
                            'Even if your subscription ends, your existing files remain intact.',
                            isLast: true,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),

            // Bottom CTA Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              decoration: const BoxDecoration(
                color: Color(0xFF17152D),
                border: Border(
                  top: BorderSide(color: Color(0xFF322E58), width: 1),
                ),
              ),
              child: Row(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Total: ₹${selectedPlan.price}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        selectedPlan.billingCycle == 'YEARLY'
                            ? 'Billed annually'
                            : 'Billed monthly',
                        style: const TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 20),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () {
                        subProvider.selectPlan(selectedPlan);
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => RazorpayPaymentScreen(
                              selectedPlan: selectedPlan,
                            ),
                          ),
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.accentViolet,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        elevation: 4,
                      ),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            'Continue to Payment',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(width: 8),
                          Icon(Icons.arrow_forward_rounded, size: 18),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeatureItem(
    String title,
    String subtitle, {
    bool isLast = false,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 2),
            padding: const EdgeInsets.all(3),
            decoration: const BoxDecoration(
              color: Color(0xFF16A34A),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.check, color: Colors.white, size: 11),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 11,
                    height: 1.3,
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
