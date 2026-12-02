import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../models/subscription_info_model.dart';
import '../models/subscription_plan_model.dart';

class PaymentSuccessScreen extends StatelessWidget {
  final SubscriptionPlanModel plan;
  final String orderId;
  final String paymentId;
  final SubscriptionInfoModel? subscriptionInfo;

  const PaymentSuccessScreen({
    super.key,
    required this.plan,
    required this.orderId,
    required this.paymentId,
    this.subscriptionInfo,
  });

  @override
  Widget build(BuildContext context) {
    final expiryText = subscriptionInfo?.subscriptionEndDate != null
        ? subscriptionInfo!.subscriptionEndDate!.split('T').first
        : 'Active for ${plan.durationDays} days';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        Navigator.of(context)
            .pushNamedAndRemoveUntil('/dashboard', (route) => false);
      },
      child: Scaffold(
        backgroundColor: AppColors.backgroundColor(context),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Spacer(),

                // Animated Success Checkmark Ring
                Center(
                  child: Container(
                    width: 90,
                    height: 90,
                    decoration: BoxDecoration(
                      color: AppColors.successSoft,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.success.withValues(alpha: 0.2),
                          blurRadius: 24,
                          spreadRadius: 6,
                        ),
                      ],
                    ),
                    child: const Center(
                      child: Icon(
                        Icons.check_circle_rounded,
                        color: AppColors.success,
                        size: 56,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),

                // Success Title & Subtitle
                Text(
                  'Payment Verified!',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primaryColor(context),
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Your Vertex Docs Pro subscription has been successfully activated on the backend.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondaryColor(context),
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 32),

                // Subscription Confirmation Card
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceCardColor(context),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.borderColor(context)),
                  ),
                  child: Column(
                    children: [
                      _buildReceiptRow(
                        'Activated Tier',
                        plan.name,
                        isHighlight: true,
                      ),
                      Divider(
                        height: 20,
                        color: AppColors.borderColor(context),
                      ),
                      _buildReceiptRow(
                        'Cloud Vault Quota',
                        '5 GB Private Storage',
                      ),
                      Divider(
                        height: 20,
                        color: AppColors.borderColor(context),
                      ),
                      _buildReceiptRow('Valid Until', expiryText),
                      Divider(
                        height: 20,
                        color: AppColors.borderColor(context),
                      ),
                      _buildReceiptRow(
                        'Payment Reference',
                        paymentId,
                        isSmall: true,
                      ),
                      Divider(
                        height: 20,
                        color: AppColors.borderColor(context),
                      ),
                      _buildReceiptRow(
                        'Order Reference',
                        orderId,
                        isSmall: true,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Cloud Vault Access Status Chip
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFBFDBFE)),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.cloud_done_rounded,
                        color: AppColors.accentViolet,
                        size: 20,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Cloud Vault enabled. You can now upload and sync documents across all your devices.',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF1E3A8A),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const Spacer(),

                // Return Home Button
                ElevatedButton(
                  onPressed: () {
                    // Navigate to root dashboard and clear stack
                    Navigator.of(
                      context,
                    ).pushNamedAndRemoveUntil('/dashboard', (route) => false);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    elevation: 2,
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.home_rounded, size: 20),
                      SizedBox(width: 8),
                      Text(
                        'Go to Dashboard',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReceiptRow(
    String label,
    String value, {
    bool isHighlight = false,
    bool isSmall = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: isSmall ? 11 : 13,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: isSmall ? 11 : 13,
              fontWeight: isHighlight ? FontWeight.w800 : FontWeight.w600,
              color: isHighlight
                  ? AppColors.accentViolet
                  : AppColors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}
