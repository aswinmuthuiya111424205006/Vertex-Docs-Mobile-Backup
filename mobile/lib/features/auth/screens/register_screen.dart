import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/legal_config.dart';
import '../../../shared/widgets/vertex_logo.dart';
import '../../documents/providers/document_provider.dart';
import '../providers/auth_provider.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  static const Color _emerald = Color(0xFF059669);
  static const Color _emeraldDark = Color(0xFF047857);
  static const Color _mintBgTop = Color(0xFFECFDF5);
  static const Color _mintBorder = Color(0xFFA7F3D0);

  final _formKey = GlobalKey<FormState>();
  final _fullNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  final List<TextEditingController> _otpControllers = List.generate(
    6,
    (_) => TextEditingController(),
  );
  final List<FocusNode> _otpFocusNodes = List.generate(6, (_) => FocusNode());

  bool _isPasswordVisible = false;
  bool _isConfirmVisible = false;

  // Email OTP state
  bool _otpSent = false;
  bool _isSendingOtp = false;
  bool _isVerifyingOtp = false;
  String? _verificationTicket;
  String? _verifiedEmail;
  String? _otpStatusMessage;
  String? _otpErrorMessage;
  int _resendCountdown = 0;
  Timer? _resendTimer;

  // Mandatory consent ONLY
  bool _termsAccepted = false;
  bool _privacyNoticeAcknowledged = false;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _resendTimer?.cancel();
    _fullNameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    for (final c in _otpControllers) {
      c.dispose();
    }
    for (final f in _otpFocusNodes) {
      f.dispose();
    }
    super.dispose();
  }

  bool get _isEmailValid {
    final v = _emailController.text.trim();
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v);
  }

  bool get _isEmailVerified {
    final normalized = _emailController.text.trim().toLowerCase();
    return _verificationTicket != null &&
        _verificationTicket!.isNotEmpty &&
        _verifiedEmail == normalized;
  }

  String get _enteredOtp => _otpControllers.map((c) => c.text.trim()).join();

  double get _passwordStrength {
    final p = _passwordController.text;
    if (p.isEmpty) return 0;
    double score = 0;
    if (p.length >= 8) score += 0.35;
    if (RegExp(r'[A-Z]').hasMatch(p) && RegExp(r'[a-z]').hasMatch(p)) {
      score += 0.25;
    }
    if (RegExp(r'\d').hasMatch(p)) score += 0.2;
    if (RegExp(r'[^A-Za-z0-9]').hasMatch(p)) score += 0.2;
    return score.clamp(0.0, 1.0);
  }

  String get _passwordStrengthLabel {
    final s = _passwordStrength;
    if (s < 0.4) return 'Weak';
    if (s < 0.75) return 'Fair';
    return 'Strong';
  }

  Color get _passwordStrengthColor {
    final s = _passwordStrength;
    if (s < 0.4) return AppColors.error;
    if (s < 0.75) return const Color(0xFFD97706);
    return _emerald;
  }

  bool get _canSubmit {
    if (_isSubmitting) return false;
    if (_fullNameController.text.trim().length < 2) return false;
    if (!_isEmailVerified) return false;
    if (_passwordController.text.length < 8) return false;
    if (_confirmPasswordController.text != _passwordController.text) {
      return false;
    }
    if (!_termsAccepted || !_privacyNoticeAcknowledged) return false;
    return true;
  }

  void _onEmailChanged(String value) {
    final normalized = value.trim().toLowerCase();
    if (_verifiedEmail != null && normalized != _verifiedEmail) {
      _verificationTicket = null;
      _verifiedEmail = null;
      _otpSent = false;
      _otpStatusMessage = null;
      _otpErrorMessage = null;
      for (final c in _otpControllers) {
        c.clear();
      }
    }
    setState(() {});
  }

  void _startResendCountdown() {
    _resendTimer?.cancel();
    setState(() => _resendCountdown = 60);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendCountdown <= 1) {
        timer.cancel();
        setState(() => _resendCountdown = 0);
      } else {
        setState(() => _resendCountdown -= 1);
      }
    });
  }

  Future<void> _sendOtp() async {
    if (!_isEmailValid || _isSendingOtp || _resendCountdown > 0) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _isSendingOtp = true;
      _otpErrorMessage = null;
      _otpStatusMessage = null;
    });

    final authProvider = context.read<AuthProvider>();
    final email = _emailController.text.trim().toLowerCase();
    final ok = await authProvider.sendRegistrationEmailOtp(email);

    if (!mounted) return;
    if (ok) {
      for (final c in _otpControllers) {
        c.clear();
      }
      setState(() {
        _isSendingOtp = false;
        _otpSent = true;
        _otpStatusMessage = '6-digit verification code sent to $email';
      });
      _startResendCountdown();
      _otpFocusNodes.first.requestFocus();
    } else {
      setState(() {
        _isSendingOtp = false;
        _otpErrorMessage =
            authProvider.errorMessage ?? 'Could not send verification code.';
      });
    }
  }

  Future<void> _verifyOtp() async {
    final code = _enteredOtp;
    if (code.length != 6 || _isVerifyingOtp) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _isVerifyingOtp = true;
      _otpErrorMessage = null;
    });

    final authProvider = context.read<AuthProvider>();
    final email = _emailController.text.trim().toLowerCase();
    final ticket = await authProvider.verifyRegistrationEmailOtp(
      email: email,
      otp: code,
    );

    if (!mounted) return;
    if (ticket != null && ticket.isNotEmpty) {
      _resendTimer?.cancel();
      setState(() {
        _isVerifyingOtp = false;
        _verificationTicket = ticket;
        _verifiedEmail = email;
        _resendCountdown = 0;
        _otpErrorMessage = null;
        _otpStatusMessage = 'Email verified';
      });
    } else {
      setState(() {
        _isVerifyingOtp = false;
        _otpErrorMessage =
            authProvider.errorMessage ??
            'Invalid or expired verification code.';
      });
    }
  }

  void _handleOtpBoxChanged(int index, String value) {
    final digits = value.replaceAll(RegExp(r'\D'), '');
    if (digits.length > 1) {
      // Full paste support across the 6 boxes
      for (int i = 0; i < 6; i++) {
        _otpControllers[i].text = i < digits.length ? digits[i] : '';
      }
      final nextIdx = digits.length >= 6 ? 5 : digits.length;
      _otpFocusNodes[nextIdx].requestFocus();
      setState(() {});
      return;
    }

    if (digits.isEmpty) {
      _otpControllers[index].text = '';
      if (index > 0) {
        _otpFocusNodes[index - 1].requestFocus();
      }
    } else {
      _otpControllers[index].text = digits;
      _otpControllers[index].selection = const TextSelection.collapsed(
        offset: 1,
      );
      if (index < 5) {
        _otpFocusNodes[index + 1].requestFocus();
      } else {
        FocusScope.of(context).unfocus();
      }
    }
    setState(() => _otpErrorMessage = null);
  }

  void _changeVerifiedEmail() {
    _resendTimer?.cancel();
    setState(() {
      _verificationTicket = null;
      _verifiedEmail = null;
      _otpSent = false;
      _resendCountdown = 0;
      _otpStatusMessage = null;
      _otpErrorMessage = null;
      for (final c in _otpControllers) {
        c.clear();
      }
    });
  }

  Future<void> _submitRegister() async {
    if (kReleaseMode && !LegalConfig.LEGAL_DOCUMENTS_APPROVED) {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Registration Unavailable'),
          content: const Text(
            'Production account registration is temporarily paused pending publication '
            'of final approved legal documents.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }

    if (!_formKey.currentState!.validate() || !_canSubmit) return;

    FocusScope.of(context).unfocus();
    setState(() => _isSubmitting = true);

    final authProvider = context.read<AuthProvider>();
    final normalizedEmail = _emailController.text.trim().toLowerCase();
    final normalizedName = _fullNameController.text.trim();

    final success = await authProvider.register(
      email: normalizedEmail,
      password: _passwordController.text,
      fullName: normalizedName,
      verificationTicket: _verificationTicket!,
      termsAccepted: _termsAccepted,
      privacyNoticeAcknowledged: _privacyNoticeAcknowledged,
      termsVersion: LegalConfig.termsVersion,
      privacyPolicyVersion: LegalConfig.privacyPolicyVersion,
    );

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (success) {
      final user = authProvider.currentUser;
      if (user != null) {
        final docProvider = context.read<DocumentProvider>();
        docProvider.updateSubscriptionStatus(
          user.hasCloudAccess,
          user.storagePlan,
        );
        docProvider.setUserId(user.id);
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Account created successfully! Welcome to Vertex Docs.',
          ),
          backgroundColor: _emerald,
          behavior: SnackBarBehavior.floating,
        ),
      );
      Navigator.of(context)
          .pushNamedAndRemoveUntil('/dashboard', (route) => false);
    } else if (authProvider.errorMessage != null) {
      final msg = authProvider.errorMessage!;
      final isConflict =
          msg.toLowerCase().contains('already exists') ||
          msg.toLowerCase().contains('conflict');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: AppColors.error,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 5),
          action: isConflict
              ? SnackBarAction(
                  label: 'Sign In',
                  textColor: Colors.white,
                  onPressed: () => Navigator.of(context).pop(),
                )
              : null,
        ),
      );
    }
  }

  InputDecoration _roundedInput({
    required String label,
    required String hint,
    required IconData icon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: Icon(icon, color: _emerald, size: 20),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: _emerald, width: 1.8),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.error),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isVerified = _isEmailVerified;

    return Scaffold(
      backgroundColor: Colors.white,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_mintBgTop, Colors.white],
            stops: [0.0, 0.38],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Top Bar
                      Row(
                        children: [
                          IconButton(
                            key: const Key('register_back_btn'),
                            tooltip: 'Back to Sign In',
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(
                              Icons.arrow_back_rounded,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          const Spacer(),
                          const VertexLogo(size: 30, showText: true),
                          const Spacer(),
                          const SizedBox(width: 48),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Header Title
                      const Text(
                        'Create Your Account',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF064E3B),
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Verify your email to get started with Vertex Docs',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: Color(0xFF475569),
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Registration Card
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: _mintBorder),
                          boxShadow: [
                            BoxShadow(
                              color: _emerald.withValues(alpha: 0.08),
                              blurRadius: 24,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // 1. Full Name
                              TextFormField(
                                key: const Key('register_fullname_field'),
                                controller: _fullNameController,
                                textInputAction: TextInputAction.next,
                                textCapitalization: TextCapitalization.words,
                                decoration: _roundedInput(
                                  label: 'Full Name',
                                  hint: 'Enter your full name',
                                  icon: Icons.person_outline_rounded,
                                ),
                                onChanged: (_) => setState(() {}),
                                validator: (v) {
                                  if (v == null || v.trim().length < 2) {
                                    return 'Please enter your full name';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 14),

                              // 2. Email Address + Send OTP
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: TextFormField(
                                      key: const Key('register_email_field'),
                                      controller: _emailController,
                                      readOnly: isVerified,
                                      keyboardType: TextInputType.emailAddress,
                                      textInputAction: TextInputAction.next,
                                      decoration: _roundedInput(
                                        label: 'Email Address',
                                        hint: 'you@example.com',
                                        icon: Icons.email_outlined,
                                        suffixIcon: isVerified
                                            ? const Icon(
                                                Icons.verified_rounded,
                                                color: _emerald,
                                              )
                                            : null,
                                      ),
                                      onChanged: _onEmailChanged,
                                      validator: (v) {
                                        if (v == null ||
                                            !RegExp(
                                              r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                                            ).hasMatch(v.trim())) {
                                          return 'Enter a valid email address';
                                        }
                                        return null;
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  if (!isVerified)
                                    SizedBox(
                                      height: 52,
                                      child: FilledButton(
                                        key: const Key('register_send_otp_btn'),
                                        style: FilledButton.styleFrom(
                                          backgroundColor: _emerald,
                                          disabledBackgroundColor: const Color(
                                            0xFFE2E8F0,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                          ),
                                        ),
                                        onPressed:
                                            (_isEmailValid &&
                                                !_isSendingOtp &&
                                                _resendCountdown == 0)
                                            ? _sendOtp
                                            : null,
                                        child: _isSendingOtp
                                            ? const SizedBox(
                                                width: 18,
                                                height: 18,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color: Colors.white,
                                                    ),
                                              )
                                            : Text(
                                                _otpSent
                                                    ? (_resendCountdown > 0
                                                          ? '${_resendCountdown}s'
                                                          : 'Resend')
                                                    : 'Send OTP',
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 13,
                                                ),
                                              ),
                                      ),
                                    ),
                                ],
                              ),

                              // Verified badge
                              if (isVerified) ...[
                                const SizedBox(height: 10),
                                Container(
                                  key: const Key(
                                    'register_email_verified_badge',
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _mintBgTop,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: _mintBorder),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.check_circle_rounded,
                                        color: _emerald,
                                        size: 18,
                                      ),
                                      const SizedBox(width: 8),
                                      const Expanded(
                                        child: Text(
                                          'Email Verified',
                                          style: TextStyle(
                                            color: _emeraldDark,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: _changeVerifiedEmail,
                                        style: TextButton.styleFrom(
                                          minimumSize: Size.zero,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                        ),
                                        child: const Text(
                                          'Change',
                                          style: TextStyle(
                                            color: _emeraldDark,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],

                              // 3. 6-Box OTP Verification Section
                              AnimatedSize(
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOut,
                                child: (_otpSent && !isVerified)
                                    ? _buildOtpSection()
                                    : const SizedBox.shrink(),
                              ),

                              if (_otpErrorMessage != null &&
                                  !isVerified &&
                                  !_otpSent) ...[
                                const SizedBox(height: 8),
                                Text(
                                  _otpErrorMessage!,
                                  style: const TextStyle(
                                    color: AppColors.error,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],

                              const SizedBox(height: 14),

                              // 4. Password
                              TextFormField(
                                key: const Key('register_password_field'),
                                controller: _passwordController,
                                obscureText: !_isPasswordVisible,
                                textInputAction: TextInputAction.next,
                                decoration: _roundedInput(
                                  label: 'Password',
                                  hint: 'Minimum 8 characters',
                                  icon: Icons.lock_outline_rounded,
                                  suffixIcon: IconButton(
                                    key: const Key('register_toggle_pw_btn'),
                                    tooltip: _isPasswordVisible
                                        ? 'Hide password'
                                        : 'Show password',
                                    icon: Icon(
                                      _isPasswordVisible
                                          ? Icons.visibility_off_outlined
                                          : Icons.visibility_outlined,
                                      color: const Color(0xFF64748B),
                                    ),
                                    onPressed: () => setState(
                                      () => _isPasswordVisible =
                                          !_isPasswordVisible,
                                    ),
                                  ),
                                ),
                                onChanged: (_) => setState(() {}),
                                validator: (v) {
                                  if (v == null || v.length < 8) {
                                    return 'Password must be at least 8 characters';
                                  }
                                  return null;
                                },
                              ),
                              if (_passwordController.text.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Expanded(
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(4),
                                        child: LinearProgressIndicator(
                                          value: _passwordStrength,
                                          minHeight: 5,
                                          backgroundColor: const Color(
                                            0xFFE2E8F0,
                                          ),
                                          valueColor: AlwaysStoppedAnimation(
                                            _passwordStrengthColor,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      _passwordStrengthLabel,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: _passwordStrengthColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                              const SizedBox(height: 14),

                              // 5. Confirm Password
                              TextFormField(
                                key: const Key(
                                  'register_confirm_password_field',
                                ),
                                controller: _confirmPasswordController,
                                obscureText: !_isConfirmVisible,
                                textInputAction: TextInputAction.done,
                                decoration: _roundedInput(
                                  label: 'Confirm Password',
                                  hint: 'Re-enter your password',
                                  icon: Icons.lock_reset_rounded,
                                  suffixIcon: IconButton(
                                    key: const Key(
                                      'register_toggle_confirm_pw_btn',
                                    ),
                                    tooltip: _isConfirmVisible
                                        ? 'Hide password'
                                        : 'Show password',
                                    icon: Icon(
                                      _isConfirmVisible
                                          ? Icons.visibility_off_outlined
                                          : Icons.visibility_outlined,
                                      color: const Color(0xFF64748B),
                                    ),
                                    onPressed: () => setState(
                                      () => _isConfirmVisible =
                                          !_isConfirmVisible,
                                    ),
                                  ),
                                ),
                                onChanged: (_) => setState(() {}),
                                validator: (v) {
                                  if (v != _passwordController.text) {
                                    return 'Passwords do not match';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 16),

                              // 6. Mandatory Consents ONLY (Terms + Privacy Notice)
                              _buildConsentRow(
                                checkboxKey: const Key(
                                  'register_terms_checkbox',
                                ),
                                value: _termsAccepted,
                                prefix: 'I have read and agree to the ',
                                linkLabel: 'Terms of Service',
                                route: '/legal/terms',
                                onChanged: (val) => setState(
                                  () => _termsAccepted = val ?? false,
                                ),
                              ),
                              const SizedBox(height: 8),
                              _buildConsentRow(
                                checkboxKey: const Key(
                                  'register_privacy_checkbox',
                                ),
                                value: _privacyNoticeAcknowledged,
                                prefix: 'I acknowledge that I have read the ',
                                linkLabel: 'Privacy Notice',
                                route: '/legal/privacy',
                                onChanged: (val) => setState(
                                  () =>
                                      _privacyNoticeAcknowledged = val ?? false,
                                ),
                              ),
                              const SizedBox(height: 20),

                              // 7. Create Account Button
                              SizedBox(
                                height: 50,
                                child: FilledButton(
                                  key: const Key('register_create_account_btn'),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: _emerald,
                                    disabledBackgroundColor: const Color(
                                      0xFFCBD5E1,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  onPressed: _canSubmit
                                      ? _submitRegister
                                      : null,
                                  child: _isSubmitting
                                      ? const SizedBox(
                                          width: 20,
                                          height: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.2,
                                            color: Colors.white,
                                          ),
                                        )
                                      : const Text(
                                          'Create Account',
                                          style: TextStyle(
                                            fontSize: 15.5,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                        ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Sign in footer
                      Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Text(
                            'Already have an account? ',
                            style: TextStyle(
                              fontSize: 13.5,
                              color: Color(0xFF475569),
                            ),
                          ),
                          TextButton(
                            onPressed: () => Navigator.of(context).pop(),
                            child: const Text(
                              'Sign In',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: _emerald,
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
      ),
    );
  }

  Widget _buildOtpSection() {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _mintBgTop,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _mintBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Verification Code',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: Color(0xFF064E3B),
            ),
          ),
          if (_otpStatusMessage != null) ...[
            const SizedBox(height: 4),
            Text(
              _otpStatusMessage!,
              style: const TextStyle(
                fontSize: 12,
                color: _emeraldDark,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: List.generate(6, (index) {
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    left: index == 0 ? 0 : 3,
                    right: index == 5 ? 0 : 3,
                  ),
                  child: SizedBox(
                    height: 48,
                    child: TextField(
                      key: Key('register_otp_box_$index'),
                      controller: _otpControllers[index],
                      focusNode: _otpFocusNodes[index],
                      textAlign: TextAlign.center,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF064E3B),
                      ),
                      decoration: InputDecoration(
                        counterText: '',
                        filled: true,
                        fillColor: Colors.white,
                        contentPadding: EdgeInsets.zero,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(color: _mintBorder),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(
                            color: _emerald,
                            width: 2,
                          ),
                        ),
                      ),
                      onChanged: (v) => _handleOtpBoxChanged(index, v),
                    ),
                  ),
                ),
              );
            }),
          ),
          if (_otpErrorMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              _otpErrorMessage!,
              style: const TextStyle(
                color: AppColors.error,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  key: const Key('register_verify_otp_btn'),
                  style: FilledButton.styleFrom(
                    backgroundColor: _emerald,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: (_enteredOtp.length == 6 && !_isVerifyingOtp)
                      ? _verifyOtp
                      : null,
                  child: _isVerifyingOtp
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Verify OTP',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                ),
              ),
              const SizedBox(width: 10),
              TextButton(
                key: const Key('register_resend_otp_btn'),
                onPressed: (_resendCountdown == 0 && !_isSendingOtp)
                    ? _sendOtp
                    : null,
                child: Text(
                  _resendCountdown > 0
                      ? 'Resend in ${_resendCountdown}s'
                      : 'Resend OTP',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: _resendCountdown > 0
                        ? const Color(0xFF64748B)
                        : _emeraldDark,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildConsentRow({
    required Key checkboxKey,
    required bool value,
    required String prefix,
    required String linkLabel,
    required String route,
    required ValueChanged<bool?> onChanged,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 24,
          height: 24,
          child: Checkbox(
            key: checkboxKey,
            value: value,
            activeColor: _emerald,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
            onChanged: onChanged,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  prefix,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF334155),
                  ),
                ),
                GestureDetector(
                  onTap: () => Navigator.of(context).pushNamed(route),
                  child: Text(
                    linkLabel,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: _emerald,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
                const Text(
                  '.',
                  style: TextStyle(fontSize: 12.5, color: Color(0xFF334155)),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
