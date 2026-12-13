import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../shared/widgets/primary_button.dart';
import '../../../shared/widgets/vertex_logo.dart';
import '../providers/auth_provider.dart';
import 'reset_password_screen.dart';

class VerifyResetOtpScreen extends StatefulWidget {
  final String email;

  const VerifyResetOtpScreen({super.key, required this.email});

  static String maskEmail(String email) {
    final trimmed = email.trim().toLowerCase();
    final parts = trimmed.split('@');
    if (parts.length != 2 || parts[0].isEmpty) return trimmed;
    final local = parts[0];
    final domain = parts[1];
    if (local.length <= 2) {
      return '${local[0]}***@$domain';
    }
    return '${local[0]}${'*' * (local.length - 2).clamp(1, 5)}${local[local.length - 1]}@$domain';
  }

  @override
  State<VerifyResetOtpScreen> createState() => _VerifyResetOtpScreenState();
}

class _VerifyResetOtpScreenState extends State<VerifyResetOtpScreen> {
  final _formKey = GlobalKey<FormState>();
  final _otpController = TextEditingController();

  static const int _otpValiditySeconds = 300; // 5 minutes
  static const int _resendCooldownSeconds = 60; // 60 seconds

  int _remainingSeconds = _otpValiditySeconds;
  int _resendCooldown = _resendCooldownSeconds;
  bool _isResending = false;
  String? _inlineError;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _startTimers();
  }

  void _startTimers() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        if (_remainingSeconds > 0) _remainingSeconds--;
        if (_resendCooldown > 0) _resendCooldown--;
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _otpController.dispose();
    super.dispose();
  }

  String _formatDuration(int totalSeconds) {
    final minutes = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  Future<void> _handleResendOtp() async {
    if (_resendCooldown > 0 || _isResending) return;

    setState(() {
      _isResending = true;
      _inlineError = null;
    });

    final authProvider = context.read<AuthProvider>();
    final res = await authProvider.forgotPassword(email: widget.email);

    if (!mounted) return;
    setState(() => _isResending = false);

    if (res != null) {
      setState(() {
        _remainingSeconds = _otpValiditySeconds;
        _resendCooldown = _resendCooldownSeconds;
        _otpController.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('A new 6-digit verification code has been sent.'),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      final msg =
          authProvider.errorMessage ?? 'Unable to resend verification code.';
      setState(() => _inlineError = msg);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: AppColors.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _handleVerifyOtp() async {
    if (_remainingSeconds <= 0) {
      setState(() {
        _inlineError =
            'Verification code has expired. Please resend a new code.';
      });
      return;
    }

    if (!_formKey.currentState!.validate()) return;

    FocusScope.of(context).unfocus();
    setState(() => _inlineError = null);

    final authProvider = context.read<AuthProvider>();
    final resetToken = await authProvider.verifyResetOtp(
      email: widget.email,
      otp: _otpController.text.trim(),
    );

    if (!mounted) return;

    if (resetToken != null) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (ctx) =>
              ResetPasswordScreen(email: widget.email, resetToken: resetToken),
        ),
      );
    } else {
      final msg =
          authProvider.errorMessage ?? 'Invalid or expired verification code.';
      setState(() => _inlineError = msg);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: AppColors.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final isExpired = _remainingSeconds <= 0;
    final maskedEmail = VerifyResetOtpScreen.maskEmail(widget.email);

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: AppColors.primaryColor(context),
            size: 20,
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 440),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
              decoration: BoxDecoration(
                color: AppColors.surfaceCardColor(context),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppColors.borderColor(context)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x0E081B3A),
                    blurRadius: 24,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const VertexLogo(size: 56, showText: false),
                    const SizedBox(height: 16),
                    Text(
                      'Verify Email Code',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primaryColor(context),
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Enter the 6-digit verification code sent to $maskedEmail',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondaryColor(context),
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: isExpired
                            ? AppColors.error.withAlpha(20)
                            : (AppColors.isDarkMode(context)
                                  ? AppColors.darkSecondaryCard
                                  : AppColors.lightBlue),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isExpired
                              ? AppColors.error.withAlpha(90)
                              : AppColors.primaryColor(context).withAlpha(40),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            isExpired
                                ? Icons.timer_off_outlined
                                : Icons.timer_outlined,
                            size: 18,
                            color: isExpired
                                ? AppColors.error
                                : AppColors.primaryColor(context),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            isExpired
                                ? 'Code expired — request a new one'
                                : 'Code expires in ${_formatDuration(_remainingSeconds)}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: isExpired
                                  ? AppColors.error
                                  : AppColors.textColor(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      '6-Digit OTP',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textColor(context),
                      ),
                    ),
                    const SizedBox(height: 8),
                    AutofillGroup(
                      child: TextFormField(
                        controller: _otpController,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        maxLength: 6,
                        autofillHints: const [AutofillHints.oneTimeCode],
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(6),
                        ],
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 10,
                          color: AppColors.textColor(context),
                        ),
                        decoration: InputDecoration(
                          counterText: '',
                          hintText: '000000',
                          hintStyle: TextStyle(
                            color: AppColors.textSecondaryColor(context)
                                .withAlpha(110),
                            letterSpacing: 10,
                          ),
                          filled: true,
                          fillColor: AppColors.isDarkMode(context)
                              ? AppColors.darkSecondaryCard
                              : const Color(0xFFF8FAFC),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(
                              color: AppColors.borderColor(context),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(
                              color: AppColors.borderColor(context),
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(
                              color: AppColors.primaryColor(context),
                              width: 1.8,
                            ),
                          ),
                        ),
                        validator: (val) {
                          final trimmed = (val ?? '').trim();
                          if (trimmed.isEmpty) {
                            return 'Please enter the 6-digit code';
                          }
                          if (!RegExp(r'^\d{6}$').hasMatch(trimmed)) {
                            return 'Enter a valid 6-digit numeric code';
                          }
                          return null;
                        },
                      ),
                    ),
                    if (_inlineError != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _inlineError!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: AppColors.error,
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
                    PrimaryButton(
                      label: 'Verify Code',
                      isLoading: authProvider.isLoading,
                      onPressed: isExpired ? null : _handleVerifyOtp,
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          "Didn't receive the code?",
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondaryColor(context),
                          ),
                        ),
                        TextButton(
                          onPressed: (_resendCooldown > 0 || _isResending)
                              ? null
                              : _handleResendOtp,
                          child: Text(
                            _isResending
                                ? 'Sending...'
                                : _resendCooldown > 0
                                ? 'Resend OTP in ${_resendCooldown}s'
                                : 'Resend OTP',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: (_resendCooldown > 0 || _isResending)
                                  ? AppColors.textSecondaryColor(context)
                                  : AppColors.accentViolet,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
