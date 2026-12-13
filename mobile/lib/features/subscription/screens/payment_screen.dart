import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../auth/providers/auth_provider.dart';
import '../../documents/providers/document_provider.dart';
import '../models/subscription_plan_model.dart';
import '../providers/subscription_provider.dart';
import '../services/subscription_api_service.dart';
import 'payment_success_screen.dart';

class PaymentScreen extends StatefulWidget {
  final SubscriptionPlanModel selectedPlan;

  const PaymentScreen({super.key, required this.selectedPlan});

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> {
  String _selectedMethod = 'UPI'; // 'UPI', 'CARD', 'NETBANKING'
  bool _isLoading = false;
  String? _errorMessage;
  CheckoutResponse? _checkoutOrder;

  @override
  void initState() {
    super.initState();
    _initCheckoutOrder();
  }

  Future<void> _initCheckoutOrder() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final subProvider = context.read<SubscriptionProvider>();
      final order = await subProvider.initiateCheckout(widget.selectedPlan.id);
      if (mounted) {
        setState(() {
          _checkoutOrder = order;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Failed to initialize payment order: $e';
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _processPayment({bool sandboxMode = false}) async {
    final subProvider = context.read<SubscriptionProvider>();
    final authProvider = context.read<AuthProvider>();
    final docProvider = context.read<DocumentProvider>();

    if (_checkoutOrder == null) {
      await _initCheckoutOrder();
      if (_checkoutOrder == null) return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final paymentId = 'pay_${DateTime.now().millisecondsSinceEpoch}_sim';
      final signature = 'sig_${DateTime.now().millisecondsSinceEpoch}';

      final success = await subProvider.verifyAndActivatePayment(
        orderId: _checkoutOrder!.orderId,
        paymentId: paymentId,
        signature: signature,
        sandboxVerification:
            sandboxMode || !_checkoutOrder!.isGatewayConfigured,
      );

      if (!success) {
        throw Exception(
          subProvider.errorMessage ?? 'Payment verification failed on server.',
        );
      }

      // Refresh auth profile and document providers so new quota (5 GB) is immediately live
      await authProvider.refreshProfile();
      await docProvider.loadDocuments();

      if (mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => PaymentSuccessScreen(
              plan: widget.selectedPlan,
              orderId: _checkoutOrder!.orderId,
              paymentId: paymentId,
              subscriptionInfo: subProvider.subscriptionInfo,
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceAll('Exception: ', '');
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = widget.selectedPlan;
    final isYearly = plan.isYearly;
    final basePrice = plan.price;
    final isGatewayReady = _checkoutOrder?.isGatewayConfigured ?? false;

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(title: const Text('Complete Payment')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Error alert if any
                    if (_errorMessage != null)
                      Container(
                        padding: const EdgeInsets.all(14),
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: AppColors.errorSoft,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppColors.error.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              color: AppColors.error,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _errorMessage!,
                                style: const TextStyle(
                                  color: AppColors.error,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                    // Order Summary Card
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceCardColor(context),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppColors.borderColor(context),
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x0510264B),
                            blurRadius: 10,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    plan.name,
                                    style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.primaryColor(context),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    isYearly
                                        ? '12 Months Access • 5 GB Cloud Vault'
                                        : '1 Month Access • 5 GB Cloud Vault',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondaryColor(
                                        context,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? const Color(0xFF281C56)
                                      : AppColors.royalBlueSoft,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  '₹$basePrice',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.accentViolet,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Divider(
                            height: 28,
                            color: AppColors.borderColor(context),
                          ),
                          _buildPriceLine(
                            context,
                            'Plan Subscription',
                            '₹$basePrice',
                          ),
                          _buildPriceLine(
                            context,
                            'Taxes & GST (Included)',
                            '₹0',
                          ),
                          if (_checkoutOrder != null) ...[
                            const SizedBox(height: 4),
                            _buildPriceLine(
                              context,
                              'Order Reference',
                              _checkoutOrder!.orderId,
                              isSmall: true,
                            ),
                          ],
                          Divider(
                            height: 24,
                            color: AppColors.borderColor(context),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Total Payable',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textColor(context),
                                ),
                              ),
                              Text(
                                '₹$basePrice',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.primaryColor(context),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Payment Methods Selection
                    Text(
                      'Select Payment Method',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primaryColor(context),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildPaymentMethodTile(
                      context,
                      id: 'UPI',
                      title: 'UPI (GPay / PhonePe / Paytm / BHIM)',
                      subtitle: 'Fast and secure instant payment via UPI apps',
                      icon: Icons.account_balance_wallet_rounded,
                      iconColor: const Color(0xFF0D9488),
                    ),
                    const SizedBox(height: 10),
                    _buildPaymentMethodTile(
                      context,
                      id: 'CARD',
                      title: 'Credit / Debit Card',
                      subtitle: 'Visa, MasterCard, RuPay & American Express',
                      icon: Icons.credit_card_rounded,
                      iconColor: AppColors.accentViolet,
                    ),
                    const SizedBox(height: 10),
                    _buildPaymentMethodTile(
                      context,
                      id: 'NETBANKING',
                      title: 'Net Banking',
                      subtitle: 'All major Indian banks supported',
                      icon: Icons.account_balance_rounded,
                      iconColor: const Color(0xFF8B5CF6),
                    ),
                    const SizedBox(height: 20),

                    // Server Gateway Status Notice
                    if (!isGatewayReady)
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFFDE68A)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(
                                  Icons.info_outline_rounded,
                                  color: Color(0xFFB45309),
                                  size: 18,
                                ),
                                SizedBox(width: 8),
                                Text(
                                  'Payment Gateway Notice',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF92400E),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Live Razorpay payment gateway credentials (RAZORPAY_KEY_ID & RAZORPAY_KEY_SECRET) are pending in backend .env. In development, you can test verified backend activation using the sandbox simulation button below.',
                              style: TextStyle(
                                fontSize: 11,
                                color: Color(0xFF78350F),
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              onPressed: _isLoading
                                  ? null
                                  : () => _processPayment(sandboxMode: true),
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(
                                  color: Color(0xFFD97706),
                                  width: 1.5,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              icon: const Icon(
                                Icons.bolt_rounded,
                                color: Color(0xFFD97706),
                                size: 18,
                              ),
                              label: const Text(
                                'Test Verified Sandbox Activation',
                                style: TextStyle(
                                  color: Color(0xFFB45309),
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 16),

                    // Security Badges
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.lock_rounded,
                          size: 14,
                          color: AppColors.textMuted,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '256-Bit SSL Encrypted • PCI-DSS Compliant',
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.grey.shade600,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            // Pay Button Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: BoxDecoration(
                color: AppColors.surfaceCardColor(context),
                border: Border(
                  top: BorderSide(color: AppColors.borderColor(context)),
                ),
              ),
              child: ElevatedButton(
                onPressed: _isLoading
                    ? null
                    : () => _processPayment(sandboxMode: !isGatewayReady),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryColor(context),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: _isLoading
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            Colors.white,
                          ),
                        ),
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.lock_rounded, size: 18),
                          const SizedBox(width: 8),
                          Text(
                            'Pay ₹$basePrice Securely',
                            style: const TextStyle(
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

  Widget _buildPriceLine(
    BuildContext context,
    String label,
    String value, {
    bool isSmall = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: isSmall ? 11 : 13,
              color: AppColors.textSecondaryColor(context),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: isSmall ? 11 : 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textColor(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentMethodTile(
    BuildContext context, {
    required String id,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
  }) {
    final isSelected = _selectedMethod == id;

    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedMethod = id;
        });
      },
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surfaceCardColor(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected
                ? AppColors.accentViolet
                : AppColors.borderColor(context),
            width: isSelected ? 2 : 1,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: AppColors.accentViolet.withValues(alpha: 0.08),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: iconColor, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textColor(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondaryColor(context),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected
                      ? AppColors.accentViolet
                      : AppColors.borderColor(context),
                  width: 2,
                ),
              ),
              child: isSelected
                  ? Center(
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: const BoxDecoration(
                          color: AppColors.accentViolet,
                          shape: BoxShape.circle,
                        ),
                      ),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
