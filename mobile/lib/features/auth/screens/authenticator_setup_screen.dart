import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/constants/app_colors.dart';
import '../services/auth_api_service.dart';

/// Screen 7: Google Authenticator TOTP 2FA Setup.
class AuthenticatorSetupScreen extends StatefulWidget {
  const AuthenticatorSetupScreen({super.key});

  @override
  State<AuthenticatorSetupScreen> createState() =>
      _AuthenticatorSetupScreenState();
}

class _AuthenticatorSetupScreenState extends State<AuthenticatorSetupScreen> {
  final _codeController = TextEditingController();
  bool _isEnrolling = false;
  bool _isVerifying = false;
  bool _isVerified = false;
  String? _errorMessage;

  String? _factorId;
  String? _secret;
  String? _otpauthUri;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _startEnrollment() async {
    setState(() {
      _isEnrolling = true;
      _errorMessage = null;
    });
    try {
      final res = await AuthApiService.enrollTotp(
        friendlyName: 'Vertex Docs Authenticator',
      );
      if (!mounted) return;
      setState(() {
        _isEnrolling = false;
        _factorId = res['factorId']?.toString();
        _secret = res['secret']?.toString();
        _otpauthUri = res['otpauthUri']?.toString();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isEnrolling = false;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _verifyEnrollment() async {
    final code = _codeController.text.trim();
    if (_factorId == null || !RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(
        () =>
            _errorMessage = 'Enter the 6-digit code from Google Authenticator.',
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _isVerifying = true;
      _errorMessage = null;
    });
    try {
      await AuthApiService.verifyTotpEnrollment(
        factorId: _factorId!,
        code: code,
      );
      if (!mounted) return;
      setState(() {
        _isVerifying = false;
        _isVerified = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Google Authenticator two-factor authentication enabled.',
          ),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isVerifying = false;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _copySecret() {
    final sec = _secret;
    if (sec == null || sec.isEmpty) return;
    Clipboard.setData(ClipboardData(text: sec));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Setup key copied to clipboard.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0.5,
        title: const Text(
          'Authenticator Setup',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFBFDBFE)),
                    ),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.shield_outlined,
                              color: Color(0xFF1D4ED8),
                            ),
                            SizedBox(width: 8),
                            Text(
                              'Two-Factor Authentication (2FA)',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF1E3A8A),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Protect your JM Vertex Docs account with a time-based 6-digit code. '
                          'Google Authenticator is completely free on Android and iOS.',
                          style: TextStyle(
                            fontSize: 13,
                            color: Color(0xFF1E40AF),
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  if (_isVerified) ...[
                    Container(
                      key: const Key('mfa_enabled_confirmation'),
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFA7F3D0)),
                      ),
                      child: Column(
                        children: [
                          const Icon(
                            Icons.verified_user_rounded,
                            color: Color(0xFF059669),
                            size: 48,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Authenticator Enabled',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF064E3B),
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Your account now requires a 6-digit code from Google Authenticator on sign in.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Color(0xFF047857)),
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              onPressed: () => Navigator.of(context).pop(true),
                              child: const Text('Done'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else if (_otpauthUri == null) ...[
                    FilledButton.icon(
                      key: const Key('mfa_enable_authenticator_btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        minimumSize: const Size(double.infinity, 50),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _isEnrolling ? null : _startEnrollment,
                      icon: _isEnrolling
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.qr_code_2_rounded),
                      label: const Text(
                        'Enable Authenticator',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ] else ...[
                    const Text(
                      '1. Scan this QR code in Google Authenticator',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: QrImageView(
                          key: const Key('mfa_totp_qr_view'),
                          data: _otpauthUri!,
                          size: 190,
                          backgroundColor: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Or enter this setup key manually in Google Authenticator:',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFCBD5E1)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: SelectableText(
                              _secret ?? '',
                              key: const Key('mfa_manual_secret_text'),
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          IconButton(
                            key: const Key('mfa_copy_secret_btn'),
                            tooltip: 'Copy setup key',
                            onPressed: _copySecret,
                            icon: const Icon(Icons.copy_rounded, size: 19),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      '2. Enter the 6-digit code shown in your app',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const Key('mfa_setup_code_field'),
                      controller: _codeController,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 6,
                      ),
                      decoration: InputDecoration(
                        counterText: '',
                        hintText: '000000',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      key: const Key('mfa_verify_enroll_btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        minimumSize: const Size(double.infinity, 50),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _isVerifying ? null : _verifyEnrollment,
                      child: _isVerifying
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text(
                              'Verify & Activate',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                    ),
                  ],

                  if (_errorMessage != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _errorMessage!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppColors.error,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
