import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../../documents/providers/document_provider.dart';
import '../../../subscription/models/subscription_plan_model.dart';
import '../../../subscription/providers/subscription_provider.dart';
import '../../models/payment_model.dart';
import '../../providers/payment_provider.dart';
import '../widgets/payment_button.dart';
import 'payment_history_screen.dart';

class RazorpayPaymentScreen extends StatefulWidget {
  final SubscriptionPlanModel selectedPlan;

  const RazorpayPaymentScreen({super.key, required this.selectedPlan});

  @override
  State<RazorpayPaymentScreen> createState() => _RazorpayPaymentScreenState();
}

class _RazorpayPaymentScreenState extends State<RazorpayPaymentScreen> {
  late Razorpay _razorpay;
  String _selectedMethod = 'UPI'; // 'UPI', 'CARD', 'NETBANKING'
  bool _isLoading = false;
  String? _statusMessage;
  String? _errorMessage;
  PaymentOrderModel? _currentOrder;

  @override
  void initState() {
    super.initState();
    _initRazorpay();
    _preparePaymentOrder();
  }

  void _initRazorpay() {
    _razorpay = Razorpay();
    _razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, _handlePaymentSuccess);
    _razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, _handlePaymentError);
    _razorpay.on(Razorpay.EVENT_EXTERNAL_WALLET, _handleExternalWallet);
  }

  @override
  void dispose() {
    _razorpay.clear();
    super.dispose();
  }

  /// 1. Create order on backend before opening checkout.
  Future<void> _preparePaymentOrder() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _statusMessage = 'Creating secure payment order...';
    });

    try {
      final paymentProvider = context.read<PaymentProvider>();
      final order = await paymentProvider.initiateOrder(widget.selectedPlan.id);

      if (mounted) {
        setState(() {
          _currentOrder = order;
          _isLoading = false;
          _statusMessage = null;
          if (order == null) {
            _errorMessage =
                paymentProvider.errorMessage ??
                'Failed to initialize payment order on server.';
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _statusMessage = null;
          _errorMessage = e.toString().replaceAll('Exception: ', '');
        });
      }
    }
  }

  /// 2. Open Razorpay native Checkout sheet.
  Future<void> _openRazorpayCheckout() async {
    if (_currentOrder == null) {
      await _preparePaymentOrder();
      if (_currentOrder == null || !mounted) return;
    }

    final authProvider = context.read<AuthProvider>();
    final user = authProvider.user;
    final keyId = _currentOrder!.keyId;

    // Check if Razorpay keys are configured
    if (keyId == null ||
        keyId.trim().isEmpty ||
        !_currentOrder!.isGatewayConfigured) {
      _showDevSandboxDialog();
      return;
    }

    setState(() {
      _errorMessage = null;
    });

    final options = {
      'key': keyId.trim(),
      'amount': _currentOrder!.amount, // in paise
      'name': 'JM Doxs Pro',
      'order_id': _currentOrder!.orderId,
      'description': 'JM Doxs ${widget.selectedPlan.name} Subscription',
      'timeout': 300, // 5 minutes
      'prefill': {'email': user?.email ?? '', 'contact': ''},
      'theme': {'color': '#00A844'},
      'modal': {'confirm_close': true},
    };

    try {
      _razorpay.open(options);
    } catch (e) {
      setState(() {
        _errorMessage = 'Could not open Razorpay checkout: $e';
      });
    }
  }

  /// 3. Razorpay callback: payment succeeded at gateway.
  /// CRITICAL SECURITY: Never trust callback alone; always verify on backend.
  Future<void> _handlePaymentSuccess(PaymentSuccessResponse response) async {
    final orderId = response.orderId ?? _currentOrder?.orderId ?? '';
    final paymentId = response.paymentId ?? '';
    final signature = response.signature ?? '';

    await _verifyAndActivate(
      orderId: orderId,
      paymentId: paymentId,
      signature: signature,
      sandboxVerification: false,
    );
  }

  /// 4. Razorpay callback: payment failed or cancelled by user.
  void _handlePaymentError(PaymentFailureResponse response) {
    if (mounted) {
      setState(() {
        _isLoading = false;
        _statusMessage = null;
        if (response.code == Razorpay.PAYMENT_CANCELLED) {
          _errorMessage = 'Payment cancelled by user. You can try again.';
        } else {
          _errorMessage =
              response.message ??
              'Payment transaction was not completed (Code: ${response.code}).';
        }
      });
    }
  }

  /// 5. Razorpay callback: external wallet chosen.
  void _handleExternalWallet(ExternalWalletResponse response) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Redirected to external wallet: ${response.walletName}',
          ),
          backgroundColor: AppColors.primary,
        ),
      );
    }
  }

  /// 6. Backend verification and activation.
  Future<void> _verifyAndActivate({
    required String orderId,
    required String paymentId,
    required String signature,
    required bool sandboxVerification,
  }) async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
        _statusMessage = 'Verifying payment signature with bank...';
      });
    }

    final paymentProvider = context.read<PaymentProvider>();
    final authProvider = context.read<AuthProvider>();
    final docProvider = context.read<DocumentProvider>();

    final result = await paymentProvider.verifyPayment(
      orderId: orderId,
      paymentId: paymentId,
      signature: signature,
      sandboxVerification: sandboxVerification,
    );

    if (result != null && result.success) {
      // Refresh user profile, cloud documents, and subscription info to immediately apply new quota (5 GB)
      await authProvider.refreshProfile();
      await docProvider.loadDocuments();
      if (mounted) {
        context.read<SubscriptionProvider>().loadSubscription();
      }

      if (mounted) {
        setState(() {
          _isLoading = false;
          _statusMessage = null;
        });

        _showSuccessDialog(result.payment);
      }
    } else {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _statusMessage = null;
          _errorMessage =
              paymentProvider.errorMessage ??
              'Payment verification failed on server.';
        });
      }
    }
  }

  void _showDevSandboxDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(
              Icons.info_outline_rounded,
              color: Color(0xFFD97706),
              size: 24,
            ),
            SizedBox(width: 10),
            Text(
              'Test Mode Notice',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: const Text(
          'Backend Razorpay Test credentials (RAZORPAY_KEY_ID & RAZORPAY_KEY_SECRET) are pending in backend .env.\n\nYou can simulate and verify a complete test-mode payment activation through the server now.',
          style: TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'Cancel',
              style: TextStyle(color: AppColors.textSecondary),
            ),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              final simulatedPayId =
                  'pay_test_${DateTime.now().millisecondsSinceEpoch}';
              final simulatedSig =
                  'sig_test_${DateTime.now().millisecondsSinceEpoch}';
              _verifyAndActivate(
                orderId:
                    _currentOrder?.orderId ??
                    'order_sim_${DateTime.now().millisecondsSinceEpoch}',
                paymentId: simulatedPayId,
                signature: simulatedSig,
                sandboxVerification: true,
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text('Test Verified Activation'),
          ),
        ],
      ),
    );
  }

  void _showSuccessDialog(PaymentTransactionModel? payment) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceCardColor(context),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        contentPadding: const EdgeInsets.all(24),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: const BoxDecoration(
                color: Color(0xFFDCFCE7),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.check_circle_rounded,
                color: Color(0xFF16A34A),
                size: 48,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Payment Verified!',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: AppColors.primaryColor(context),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Your ${widget.selectedPlan.name} plan is now active with 5 GB Cloud Vault storage.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: AppColors.textSecondaryColor(context),
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.backgroundColor(context),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.borderColor(context)),
              ),
              child: Column(
                children: [
                  _buildReceiptRow(
                    context,
                    'Amount Paid',
                    '₹${widget.selectedPlan.price}',
                  ),
                  if (payment?.paymentId != null) ...[
                    const SizedBox(height: 6),
                    _buildReceiptRow(
                      context,
                      'Payment ID',
                      payment!.paymentId!,
                    ),
                  ],
                  if (payment?.orderId != null) ...[
                    const SizedBox(height: 6),
                    _buildReceiptRow(context, 'Order ID', payment!.orderId),
                  ],
                  const SizedBox(height: 6),
                  _buildReceiptRow(
                    context,
                    'Status',
                    'CAPTURED',
                    isStatus: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      Navigator.pop(ctx); // Close dialog
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const PaymentHistoryScreen(),
                        ),
                      );
                    },
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: AppColors.primaryColor(context)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    child: Text(
                      'View Receipt',
                      style: TextStyle(color: AppColors.primaryColor(context)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.pop(ctx); // Close dialog
                      Navigator.pop(context); // Return to previous screen
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryColor(context),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    child: const Text('Done'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReceiptRow(
    BuildContext context,
    String label,
    String value, {
    bool isStatus = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: AppColors.textSecondaryColor(context),
          ),
        ),
        Flexible(
          child: Text(
            value,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: isStatus
                  ? const Color(0xFF16A34A)
                  : AppColors.textColor(context),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final plan = widget.selectedPlan;
    final isYearly = plan.isYearly;
    final basePrice = plan.price;
    final isGatewayReady = _currentOrder?.isGatewayConfigured ?? false;

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(
        title: const Text(
          'Razorpay Secure Checkout',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.history_rounded),
            tooltip: 'Payment History',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const PaymentHistoryScreen()),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Error Notice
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
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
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
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.primaryColor(
                                      context,
                                    ),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  icon: const Icon(
                                    Icons.refresh_rounded,
                                    size: 14,
                                  ),
                                  label: const Text(
                                    'Retry',
                                    style: TextStyle(fontSize: 11),
                                  ),
                                  onPressed: _preparePaymentOrder,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                    // Processing Notice
                    if (_statusMessage != null && _isLoading)
                      Container(
                        padding: const EdgeInsets.all(14),
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: Theme.of(context).brightness == Brightness.dark
                              ? const Color(0xFF281C56)
                              : AppColors.royalBlueSoft,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppColors.accentViolet.withValues(
                              alpha: 0.3,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.accentViolet,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                _statusMessage!,
                                style: TextStyle(
                                  color: AppColors.textColor(context),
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
                          if (_currentOrder != null) ...[
                            const SizedBox(height: 4),
                            _buildPriceLine(
                              context,
                              'Razorpay Order ID',
                              _currentOrder!.orderId,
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
                                'Total Amount Due',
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

                    // Payment Method Preferences
                    Text(
                      'Payment Method',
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
                      subtitle:
                          'Fast, secure & zero extra charges via UPI apps',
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

                    // Gateway status banner if test keys not entered yet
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
                                  'Razorpay Test Mode Notice',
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
                              'Your backend is configured and ready for your Razorpay Test Mode credentials (RAZORPAY_KEY_ID in .env). You can test verified server-side activation below.',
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
                                  : _showDevSandboxDialog,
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
                                'Test Verified Server Activation',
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

                    // Security Credentials Badges
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.verified_user_rounded,
                          size: 14,
                          color: Color(0xFF16A34A),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Razorpay Secured • 256-Bit SSL • PCI-DSS Level 1',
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
              child: PaymentButton(
                text: 'Pay ₹$basePrice Securely',
                amountRupees: basePrice,
                isLoading: _isLoading,
                onPressed: _openRazorpayCheckout,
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
