import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/security/biometric_service.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/screens/authenticator_setup_screen.dart';
import '../../auth/services/auth_api_service.dart';
import '../services/profile_api_service.dart';
import 'active_sessions_screen.dart';

class AccountSecurityScreen extends StatefulWidget {
  final Map<String, dynamic>? initialSecurityStatus;

  const AccountSecurityScreen({super.key, this.initialSecurityStatus});

  static Future<void> show(BuildContext context) {
    return Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const AccountSecurityScreen()));
  }

  @override
  State<AccountSecurityScreen> createState() => _AccountSecurityScreenState();
}

class _AccountSecurityScreenState extends State<AccountSecurityScreen> {
  final _formKey = GlobalKey<FormState>();
  final _oldPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _obscureOld = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _isSubmitting = false;

  bool _biometricAvailable = false;
  bool _biometricEnabled = false;
  String _biometricLabel = 'Biometric Lock';

  bool _loadingSecurityStatus = true;
  String? _registeredEmail;
  bool _emailVerified = false;
  bool _mfaEnabled = false;
  List<Map<String, dynamic>> _mfaFactors = const [];
  List<Map<String, dynamic>> _securityEvents = const [];

  @override
  void initState() {
    super.initState();
    _initBiometrics();
    if (widget.initialSecurityStatus != null) {
      _applySecurityStatus(widget.initialSecurityStatus!);
    } else {
      _loadSecurityStatus();
    }
  }

  void _applySecurityStatus(Map<String, dynamic> status) {
    final factors = (status['factors'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final events = (status['recentEvents'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    _loadingSecurityStatus = false;
    _registeredEmail = status['email']?.toString();
    _emailVerified = status['emailVerified'] == true;
    _mfaEnabled = status['mfaEnabled'] == true && factors.isNotEmpty;
    _mfaFactors = factors;
    _securityEvents = events;
  }

  Future<void> _loadSecurityStatus() async {
    try {
      final status = await AuthApiService.getSecurityStatus();
      if (!mounted) return;
      setState(() => _applySecurityStatus(status));
    } catch (_) {
      if (mounted) {
        setState(() => _loadingSecurityStatus = false);
      }
    }
  }

  Future<void> _openAuthenticatorSetup() async {
    final enabled = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const AuthenticatorSetupScreen()),
    );
    if (enabled == true) {
      await _loadSecurityStatus();
    }
  }

  Future<void> _disableAuthenticator(String factorId) async {
    final ctrl = TextEditingController();
    final passwordOrCode = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Disable Authenticator'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Enter your 6-digit authenticator code or current password to disable 2FA:',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: '6-digit code or password',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Disable 2FA'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (passwordOrCode == null || passwordOrCode.isEmpty) return;

    try {
      final isCode = RegExp(r'^\d{6}$').hasMatch(passwordOrCode);
      await AuthApiService.unenrollTotp(
        factorId: factorId,
        code: isCode ? passwordOrCode : null,
        password: isCode ? null : passwordOrCode,
      );
      await _loadSecurityStatus();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Authenticator removed.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceFirst('Exception: ', '')),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _secureLogout() async {
    try {
      await context.read<AuthProvider>().logout();
    } catch (_) {}
    if (mounted) {
      Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);
    }
  }

  Future<void> _initBiometrics() async {
    final available = await BiometricService.isBiometricsAvailable();
    final enabled = await BiometricService.isBiometricLockEnabled();
    final label = await BiometricService.getBiometricLabel();
    if (mounted) {
      setState(() {
        _biometricAvailable = available;
        _biometricEnabled = enabled;
        _biometricLabel = label;
      });
    }
  }

  Future<void> _toggleBiometrics(bool value) async {
    if (value) {
      final authed = await BiometricService.authenticate(
        reason: 'Confirm your biometric identity to enable $_biometricLabel',
      );
      if (authed) {
        await BiometricService.setBiometricLockEnabled(true);
        if (mounted) {
          setState(() => _biometricEnabled = true);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('$_biometricLabel enabled for app protection.'),
              backgroundColor: AppColors.success,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    } else {
      await BiometricService.setBiometricLockEnabled(false);
      if (mounted) {
        setState(() => _biometricEnabled = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Biometric Lock disabled.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Widget _buildMfaAndStatusCard(BuildContext context) {
    final emailDisplay =
        _registeredEmail ??
        context.read<AuthProvider>().currentUser?.email ??
        'Signed in account';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.verified_user_outlined,
                color: AppColors.primary,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Account & Two-Factor Security',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
              if (_loadingSecurityStatus)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            emailDisplay,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              Chip(
                label: Text(
                  _emailVerified ? 'Email Verified' : 'Email Unverified',
                  style: const TextStyle(fontSize: 11.5),
                ),
                backgroundColor: _emailVerified
                    ? const Color(0xFFDCFCE7)
                    : const Color(0xFFFEF3C7),
              ),
              Chip(
                key: const Key('security_mfa_status_chip'),
                label: Text(
                  _mfaEnabled ? 'Authenticator: Enabled' : 'Authenticator: Off',
                  style: const TextStyle(fontSize: 11.5),
                ),
                backgroundColor: _mfaEnabled
                    ? const Color(0xFFDBEAFE)
                    : const Color(0xFFF1F5F9),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (!_mfaEnabled)
            FilledButton.icon(
              key: const Key('security_enable_mfa_btn'),
              style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
              onPressed: _openAuthenticatorSetup,
              icon: const Icon(Icons.qr_code_2_rounded, size: 18),
              label: const Text('Enable Google Authenticator'),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final f in _mfaFactors)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(
                      Icons.phonelink_lock_rounded,
                      color: AppColors.primary,
                    ),
                    title: Text(
                      f['friendlyName']?.toString() ?? 'Authenticator',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      'Verified • ${f['issuer'] ?? 'JM Vertex Docs'}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: TextButton(
                      key: const Key('security_disable_mfa_btn'),
                      onPressed: () =>
                          _disableAuthenticator(f['id'].toString()),
                      child: const Text(
                        'Disable',
                        style: TextStyle(color: AppColors.error),
                      ),
                    ),
                  ),
              ],
            ),
          if (_securityEvents.isNotEmpty) ...[
            const Divider(height: 20),
            const Text(
              'Recent Security Activity',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            for (final ev in _securityEvents.take(4))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(
                  '• ${ev['eventType']}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF475569),
                  ),
                ),
              ),
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const Key('security_logout_btn'),
            onPressed: _secureLogout,
            icon: const Icon(Icons.logout_rounded, size: 18),
            label: const Text('Secure Logout'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _oldPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _updatePassword() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSubmitting = true);

    try {
      await ProfileApiService.changePassword(
        oldPassword: _oldPasswordController.text,
        newPassword: _newPasswordController.text,
      );

      if (mounted) {
        _oldPasswordController.clear();
        _newPasswordController.clear();
        _confirmPasswordController.clear();

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.passwordChangedSuccess),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceAll('Exception: ', '')),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _confirmDeleteAccount() async {
    final confirmController = TextEditingController();
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.delete_forever_rounded, color: AppColors.error),
            const SizedBox(width: 8),
            Text(context.l10n.deleteAccountTitle),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.l10n.deleteAccountIrreversible,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                context.l10n.typeDeleteToConfirm,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: confirmController,
                decoration: const InputDecoration(
                  hintText: 'DELETE',
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(context.l10n.cancel),
          ),
          ElevatedButton(
            onPressed: () {
              if (confirmController.text.trim() == 'DELETE') {
                Navigator.of(ctx).pop(true);
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            child: Text(context.l10n.confirmDelete),
          ),
        ],
      ),
    );

    if (shouldDelete != true) return;

    try {
      await ProfileApiService.deleteAccount();
      if (mounted) {
        Navigator.of(context)
            .pushNamedAndRemoveUntil('/login', (route) => false);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to delete account: $e'),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(title: Text(context.l10n.securityAndPassword)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildMfaAndStatusCard(context),
            const SizedBox(height: 16),
            // Change Password Card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.surfaceCardColor(context),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.borderColor(context)),
                boxShadow: AppColors.subtleShadow,
              ),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.changeAccountPassword,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textColor(context),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      context.l10n.changePasswordInstructions,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                    const SizedBox(height: 18),
                    TextFormField(
                      controller: _oldPasswordController,
                      obscureText: _obscureOld,
                      decoration: InputDecoration(
                        labelText: context.l10n.currentPassword,
                        prefixIcon: const Icon(
                          Icons.lock_clock_rounded,
                          color: AppColors.primary,
                        ),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscureOld
                                ? Icons.visibility_off
                                : Icons.visibility,
                          ),
                          onPressed: () =>
                              setState(() => _obscureOld = !_obscureOld),
                        ),
                      ),
                      validator: (val) => (val == null || val.isEmpty)
                          ? context.l10n.pleaseEnterCurrentPassword
                          : null,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _newPasswordController,
                      obscureText: _obscureNew,
                      decoration: InputDecoration(
                        labelText: context.l10n.newPassword,
                        prefixIcon: const Icon(
                          Icons.lock_outline_rounded,
                          color: AppColors.primary,
                        ),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscureNew
                                ? Icons.visibility_off
                                : Icons.visibility,
                          ),
                          onPressed: () =>
                              setState(() => _obscureNew = !_obscureNew),
                        ),
                      ),
                      validator: (val) {
                        if (val == null || val.isEmpty)
                          return context.l10n.pleaseEnterNewPassword;
                        if (val.length < 8)
                          return context.l10n.passwordTooShort;
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _confirmPasswordController,
                      obscureText: _obscureConfirm,
                      decoration: InputDecoration(
                        labelText: context.l10n.confirmNewPassword,
                        prefixIcon: const Icon(
                          Icons.check_circle_outline_rounded,
                          color: AppColors.primary,
                        ),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscureConfirm
                                ? Icons.visibility_off
                                : Icons.visibility,
                          ),
                          onPressed: () => setState(
                            () => _obscureConfirm = !_obscureConfirm,
                          ),
                        ),
                      ),
                      validator: (val) {
                        if (val != _newPasswordController.text)
                          return context.l10n.passwordsDoNotMatch;
                        return null;
                      },
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _isSubmitting ? null : _updatePassword,
                        child: _isSubmitting
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  color: Colors.white,
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(context.l10n.updatePassword),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Biometric Vault Protection Card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.surfaceCardColor(context),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.borderColor(context)),
                boxShadow: AppColors.subtleShadow,
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.success.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.fingerprint_rounded,
                      color: AppColors.success,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _biometricLabel,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textColor(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _biometricAvailable
                              ? context.l10n.requireBiometricConfirmation
                              : context.l10n.biometricsUnavailable,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondaryColor(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: _biometricEnabled,
                    onChanged: _biometricAvailable ? _toggleBiometrics : null,
                    activeThumbColor: AppColors.primary,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Active Sessions Link Card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.surfaceCardColor(context),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.borderColor(context)),
                boxShadow: AppColors.subtleShadow,
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.devices_rounded,
                      color: AppColors.primary,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.l10n.deviceSessions,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textColor(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          context.l10n.manageActiveLogins,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondaryColor(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.arrow_forward_ios_rounded, size: 16),
                    onPressed: () => ActiveSessionsScreen.show(context),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Danger Zone
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.error.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: AppColors.error.withValues(alpha: 0.2),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.warning_amber_rounded,
                        color: AppColors.error,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        context.l10n.dangerZone,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.error,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    context.l10n.dangerZoneWarning,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondaryColor(context),
                    ),
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: _confirmDeleteAccount,
                    icon: const Icon(
                      Icons.delete_forever_rounded,
                      color: AppColors.error,
                    ),
                    label: Text(
                      context.l10n.deleteAccountAndVault,
                      style: const TextStyle(color: AppColors.error),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: AppColors.error),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }
}
